import Core
import Foundation
import Synchronization

/// Reads the app in front with a language model of our own and answers one question about it: what is the next thing to use?
///
/// It works on its own thread. It reads ahead while nobody is talking, and it only ever answers the newest question: by the time an
/// older one would be answered, the person has said more.
public final class Picker: @unchecked Sendable {
    /// After `failed` it tries again with the next question. Until then it holds on to no memory.
    public enum State: Sendable, Equatable { case resting, loading, ready, failed(Trouble) }
    /// Work that takes time outside the readings of the model.
    public enum Work: Sendable { case page, clues, windows, text, apps }
    /// What it reads, each on top of the one before it: the instructions, the app's menus, the window, and what is going on right now.
    /// What is out of sight comes on top of the window too, but it is only needed when the window alone gives no good answer.
    public enum Part: Int, Sendable, CaseIterable {
        case lesson, menus, window, now, further, nowFurther

        var below: Part {
            switch self {
            case .lesson, .menus: .lesson
            case .window: .menus
            case .now, .further: .window
            case .nowFurther: .further
            }
        }

        /// The most tokens it may take, so that all of them always fit. Only apps with menus in a language of many signs come near it.
        var most: Int {
            switch self {
            case .lesson: .max
            case .menus: 2400
            case .window: 2800
            case .further: 1200
            case .now, .nowFurther: 600
            }
        }
    }
    public enum News: Sendable {
        case state(State), picked(Pick)
        case progress(Progress)
        /// It has no answer to this one, and why not. Every question gets one of the two, unless a newer one came in between.
        case noAnswer(Ask, String)
        /// The likeliest answers to one question, for the log, and the chance that what the model would like to say is there at all.
        case weighed([(name: String, chance: Double)], here: Double)
        /// How likely it is that nothing is left of the request, and what is, as far as the model can say.
        case left(String?, nothing: Double)
        /// It has answered a question from a window. How sure it is of these words, and how likely that the window doesn't say it at all.
        case told(sure: Double, missing: Double)
        /// This command works in the folder that is open, whatever is selected.
        case needsNothing(String)
        /// So many tokens were read, in so many seconds.
        case read(Part, Int, Double)
        case spent(Work, Double)
        /// Everything that can be read ahead has been read.
        case caughtUp
    }

    private struct Inbox {
        var screen: Screen?, ask: Ask?, wish: Wish?, ahead: Ask?
        var waking = false, working = false, inUse = false, tight = false, dropped = false
        var isIdle: Bool { !inUse && !working }
        var canPrepare: Bool { isIdle && !tight }
        var canReadAhead: Bool { !dropped && (inUse || !tight) }
        /// How many requests have come, and how often everything has been dropped. An answer that is being written is about something nobody wants any more once
        /// one of these is another number.
        var asks = 0, drops = 0
    }
    /// A question about what a window says. `hears` gets the answer as far as it has come, and says whether anybody still wants it.
    private struct Wish {
        let said: String, title: String, lines: [String], day: String, last: Reply.Answered?, isGuess: Bool, asks: Int, drops: Int
        let hears: @Sendable (String) -> Void
        let done: @Sendable (String?) -> Void
    }
    private struct Text {
        var text: String?, tokens: [Int32] = []
        /// How many of them have been read, and how long that took. Nil until there is a copy to read on.
        var read: Int?, seconds = 0.0
        var isRead: Bool { text != nil && read == tokens.count }
        var unread: Int { tokens.count - (read ?? 0) }
    }

    /// What only some requests need. The model reads it on top of the instructions, on one of the copies for the menus of other apps.
    private enum Extra {
        /// How sums are written.
        case sums
        /// How to say what is left of a request. Every request with more than one step needs it, so it has a copy of its own.
        case rest
        /// How to answer a question about what a window says. This one and the next don't go on from the instructions.
        case reply
        /// How to write a message to somebody.
        case message
        var text: String { switch self { case .sums: Lesson.sums; case .rest: Lesson.rest; case .reply: Reply.lesson; case .message: Message.lesson } }
        var isAlone: Bool { self == .reply || self == .message }
    }
    /// The menus of an app that was in front a while ago, and the copy the model has read them on. Or, without a page, something extra.
    private struct Known {
        let page: Page?, bundle: String, extra: Extra?, count: Int, copy: Int
        /// How far it has got with that.
        var read: Int
    }

    /// Every copy of what the model has read costs memory, whether it is used or not. Two are for guessing.
    private static let guesses = (Part.allCases.count, Part.allCases.count + 1)
    /// The next ones are for the menus of the apps used last. Reading them takes longer than reading a window, and they hardly ever change. There
    /// is room for three or four apps besides what it reads about answers, messages and sums.
    private static let remembered = (copies: (guesses.1 + 1)...(guesses.1 + 6), tokens: 5400)
    /// One has read the second lesson, which is about where something is that isn't here, and the last one how to say what is left.
    private static let aside = remembered.copies.upperBound + 1, left = aside + 1
    /// The most tokens a request may take, together with the questions that follow from it and the answers it tries.
    private static let question = 1600
    /// How much it reads in one go. In between it looks whether there is something newer to do.
    private static let bite = 160
    /// From here on, an answer is worth acting on. Below it, it looks at what is out of sight too.
    public static let sureEnough = 0.5
    /// From here on nobody looks for a file that is called like what they said.
    private static let sureOfFile = Gate.surely
    /// How sure the model has to be of a sum it writes. The same sum can be written in several ways, which share its
    /// chance. Below that they are asked, as long as it is more than a wild guess.
    private static let sureOfSum = 0.35, guessedSum = 0.1
    /// How much more likely it gets that they want something worked out once the model can write it as a sum.
    private static let sumSays = 15.0
    /// An answer with this much leaves so little for the others that nobody has to look for them.
    private static let enough = 0.7
    /// The same for which of their words go somewhere.
    private static let enoughWords = 0.4
    /// How sure it has to be of a place. The same thing can be said to be there in several ways, and all of those count together.
    private static let enoughPlaces = Gate.enough(.waits)
    /// The most tokens of a window that go into one answer, and the most of the answer itself.
    private static let reply = (window: 1300, answer: 200)
    /// The most tokens of a message. Nobody says more than that in one go.
    private static let longestMessage = 300
    /// How likely it is that the window doesn't say it when an answer isn't worth showing to somebody who may have wanted something else, and when there is no
    /// other answer.
    private static let maybeMissing = 0.1, surelyMissing = 0.4

    private let file: URL, saved: URL?
    private let queue = DispatchQueue(label: "picker", qos: .userInteractive)
    private let inbox = Mutex(Inbox())
    private let apps: @Sendable () -> [String]
    private let canUse: @Sendable (Int) -> Bool?
    private let lookAround: @Sendable () -> Open.List
    private let windows = Mutex<Windows?>(nil)
    private let files: @Sendable (String) -> [String]?
    private let text: @Sendable () -> WindowText?
    private let isWord: @Sendable (String) -> Bool
    /// The command that was still gray a while after these steps. Nobody waits for it twice.
    private var waited: (command: Int, done: [String])?
    private static let momentOfGray = 0.6
    private let tell: @Sendable (News) -> Void
    /// Loads the model. A test puts a pretend one in its place.
    var makeModel = Model.init(file:copies:progress:room:)
    private var model: Model?
    private var state = State.resting
    var keepsFor = DispatchTimeInterval.seconds(60 * 60)
    private let idle: DispatchSourceTimer
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical])
    private var drops = 0

    private var parts = [Text](repeating: Text(), count: Part.allCases.count)
    /// The one used last comes last.
    private var known: [Known] = []
    private var installed: [String] = [], withApps: URL?
    /// The disk may stay full for many sessions. Only a real request is worth another reading then.
    private var tried = Set<URL>()
    /// The window as it was when it was read, and as it is now.
    private var base: Screen?, screen: Screen?
    private var previous: Open?
    private var page: Page?, tokens: [String: [Int32]] = [:]
    /// The best answers to the words so far, which are the first guesses for the next ones about the same step.
    private var likely: [String] = [], step: [Int] = []
    /// What the model has said on top of exactly what it has read by now. Right after a step the window is looked at several times, and mostly it still
    /// reads the same. Then only the rules are gone through again, with what is there now, and the model isn't asked twice.
    private struct Question: Hashable { let part: Part, text: [Int32], names: [String], enough: Double }
    private var said: [Question: Model.Found] = [:]
    /// What the first copy for guessing has read, and on top of which part. Most questions go on from the one before.
    private var held: (part: Part, text: [Int32])?
    /// The question it is working on, how it ends, and whether the one that came in last makes that pointless.
    private var asked: Ask?, ending: String?, outdated: (by: Ask, isIt: Bool)?
    /// The question that what can be seen gave no good answer to.
    private var unsure: (now: String, words: [Int32])?
    /// What could be used in each app while nothing was selected, and what couldn't.
    private var forNothing: [String: [String: Bool]] = [:]
    /// How much of what the model would have said last is there at all.
    private var here = 1.0
    /// Every word they said for this request.
    private var heard: Set<String> = [], wantsLine = false, asks = false
    /// The same with what isn't in `heard` because it is only what is left of the request, in the model's words. Those can leave out which card it was.
    private var everything: Set<String> = []
    /// The one they count to, and the words they do it in.
    private var theOne: (id: Int, said: String)?
    /// The last words that were said in full.
    private var full: (said: String, after: Earlier, text: String)?
    /// The last message it wrote for them.
    private var composed: (said: String, text: String)?
    /// The last sum they wanted worked out.
    private var summed: (said: String, after: Earlier?, text: String, chance: Double)?
    /// The keys of the calculator that is in front.
    private var keypad: Keypad?
    /// The second lesson, and how much of it has been read. Nil as long as nobody has looked whether it is on disk.
    private var second: (tokens: [Int32], read: Int)?
    /// Every word in the window that is in front, for finding out what isn't there.
    private var words: Clues.Words?, all: (text: WindowText, words: Clues.Words)?
    /// What else was open when that was needed last, and for which request.
    private var surroundings: (request: Int, list: Open.List)?
    private var usedPartialList = false
    private var retriedRequest: Int?
    /// Where the last thing was that they were looking for, and what was left of their last request.
    private var sought: (text: String, places: [(place: Aside.Place, name: String, chance: Double)])?, leftOver: (question: String, nothing: Double, text: String?, wrote: Bool)?
    /// What they name is open in another window, or nothing here goes by it. What is out of sight doesn't have it either, and on a long page that takes seconds to
    /// read. So that has to wait until it is clear that they mean this window after all.
    private var staysInSight = false, readsOn = false
    /// After how many steps of a request it has looked for the way to something that isn't on the page.
    private var led: (request: Int, at: Set<Int>)?
    /// The last question that the window didn't answer.
    private var missing: (said: String, window: String)?
    /// What the names in their last request stand for, and which files of theirs are called like something in it, as far as somebody had to know.
    private var facts: (request: Int, kinds: [String: Aside.Kind], files: [String: [String]?]) = (-1, [:], [:])

    /// `saved` is a folder for what the model has read of the instructions, so that it only has to read them once.
    /// `canUse` asks the app whether something can be used at this moment, or gives nil when nobody knows. `others` says what is open besides the window in front,
    /// `files` what files and folders of theirs with these words in their name are called, nil when nobody knows, `text` everything that is written in the window,
    /// and `isWord` whether a word is in the dictionary.
    public init(file: URL, saved: URL? = nil, apps: @escaping @Sendable () -> [String] = { [] }, canUse: @escaping @Sendable (Int) -> Bool? = { _ in nil }, others: @escaping @Sendable () -> Open.List = { ([], false) },
                files: @escaping @Sendable (String) -> [String]? = { _ in nil }, text: @escaping @Sendable () -> WindowText? = { nil }, isWord: @escaping @Sendable (String) -> Bool = { _ in true },
                tell: @escaping @Sendable (News) -> Void) {
        (self.file, self.saved, self.apps, self.canUse, lookAround, self.files, self.text, self.isWord, self.tell) = (file, saved, apps, canUse, others, files, text, isWord, tell)
        idle = DispatchSource.makeTimerSource(queue: queue)
        idle.setEventHandler { [weak self] in
            if let self, self.inbox.withLock(\.isIdle) { self.letGo() }
        }
        idle.activate()
        pressure.setEventHandler { [weak self] in
            guard let self else { return }
            self.memoryIsTight(!self.pressure.data.isDisjoint(with: [.warning, .critical]))
        }
        pressure.activate()
    }

    // MARK: From outside

    /// Loads the model if needed. Then it reads what any request may need, so that the first one doesn't have to wait for that.
    public func wake() { add { $0.waking = true } }

    /// The hour starts when the session ends. Even a long pause between steps mustn't cost another start.
    package func use(_ active: Bool) {
        let wasActive = inbox.withLock { box in defer { box.inUse = active }; return box.inUse }
        guard active != wasActive else { return }
        if active { idle.schedule(wallDeadline: .distantFuture) } else {
            queue.async { self.whenIdle() }
            prepare()
        }
    }

    func memoryIsTight(_ tight: Bool) {
        inbox.withLock { $0.tight = tight }
        if tight { queue.async { self.whenIdle() } }
    }

    private func whenIdle() {
        guard model != nil, let tight = inbox.withLock({ $0.isIdle ? $0.tight : nil }) else { return }
        if tight { letGo() } else { idle.schedule(wallDeadline: .now() + keepsFor) }
    }

    /// The list changes even when the instructions haven't. Check the very file that a start would use, without clearing any old ones.
    public var isPrepared: Bool { saved == nil || isPrepared(for: apps()) }

    package func isPrepared(for list: [String]) -> Bool {
        guard let url = savedList(list) else { return true }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Only what has to be read before the first question. A session starting meanwhile can use that same model.
    package func prepare() {
        guard saved != nil else { return }
        queue.async(qos: .utility) {
            guard self.inbox.withLock(\.canPrepare) else { return }
            let list = self.apps()
            let wasLoaded = self.model != nil
            guard !wasLoaded || list != self.installed, let file = self.savedList(list),
                  !FileManager.default.fileExists(atPath: file.path), self.inbox.withLock(\.canPrepare), self.tried.insert(file).inserted else { return }
            self.load(list)
            // A change of list starts the model again. Give it back the hour it had before.
            if wasLoaded { self.whenIdle() } else if self.inbox.withLock(\.isIdle) { self.letGo() }
        }
    }

    /// Has the graphics part break down, as it does when the Mac runs out of memory. Only for trying out what happens then.
    package func pretendBroken() { queue.async { self.model?.pretendBroken() } }

    /// For comparing requests from a file. Start each with the instructions ready but no part of any window read.
    package func forgetWindows() async {
        drop()
        await withCheckedContinuation { done in
            queue.async {
                if let model = self.model {
                    self.set(.menus, nil, model)
                    for old in self.known where old.page != nil { model.forget(old.copy) }
                    self.known.removeAll { $0.page != nil }
                    (self.screen, self.page, self.base, self.unsure, self.said, self.leftOver) = (nil, nil, nil, nil, [:], nil)
                }
                done.resume()
            }
        }
    }

    /// Lets go of the model and its memory.
    public func rest() async {
        await withCheckedContinuation { done in
            queue.async {
                self.letGo()
                done.resume()
            }
        }
    }

    public func read(_ screen: Screen) { add { $0.screen = screen } }

    package func prepareRest(_ ask: Ask) { add { $0.ahead = ask } }

    public func ask(_ ask: Ask) {
        add { box in
            windows.withLock { if $0?.request != ask.request { $0 = Windows(ask.request, lookAround) } }
            (box.ask, box.asks, box.ahead) = (ask, box.asks + 1, nil)
        }
    }

    /// Take the list for the question on the model's thread. A newer one may already be on its way.
    private var others: @Sendable () -> Open.List {
        let reading = windows.withLock { $0?.request == asked?.request ? $0 : nil }
        return { reading?.open() ?? ([], true) }
    }

    /// Answers a question from what a window says. `hears` gets the answer as far as it has come. Nil when it was dropped, when they ask for something else
    /// meanwhile, or when it can't. With `isGuess` nobody knows whether the answer is in there. Then it is also nil when the model isn't sure of that.
    /// `last` is the question before it, when that has just been answered.
    public func reply(to said: String, from title: String, _ lines: [String], on day: String, after last: Reply.Answered? = nil, isGuess: Bool, hears: @escaping @Sendable (String) -> Void) async -> String? {
        await withCheckedContinuation { done in
            add { box in
                box.wish?.done(nil)
                box.wish = Wish(said: said, title: title, lines: lines, day: day, last: last, isGuess: isGuess, asks: box.asks, drops: box.drops, hears: hears) { done.resume(returning: $0) }
            }
        }
    }

    /// Forgets what is still waiting, and stops writing.
    public func drop() {
        inbox.withLock { box in
            windows.withLock { $0 = nil }
            box.wish?.done(nil)
            (box.ask, box.wish, box.screen, box.drops, box.dropped, box.ahead) = (nil, nil, nil, box.drops + 1, true, nil)
        }
    }

    private func add(_ change: (inout Inbox) -> Void) {
        let start = inbox.withLock { box in
            change(&box)
            box.dropped = false
            defer { box.working = true }
            return !box.working
        }
        if start { queue.async { self.work() } }
    }

    // MARK: Loading

    private func change(_ new: State) {
        guard new != state else { return }
        state = new
        tell(.state(new))
    }

    private func letGo() {
        idle.schedule(wallDeadline: .distantFuture)
        (model, base, screen, page, tokens, likely, known, said, second) = (nil, nil, nil, nil, [:], [], [], [:], nil)
        for part in parts.indices { parts[part] = Text() }
        change(.resting)
    }

    private func load(_ list: [String]? = nil) {
        // The list belongs to the instructions. It may have changed since the last request.
        let current = list ?? (model == nil ? nil : apps())
        if let current, model != nil {
            guard current != installed else { return }
            let screen = screen
            letGo()
            self.screen = screen
        }
        change(.loading)
        do {
            Model.fetch(file)
            installed = current ?? apps()
            withApps = savedList(installed).flatMap(place)
            let ready = withApps.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            if let lesson = ready ?? kept { Model.fetch(lesson) }
            if list == nil { for file in [asideKept, replyKept].compactMap(\.self) { Model.fetch(file) } }
            // All of it has to fit at once, also when the instructions get longer or somebody has hundreds of apps.
            let new = try makeModel(file, Self.left + 1, { [tell] in tell(.progress(.load($0))) }) { count in
                Part.allCases.dropFirst().reduce([Lesson.text, named, Lesson.rest, Aside.lesson].reduce(Self.question + Self.remembered.tokens) { $0 + count($1) }) { $0 + $1.most }
            }
            try learn(new)
            model = new
            change(.ready)
        } catch {
            giveUp(error)
        }
    }

    private func names(_ list: [String]) -> String { "Apps on this Mac: \(list.joined(separator: ", "))\n\n" }
    private var named: String { names(installed) }
    private func savedList(_ list: [String]) -> URL? { saved.map { $0.appending(path: name(for: file, "apps-", Lesson.text + names(list))) } }
    private var kept: URL? { saved.map { $0.appending(path: name(for: file, "lesson-", Lesson.text)) } }
    private var asideKept: URL? { saved.map { $0.appending(path: name(for: file, "aside-", Aside.lesson)) } }
    private var replyKept: URL? { saved.map { $0.appending(path: name(for: file, "reply-", Reply.lesson)) } }

    /// Reads the instructions, or puts back what an earlier start has read of them.
    private func learn(_ model: Model) throws {
        let start = ContinuousClock.now, lesson = model.tokens(Lesson.text, marks: true), list = model.tokens(named)
        // Only this copy can go to disk. It has never seen a screen or a request. Keep the lesson alone too for when the list changes.
        let all = lesson + list
        if withApps.map({ model.restore(0, as: all, from: $0) }) != true {
            if kept.map({ model.restore(0, as: lesson, from: $0) }) != true {
                try reading(.instructions, lesson, on: 0, then: list.count, model)
                if let kept = kept.flatMap(place) { try model.save(0, as: lesson, to: kept) }
            }
            let began = ContinuousClock.now
            try reading(.apps, list, on: 0, model)
            if let withApps { try model.save(0, as: all, to: withApps) }
            tell(.spent(.apps, (.now - began) / .seconds(1)))
        }
        second = nil
        try model.finish()
        tell(.read(.lesson, lesson.count + list.count, (ContinuousClock.now - start) / .seconds(1)))
        parts[0] = Text(text: "", read: 0)
    }

    /// Without a model there is nothing to do, and holding on to one that can't work only takes memory away from the other apps.
    private func giveUp(_ error: Error) {
        let screen = screen
        letGo()
        self.screen = screen  // Nobody sends it again as long as nothing changes in it, and they may ask again.
        // Another session may have started during the failed load. Its first question belongs to the next try.
        guard inbox.withLock({ box in
            if box.waking { return false }
            box.wish?.done(nil)
            (box.ask, box.wish) = (nil, nil)
            return true
        }) else { return }
        change(.failed(error as? Model.Failure == .noFile ? .noModel : .noMemory))
    }

    /// Another model, or a newer one, must not use what this one has read. Neither must newer instructions.
    private func name(for file: URL, _ start: String, _ text: String) -> String {
        let facts = (try? FileManager.default.attributesOfItem(atPath: file.path)) ?? [:]
        let sign = "\(file.path) \(facts[.size] ?? 0) \((facts[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) \(text)"
        return start + String(sign.utf8.reduce(14_695_981_039_346_656_037 as UInt64) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }, radix: 36) + ".state"
    }

    /// The old list goes even if there isn't room for the new one. A start that was cut short may have left a piece behind too.
    private func place(for kept: URL) -> URL? {
        let folder = kept.deletingLastPathComponent(), files = FileManager.default, prefix = kept.lastPathComponent.prefix { $0 != "-" } + "-"
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                let name = file.lastPathComponent
                if name.hasPrefix(prefix), name != kept.lastPathComponent, name.hasSuffix(".state") || name.hasSuffix(".state.new") { try files.removeItem(at: file) }
            }
            return kept
        } catch { return nil }
    }

    // MARK: Working

    private func work() {
        defer { whenIdle() }
        while true {
            let job: (load: Bool, screen: Screen?, ask: Ask?, wish: Wish?, ahead: Ask?)? = inbox.withLock { box in
                // After a failure a new window can wait for a question or another start.
                if case .failed = state, !box.waking, box.ask == nil, box.wish == nil { box.working = false; return nil }
                if box.waking || model == nil {
                    // After a drop and a new start the model may still be here, but the last window belongs to the previous session.
                    if box.waking, box.drops != drops { screen = nil }
                    box.waking = false
                    return (true, nil, nil, nil, nil)
                }
                // Without a window there is nothing to answer with. And as long as somebody waits for what the window says, that goes first: when it is in
                // there, nobody has to know any more what else could be done about it.
                let ask = screen == nil && box.screen == nil || box.wish != nil ? nil : box.ask
                guard box.screen != nil || ask != nil || box.wish != nil || box.ahead != nil || box.ask == nil && box.canReadAhead && (partToRead != nil || needed != nil || needsAside) else { box.working = false; return nil }
                if drops != box.drops { (surroundings, previous) = (nil, nil) }
                drops = box.drops
                defer { (box.screen, box.wish, box.ahead) = (nil, nil, nil); if ask != nil { box.ask = nil } }
                return (false, box.screen, ask, box.wish, box.ahead)
            }
            guard let job else {
                if model != nil { tell(.caughtUp) }
                return
            }
            guard !job.load, let model else { load(); continue }
            if let new = job.screen { look(at: new, model) }
            if let wish = job.wish {
                let text = reply(to: wish, model)
                if wish.isGuess, let text, !Reply.isMissing(text) { inbox.withLock { box in if box.asks == wish.asks { box.ask = nil } } }
                wish.done(text)
            }
            if let ask = job.ask { reply(to: ask, model) } else if let ahead = job.ahead, Self.shouldAsk(ahead, keypad: keypad) {
                do { _ = try rest(of: ahead, model, writing: false) } catch { recover(model) }
            } else if job.screen == nil, job.wish == nil, let part = partToRead {
                do { _ = try readOn(part, model, most: 1) } catch { recover(model) }
            } else if job.screen == nil, job.wish == nil, let needed {
                // While nobody is asking, a window that has just arrived comes before the rest of the instructions.
                do { _ = try read(needed, model) { self.inbox.withLock { $0.canReadAhead && $0.screen == nil && $0.ask == nil && $0.wish == nil } } } catch { recover(model) }
            } else if job.screen == nil, job.wish == nil, needsAside {
                do { _ = try readAside(model, most: 1) } catch { recover(model) }
            }
        }
    }

    /// Writes an answer.
    private func reply(to wish: Wish, _ model: Model) -> String? {
        let isWanted = { self.inbox.withLock { ($0.asks, $0.drops) == (wish.asks, wish.drops) } }
        for isLast in [false, true] {
            do {
                guard isWanted() else { return nil }
                let window = model.tokens(Reply.window(wish.title, wish.lines)).prefix(Self.reply.window)
                let all = model.tokens(Lesson.asks, marks: true) + window + model.tokens(Reply.question(wish.said, on: wish.day, after: wish.last)) + model.tokens(Lesson.answers, marks: true)
                guard let start = try read(.reply, model, then: all.count - 1, while: isWanted) else { return nil }
                let copy = Self.guesses.0
                held = nil
                defer { model.forget(copy) }
                model.branch(from: start, to: copy)
                guard try reading(.answer, Array(all.dropLast()), on: copy, model, while: isWanted) else { return nil }
                // An answer always sounds sure. How likely "It doesn't say" would have been tells whether it is.
                let none = model.tokens(Reply.missing), other = Self.guesses.1
                model.branch(from: copy, to: other)
                defer { model.forget(other) }
                let chances = try zip(model.readAll([all[all.count - 1]] + none.dropLast(), on: other), none).map { try model.chances(at: $0, of: [$1])[0] }, missing = chances.reduce(1, *)
                guard missing < (wish.isGuess ? Self.maybeMissing : Self.surelyMissing) else {
                    if missing >= Self.surelyMissing { self.missing = (wish.said, wish.title) }
                    tell(.told(sure: 0, missing: missing))
                    return missing < Self.surelyMissing ? nil : Reply.missing
                }
                try model.read([all[all.count - 1]], on: copy)
                // "It doesn't say when" says the same, so the last sign of it makes no difference.
                let new = try model.write(on: copy, most: Self.reply.answer, unless: zip(none, chances).dropLast()) { text in
                    guard isWanted() else { return false }
                    wish.hears(text)
                    return true
                }
                tell(.told(sure: new.chance, missing: missing))
                let text = new.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return isWanted() && !text.isEmpty ? text : nil
            } catch { guard recover(model), !isLast else { return nil } }
        }
        return nil
    }

    /// Never leaves somebody waiting. When something goes wrong in the model, it reads everything once more before it gives up.
    private func reply(to ask: Ask, _ model: Model) {
        tell(.progress(.deciding(true)))
        defer { tell(.progress(.deciding(false))) }
        (asked, ending, outdated) = (ask, nil, nil)
        for isLast in [false, true] {
            var retrying = false
            do {
                if page == nil, let screen { look(at: screen, model) }
                usedPartialList = false
                var pick = try answer(ask, model)
                if usedPartialList, pick?.action == .finished, pick?.name == Page.nothing, retriedRequest != ask.request {
                    try inbox.withLock { box in
                        guard box.ask == nil, box.wish == nil, box.drops == drops else { throw CancellationError() }
                        windows.withLock { $0 = Windows(ask.request, lookAround) }
                    }
                    (retriedRequest, retrying, surroundings) = (ask.request, true, nil)
                    pick = try answer(ask, model)
                    if isNewerWaiting { throw CancellationError() }
                }
                guard !wasDropped else { return }
                if let pick { return tell(.picked(pick)) }
                guard isNewerWaiting else { return tell(.noAnswer(ask, "nothing fits")) }
                // Something about what the window says came in between. That goes first, and then it goes on from here with everything it has read.
                return inbox.withLock { box in if box.ask == nil, box.drops == drops { box.ask = ask } }
            } catch is CancellationError {
                return inbox.withLock { box in
                    guard box.drops == drops else { return }
                    if box.wish != nil, box.ask == nil { box.ask = ask }
                    // More words can belong to the same request. They mustn't wait behind the abandoned search.
                    if retrying, let new = box.ask, new.request == ask.request, new.said != ask.said {
                        surroundings = nil
                        windows.withLock { $0 = Windows(new.request, lookAround) }
                    }
                }
            } catch {
                guard recover(model) else { return }
                if isLast { tell(.noAnswer(ask, "\(error)")) }
            }
        }
    }

    private var wasDropped: Bool { inbox.withLock { $0.drops != drops } }

    /// Whether something came in that goes before what it is working at: a newer request, or a question about what the window says.
    private var isNewerWaiting: Bool { inbox.withLock { $0.ask != nil || $0.wish != nil || $0.drops != drops } }

    /// Whether the window looks different by now from what the question was about. Then nobody waits for its answer any more. When only more words have come,
    /// it still says where this is going, and when the model would be asked exactly the same again, it is the answer to the newer question too.
    private var isOutdated: Bool {
        if inbox.withLock({ $0.wish != nil || $0.drops != drops }) { return true }
        guard let asked, let (new, screen) = inbox.withLock({ box in box.ask.map { ($0, box.screen) } }), (new.request, new.look) != (asked.request, asked.look) else { return false }
        if let seen = outdated, seen.by == new { return seen.isIt }
        let isIt = !readsTheSame(new, on: screen)
        outdated = (new, isIt)
        return isIt
    }

    private func readsTheSame(_ new: Ask, on later: Screen?) -> Bool {
        guard let asked, let old = page, let base, let screen = later ?? screen, new.said == asked.said, new.leansOn == asked.leansOn, old.hasSameMenus(as: screen), Page.isSameWindow(base, screen) else { return false }
        let page = Page(screen, apps: installed, since: old)
        let now = Page.soFar(page.now(screen, since: base), before: new.before, done: new.done)
        return [(Part.menus, page.menus), (.window, page.visible), (.further, page.further), (.now, now)].allSatisfy { parts[$0.rawValue].text ?? "" == $1 }
            && ending.map { $0 == page.words(new.said, new.counted, on: screen) } ?? (new.counted == asked.counted)
    }

    /// After something went wrong in the model. Mostly it is enough to read the window again. When the graphics part has broken down, everything has to be
    /// read again, and that takes a second. False when even that doesn't work.
    @discardableResult private func recover(_ model: Model) -> Bool {
        startOver(model)
        guard model.isBroken else { return true }
        do {
            try model.renew()
            try learn(model)
            return true
        } catch {
            giveUp(error)
            return false
        }
    }

    /// Forgets everything but the instructions. The window is read again when it is needed.
    private func startOver(_ model: Model) {
        for part in Part.allCases.dropFirst() { set(part, nil, model) }
        for one in known { model.forget(one.copy) }
        (base, page, known, said) = (nil, nil, [], [:])
    }

    /// Takes in a new reading of the screen. Only what is really new will be read again.
    private func look(at new: Screen, _ model: Model) {
        let began = ContinuousClock.now
        defer { tell(.spent(.page, (.now - began) / .seconds(1))) }
        if let screen, screen.app != new.app || screen.window != new.window {
            previous = Open(app: screen.app, title: screen.window)
        }
        (screen, keypad, words, all) = (new, Keypad(new), nil, nil)
        let hasMenus = page?.hasSameMenus(as: new) ?? false, isSame = base.map { Page.isSameWindow($0, new) } ?? false
        // They went back to an app they were in before.
        let old = hasMenus ? nil : known.last { $0.page?.hasSameMenus(as: new) ?? false }
        if hasMenus, isSame { page = Page(new, apps: installed, since: page) } else {
            page = Page(new, apps: installed, menusOf: hasMenus ? page : old?.page)
            (base, unsure) = (new, nil)
            if !hasMenus || tokens.count > 5000 { tokens = [:] }
        }
        set(.menus, page!.menus, model)
        if let old {
            model.branch(from: old.copy, to: Part.menus.rawValue)
            parts[Part.menus.rawValue].read = parts[Part.menus.rawValue].tokens.count
            remember(model)
        }
        set(.window, page!.visible, model)
        set(.further, page!.further.isEmpty ? nil : page!.further, model)
        // Which commands of an app don't need a selection can be seen while nothing is selected. The last time counts.
        forNothing[new.bundle, default: [:]].merge(page!.usableForNothing(on: new)) { $1 }
    }

    /// When it is too long, `end` stays, which is how the text ends.
    private func set(_ part: Part, _ text: String?, end: String = "", _ model: Model) {
        guard parts[part.rawValue].text != text else { return }
        var tokens = text.map { model.tokens($0) } ?? []
        if tokens.count > part.most {
            let last = model.tokens(end).suffix(part.most)
            tokens = Array(tokens.prefix(part.most - last.count)) + last
        }
        parts[part.rawValue] = Text(text: text, tokens: tokens)
        said = [:]
        model.forget(part.rawValue)
        startOver(above: part, model)
    }

    /// Keeps the menus it has just read, instead of those that haven't been needed for the longest time.
    private func remember(_ model: Model) {
        // An app that is just starting has none yet, and that isn't worth remembering.
        guard let screen = base, !screen.commands.isEmpty, let page, parts[Part.menus.rawValue].isRead else { return }
        let count = parts[Part.menus.rawValue].tokens.count
        known.removeAll { $0.bundle == screen.bundle }
        guard let copy = room(for: count, model) else { return }
        model.branch(from: Part.menus.rawValue, to: copy)
        known.append(Known(page: page, bundle: screen.bundle, extra: nil, count: count, copy: copy, read: count))
    }

    private func room(for count: Int, _ model: Model) -> Int? {
        func isFull() -> Bool {
            let others = known.filter { $0.copy != Self.left }
            return others.count == Self.remembered.copies.count || others.reduce(count) { $0 + $1.count } > Self.remembered.tokens
        }
        while isFull(), let i = known.firstIndex(where: { $0.copy != Self.left }) { known.remove(at: i) }
        for copy in Self.remembered.copies where !known.contains(where: { $0.copy == copy }) { model.forget(copy) }
        return Self.remembered.copies.first { copy in !known.contains { $0.copy == copy } }
    }

    /// What it will need soon and hasn't read yet: how sums are written while a calculator is in front, how to say what is left after the first step, and how to write to somebody.
    /// How to answer questions is only read ahead when it isn't on disk yet, for the first question ever.
    private var needed: Extra? {
        [keypad == nil ? nil : .sums, .rest, .message, replyKept.map { FileManager.default.fileExists(atPath: $0.path) } ?? true ? nil : .reply].compactMap(\.self)
            .first { extra in !known.contains { $0.extra == extra && $0.read == $0.count } }
    }

    /// The copy on which the model has read that. Nil when something newer came in between, and then it goes on from there the next time.
    private func read(_ extra: Extra, _ model: Model, then more: Int = 0, while isWanted: (() -> Bool)? = nil) throws -> Int? {
        let isAlone = extra.isAlone, tokens = model.tokens(extra.text, marks: isAlone), kept = extra == .reply ? replyKept : nil
        if let i = known.firstIndex(where: { $0.extra == extra }) { known.append(known.remove(at: i)) } else {
            guard let copy = extra == .rest ? Self.left : room(for: tokens.count, model) else { return nil }
            if isAlone { model.forget(copy) } else { model.branch(from: Part.lesson.rawValue, to: copy) }
            let isBack = kept.map { model.restore(copy, as: tokens, from: $0) } == true
            known.append(Known(page: nil, bundle: "", extra: extra, count: tokens.count, copy: copy, read: isBack ? tokens.count : 0))
        }
        let i = known.count - 1
        while known[i].read < tokens.count {
            guard isWanted?() ?? !isNewerWaiting else { return nil }
            let next = min(tokens.count, known[i].read + Self.bite)
            try bite(.extra, tokens, known[i].read..<next, on: known[i].copy, then: more, model)
            known[i].read = next
            if next == tokens.count, let kept = kept.flatMap(place) { try model.save(known[i].copy, as: tokens, to: kept) }
        }
        return known[i].copy
    }

    private var needsAside: Bool { second.map { $0.read < $0.tokens.count } ?? true }

    /// Reads the second lesson, or a few bites of it, or puts back what an earlier start has read. False when it isn't through yet.
    private func readAside(_ model: Model, most: Int = .max) throws -> Bool {
        if second == nil {
            let tokens = model.tokens(Aside.lesson, marks: true)
            second = (tokens, asideKept.map { model.restore(Self.aside, as: tokens, from: $0) } == true ? tokens.count : 0)
        }
        guard needsAside, let tokens = second?.tokens else { return true }
        var bites = 0
        while let read = second?.read, read < tokens.count {
            guard bites < most, !isNewerWaiting else { return false }
            let next = min(tokens.count, read + Self.bite)
            try bite(.extra, tokens, read..<next, on: Self.aside, model)
            (second!.read, bites) = (next, bites + 1)
        }
        if let kept = asideKept.flatMap(place) { try model.save(Self.aside, as: tokens, to: kept) }
        return true
    }

    /// A part that is different makes everything on top of it worthless.
    private func startOver(above part: Part, _ model: Model) {
        for other in Part.allCases where other != .lesson && other != part && other.below == part {
            (parts[other.rawValue].read, parts[other.rawValue].seconds) = (nil, 0)
            model.forget(other.rawValue)
            startOver(above: other, model)
        }
    }

    /// What can be read ahead of time, in the order it is needed.
    private var partToRead: Part? { [Part.menus, .window, .further].first { parts[$0.rawValue].text != nil && !parts[$0.rawValue].isRead } }

    /// The instructions and a page for an answer can both take much longer than the decision itself.
    @discardableResult private func reading(_ what: Reading, _ tokens: [Int32], on copy: Int, then more: Int = 0, _ model: Model, while wanted: () -> Bool = { true }) throws -> Bool {
        for start in stride(from: 0, to: tokens.count, by: Self.bite) {
            guard wanted() else { return false }
            try bite(what, tokens, start..<min(tokens.count, start + Self.bite), on: copy, then: more, model)
        }
        return true
    }

    /// Only the time the model spends on these tokens counts towards how fast it reads. A pause in between may last as long as somebody talks.
    private func bite(_ what: Reading, _ tokens: [Int32], _ range: Range<Int>, on copy: Int, then more: Int = 0, _ model: Model) throws {
        let left = tokens.count - range.lowerBound + more
        tell(.progress(.reading(what, left: left)))
        let start = ContinuousClock.now
        try model.read(Array(tokens[range]), on: copy)
        try model.finish()  // Otherwise the clock can stop while the graphics part is still reading.
        tell(.progress(.reading(what, left: left - range.count, tokens: range.count, seconds: (.now - start) / .seconds(1))))
    }

    /// Reads a part and everything below it, or only a few bites. False when it stopped before the end.
    private func readOn(_ part: Part, _ model: Model, most: Int = .max, unless isOver: () -> Bool = { false }) throws -> Bool {
        if part != .lesson, !(try readOn(part.below, model, most: most, unless: isOver)) { return false }
        let i = part.rawValue
        guard !parts[i].isRead else { return true }
        let start = ContinuousClock.now
        defer { parts[i].seconds += (ContinuousClock.now - start) / .seconds(1) }
        if parts[i].read == nil {
            model.branch(from: part.below.rawValue, to: i)
            parts[i].read = 0
        }
        var bites = 0
        while let read = parts[i].read, read < parts[i].tokens.count {
            if bites == most || isOver() { return false }
            let next = min(parts[i].tokens.count, read + Self.bite)
            // The window follows its menus. What is out of sight only counts once it turns out to be needed.
            let more = part == .menus ? parts[Part.window.rawValue].unread : 0
            try bite(.window(screen?.app ?? ""), parts[i].tokens, read..<next, on: i, then: more, model)
            parts[i].read = next
            bites += 1
        }
        tell(.read(part, parts[i].tokens.count, parts[i].seconds + (ContinuousClock.now - start) / .seconds(1)))
        if part == .menus { remember(model) }
        return true
    }

    // MARK: Answering

    private struct Found { var name: String, chance: Double }

    private func answer(_ ask: Ask, _ model: Model) throws -> Pick? {
        if facts.request != ask.request { facts = (ask.request, [:], [:]) }
        // "Summarize this" is about the window, whatever it has to press for that. There is nothing to think about.
        if ask.done.isEmpty, ask.chosen == nil, let screen, Speech.wantsToBeTold(ask.said), !Speech.couldHoldMore(ask.said), try clues(ask.said, on: screen, model).nowhere.isEmpty {
            var pick = Pick(ask, .answer, sure: 1, name: Page.question)
            pick.isAboutThis = true
            return pick
        }
        if ask.seeks { return try seek(ask, model) }
        guard let earlier = ask.leansOn, let full = try inFull(ask.said, after: earlier, model) else { return try next(ask, model) }
        var again = ask
        (again.said, again.leansOn, again.own) = (full, nil, ask.said + " " + earlier.said)
        again.before.removeAll { $0 == earlier }  // It says everything now.
        guard var pick = try decide(again, model) else { return nil }
        (pick.ask, pick.inFull) = (ask, full)
        return pick
    }

    static func shouldAsk(_ ask: Ask, keypad: Keypad?) -> Bool {
        !ask.done.isEmpty && ask.chosen == nil && ask.confirm == nil && !ask.isToWrite && keypad == nil
    }

    /// A match on the new page only tells how to go on. The words and the steps tell whether to go on at all.
    private func next(_ ask: Ask, _ model: Model) throws -> Pick? {
        guard let screen else { return nil }
        guard Self.shouldAsk(ask, keypad: keypad) else { return try decide(ask, model) }
        guard let left = try rest(of: ask, model, writing: ask.isElsewhere), !isNewerWaiting else { return nil }
        if left.nothing >= (ask.hasAnotherWish ? Gate.surely : Gate.nothingLeft) {
            var pick = Pick(ask, .finished, sure: left.nothing, name: Page.allDone)
            pick.finishedEarly = true
            pick.nothing = left.nothing
            return pick
        }
        let more = left.nothing < Gate.surelyLeft
        var pick: Pick
        if ask.isElsewhere, let text = left.text {
            // The words that took them there would only lead astray now.
            guard let next = try decide(ask, for: text, isUnfinished: more, model) else { return nil }
            pick = next
        } else {
            guard let usual = try decide(ask, model) else { return nil }
            pick = usual
            if !usual.isCertain(on: screen), more, let text = try rest(of: ask, model)?.text,
               let other = try decide(ask, for: text, isUnfinished: true, model), other.isCertain(on: screen) || other.namesNothingHere { pick = other }
        }
        pick.nothing = left.nothing
        // The words and the steps can't tell. Here is something they have named and no step has used, so that is what is left.
        let best = pick.action != .finished ? pick.name : pick.options.first { $0.action != .finished && $0.sure >= Gate.worthAsking }?.name
        if !more, let best, Clues.isUnused(best, in: ask.said, after: ask.done) { pick.nothing = 0 }
        return pick
    }

    /// The usual question, only about what is left of the request.
    private func decide(_ ask: Ask, for rest: String, isUnfinished: Bool, _ model: Model) throws -> Pick? {
        var again = ask
        (again.said, again.own, again.whole) = (rest, ask.own ?? ask.said, ask.said)
        // Only a wish of its own can change the same thing again.
        if Speech.plain(rest) != Speech.plain(ask.said) {
            again.over.removeAll { $0.setsState }
            again.filled = []
        }
        guard var pick = try decide(again, isUnfinished: isUnfinished, model), let screen else { return nil }
        if ask.isElsewhere, !pick.isCertain(on: screen), let way = try lead(again, model) {
            // It wasn't sure what to use here. When both questions name the same thing, that is the way. "Nothing" and "ask which one" are no steps, so there the way
            // is all there is, and "just a question" is only an answer for somebody who has one. Nor is an app that they haven't named, now that they are where they wanted
            // to be: whoever says "open my Fernwork and tell Theo" doesn't write to Theo in Mail.
            let isAway = if case .open(let app) = pick.action { !Page.isMentioned(app, by: Speech.plain(ask.said)) } else { false }
            let isStep = pick.action.doesSomething && !isAway || pick.action == .answer && Speech.wantsToKnow(rest)
            if !isStep { pick = way } else if pick.action == way.action { pick.sure = max(pick.sure, way.sure) }
        }
        let clues = try clues(Speech.first(of: rest), on: screen, model)
        (pick.ask, pick.rest) = (ask, rest)
        pick.namesNothingHere = clues.site != nil || clues.unknown != nil || clues.isElsewhere && pick.fitsHere < 0.5 && !pick.isCertain(on: screen)
        return pick
    }

    /// The way to it on a site where they have been taken, when it isn't on this page: "Messages" for "star the chat with Theo". Two pages are enough. Whoever
    /// hasn't found it by then is only wandering around.
    private func lead(_ ask: Ask, _ model: Model) throws -> Pick? {
        // What they have opened already only leads back here.
        guard let page, let screen, let ending, case let ways = page.ways(on: screen).filter({ !page.isOver($0, in: ask, on: screen) }), !ways.isEmpty else { return nil }
        if led?.request != ask.request { led = (ask.request, []) }
        guard led!.at.contains(ask.done.count) || led!.at.count < 2, !isNewerWaiting else { return nil }
        defer { model.forget(Self.guesses.0); held = nil }
        let from = parts[Part.nowFurther.rawValue].isRead ? Part.nowFurther : .now, marks = Lesson.answers, again = model.tokens(Lesson.again, marks: true)
        let usual = model.tokens(ending) + model.tokens(marks, marks: true), text = usual + model.tokens(Page.nothing) + again + model.tokens(Lesson.leads) + model.tokens(marks, marks: true)
        let answers = try choose(after: text, among: ways + [Page.nothing], begun: (ways + [Page.nothing]).map { page.start(of: $0) }, from: from, model, isName: false)
        var found = answers.filter { $0.name != Page.nothing }
        guard answers.first?.name != Page.nothing, !found.isEmpty else { return nil }
        // The usual question has a view on these too, although it liked something else better. "Tell Theo Wednesday works" makes this one think of the orders as well, and
        // the usual one only of the messages. What both find likely is it.
        if found.count > 1, !isNewerWaiting {
            let first = try choose(after: usual, among: ways, begun: ways.map { page.start(of: $0) }, from: from, model, isName: false)
            let unread = max(0.005, (1 - first.reduce(0) { $0 + $1.chance }) / Double(max(1, ways.count - first.count))), all = found.reduce(0) { $0 + $1.chance }
            let both = found.map { one in one.chance * (first.first { $0.name == one.name }?.chance ?? unread) }, sum = both.reduce(0, +)
            for i in found.indices { found[i].chance = all * both[i] / sum }
            found.sort { ($0.chance, $1.name) > ($1.chance, $0.name) }
        }
        guard let best = found.first, best.chance >= Gate.worthAsking, let action = page.entries[best.name]?.target.action else { return nil }
        led!.at.insert(ask.done.count)
        return Pick(ask, action, sure: best.chance, name: best.name, options: options(found, page, screen))
    }

    /// Asking other apps can take seconds. While they take their time the model can go on reading.
    private func whileReading<T: Sendable>(_ model: Model, _ work: Work, _ look: @escaping @Sendable () -> T) throws -> T {
        // The other app may answer long after a stop. Only the picker knows when it has stopped waiting for it.
        if work == .windows { tell(.progress(.windows(true))) }
        defer { if work == .windows { tell(.progress(.windows(false))) } }
        let timed: @Sendable () -> T = { [tell] in
            let began = ContinuousClock.now
            defer { tell(.spent(work, (.now - began) / .seconds(1))) }
            return look()
        }
        if wasDropped { throw CancellationError() }
        if work == .clues, partToRead == nil || partToRead == .further { return timed() }
        let found = Mutex<T?>(nil), group = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: group) {
            let result = timed()
            found.withLock { $0 = .some(result) }
        }
        // Don't start a bite for a check that comes back right away.
        while group.wait(timeout: .now() + .milliseconds(10)) == .timedOut {
            if work == .windows ? isNewerWaiting : wasDropped { throw CancellationError() }
            if let part = partToRead, part != .further, !isNewerWaiting { _ = try readOn(part, model, most: 1) }
        }
        return found.withLock { $0! }
    }

    /// The first letter can be seconds old by the time they have typed the name of a window.
    private func around(_ ask: Ask, _ model: Model) throws -> [Open] {
        if ask.isTyped {
            windows.withLock { list in
                guard let old = list, old.request == ask.request, .now - old.began > .seconds(2) else { return }
                list = Windows(ask.request, lookAround)
                surroundings = nil
            }
        }
        if surroundings?.request != ask.request {
            let list = try whileReading(model, .windows, others)
            // The question uses shortened titles. Its answer refers to a full title on this list.
            if surroundings?.list.open != list.open { sought = nil }
            surroundings = (ask.request, list)
        }
        usedPartialList = surroundings?.list.isPartial == true
        return surroundings?.list.open ?? []
    }

    /// What plain code can say about where that is.
    private func clues(_ said: String, open: [Open] = [], previous: Open? = nil, on screen: Screen, _ model: Model) throws -> Clues {
        let clues = try whileReading(model, .clues) { [words = shown(on: screen), installed, isWord] in
            Clues(said, among: words, apps: installed, open: open, previous: previous, isWord: isWord)
        }
        // What somebody asks about is hardly ever on a button. It stands in the text of a page or in a letter, and that takes a moment to read.
        guard !clues.nowhere.isEmpty, Speech.wantsToKnow(said) else { return clues }
        return try Clues(said, among: written(on: screen, model).words, apps: installed, open: open, previous: previous, isWord: isWord)
    }

    /// Every word on something that can be used in the window, and everything that is written in it. Both are only read once for each version of it.
    private func shown(on screen: Screen) -> Clues.Words {
        if words == nil { words = Clues.Words(screen, apps: installed) }
        return words!
    }
    private func written(on screen: Screen, _ model: Model) throws -> (text: WindowText, words: Clues.Words) {
        if all == nil {
            let text = try whileReading(model, .text, text) ?? WindowText()
            all = (text, shown(on: screen).with(text.lines.map(\.words)))
        }
        return all!
    }

    /// Whether the window can still say what they want to know.
    private func mayAnswer(_ question: String, on screen: Screen, _ model: Model) throws -> Bool {
        // The title of a page can stand in that of the window together with the name of the browser.
        if let missing, missing.said == question, missing.window == screen.window || !missing.window.isEmpty && screen.window.hasPrefix(missing.window) || !screen.window.isEmpty && missing.window.hasPrefix(screen.window) { return false }
        return try Excerpt.mayAnswer(question, in: written(on: screen, model).text)
    }

    /// Whether they ask something that the window has been read for in vain, or that nothing in it is about. Who "he" is only shows there all the same.
    private func isNoPlaceFor(_ question: String, on screen: Screen, _ model: Model) throws -> Bool {
        try Speech.wantsToKnow(question) && !Speech.asksAboutSomebody(question) && !Speech.asksAboutThis(question) && !mayAnswer(question, on: screen, model)
    }

    /// What is still to be done, in the model's words, and how likely it is that nothing is. Nil when something newer came in between.
    private func rest(of ask: Ask, _ model: Model, writing: Bool = true) throws -> (nothing: Double, text: String?)? {
        let question = Lesson.rest(of: ask.said, after: ask.done)
        let saved = leftOver?.question == question ? leftOver : nil
        if saved == nil || writing && saved?.wrote == false {
            guard !isNewerWaiting, let start = try read(.rest, model) else { return nil }
            let copy = Self.guesses.0
            held = nil
            defer { model.forget(copy) }
            model.branch(from: start, to: copy)
            try model.read(model.tokens(question), on: copy)
            var rest: String?
            let nothing = try saved?.nothing ?? model.chances(of: Array(model.tokens(Lesson.nothingLeft).prefix(1)))[0]
            if writing && nothing < Gate.nothingLeft {
                let new = try model.write(on: copy, most: 40, until: "\n"), text = new.text.trimmingCharacters(in: .whitespacesAndNewlines)
                rest = new.isWhole && !text.isEmpty && Speech.plain(text) != Speech.plain(Lesson.nothingLeft) ? text : nil
            }
            leftOver = (question, nothing, rest, writing || nothing >= Gate.nothingLeft)
            tell(.left(rest, nothing: nothing))
        }
        return leftOver.map { ($0.nothing, $0.text) }
    }

    /// A question for the second lesson, the way its examples are written.
    private func asking(_ question: String, _ model: Model) -> [Int32] { model.tokens(Lesson.asks, marks: true) + model.tokens(question) + model.tokens(Lesson.answers, marks: true) }

    /// Nothing here seems to be what they mean, so where is it? When it is here after all, the answer to the usual question counts.
    private func seek(_ ask: Ask, _ model: Model) throws -> Pick? {
        var usual = ask
        usual.seeks = false
        guard var here = try answer(usual, model), let page, let screen, !isNewerWaiting else { return nil }
        here.ask = ask
        /// It is here after all, so what is out of sight counts as well.
        func stay() throws -> Pick? {
            guard ask.done.isEmpty, here.sure < Self.sureEnough, parts[Part.further.rawValue].text != nil, !parts[Part.further.rawValue].isRead else { return here }
            guard var all = try readingOn({ try answer(usual, model) }) else { return nil }
            all.ask = ask
            return all
        }
        // What has been done already is nothing to look for any more.
        var all = ask.said
        if !ask.done.isEmpty {
            guard let left = try rest(of: ask, model) else { return nil }
            guard let rest = left.text else { return here }
            all = rest
        }
        // Where the second thing is only counts once the first is done: "show me my loans, and then open Taskbarn".
        let said = Speech.first(of: all), back = Speech.backTo(said)
        let open = try around(ask, model), clues = try clues(back ?? said, open: open, previous: back == nil ? nil : previous, on: screen, model)
        // Its words may show here, and still nothing here is called that.
        let isOnlyNamed = here.action.control.flatMap(screen.control).map { Page.isOnlyNamed($0, on: screen) } ?? false
        let site = clues.site ?? clues.called.flatMap { !isOnlyNamed && (here.action.control != nil && Clues.areAll($0, in: here.name) || clues.isOneHere) ? nil : $0 }
        let kind = try (site ?? clues.unknown).map { try self.kind(of: $0, in: all, model) } ?? nil, isNoApp = clues.unknown != nil && (kind?.isInApps ?? 1) < 0.5
        let theirs = file(clues, on: screen), isFile = theirs != nil || clues.opened.contains(where: hasFile), isNoFile = !isFile && kind.map { $0.isInApps < 0.5 } ?? false
        // Nothing here has that name, and no app and no file of theirs has it either. Then it is open already, or it is a site. For the name of a site that everybody
        // knows, it makes no difference that some file has it in its name as well.
        if let name = site, let kind, isNoFile || kind.isSite >= Gate.enough(.waits) && !isCalled(name) {
            let sure = clues.unknown == nil || name.split(separator: " ").allSatisfy({ isWord(String($0)) }) ? kind.isSite : 1 - kind.isInApps, way = Aside.way(to: name, open: open)
            if sure >= Gate.enough(.waits), !ask.ways.contains(.go(way.door)) {
                return Pick(ask, .go(way.door), sure: sure, name: way.name, options: [Option(way.name, .go(way.door), sure: sure)])
            }
        }
        // Something here fits, and what they want opened is no name of anything else. So it is only unclear which of the things here they mean.
        if back == nil, ask.done.isEmpty, here.fitsHere >= 0.5, clues.names.isEmpty, !clues.opened.isEmpty, !isFile { return try stay() }
        // From here on only a name leads away again, that of a site or a file. What they want in the place they have got to can sound like something from an app:
        // "open the chat with Theo".
        let hasGone = ask.ways.contains { switch $0.door { case .web, .window: true; case .files, nil: false } }
        if hasGone, !isFile { return here }
        // What has been tried led nowhere. The same way once more would only do the same.
        let hasSearched = ask.ways.contains { if case .files = $0.door { true } else { false } }
        /// The name of a site says where to go wherever it stands: "Taskbarn, open the chat with Olu", "it's on Viewtube".
        func go(to names: [String], unless isKnown: (String, Door) -> Bool = { _, _ in false }) throws -> (pick: Pick?, isOutdated: Bool) {
            for name in names {
                let way = Aside.way(to: name, open: open), isHost = clues.hosts.contains(name), isOpen = if case .window = way.door { isHost } else { false }
                // It goes there anyway.
                if !isOpen && isKnown(name, way.door) || ask.ways.contains(.go(way.door)) { continue }
                guard let kind = try self.kind(of: name, in: all, model) else { return (nil, true) }
                // Whatever isn't known to be a site may as well be somebody, or a place. But where they want it done is one when it is in no dictionary and nothing
                // else comes to mind, or when a page that has the name is open.
                let sure = isOpen || isHost && !name.split(separator: " ").allSatisfy({ isWord(String($0)) }) ? 1 - kind.isInApps : kind.isSite
                guard sure >= Gate.enough(Safety.level(of: .go(way.door), on: screen)) else { continue }
                return (Pick(ask, .go(way.door), sure: sure, name: way.name, options: [Option(way.name, .go(way.door), sure: sure)]), false)
            }
            return (nil, false)
        }
        // "Search YouTube for sea shanties", "book the squash court on Courtly" in front of a calendar: they say themselves where they want that done.
        if !hasGone, case let (pick, isOutdated) = try go(to: clues.named.filter(clues.hosts.contains)), pick != nil || isOutdated { return pick }
        let isNotHere = try !hasGone && isNoPlaceFor(said, on: screen, model)
        let answers = Aside.answers(to: said, apps: installed, open: clues.open).filter { answer in
            switch answer.place {
            case .door(.files(let words)): !hasSearched && !(isNoApp && isNoFile) && Clues.isName(words)
            case .app(let app): !hasGone && !isNoApp && !ask.ways.contains(.open(app: app))
            case .settings: !hasGone && !isNoApp && !ask.ways.contains(.open(app: Aside.settings))
            // They have been there before, so a new search is no way back to something that goes by their words here.
            case .door(.web) where back.map { here.sure >= Gate.enough(.free) && here.action.control != nil && Clues.areAny($0, in: here.name) } ?? false: false
            case .answer, .door: !hasGone
            case .here, .nothing: true
            }
        }
        let says = Speech.wantsToKnow(said) ? try Excerpt.best(in: written(on: screen, model).text, for: said) : nil
        let question = Aside.whereIs(said, best: page.short(here, on: screen), says: says, clues: clues, file: theirs?.name, on: screen), key = "\(ask.ways.count) \(question)"
        if sought?.text != key {
            guard try readAside(model) else { return nil }
            defer { model.forget(Self.guesses.0); held = nil }
            let found = try model.find(after: asking(question, model), among: answers.map { model.tokens($0.text) }, from: Self.aside, on: Self.guesses, enough: Self.enoughPlaces, unless: { self.isOutdated })
            guard let found, case let sum = found.chances.values.reduce(found.rest, +), sum > 0 else { return nil }
            var places: [(place: Aside.Place, name: String, chance: Double)] = [], lost = 0.0
            for (i, chance) in found.chances.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }) {
                let (name, place) = answers[i], share = chance / sum
                // Nothing of theirs is called that, so it isn't among their files, however likely that sounds.
                if case .door(.files(let words)) = place, share < 0.02 || !hasFile(words) {
                    lost += share
                    continue
                }
                // On the web is on the web, whichever of their words go there. The likeliest ones do.
                if let j = places.firstIndex(where: { $0.place.isSame(as: place) }) { places[j].chance += share } else { places.append((place, name, share)) }
            }
            places = Aside.joined(places.map { ($0.place, $0.name, $0.chance / max(1 - lost, 0.01)) }, said: all, file: hasSearched ? nil : theirs, isNotHere: isNotHere).sorted { $0.chance > $1.chance }
            tell(.weighed(places.prefix(5).map { ($0.name, $0.chance) }, here: sum))
            sought = (key, places)
        }
        let places = sought?.places ?? []
        // When it sounds like something that can be done here, no other name in it says where to go.
        if !hasGone, !Aside.isHere(places, on: screen) {
            let isKnown = { (name: String, door: Door) in places.contains { if case .door(.web(let words)) = $0.place { Arrival.isIn(words, name) } else { $0.place == .door(door) } } }
            if case let (pick, isOutdated) = try go(to: clues.named.filter { !clues.hosts.contains($0) && !hasFile($0) }, unless: isKnown), pick != nil || isOutdated { return pick }
        }
        let pick = Aside.choose(among: places, instead: here, on: screen)
        return pick.action.leaves ? pick : try stay().map { Aside.choose(among: places, instead: $0, on: screen) }
    }

    /// What a file of theirs is called that goes by words they use, when nothing in the window does. Two words in a row hardly ever fit by chance.
    private func file(_ clues: Clues, on screen: Screen) -> (words: String, name: String)? {
        for words in clues.runs.prefix(4) where !screen.controls.contains(where: { Clues.areAll(words, in: $0.name) }) {
            if let name = look(for: words)?.first { return (words, name) }
        }
        return nil
    }
    private func hasFile(_ words: String) -> Bool { look(for: words).map { !$0.isEmpty } ?? true }
    /// Whether a file of theirs is called just that, besides what kind of file it is.
    private func isCalled(_ words: String) -> Bool { look(for: words).map { $0.contains { Speech.plain(String($0.dropLast(Written.ending(of: $0)?.count ?? 0))) == Speech.plain(words) } } ?? true }
    private func look(for words: String) -> [String]? {
        if let names = facts.files[words] { return names }
        let names = files(words)
        facts.files[words] = .some(names)
        return names
    }

    /// What a name stands for that no app has. Nil when something newer came in between.
    private func kind(of name: String, in said: String, _ model: Model) throws -> Aside.Kind? {
        let question = Aside.kind(of: name, in: said)
        if let kind = facts.kinds[question] { return kind }
        guard try readAside(model) else { return nil }
        defer { model.forget(Self.guesses.0); held = nil }
        let found = try model.find(after: model.tokens(question, marks: true), among: Aside.kinds.map { model.tokens($0) }, from: Self.aside, on: Self.guesses, enough: 0.95, unless: { self.isOutdated })
        facts.kinds[question] = found.map { Aside.Kind($0.chances, rest: $0.rest) }
        return facts.kinds[question]
    }

    /// What they want in words that don't lean on the request before, or nil when theirs are enough as they are.
    private func inFull(_ said: String, after earlier: Earlier, _ model: Model) throws -> String? {
        if full.map({ $0.said != said || $0.after != earlier }) ?? true {
            guard !isNewerWaiting else { return nil }
            let copy = Self.guesses.0
            defer { model.forget(copy) }
            model.branch(from: Part.lesson.rawValue, to: copy)
            try model.read(model.tokens("\n" + Lesson.inFull(said, after: earlier)) + model.tokens(Lesson.answers, marks: true), on: copy)
            let new = try model.write(on: copy, most: 40)
            full = (said, earlier, new.isWhole ? new.text.trimmingCharacters(in: .whitespacesAndNewlines) : "")
        }
        return full.flatMap { $0.text.isEmpty || Speech.plain($0.text) == Speech.plain(said) ? nil : $0.text }
    }

    /// What goes into a message. Nil when it would say something that they haven't said.
    private func message(_ ask: Ask, _ model: Model) throws -> String? {
        // What is left of a request can be shorter than what they said. It only counts when it has to say which of several messages this is.
        let whole = ask.whole ?? ask.said, said = Message.isSeveral(in: whole) ? ask.said : whole
        if composed?.said != said {
            guard let start = try read(.message, model) else { return nil }
            let copy = Self.guesses.0
            held = nil
            defer { model.forget(copy) }
            model.branch(from: start, to: copy)
            try model.read(model.tokens(Lesson.asks, marks: true) + model.tokens(Message.question(said)) + model.tokens(Lesson.answers, marks: true), on: copy)
            let new = try model.write(on: copy, most: Self.longestMessage) { _ in !self.isNewerWaiting }
            guard !isNewerWaiting else { return nil }
            composed = (said, new.isWhole ? new.text.trimmingCharacters(in: .whitespacesAndNewlines) : "")
        }
        // "And the bread" was put in full by the model. What goes to somebody still has to be what they said themselves.
        guard let text = composed?.text, [said, ask.own ?? said].allSatisfy({ Message.isTheirs(text, said: $0) }) else { return nil }
        // Typed words are copied as they are, with every sign in them.
        return ask.isTyped && !Message.isMeant(in: said) ? said.range(of: text, options: .caseInsensitive).map { String(said[$0]) } : text
    }

    /// Whether this answer enters something in a calculator.
    private func isKey(_ name: String, _ keypad: Keypad, _ page: Page, _ screen: Screen) -> Bool {
        switch page.entries[name]?.target {
        case .control(let id)?: keypad.has(id)
        case .type?: screen.focus.flatMap(screen.control)?.kind != .field
        default: false
        }
    }

    /// The step that enters what they want worked out, when that is what they want. Whether the model can write what they
    /// said as a sum tells.
    private func sum(_ ask: Ask, _ best: [Found], _ keypad: Keypad, _ page: Page, _ screen: Screen, _ model: Model) throws -> (action: Action, name: String, sure: Double)? {
        let isEntered = ask.done.contains(where: Keypad.isUsed)
        func isKey(_ name: String) -> Bool {
            self.isKey(name, keypad, page, screen) || isEntered && page.entries[name]?.target.action.control.map { keypad.onlyMakesRoom($0, for: ask.said) } ?? false
        }
        let keys = best.filter { isKey($0.name) }.reduce(0) { $0 + $1.chance }, end = best.first { [Page.allDone, Page.nothing].contains($0.name) }?.chance ?? 0
        let other = best.first { !isKey($0.name) && page.entries[$0.name]?.target.action.doesSomething ?? false }?.chance ?? 0
        // From here on, no sum that the model could write would be likelier.
        let odds = (1 - other) * Self.sumSays
        guard max(odds / (odds + other), 1 - other) > other, let sum = try sum(ask, model) else { return nil }
        guard sum.chance >= Self.guessedSum, keypad.presses(for: sum.text) != nil else {
            // The two don't agree, so it may be neither. Only in the middle of something these keys alone can't do, like a root, do they go one by one.
            guard !ask.done.contains(where: { $0.hasPrefix("pressed") }), let first = best.first, isKey(first.name), let action = page.entries[first.name]?.target.action, action.control != nil else { return nil }
            return (action, first.name, min(first.chance, 0.5))
        }
        let name = Keypad.rest(of: Keypad.shown(sum.text), after: ask.done)
        // Once it has been entered, whoever still thinks of a key has got what they wanted. Until then nothing is all done.
        guard let presses = keypad.presses(for: name) else { return keys + end > other ? (.finished, Page.allDone, keys + end) : nil }
        let sure = name.hasSuffix("=") ? odds / (odds + other) : max(keys + end, sum.chance * (1 - other))
        guard sure > other else { return nil }
        return (.keys(presses.map(\.id)), name, sum.chance < Self.sureOfSum ? min(sure, 0.5) : sure)
    }

    /// What they want worked out, the way it is typed in a calculator: "64*18%=" for "what's 18 percent of 64". Empty when it is no sum.
    private func sum(_ ask: Ask, _ model: Model) throws -> (text: String, chance: Double)? {
        // A number in any other request, like "make it 800 pixels wide", has nothing to do with this one.
        let earlier = ask.before.last.flatMap { Keypad.isUsed(in: $0.did) ? $0 : nil }
        if summed.map({ $0.said != ask.said || $0.after != earlier }) ?? true {
            guard !isNewerWaiting, let start = try read(.sums, model) else { return nil }
            let copy = Self.guesses.0
            held = nil
            defer { model.forget(copy) }
            model.branch(from: start, to: copy)
            try model.read(model.tokens(Lesson.sum(ask.said, after: earlier)) + model.tokens(Lesson.answers, marks: true), on: copy)
            let new = try model.write(on: copy, most: 40)
            summed = (ask.said, earlier, new.isWhole ? new.text : "", new.chance)
        }
        return summed.map { ($0.text, $0.chance) }
    }

    /// The answer to a question, with how likely it is that nothing is left to do. When something is left for sure, that is no answer.
    private func decide(_ ask: Ask, isUnfinished: Bool = false, _ model: Model) throws -> Pick? {
        var known: Clues?
        if ask.done.isEmpty, let screen {
            let first = Speech.first(of: ask.said), back = ask.chosen == nil ? Speech.backTo(first) : nil
            if let back, let action = Names.instant("go to " + back, on: screen, apps: installed), action.leaves || action.control != nil {
                let name = action.control.flatMap { page?.names[$0] } ?? back
                return Pick(ask, action, sure: 1, name: name, options: [Option(name, action, control: action.control.flatMap(screen.control), sure: 1)])
            }
            // "Look it up in the dictionary": they have said where, so there is nothing to think about.
            if ask.chosen == nil, let app = Names.host(in: first, apps: installed, on: screen) {
                let name = "open \(app)", way = Action.open(app: app)
                return Pick(ask, way, sure: 1, name: name, options: [Option(name, way, sure: 1)])
            }
            known = try clues(back ?? first, on: screen, model)
            // Asking every app what it has open takes a moment, so that is only done when nothing they talk about shows here, or when they want something opened that goes
            // by more than anything here.
            if !Speech.saysHere(first), back != nil || known!.isElsewhere || !known!.isOneHere && !known!.things.isEmpty && Speech.wantsOpen(first) {
                known = try clues(back ?? first, open: around(ask, model), on: screen, model)
            }
            // They want to be in a window that is open. Only one goes by all of what they said, and nothing here does. There is nothing to think about.
            if ask.chosen == nil, back != nil || known!.isInTitle && Speech.wantsOpen(first), case let name = known!.things.joined(separator: " "), case let hits = known!.open.filter({ Clues.areAll(name, in: $0.title) }),
               hits.count == 1, Speech.plain(hits[0].title).firstRange(of: Speech.plain(name)) != nil, case let way = Aside.way(to: name, open: hits), case .window = way.door {
                return Pick(ask, .go(way.door), sure: 1, name: way.name, options: [Option(way.name, .go(way.door), sure: 1)])
            }
        }
        // Where a question isn't answered, something out of sight could still lead to it. But mostly the answer is somewhere else, and all of a long page takes seconds.
        let isNotSaid = try !readsOn && ask.done.isEmpty && ask.chosen == nil && screen.map { try isNoPlaceFor(ask.said, on: $0, model) } ?? false
        staysInSight = !readsOn && (isNotSaid || known.map { $0.isInTitle || $0.site != nil || $0.unknown != nil || !$0.hosts.isEmpty } ?? false)
        defer { staysInSight = false }
        guard let (found, over, fitsHere) = try weigh(ask, isUnfinished: isUnfinished, model) else { return nil }
        var pick = found
        (pick.over, pick.fitsHere) = (over, fitsHere)
        if let clues = known, let screen {
            // The words that go into a field needn't stand anywhere yet. But when it would only write down everything they have said, it may not have understood them.
            var written = switch pick.action { case .type(let words), .set(_, let words): words; default: "" }
            if pick.sure < Gate.enough(.waits), Arrival.isIn(written, ask.said) { written = "" }
            // What goes into a text says nothing about where: "say we saw the same oak on eBay". What goes into a search does.
            let isText = !Page.onlyLooks(pick.action, on: screen), isPlace = clues.hosts.contains { !isText || !Arrival.isIn(written, $0) }
            // In small letters nobody can see what is a name, so there it has to be unsure too: "open my packing list".
            pick.namesNothingHere = clues.names.contains { !Arrival.isIn(written, $0) } || isPlace || !clues.opened.isEmpty && !pick.isCertain(on: screen) || clues.isInTitle && written.isEmpty
            // The "BBC News" of an old page isn't Hacker News.
            if let name = clues.called, pick.goal == nil, let control = pick.action.control.flatMap(screen.control) {
                if Page.isOnlyNamed(control, on: screen) || !Clues.areAll(name, in: pick.name) && !pick.isCertain(on: screen) { pick.namesNothingHere = true }
            }
            // A file of theirs goes by the very words, and what it would use here doesn't: "the household budget" isn't the note called "Budget review".
            if !pick.namesNothingHere, pick.sure < Self.sureOfFile, let words = clues.runs.first, !Clues.areAll(words, in: pick.name), !Arrival.isIn(written, words) {
                pick.namesNothingHere = file(clues, on: screen) != nil
            }
            // Unless that is what they ask for: "search for Reykjavik" on a page with a search field.
            pick.onlyLooks = !clues.nowhere.isEmpty && Page.onlyLooks(pick.action, on: screen) && !(Speech.saysSearch(ask.said) && pick.isCertain(on: screen))
            // It only writes that name down, and it isn't sure of that either.
            if staysInSight, !isNotSaid, !pick.namesNothingHere, pick.sure < Self.sureEnough { return try readingOn { try decide(ask, isUnfinished: isUnfinished, model) } }
        }
        // At the top of a browser, words go to the web like through the door for that, and only there the page that is open now would be gone. Unless they say themselves
        // where the words go.
        if let screen, !ask.isElsewhere, ask.chosen == nil, !Self.isAboutTheBar(ask.said) {
            let bar = pick.action == .finished ? nil : (pick.action.control ?? screen.focus).flatMap(screen.control), old = pick.action
            let words: String? = switch old { case .type(let words), .set(_, let words): words; default: nil }
            if let bar, let words, !words.isEmpty, Aside.isAddressBar(bar, on: screen) {
                (pick.action, pick.name, pick.goal, pick.place) = (.go(.web(words)), "web: \(words)", nil, nil)
                let options = pick.options.map { $0.action == old || $0.action.control == bar.id ? Option(pick.name, pick.action, sure: $0.sure) : $0 }
                pick.options = Option.merged(options)
                if pick.options.count < options.count, let one = pick.options.first(where: { $0.action == pick.action }) { pick.sure = one.sure }
            }
        }
        // A long page has nearly every word in it, so its text alone doesn't settle that.
        if pick.action == .answer, let screen { pick.isAboutThis = Clues(Speech.first(of: ask.said), among: shown(on: screen), apps: installed, isWord: isWord).nowhere.isEmpty }
        return pick
    }

    /// Whether they say themselves that something belongs into the bar at the top of the browser.
    private static func isAboutTheBar(_ said: String) -> Bool { !Set(Speech.plain(said)).isDisjoint(with: ["address", "bar", "url"]) }

    /// With everything in the window, also what is out of sight.
    private func readingOn(_ decide: () throws -> Pick?) rethrows -> Pick? {
        readsOn = true
        defer { readsOn = false }
        return try decide()
    }

    private func weigh(_ ask: Ask, isUnfinished: Bool, _ model: Model) throws -> (Pick, over: Double, fitsHere: Double)? {
        guard let page, let screen, let base else { return nil }
        // A copy left behind would keep everything it has read, also windows that are long gone.
        defer { model.forget(Self.guesses.0); held = nil }
        if step != [ask.request, ask.done.count] { (step, likely) = ([ask.request, ask.done.count], []) }
        // A box may be waiting for its button. Then the likeliest answer alone doesn't settle it, however likely it is.
        let button = ask.confirm.flatMap { id in page.entries.first { $0.value.target == .control(id) }?.key }, enough = button == nil ? Self.enough : 1
        (heard, wantsLine, asks) = (Set(Speech.plain(ask.said)), Speech.wantsLine(ask.said), Speech.wantsToKnow(ask.said))
        everything = heard.union(Speech.plain(ask.own ?? ""))
        theOne = Page.only(ask.counted, in: ask.said).map { ($0, ask.own ?? ask.said) }
        let now = Page.soFar(page.now(screen, since: base), before: ask.before, done: ask.done), hasMore = parts[Part.further.rawValue].text != nil
        // A lot can be different in a big window, but without what was done already the model would do it again.
        let soFar = Page.soFar("", before: ask.before, done: ask.done, isFirst: false)
        set(.now, now, end: soFar, model)
        set(.nowFurther, hasMore ? now : nil, end: soFar, model)
        let ending = page.words(ask.said, ask.counted, on: screen)
        var words = model.tokens(ending) + model.tokens(Lesson.answers, marks: true)
        self.ending = ending
        // What is out of sight counts too, as soon as it has been read, or when it is known that the rest gives no good answer.
        var from = parts[Part.further.rawValue].isRead || hasMore && !staysInSight && unsure.map { $0 == (now, words) } ?? false ? Part.nowFurther : .now
        guard try readOn(from, model, unless: { self.isNewerWaiting }) else { return nil }

        // Whoever has been taken to a page wants something there. From the top of the browser it would only go away from it again.
        let bar = ask.isElsewhere && !Self.isAboutTheBar(ask.said) ? screen.controls.first { Aside.isAddressBar($0, on: screen) }.map { Page.Target.control($0.id) } : nil
        let known = page.order.filter { name in
            let target = page.entries[name]?.target
            return (target != .takeBack || ask.canTakeBack) && (bar == nil || target != bar) && !page.repeats(ask.besides, name) && !page.isUseless(name, for: ask.said, on: screen)
        }
        let over = ask.over.isEmpty ? [] : known.filter { page.isOver($0, in: ask, on: screen) }
        let all = over.isEmpty && ask.filled.isEmpty ? known : known.filter { !over.contains($0) && !page.isFilled($0, in: ask, on: screen) }
        var best: [Found]
        if let chosen = ask.chosen, page.entries[chosen] != nil { best = [Found(name: chosen, chance: 1)] } else {
            // They have said what to do. Only if it isn't about the text do we ask about the rest of the window.
            if theOne == nil, ask.done.isEmpty || ask.whole != nil, page.entries[Page.selectSome] != nil,
               Speech.asksForWords(ask.said, on: screen), !screen.isCovered, all.contains(Page.selectSome) {
                let select = Found(name: Page.selectSome, chance: 1)
                let sight = Sight(ask: ask, page: page, screen: screen, words: words, from: from, all: all, best: [select])
                if let way = try way(to: select, sight, model, orNothing: true) { return (way.pick, 0, 1) }
            }
            // Nothing can be all done before anything was done, nor while something is left. Otherwise, whoever still wants what has been done is all done, too.
            let canBeDone = !ask.done.isEmpty && !isUnfinished, first = all.filter { canBeDone || page.entries[$0]?.target != .allDone }, done = isUnfinished ? [] : over + ask.gone.filter { page.entries[$0] == nil }
            best = try choose(after: words, among: first, done: done, from: from, model, enough: enough)
            let isUnsure = (best.first?.chance ?? 0) < Self.sureEnough, menus = page.unseenMenus(of: best.map { ($0.name, $0.chance) }, said: ask.said, isUnsure: isUnsure)
            let readsOn = hasMore && isUnsure && !staysInSight
            // When something newer has come in, nothing was looked at, and that says nothing about what can be seen.
            if from == .now, isUnsure, !isNewerWaiting { unsure = (now, words) }
            // What can be seen gives no good answer, so read the rest now. In a big app that is also what is in some of its menus.
            if from == .now && readsOn || !menus.isEmpty {
                guard !isNewerWaiting else { return nil }
                if readsOn {
                    guard try readOn(.nowFurther, model, unless: { self.isNewerWaiting }) else { return nil }
                    from = .nowFurther
                }
                if !menus.isEmpty { words = model.tokens(page.words(ask.said, ask.counted, menus: menus, on: screen)) + model.tokens(Lesson.answers, marks: true) }
                best = try choose(after: words, among: first, done: done, from: from, model, enough: enough)
            }
        }
        let fitsHere = best.reduce(0) { $0 + (page.isHere($1.name, on: screen) ? $1.chance : 0) }
        // Whoever wants something worked out gets the whole sum entered.
        if let keypad, let (action, name, sure) = try sum(ask, best, keypad, page, screen, model) {
            let others = best.filter { !isKey($0.name, keypad, page, screen) && page.entries[$0.name]?.target != .allDone }
            let choices = Option.merged([Option(name, action, control: action.control.flatMap(screen.control), sure: sure)] + options(others, page, screen))
            let total = choices.first { $0.action == action }?.sure ?? sure
            return (Pick(ask, action, sure: total, name: name, options: choices), action == .finished ? total : 0, 1)
        }
        // Everything they said is in the box now, so what is left is its button. If they don't want it pressed yet, the model hardly thinks of it.
        if let button, let i = best.firstIndex(where: { $0.name == button }),
           let end = best.firstIndex(where: { [Page.allDone, Page.nothing].contains($0.name) }), best[i].chance >= best[end].chance * 0.2 {
            best[i].chance += best[end].chance
            best.remove(at: end)
            best.sort { $0.chance > $1.chance }
        }
        best = try sparing(Sight(ask: ask, page: page, screen: screen, words: words, from: from, all: all, best: best), model)
        guard let first = best.first else { return nil }
        let end = best.first { [Page.allDone, Page.nothing].contains($0.name) }?.chance ?? 0
        if page.entries[first.name]?.target == .askWhich {
            // It could be several things. Which ones?
            guard !isNewerWaiting else { return nil }
            let real = all.filter { page.entries[$0].map { $0.target.action.doesSomething } ?? false }
            return (Pick(ask, .askWhich, sure: first.chance, name: first.name, options: options(try choose(after: words, among: real, from: from, model), page, screen)), end, fitsHere)
        }

        let sight = Sight(ask: ask, page: page, screen: screen, words: words, from: from, all: all, best: best)
        guard var pick = try way(to: first, sight, model)?.pick else { return nil }
        // Several things they could mean often start with the same step, such as selecting the file it is about. As long as they do, nobody has to be asked
        // which one it is, and once that is done it is often clear. Nothing gets opened either as long as they may want something else done with it.
        let others = best.dropFirst().prefix(3).filter { $0.chance >= 0.1 }, opens = if case .double = pick.action { true } else { false }
        if opens || pick.sure < Gate.enough(Safety.level(of: pick.action, on: screen)), ([first] + others).contains(where: { canStartWithSelecting($0, sight) }) {
            var picks = [pick]
            for other in others { if let next = try way(to: other, sight, model)?.pick { picks.append(next) } }
            guard !isNewerWaiting else { return nil }
            // Opening something selects it too. As long as it isn't clear that they want it open, selecting it is as far as this goes.
            let steps = picks.map { pick in if case .double(let id) = pick.action { Action.press(id) } else { pick.action } }
            let sums = steps.map { step in zip(steps, picks).reduce(0) { $0 + ($1.0 == step ? $1.1.sure : 0) } }
            if let i = sums.indices.max(by: { (sums[$0], $1) < (sums[$1], $0) }), sums[i] > picks[i].sure {
                // When it has to ask, "Bold for “lake”?" says more than "“lake”?".
                let isEnough = sums[i] >= Gate.enough(Safety.level(of: steps[i], on: screen)), j = isEnough ? i : sums.indices.first { steps[$0] == steps[i] && picks[$0].goal != nil } ?? i
                // It is clear when several of them need it open.
                let toOpen = picks.first { if case .double(let id) = $0.action { steps[i] == .press(id) } else { false } }?.action
                let open = picks.reduce(0) { $0 + ($1.action == toOpen ? $1.sure : 0) }, isOpen = toOpen.map { open >= Gate.enough(Safety.level(of: $0, on: screen)) } ?? false
                (pick, pick.action, pick.sure) = (picks[j], isOpen ? toOpen! : steps[i], isOpen ? open : sums[i])
                if let k = pick.options.firstIndex(where: { $0.action == pick.action }) {
                    pick.options[k].sure = pick.sure
                    pick.options.sort { $0.sure > $1.sure }
                }
            }
        }
        return (pick, end, fitsHere)
    }

    /// The first step towards something, and the row of a list that all of it is about.
    private struct Way {
        var pick: Pick, row: Int?
        init(pick: Pick, row: Int? = nil) { (self.pick, self.row) = (pick, row) }
    }

    /// Everything a question is about.
    private struct Sight { let ask: Ask, page: Page, screen: Screen, words: [Int32], from: Part, all: [String], best: [Found] }

    /// The answers without commands that nobody needs to get what they want. For "change Oslo to Bergen" the app finds the words by itself, so "Find…" speaks for
    /// writing too.
    private func sparing(_ sight: Sight, _ model: Model) throws -> [Found] {
        let (page, screen) = (sight.page, sight.screen)
        guard let field = screen.focus.flatMap(screen.control), let writing = sight.best.first(where: { page.writes($0.name, on: screen) })?.name ?? sight.all.first(where: { page.writes($0, on: screen) }) else { return sight.best }
        let own = sight.best.first { $0.name == writing }?.chance ?? 0, others = sight.best.filter { $0.chance >= 0.05 && page.preparation($0.name, on: screen) != nil }
        // When the model is sure that they only want something found, and doesn't think of writing at all, it isn't asked what to write.
        guard let likeliest = others.first, own >= 0.05 || likeliest.chance < Self.sureEnough || page.preparation(likeliest.name, on: screen) != .find else { return sight.best }
        guard !isNewerWaiting, let pick = try way(to: Found(name: writing, chance: 1), sight, model)?.pick, pick.sure >= Self.sureEnough, let place = pick.place else { return sight.best }
        let words: String = switch pick.action { case .type(let words), .set(_, let words): words; default: "" }
        let needless = others.filter { page.isNeedless($0.name, toWrite: words, at: place, in: screen.text(in: field), on: screen) }
        guard !words.isEmpty, !needless.isEmpty else { return sight.best }
        let rest = sight.best.filter { one in one.name != writing && !needless.contains { $0.name == one.name } }
        return (rest + [Found(name: writing, chance: own + needless.reduce(0) { $0 + $1.chance })]).sorted { ($0.chance, $1.name) > ($1.chance, $0.name) }
    }

    private func canStartWithSelecting(_ wish: Found, _ sight: Sight) -> Bool {
        guard let target = sight.page.entries[wish.name]?.target else { return false }
        return Lesson.detail(of: target, on: sight.screen) == .opening || !sight.page.uses(of: target, on: sight.screen, said: sight.ask.said).isEmpty
    }

    /// The first step towards something they may want, and everything that has to be known about it: what it is for, what has to be done before it, and how.
    private func way(to wish: Found, _ sight: Sight, _ model: Model, orNothing: Bool = false) throws -> Way? {
        let (ask, page, screen) = (sight.ask, sight.page, sight.screen)
        var from = sight.from
        let wish = page.selects(wish.name, on: screen) ? Found(name: Page.selectSome, chance: wish.chance) : wish
        guard !isNewerWaiting, var entry = page.entries[wish.name] else { return nil }
        var first = wish, best = sight.best, goal: Option?, things: [Option] = [], aside: [Action: Double] = [:], text = sight.words + model.tokens(first.name)
        let control = screen.control(of: entry), hurdle = self.hurdle(of: entry, after: ask.done, on: screen)
        // A button in a row is about that row.
        var row = control.flatMap { control in control.isInRow ? screen.controls.first { $0.kind == .row && $0.box.holds(control.box.middle) }?.id : nil }
        func asking(_ question: String) -> [Int32] { model.tokens(Lesson.again, marks: true) + model.tokens(question) + model.tokens(Lesson.answers, marks: true) }
        /// What to say when it can't be used and nothing leads to it. What the menus said about it may be older than what the app has just answered.
        func blocked() -> Way {
            var goal = Option(first.name, entry.target.action, control: control, sure: first.chance)
            if hurdle == .gray { goal.control?.isEnabled = false }
            return Way(pick: Pick(ask, .askWhich, sure: first.chance, name: first.name, goal: goal))
        }
        // While there is nothing to undo, nothing has to be done first either.
        if hurdle == .gray, let control, control.kind == .command, ["undo", "redo"].contains(Speech.plain(control.name).first) { return blocked() }

        // Most commands work on what is selected, so what do their words mean by it? If that isn't selected yet, it comes first.
        // But "New Folder" works in the folder that is open, whatever is selected. So the question is which one that has to be, if they have named another one.
        // Once this request has selected something for it, all of that is settled.
        let focuses = (control?.kind == .field || entry.target == .type) && !ask.isToWrite && Speech.asksForKeyboard(ask.said)
        let isReady = focuses || ask.ready == entry.target.action
        if isReady { row = screen.controls.first { $0.kind == .row && $0.part != .sidebar && $0.isChosen }?.id }
        // The chat, the list or the album they have named has to be open first. `share` is how sure it is that the open one is meant.
        func place(after text: [Int32], writing words: String? = nil, _ chance: Double) throws -> (way: Way?, share: Double)? {
            let places = isReady ? [] : page.places(for: entry.target, writing: words, in: ask, on: screen)
            guard let open = places.last else { return (nil, 1) }
            let found = try choose(after: text + asking(Lesson.whichPlace(Page.title(of: open.name))), among: places.map(\.name), begun: places.map { page.start(of: $0.name) }, from: from, model, isName: false)
            guard let best = found.first, let one = places.first(where: { $0.name == best.name }) else { return nil }
            guard case .row(let id) = one.use else { return (nil, best.chance) }
            let goal = Option(first.name, entry.target.action, control: screen.control(of: entry), sure: chance)
            let others: [Option] = found.compactMap { one in
                guard let place = places.first(where: { $0.name == one.name }), case .row(let id) = place.use else { return nil }
                return Option(place.name, .press(id), control: screen.control(id), sure: chance * one.chance)
            }
            return (Way(pick: Pick(ask, .press(id), sure: chance * best.chance, name: one.name, goal: goal, options: others), row: id), 1)
        }
        let folders = !isReady && hurdle == nil && forNothing[screen.bundle]?[wish.name] ?? false ? page.folders(in: ask, on: screen) : nil
        var uses = isReady ? [] : folders ?? page.uses(of: entry.target, on: screen, said: ask.said), isInside = folders != nil
        if orNothing { uses.append((Page.noThing, .nothing, false)) }
        if isInside { tell(.needsNothing(wish.name)) }
        // "Red" can be a color and the name of a list, and "Photos" a folder right here. So where it is only is the question once it isn't for one of the things in here.
        let hasPlace = (hurdle == nil || hurdle == .gray) && entry.target.action.control != nil
        if hasPlace, uses.isEmpty || isInside {
            guard let there = try place(after: text, first.chance) else { return nil }
            if let way = there.way { return way }
            first.chance *= there.share
        }
        if !uses.isEmpty {
            let command = text
            func thing() throws -> [Found]? {
                text = command + asking(isInside ? Lesson.whichFolder(screen.window) : Lesson.whatFor(page.selected(on: screen)))
                let found = try choose(after: text, among: uses.map(\.name), begun: uses.map { $0.isBegun ? Passage.start(of: $0.name) : page.start(of: $0.name) }, from: from, model, isName: false)
                // What it is for may be out of sight, and the model can't name what it hasn't read yet.
                guard from == .now, !staysInSight, parts[Part.further.rawValue].text != nil, (found.first?.chance ?? 0) * here < Self.sureEnough else { return found }
                guard !isNewerWaiting, try readOn(.nowFurther, model, unless: { self.isNewerWaiting }) else { return nil }
                from = .nowFurther
                return try thing()
            }
            guard var found = try thing() else { return nil }
            if orNothing, found.first?.name == Page.noThing { return nil }
            // As long as the app hasn't shown whether this needs a selection, the model's word for it has to do.
            if !isInside, hurdle == nil, forNothing[screen.bundle]?[wish.name] == nil, let sure = found.first, sure.name == Page.noThing, let named = page.folders(in: ask, on: screen), !named.isEmpty {
                (uses, isInside) = (named, true)
                guard let folder = try thing() else { return nil }
                found = folder.map { Found(name: $0.name, chance: $0.chance * sure.chance) }
            }
            if hasPlace, !isInside, let sure = found.first, sure.name == Page.noThing {
                guard let there = try place(after: text + model.tokens(sure.name), first.chance * sure.chance) else { return nil }
                if let way = there.way { return way }
                first.chance *= there.share
            }
            let ways = found.compactMap { one in uses.first { $0.name == one.name }.map { (found: one, use: $0.use, step: preparing($0.use, page, screen, toOpen: isInside)) } }
            func isNeeded(_ step: Option?) -> Option? { step.flatMap { isDone($0, on: screen) ? nil : $0 } }
            // It makes no difference what it is for when the step is the same, and one sentence goes by several names.
            func share(_ step: Option?) -> Double { ways.reduce(0) { $0 + (isNeeded($1.step)?.action == step?.action ? $1.found.chance : 0) } }
            let shares = ways.map { share(isNeeded($0.step)) }
            guard let i = ways.indices.max(by: { (shares[$0], $1) < (shares[$1], $0) }) else { return nil }
            let way = ways[i], step = isNeeded(way.step), share = shares[i]
            first.chance *= share
            if case .row(let id) = way.use { row = id }
            // While it is gray, something else may have to be selected after all.
            for way in ways { if let step = isNeeded(way.step) { aside[step.action, default: 0] += wish.chance * way.found.chance } }
            // To select it can be all they want. If it has to ask, it is about what there is more doubt about: what to do, or what to do it to.
            let isAll = entry.target == .select
            if share < wish.chance || isAll {
                // When it may need nothing at all, that choice is the command itself.
                let itself = isAll || Lesson.detail(of: entry.target, on: screen, said: ask.said) != nil ? nil : Option(first.name, entry.target.action, control: screen.control(of: entry), sure: 0)
                for way in ways {
                    guard let step = way.step ?? (way.use == .nothing ? itself : nil) else { continue }
                    let sure = wish.chance * way.found.chance
                    things.append(Option(step.name, step.action, control: step.control, sure: sure))
                }
                things = Option.merged(things)
            }
            if isAll, step == nil { return Way(pick: Pick(ask, .finished, sure: first.chance, name: Page.allDone)) }
            if !isAll, step != nil || !things.isEmpty { goal = Option(first.name, entry.target.action, control: screen.control(of: entry), sure: first.chance) }
            if let step { return Way(pick: Pick(ask, step.action, sure: first.chance, name: step.name, goal: goal, options: things.isEmpty ? options(best, page, screen) : things), row: row) }
            text += model.tokens(way.found.name)
        }

        if let hurdle {
            guard !isNewerWaiting else { return nil }
            var isMore = false
            if hurdle == .chosen, let id = control?.id, Lesson.detail(of: entry.target, on: screen) == .opening {
                let how = try choose(after: text + asking(Lesson.how(.opening)), among: [Lesson.somethingElse, Lesson.opened], from: from, model, isName: false).first
                if how?.name == Lesson.opened { return Way(pick: Pick(ask, .double(id), sure: first.chance, name: first.name, options: options(best, page, screen)), row: id) }
                if let how, let same = try command(for: id, called: first.name, first.chance * how.chance, sight, model) { return same }
                // It has been selected all along, and they have said what else to do with it. So something is left to do.
                isMore = ask.done.isEmpty && Names.rest(of: ask.said, besides: first.name).count > 1
            }
            // What they want can't be used yet, so what has to be done first?
            text += asking(first.name + " " + Lesson.instead(hurdle))
            let others = sight.all.filter { name in
                guard name != first.name, let other = page.entries[name] else { return false }
                return other.hurdle == nil || screen.control(of: other)?.kind == .command
            }.filter { hurdle == .chosen && !isMore || ![Page.allDone, Page.nothing].contains($0) }
            best = try choose(after: text, among: others, from: from, model).filter { self.hurdle(of: page.entries[$0.name]!, on: screen) == nil }
            if hurdle != .chosen { goal = blocked().pick.goal }
            // There is no way to it, or nothing else they could mean, so that is what to tell them.
            guard let second = best.first else { return hurdle == .chosen ? Way(pick: Pick(ask, .finished, sure: first.chance, name: Page.allDone)) : blocked() }
            text += model.tokens(second.name)
            (first, entry) = (Found(name: second.name, chance: first.chance * second.chance), page.entries[second.name]!)
            // What a command needs is something to work on. If it is still gray once that is selected, the next look will tell.
            if hurdle == .gray, case .control(let id) = entry.target, Lesson.detail(of: entry.target, on: screen) == .opening {
                return Way(pick: Pick(ask, .press(id), sure: first.chance + (aside[.press(id)] ?? 0), name: first.name, goal: goal, options: options(best, page, screen)), row: id)
            }
        }

        let options = things.isEmpty ? options(best, page, screen) : things
        func found(_ action: Action, _ sure: Double) -> Way { Way(pick: Pick(ask, action, sure: sure, name: first.name, goal: goal, options: options), row: row) }
        guard let detail = Lesson.detail(of: entry.target, on: screen, said: ask.said) else { return found(entry.target.action, first.chance) }
        guard !isNewerWaiting else { return nil }
        let answers: [String] = switch detail {
        case .onOff: ["on", "off"]
        case .number(_, let all): all.map(String.init)
        case .words: Page.runs(of: ask.said).filter(ask.isTheirs) + [Lesson.noWords]
        case .opening: [Lesson.somethingElse, Lesson.opened]
        }
        // Once it has written something for them, only the words that have come since are missing.
        let field = detail == .words ? screen.control(of: entry) ?? screen.focus.flatMap(screen.control) : nil
        var message: String?
        if focuses { message = Lesson.noWords }
        else if let field, Message.goes(into: field, on: screen, ask.whole ?? ask.said), let text = try self.message(ask, model), !ask.wrote.contains(where: { Arrival.isIn($0, text) }) {
            // Its beginning can stand there already, and in a text the words go in behind that. Once it is sent, the next one is a whole one again.
            let isMore = field.isText && ask.done.last?.hasPrefix("wrote") ?? false
            message = isMore ? Message.rest(of: text, after: ask.wrote) : text
            // "Add that I'll bring dessert at the end": where it goes is no part of it. In a text that has something in it, it is up to the usual question where their
            // words end, unless they had to be put in another way.
            if field.isText, !isMore, !field.value.allSatisfy(\.isWhitespace), case let said = Speech.plain(text), answers.contains(where: { Speech.plain($0) == said }) { message = nil }
        }
        guard !isNewerWaiting else { return nil }
        let ways = try message.map { [Found(name: $0, chance: 1)] } ?? choose(after: text + asking(Lesson.how(detail)), among: answers, from: from, model, isName: false, enough: detail == .words ? Self.enoughWords : Self.enough)
        guard var how = ways.first else { return nil }
        if case .number(let now, _) = detail { how.chance = Lesson.chance(of: how.name, among: ways.map { ($0.name, $0.chance) }, now: now, said: ask.said) }
        if detail == .words, how.name == Lesson.noWords {
            // They only want to be able to write there. When the keyboard is there already, that is all.
            guard let field, field.id != screen.focus else { return Way(pick: Pick(ask, .finished, sure: first.chance, name: Page.allDone, options: options)) }
            return found(.press(field.id), first.chance)
        }
        // They still want what this request has looked up already. A search field can also hold the words of an earlier search, and those have to go in again.
        if detail == .words, ask.done.contains(where: { $0.hasPrefix("wrote") && Arrival.isIn($0, how.name) }), let field = screen.control(of: entry) ?? screen.focus.flatMap(screen.control), field.looksUp, Arrival.isIn(field.value, how.name) {
            return Way(pick: Pick(ask, .finished, sure: first.chance, name: Page.allDone, options: options))
        }
        // Whoever says words once wants them in there once.
        if detail == .words, let field = screen.control(of: entry) ?? screen.focus.flatMap(screen.control), field.isText, case let times = ask.wrote.count(where: { Arrival.isIn($0, how.name) }), times > 0, times >= Speech.times(how.name, in: ask.said) {
            return Way(pick: Pick(ask, .finished, sure: first.chance, name: Page.allDone, options: options))
        }
        if detail == .opening, case .control(let id) = entry.target {
            row = id
            if how.name == Lesson.somethingElse, first.name == wish.name, var same = try command(for: id, called: first.name, first.chance * how.chance, sight, model) {
                // To see it or to do something in there, it has to be open either way.
                if same.pick.action == .double(id) { same.pick.sure = first.chance }
                return same
            }
        }
        if detail == .words {
            text += asking(Lesson.how(detail)) + model.tokens(how.name)
            guard let there = try place(after: text, writing: how.name, first.chance) else { return nil }
            if let way = there.way { return way }
            first.chance *= there.share
        }
        let isSure = detail == .words && how.chance > Self.enoughWords || detail == .opening
        var way = found(action(for: entry.target, how.name, detail, on: screen, ask), first.chance * (isSure ? 1 : how.chance))
        // 800 in a box that is set to inches isn't 800 pixels, so what it is measured in comes first.
        if detail == .words, let field = screen.control(of: entry), !field.isText, let menu = Units.toChange(for: field, how.name, in: ask.said, on: screen) {
            let goal = Option(first.name, way.pick.action, control: field, sure: way.pick.sure)
            return Way(pick: Pick(ask, .set(menu.control.id, menu.unit), sure: way.pick.sure, name: page.names[menu.control.id] ?? menu.control.name, goal: goal, options: options))
        }
        // In a text that has something in it, words can go to many places. When nothing is said around them, it is where the cursor is.
        if detail == .words, !screen.isShell, let field = screen.control(of: entry) ?? screen.focus.flatMap(screen.control), field.isText,
           case let written = screen.text(in: field), !written.allSatisfy(\.isWhitespace), Speech.saysMore(ask.said, than: how.name) {
            guard !isNewerWaiting else { return nil }
            // The model has read the text that has the keyboard. Of any other field it only knows the beginning.
            let isThere = field.id == screen.focus, cursor = isThere ? screen.cursor : nil
            let places = Place.all(in: written, Passage.known(in: written, cursor: isThere ? screen.placedCursor : nil, said: ask.said), said: ask.said, hasSelection: isThere && screen.hasSelectedText)
            text += asking(Lesson.whereTo(isThere ? nil : Passage.shown(written, cursor: nil)))
            let found = try choose(after: text, among: places.map(\.name), begun: places.map { $0.isBegun ? Passage.start(of: $0.name) : nil }, from: from, model, isName: false)
            guard !found.isEmpty else { return nil }
            // At the end of a list and on a new line at the end are the same place, so that is what counts.
            let words: String = switch way.pick.action { case .type(let words), .set(_, let words): words; default: how.name }, end = written.utf16.count
            var fits: [(name: String, place: Place, isMissing: Bool, fit: Fit?, chance: Double)] = []
            for one in found {
                guard let place = places.first(where: { $0.name == one.name })?.place.settled(by: ask.said, in: written, cursor: cursor?.lowerBound) else { continue }
                let fit = Fit(words, in: written, selected: cursor ?? end..<end, place: place, takesLines: true), isMissing = place.isMissing(in: written)
                if let i = fits.firstIndex(where: { $0.fit == fit && $0.isMissing == isMissing }) { fits[i].chance += one.chance } else { fits.append((one.name, place, isMissing, fit, one.chance)) }
            }
            fits.sort { $0.chance > $1.chance }
            way.pick.place = fits.first?.place
            // What to write is clear, and where isn't, so that is what the question is about.
            if let best = fits.first, best.chance < Place.enough {
                let (sure, control) = (way.pick.sure, screen.control(field.id))
                way.pick.options = fits.filter { !$0.isMissing }.map { Option($0.name, way.pick.action, control: control, sure: sure * $0.chance, place: $0.place) }
                (way.pick.sure, way.pick.goal) = (sure * best.chance, nil)
            }
        }
        return way
    }

    /// "Something else done with this file" and a command that does something with this file are one wish, said twice: once exactly and once not. So what
    /// speaks for the file speaks for the likeliest of those commands. Nil when there is none, or when the file has to be selected for it first.
    private func command(for row: Int, called name: String, _ chance: Double, _ sight: Sight, _ model: Model) throws -> Way? {
        var ways: [(way: Way, chance: Double)] = []
        for other in sight.best.prefix(4) where other.name != name && other.chance >= 0.1 {
            guard let entry = sight.page.entries[other.name], sight.screen.control(of: entry).map({ $0.kind != .row }) ?? false else { continue }
            if let way = try way(to: other, sight, model), way.row == row { ways.append((way, other.chance)) }
        }
        guard var best = ways.max(by: { $0.chance < $1.chance }), best.way.pick.action != .press(row) else { return nil }
        best.way.pick.sure = chance * best.chance / ways.reduce(0) { $0 + $1.chance }
        return best.way
    }

    /// What has to be done with the thing a command is for: open it when it has to happen in there, and select it otherwise. Nil when nothing has to be selected.
    private func preparing(_ use: Use, _ page: Page, _ screen: Screen, toOpen: Bool) -> Option? {
        switch use {
        case .row(let id): screen.control(id).map { Option(page.names[id] ?? $0.name, toOpen ? .double(id) : .press(id), control: $0, sure: 1) }
        case .words(let words): Option(words, .select(words), sure: 1)
        case .everything: Option("Select All", .key("select all"), sure: 1)
        case .selection, .nothing: nil
        }
    }

    /// Whether that is selected already, and nothing else.
    private func isDone(_ step: Option, on screen: Screen) -> Bool {
        switch step.action {
        case .press(let id): screen.controls.filter { $0.kind == .row && $0.part != .sidebar && $0.isChosen }.map(\.id) == [id]
        case .select(let words): Passage.isSelected(words, in: screen.selected ?? "")
        case .double: false
        default: screen.isAllSelected
        }
    }

    /// Why something can't be used. The menus are only read once in a while, so what is gray in them is asked at the moment it matters.
    private func hurdle(of entry: Page.Entry, on screen: Screen) -> Page.Hurdle? {
        guard let control = screen.control(of: entry), control.kind == .command, let isUsable = canUse(control.id) else { return entry.hurdle }
        return isUsable ? nil : .gray
    }

    /// The same for what they want most. Until an app's menus know what was selected just now, up to a second can go by. So right after a step, gray doesn't
    /// have to mean no.
    private func hurdle(of entry: Page.Entry, after done: [String], on screen: Screen) -> Page.Hurdle? {
        if !done.isEmpty, let command = screen.control(of: entry), command.kind == .command, case let id = command.id, waited.map({ $0.command != id || $0.done != done }) ?? true, canUse(id) == false {
            waited = (id, done)
            let start = ContinuousClock.now
            while canUse(id) == false, !isNewerWaiting, ContinuousClock.now - start < .seconds(Self.momentOfGray) { Thread.sleep(forTimeInterval: 0.02) }
        }
        return hurdle(of: entry, on: screen)
    }

    private func options(_ best: [Found], _ page: Page, _ screen: Screen) -> [Option] {
        best.prefix(5).compactMap { found in
            guard let entry = page.entries[found.name], case let action = entry.target.action, action.doesSomething || action == .answer && asks, action != .select("") else { return nil }
            return Option(found.name, action, control: screen.control(of: entry), sure: found.chance)
        }
    }

    /// The likeliest of these answers, best first, each with its share of everything that could be said here. Whatever starts like one of `begun` counts for
    /// that one.
    private func choose(after text: [Int32], among others: [String], done: [String] = [], begun: [String?] = [], from part: Part, _ model: Model, isName: Bool = true, enough: Double = Picker.enough) throws -> [Found] {
        // Thousands of answers are made of the same few words. No token goes on across a single space, so each word is only taken apart once.
        var pieces: [Substring: [Int32]] = [:]
        func piece(_ text: Substring) -> [Int32] {
            if let known = pieces[text] { return known }
            let new = model.tokens(String(text))
            pieces[text] = new
            return new
        }
        func read(_ name: String) -> [Int32] {
            guard isName else {
                var out: [Int32] = [], start = name.startIndex
                while start < name.endIndex {
                    let end = name.utf8[name.utf8.index(after: start)...].firstIndex(of: 0x20) ?? name.endIndex
                    out += piece(name[start..<end])
                    start = end
                }
                return out
            }
            if let known = tokens[name] { return known }
            let new = model.tokens(name)
            tokens[name] = new
            return new
        }
        let names = others + done
        var open: Set<Int> = []
        let answers = names.enumerated().map { i, name in
            let whole = read(name)
            guard let start = isName ? page?.start(of: name) : i < begun.count ? begun[i] : nil else { return whole }
            // The whole name may go on within the token that its start ends with.
            let path = zip(whole, read(start)).prefix { $0 == $1 }.map(\.0)
            guard !path.isEmpty else { return whole }
            open.insert(i)
            return path
        }
        let places = isName && !likely.isEmpty ? Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a }) : [:]
        let menus = isName ? (page?.namesakes ?? []).compactMap { one in names.firstIndex(of: one.command).map { (name: read(one.menu), entry: $0) } } : []
        let question = Question(part: part, text: text, names: names, enough: enough)
        var shared = 0
        if said[question] == nil {
            if let held, held.part == part, held.text.count < text.count, text.starts(with: held.text) { shared = held.text.count }
            held = (part, text)
        }
        guard let found = try said[question] ?? model.find(after: text, known: shared, among: answers, from: part.rawValue, on: Self.guesses, likely: likely.compactMap { places[$0] }, begun: open, menus: menus, enough: enough, unless: { self.isOutdated }) else { return [] }
        said[question] = found
        let all = found.chances.values.reduce(found.rest, +)
        here = all
        guard all > 0 else { return [] }
        // Where to look first when the same is asked about the next words.
        if isName { likely = found.chances.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6).map { names[$0.key] } }
        var best = found.chances.map { Found(name: $0.key < others.count ? names[$0.key] : Page.allDone, chance: $0.value / all) }
        if !done.isEmpty, case let over = best.filter({ $0.name == Page.allDone }), over.count > 1 {
            best.removeAll { $0.name == Page.allDone }
            best.append(Found(name: Page.allDone, chance: over.reduce(0) { $0 + $1.chance }))
        }
        // Having nothing left to do and not being asked for anything come down to the same.
        if isName, let done = best.firstIndex(where: { $0.name == Page.allDone }), let nothing = best.firstIndex(where: { $0.name == Page.nothing }) {
            let (more, less) = best[done].chance >= best[nothing].chance ? (done, nothing) : (nothing, done)
            best[more].chance += best[less].chance
            best.remove(at: less)
        }
        if isName, let page, let screen { best = merged(best, page, screen) }
        best.sort { ($0.chance, $1.name) > ($1.chance, $0.name) }
        tell(.weighed(best.prefix(5).map { ($0.name, $0.chance) }, here: all))
        return best
    }

    /// Two ways to the same thing are one wish, and the likelier one stands for both.
    private func merged(_ all: [Found], _ page: Page, _ screen: Screen) -> [Found] {
        var out: [Found] = []
        for one in all.sorted(by: { $0.chance > $1.chance }) {
            if one.chance > 0.02, let i = out.firstIndex(where: { page.areOne($0.name, one.name, on: screen) }) { out[i].chance += one.chance } else { out.append(one) }
        }
        // "Rotate" and "Rotate Left", and they said left. It has to be likely enough by itself, because "reply that all is well" doesn't mean "Reply All".
        // Or a new line and the words that go there.
        for one in out where one.chance > 0.02 {
            func isMeant(_ other: Found) -> Bool {
                if other.chance >= max(0.05, one.chance / 4), page.says(other.name, moreThan: one.name, of: heard) || page.isListed(other.name, besides: one.name, of: heard)
                    || page.isSaid(other.name, ratherThan: one.name, by: everything) { return true }
                return wantsLine && other.chance >= 0.1 && page.holds(other.name, one.name, on: screen)
            }
            guard let i = out.firstIndex(where: isMeant),
                  let old = out.firstIndex(where: { $0.name == one.name }) else { continue }
            out[i].chance += out[old].chance
            out.remove(at: old)
        }
        // "The first one" is the first one of the list. Nothing else in a list can be meant by that, however well it goes with what they wanted before. The search
        // for answers ends with a likely one, so the right one may not even have come up.
        func control(_ one: Found) -> Control? { page.entries[one.name].flatMap(screen.control(of:)) }
        if let theOne, let name = page.order.first(where: { page.entries[$0]?.target == .control(theOne.id) }) {
            let wrong = out.filter { one in control(one).map { $0.id != theOne.id && Page.isUnnamed($0, in: theOne.said) } ?? false }
            if !wrong.isEmpty {
                let chance = wrong.reduce(0) { $0 + $1.chance }
                out.removeAll { one in wrong.contains { $0.name == one.name } }
                if let i = out.firstIndex(where: { $0.name == name }) { out[i].chance += chance } else { out.append(Found(name: name, chance: chance)) }
            }
        }
        return out
    }

    private func action(for target: Page.Target, _ how: String, _ detail: Lesson.Detail, on screen: Screen, _ ask: Ask) -> Action {
        let id: Int? = if case .control(let id) = target { id } else { nil }
        switch detail {
        case .words:
            let field = (id ?? screen.focus).flatMap(screen.control), text = Written.text(how, into: field, for: ask)
            // A name in a list is written like any other field, so that Return follows.
            return (id ?? field.flatMap { $0.isInPlace ? $0.id : nil }).map { .set($0, text) } ?? .type(text)
        case .opening: return how == Lesson.opened ? .double(id!) : .press(id!)
        case .onOff, .number: return .set(id!, how)
        }
    }
}

private extension Screen {
    /// The control an answer stands for, also when it is behind something.
    func control(of entry: Page.Entry) -> Control? {
        guard case .control(let id) = entry.target else { return nil }
        return control(id) ?? behind.first { $0.id == id }
    }
}
