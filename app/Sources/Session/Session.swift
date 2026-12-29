import Core
import Ears
import Eyes
import Foundation
import Hands
import os
import Picker
import Synchronization

/// What a session needs from the screen and from the hands. The checks use made-up ones.
public protocol Watching: Sendable {
    func watch(_ changed: @escaping @Sendable (Screen) -> Void)
    func look() async -> Screen
    /// The last reading, without looking again.
    var latest: Screen? { get }
    /// Looks until a step has shown what it did. When that takes a moment, `meanwhile` gets the screen as it is.
    func settle(_ wait: Wait, since before: Screen, meanwhile: @Sendable (Screen) -> Void) async -> Screen
    /// Whether a control can be used at this very moment. Nil when nobody knows.
    func canUse(_ id: Int) -> Bool?
    /// Everything that is written in the window in front. Nil when nothing is.
    func text() async -> WindowText?
    /// The same for somebody who can wait for it on a thread of their own.
    func textNow() -> WindowText?
    /// The other windows and tabs that are open.
    func others() -> Open.List
    /// Whether a file or a folder of theirs has these words in its name.
    func files(named words: String) -> [String]?
    func isWord(_ word: String) -> Bool
    func stop(waits: Bool)
}

public protocol Acting: Sendable {
    /// A number for everything that is done from here on. After `cancel` it is worth nothing.
    func begin() -> Int
    /// Comes back when nobody holds a key like Command any more.
    func waitForKeys(run: Int) async
    func perform(_ step: Step, run: Int) async -> Outcome
    /// Where the last step gave up, for the log.
    var gaveUpAt: Int? { get }
    /// The button that took something away that lay on top of what the last step was for.
    var closed: String? { get }
    /// How often the person has pressed a key or a button of the mouse so far, outside of this app. What the app itself sends doesn't count.
    var presses: Int { get }
    func cancel()
}

public extension Acting {
    var closed: String? { nil }
}

/// What it needs from the model.
protocol Choosing: Sendable {
    var isPrepared: Bool { get }
    func isPrepared(for list: [String]) -> Bool
    func prepare()
    func use(_ active: Bool)
    func wake()
    func rest() async
    func read(_ screen: Screen)
    func prepareRest(_ ask: Ask)
    func ask(_ ask: Ask)
    func reply(to said: String, from title: String, _ lines: [String], on day: String, after last: Reply.Answered?, isGuess: Bool, hears: @escaping @Sendable (String) -> Void) async -> String?
    func drop()
}

extension Eyes: Watching {}
extension Hands: Acting {}
extension Picker: Choosing {}

extension Session {
    /// Once speech is ready the other model can read ahead. A session of any kind goes first.
    public func preparePicker() {
        if !isOn { picker.prepare() }
    }
}

/// Connects everything: passes on what is heard, seen and answered to the brain, one thing at a time, and carries out what it decides.
public actor Session {
    public enum Way: Sendable { case talking, typing }

    public enum News: Sendable {
        /// The orb turns even when they can already talk.
        case loading(speech: Bool, picking: Bool)
        /// Until the next step. A new estimate belongs to the same wait until it ends with nil.
        case waits(WaitingFor?, seconds: Double?)
        case note(Trouble)
        case working(Bool)
        case listening(Bool)
        case noSound(String?)
        /// How loud the voice is, 0 to 1.
        case level(Float)
        case heard(String, sentence: String)
        case point(Control?)
        case doing(Step), did(Step, Outcome)
        case allDone
        /// An answer to a question about the window with this title, as far as it has come. Empty while the window is still being read. `lookUp` is what can be
        /// looked up on the web when the window doesn't say it. `from` comes with the first one and with the whole one.
        case answer(String, about: String, isWhole: Bool, lookUp: String? = nil, from: Source = .open)
        case question(Question), questionGone
        /// `at` is the control it is about, when there is one.
        /// `site` is where they would sign in.
        case trouble(Trouble, at: Control?, on: String? = nil)
        /// They have to sign in, and until they have, nothing they say is taken for a request.
        case theirTurn(Bool)
        /// The one that was started with this number is over. By the time somebody reads this, the next one may have begun.
        case ended(Int)
    }

    /// `closed` means that everything the ears still said about the turn before has arrived.
    enum Event: Sendable {
        case progress(Picker.Progress, ContinuousClock.Instant), answer(News, Int)
        case brain(Brain.Event), ears(Brain.Event), closed(Int, since: ContinuousClock.Instant), open(Bool, ContinuousClock.Instant), earsAreReady, picker(Picker.State), trouble(Trouble), idle(Int), unanswered(Int), leave(Int), note(Report.Line)
        case started(asked: ContinuousClock.Instant, at: ContinuousClock.Instant), firstHearing(Double)
        case silent(Ears.InputKind, after: Double, builtIn: Bool)
        case weighed([(name: String, chance: Double)], here: Double), left(String?, nothing: Double)
    }

    /// A question goes away by itself, sooner when the answer would do something that can't be taken back. So does a microphone nobody is talking to.
    private let sureWithin: Duration, chooseWithin: Duration
    /// Whoever comes back this soon may still mean what they did before: "no, the other one".
    private let remembersFor: Duration
    /// When nobody says or types anything any more, it ends by itself after this long.
    private let endsAfter: Duration
    static let idleFor = Duration.seconds(90)
    /// Long enough to read what was done, or what went wrong.
    static let lastLook = Duration.seconds(1.6), lastWarning = Duration.seconds(5)
    /// Finding a password can take a while.
    static let signsInWithin = Duration.seconds(240)
    /// A page that has only just come up is read once it says the same for this long. Some never do, so it doesn't wait forever. How long it may take until it
    /// says what they want to know, counted from the beginning.
    static let isStillAfter = Duration.seconds(0.3), waitsForStill = Duration.seconds(2), fillsWithin = Duration.seconds(6)

    private let ears: Ears
    private let picker: any Choosing
    private let eyes: any Watching
    private let hands: any Acting
    private let apps: @Sendable () -> [String]
    /// Whether it has to ask before it types something into their browser.
    private let asksBeforeWeb: @Sendable () -> Brain.Asking
    /// Awaited before every step, so that nothing of ours is in the way of it.
    private let stepAside: @Sendable (Step) async -> Void
    private let tell: @Sendable (News) -> Void
    private let events: AsyncStream<Event>.Continuation

    private var brain = Brain()
    private var isOn = false, isTalking = false
    /// What the ears say counts. Not yet when they are still busy with what was said before.
    private var hears = false
    // The microphone light and level must reach the stage even while start is listing apps.
    private let input = OSAllocatedUnfairLock(initialState: (turn: 0, ready: false))
    private var firstWord: (@Sendable (String) -> Void)?
    private var waitingForSound: ContinuousClock.Instant?
    private var pressed: ContinuousClock.Instant?
    private var microphone: (asked: ContinuousClock.Instant, started: ContinuousClock.Instant)?
    private var pickerState = Picker.State.resting, earsAreReady = false
    private var waits: Waits
    private var shown = "", sentence = "", isTheirTurn = false
    private var work: Task<Void, Never>?, isWorking = false
    private var activity = 0, questions = 0
    /// How long nobody has to say anything until it ends, and the words that were heard last.
    private(set) var patience: Duration
    private var lastWords: [String] = []
    /// When the brain has heard something for the last time. Its clock only moves with that.
    private var heardAt = ContinuousClock.now
    /// The last answer, the request it was for, and what it is based on.
    private var told: (request: Int, question: String, lines: [String], last: Reply.Answered?, answer: String)?
    /// The last question that got one. The next may go on from it.
    private var answered: Reply.Answered?
    /// They let go of the shortcut, so it ends by itself once everything is done.
    private var isOver = false, isLeaving = false, hadTrouble = false, wasAtRest = true
    private var turn = 0, number = 0
    private var closing: Task<Void, Never>?
    /// What the hands may do now. Steps from before the last start or stop have an older number.
    private var run = 0
    private var ended: ContinuousClock.Instant?
    /// Those who wait until the picking model can answer, or can't.
    private var waiting: [CheckedContinuation<Trouble?, Never>] = []
    /// The window right before the last step, to see what the step changes.
    private var before = Screen(version: 0)
    /// Our app is never the one in front, and macOS makes timers late and work slow in apps it thinks nobody is using.
    private var isUsed: NSObjectProtocol?
    private var diary = Diary()

    /// `saved` is a folder for what the picking model has read of its instructions, so that it only has to read them once.
    public init(speech: URL, model: URL, saved: URL? = nil, eyes: any Watching, hands: any Acting, log: URL? = nil, sureWithin: Duration = .seconds(10), chooseWithin: Duration = .seconds(20), remembersFor: Duration = .seconds(120),
                apps: @escaping @Sendable () -> [String] = { [] }, asksBeforeWeb: @escaping @Sendable () -> Brain.Asking = { .never }, stepAside: @escaping @Sendable (Step) async -> Void = { _ in },
                tell: @escaping @Sendable (News) -> Void) {
        self.init(speech: speech, eyes: eyes, hands: hands, log: log, sureWithin: sureWithin, chooseWithin: chooseWithin, remembersFor: remembersFor, keepsTimes: saved != nil, apps: apps, asksBeforeWeb: asksBeforeWeb, stepAside: stepAside, tell: tell) {
            Picker(file: model, saved: saved, apps: apps, canUse: { eyes.canUse($0) }, others: { eyes.others() }, files: { eyes.files(named: $0) }, text: { eyes.textNow() }, isWord: { eyes.isWord($0) }, tell: $0)
        }
    }

    init(speech: URL, eyes: any Watching, hands: any Acting, log: URL?, sureWithin: Duration, chooseWithin: Duration, remembersFor: Duration, endsAfter: Duration = Session.idleFor, keepsTimes: Bool = false, apps: @escaping @Sendable () -> [String], asksBeforeWeb: @escaping @Sendable () -> Brain.Asking,
         stepAside: @escaping @Sendable (Step) async -> Void, tell: @escaping @Sendable (News) -> Void, picker make: (@escaping @Sendable (Picker.News) -> Void) -> any Choosing) {
        let (stream, events) = AsyncStream<Event>.makeStream()
        waits = Waits(keepsTimes: keepsTimes)
        (self.eyes, self.hands, self.apps, self.asksBeforeWeb, self.stepAside, self.tell, self.events) = (eyes, hands, apps, asksBeforeWeb, stepAside, tell, events)
        (self.sureWithin, self.chooseWithin, self.remembersFor, self.endsAfter, patience) = (sureWithin, chooseWithin, remembersFor, endsAfter, endsAfter)
        diary.write(to: log)
        ears = Ears(folder: speech) { [input] news in
            switch news {
            case .ready: events.yield(.earsAreReady)
            case .started(let asked, let at): events.yield(.started(asked: asked, at: at))
            case .noSound(let name): input.withLock { if $0.ready { tell(.noSound(name)) } }
            case .silent(let kind, let seconds, let builtIn): events.yield(.silent(kind, after: seconds, builtIn: builtIn))
            case .echo(let line): events.yield(.note("\(.plain(line))"))
            case .firstHearing(let seconds): events.yield(.firstHearing(seconds))
            case .open(let isOpen):
                input.withLock { if $0.ready { tell(.listening(isOpen)) } }
                events.yield(.open(isOpen, .now))
            case .words(let words, let at): events.yield(.ears(.heard(words, at: at)))
            case .quiet(let seconds): events.yield(.ears(.quiet(seconds)))
            case .level(let level): input.withLock { if level == 0 || $0.ready { tell(.level(level)) } }
            case .over: events.yield(.ears(.letGo))
            case .trouble(let trouble): events.yield(.trouble(trouble))
            }
        }
        picker = make { news in
            switch news {
            case .state(let state): events.yield(.picker(state))
            case .progress(let progress): events.yield(.progress(progress, .now))
            case .picked(let pick): events.yield(.brain(.picked(pick)))
            case .noAnswer(let ask, let reason):
                events.yield(.note("model has no answer: \(.plain(reason))"))
                events.yield(.brain(.unanswered(ask)))
            case .read(let part, let count, let seconds): events.yield(.note("model read \(.plain("\(part)")): \(count) tokens in \(Diary.share(seconds)) s"))
            case .spent(let work, let seconds):
                if seconds >= 0.05 { events.yield(.note("model waited for \(.plain("\(work)")) \(Diary.share(seconds)) s")) }
            case .weighed(let all, let here): events.yield(.weighed(all, here: here))
            case .left(let rest, let nothing): events.yield(.left(rest, nothing: nothing))
            case .told(let sure, let missing): events.yield(.note("said with \(Diary.share(sure)), not in the window \(Diary.share(missing))"))
            case .needsNothing(let command): events.yield(.note("model knows that \(.name(command, .command)) works in the folder that is open"))
            case .caughtUp: events.yield(.progress(.idle, .now))
            }
        }
        Task(priority: .userInitiated) { [weak self] in
            for await event in stream { await self?.take(event) }
        }
    }

    deinit { events.finish() }

    // MARK: Starting and stopping

    /// Loads the speech model, and the larger picking model too if asked, so the first request doesn't have to wait. False when the speech model won't load.
    @discardableResult public func wake(all: Bool = true) async -> Bool {
        if all { picker.wake() }
        if !earsAreReady { waits.timing.speechBegan() }
        return await ears.wake()
    }

    /// Whether the picking model has read its instructions before, so that it can start at once.
    public nonisolated var isPrepared: Bool { picker.isPrepared }

    /// Loads the picking model and waits until it has read its instructions. Nil when it is ready, or what went wrong.
    public func wakePicker() async -> Trouble? {
        if pickerState == .ready { return nil }
        picker.wake()
        return await withCheckedContinuation { waiting.append($0) }
    }

    /// `number` comes back when it is over. With `alone` it goes without the picking model, and only does what somebody says word for word.
    /// `sound` plays a recording instead of opening the microphone.
    public func start(_ way: Way, as number: Int = 0, alone: Bool = false, sound: AsyncStream<[Float]>? = nil, previouslyAllowed: Bool = false,
                      pressed: ContinuousClock.Instant? = nil, firstWord: (@Sendable (String) -> Void)? = nil) {
        let start = ContinuousClock.now
        self.pressed = pressed
        waits.end(tell)
        if way == .talking, !earsAreReady { waits.timing.speechBegan() }
        self.firstWord = way == .talking ? firstWord : nil
        // The answer to an open question is still about the same request, so everything stays as it was.
        let isAnswer = isOn && way == .talking && brain.isAsking, time = isAnswer ? brain.now + brain.sinceHeard + 1 : 0
        turn += 1
        input.withLock { [turn] in $0 = (turn, false) }
        if isTalking || way == .typing { tell(.listening(false)) }
        // Sound can already come in while we look up the installed apps.
        Task.detached(priority: .userInitiated) { [ears, events, turn, input] in
            await ears.close(turn)
            input.withLock { if $0.turn == turn { $0.ready = way == .talking } }
            events.yield(.closed(turn, since: start))
            if way == .talking { await ears.open(turn, from: time, sound: sound, previouslyAllowed: previouslyAllowed) }
        }
        if !isAnswer {
            working(false)
            let remembers = isOn || ended.map { ContinuousClock.now - $0 < remembersFor } ?? false
            brain = Brain(apps: alone ? [] : apps(), after: brain, remembers: remembers)
            (brain.asksBeforeWeb, brain.isAlone) = (asksBeforeWeb(), alone)
            if !remembers { diary.startOver() }
            (shown, sentence, isTheirTurn, wasAtRest, run, heardAt) = ("", "", false, true, hands.begin(), .now)
        }
        let hasTyped = isAnswer && !isTalking
        diary.newSound(from: time, since: pressed ?? start)
        self.number = number
        (isTalking, isOver, isLeaving, hadTrouble, hears) = (way == .talking, false, false, false, false)
        diary.write("start \(.plain("\(way)"))")
        if !isOn {
            isOn = true
            isUsed = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Listening")
            eyes.watch { [events] screen in events.yield(.brain(.screen(screen, after: nil))) }
        } else if !isAnswer {
            // An answer that is still being written belongs to the request before this one.
            picker.drop()
            Task { [eyes, events] in events.yield(.brain(.screen(await eyes.look(), after: nil))) }
        }
        if hasTyped {
            // The stage starts anew for somebody who talks after typing, so it needs the request and the card once more.
            take(.brain(.typed("")))
            tell(.heard(shown, sentence: sentence))
            if case .asking(let question) = brain.phase { carryOut(.question(question)) }
        }
        tellLoading()
        picker.use(!brain.isAlone)
        if !brain.isAlone { picker.wake() }
        if isTalking { Task { [ears] in await ears.wake() } }
        stayAwake()
    }

    /// The card may have gone while the shortcut was on its way. Its number must never open another microphone after the orb has gone.
    package func listenAgain(_ number: Int, sound: AsyncStream<[Float]>? = nil, pressed: ContinuousClock.Instant? = nil) {
        guard isOn, self.number == number, brain.isAsking else { return }
        start(.talking, as: number, sound: sound, pressed: pressed)
    }

    /// The shortcut is held down, or it was only a short press. Nothing is done before it is up again.
    public func hold(_ isHeld: Bool) { take(.brain(.held(isHeld))) }

    /// The person let go of the shortcut they held down while talking, so that was the whole request. Ends by itself once it is done.
    public func finish() async {
        guard isOn, isTalking else { return }
        diary.write("let go")
        hold(false)
        let turn = turn
        // Fingers are often a little faster than the end of a word.
        try? await Task.sleep(for: .milliseconds(150))
        guard isOn, turn == self.turn else { return }
        await ears.finish(turn)
        guard isOn, turn == self.turn else { return }
        input.withLock { $0.ready = false }
        tell(.listening(false))
    }

    public func stop() async {
        end()
        await closing?.value
    }

    private func end() {
        guard isOn else { return }
        waits.end(tell)
        firstWord = nil
        working(false)
        (isOn, isTalking, ended, turn) = (false, false, .now, turn + 1)
        input.withLock { [turn] in $0 = (turn, false) }
        (patience, lastWords) = (endsAfter, [])
        if let isUsed { ProcessInfo.processInfo.endActivity(isUsed) }
        isUsed = nil
        diary.write("stop", story: wasAtRest ? nil : "was stopped before it was done")
        diary.turnPage()
        hands.cancel()
        picker.drop()
        picker.use(false)
        // The orb must stay until the microphone is off. A later start has its own number.
        closing = Task { [ears, turn, tell, number] in
            await ears.close(turn)
            tell(.ended(number))
        }
        eyes.stop(waits: false)
    }

    /// Starts or ends the log.
    public func write(to log: URL?) {
        diary.write(to: log)
        // They turn it on for what comes next. What they are in the middle of stays without words.
        if isOn, log != nil { diary.hide() }
    }

    /// The last things they wanted, the newest one first, for reporting what went wrong. They are never written down, and gone when the app quits.
    public var recent: [Report.Request] { diary.recent }

    /// Lets go of the picking model, and waits until what was switched on in other apps is off again. The app must not quit before this is done.
    public func rest() async {
        eyes.stop(waits: true)
        await picker.rest()
    }

    // MARK: What the person does

    /// The text in the field so far. The microphone goes off, because nobody types and talks at once.
    public func type(_ text: String) {
        if isTalking { start(.typing, as: number, alone: brain.isAlone) }
        take(.brain(.typed(text)))
    }

    public func enter() { take(.brain(.entered)) }
    /// They pressed the button for looking up what a window didn't say. Nobody has to talk or type for that. With `andLeaves` it is over once that is done.
    public func lookUp(_ words: String, andLeaves: Bool) {
        // An answer that is still being written is about something else.
        if isTalking { start(.typing, as: number, alone: brain.isAlone) } else { run = hands.begin() }
        picker.drop()
        take(.brain(.lookUp(words)))
        if andLeaves { isOver = true }
    }
    /// They chose one of the things this question was about, or none of them. By now another one may be open.
    public func answer(_ n: Int?, to question: Question) {
        guard case .asking(question) = brain.phase else { return }
        take(.brain(n.map(Brain.Event.chose) ?? .refused))
    }

    // MARK: Events

    func take(_ event: Event) {
        switch event {
        case .progress(let progress, let at):
            waits.timing.progress(progress, at: at)
            if isOn { waits.update(brain, estimate: true, tell: tell) }
        case .answer(let news, let run):
            guard isOn, self.run == run, case .answer(let text, _, let whole, _, _) = news else { return }
            if !waits.answering { waits.end(tell) }
            (waits.answering, waits.wrote) = (true, !text.isEmpty || whole)
            waits.update(brain, tell: tell)
            tell(news)
        case .picker(let state):
            diary.write("model \(.plain("\(state)"))")
            if state != pickerState {
                waits.timing.progress(.idle, at: .now)
                if state == .loading { waits.timing.progress(.load(0), at: .now) }
            }
            pickerState = state
            tellLoading()
            let trouble: Trouble? = if case .failed(let trouble) = state { trouble } else { nil }
            if state == .ready || trouble != nil {
                for one in waiting { one.resume(returning: trouble) }
                waiting = []
            }
            // Their time starts afresh, otherwise it could run out right before the answer comes. After trouble with hearing it still ends once they have read why.
            if state == .ready, isOn, !brain.isAtRest, !(isOver && hadTrouble) { stayAwake() }
            // Loading may outlive the session that asked for it.
            if let trouble, isOn, !brain.isAlone { take(.brain(.helpless(trouble))) }
        case .earsAreReady:
            diary.write("speech model ready")
            waits.timing.speechReady()
            earsAreReady = true
            tellLoading()
        case .closed(let closed, let start):
            if closed == turn { (hears, waitingForSound, microphone) = (isTalking, start, nil) }
        case .started(let asked, let at):
            if hears, waitingForSound != nil { microphone = (microphone?.asked ?? asked, at) }
        case .silent(let kind, let seconds, let builtIn):
            diary.write("\(.plain(kind.rawValue)) microphone silent for \(Diary.share(seconds)) s, \(builtIn ? "built-in took over" : "no takeover")")
        case .firstHearing(let seconds):
            if isTalking, hears { diary.write("first hearing took \(Diary.share(seconds)) s") }
        case .open(let isOpen, let at):
            guard hears, isTalking else { return }
            if isOpen, let began = waitingForSound, let microphone {
                let start = pressed ?? began
                func after(_ time: ContinuousClock.Instant) -> Report.Line { Diary.share((time - start) / .seconds(1)) }
                diary.write("first sound after \(after(at)) s, began after \(after(began)) s, asked after \(after(microphone.asked)) s, started after \(after(microphone.started)) s")
                waitingForSound = nil
            }
        case .ears(let event): if hears { take(.brain(event)) }
        case .trouble(let trouble):
            if trouble == .noModel { waits.timing.speechFailed() }
            // Only the speech model can answer before the previous microphone has closed.
            guard isTalking, hears || trouble == .noModel else { return }
            if trouble != .didNotWork {
                isOver = true
                tellLoading()
            }
            fail(trouble)
            // Only one hearing went wrong, or nobody is heard any more. Then it ends once they have read why, or once what they asked for is done.
            guard trouble != .didNotWork else { return }
            // When only the model failed, sound can still be coming in until we close.
            if trouble != .noModel { tell(.listening(false)) }
            guard brain.phase == .listening else { return }  // An open question can still be clicked on, and it goes away by itself.
            stayAwake(for: Self.lastWarning)
        case .note(let line): diary.write(line)
        case .weighed(let all, let here): diary.write(all, here: here)
        case .left(let rest, let nothing): diary.write(left: rest, nothing: nothing)
        case .idle(let count):
            guard isOn, count == activity else { return }
            // Right after an update the model reads its instructions afresh, and that can take longer than anybody keeps quiet. What they have asked for still waits for it.
            if pickerState == .loading, !brain.isAtRest { stayAwake() } else { end() }
        case .unanswered(let question):
            guard question == questions else { return }
            if brain.isAnswering { giveUp(on: question, after: min(.seconds(2), sureWithin)) } else { take(.brain(.refused)) }
        case .leave(let start):
            guard start == turn, isOver else { return }
            isLeaving = false
            if brain.isAtRest { end() }
        case .brain(let event):
            guard isOn else { return }
            diary.write(event)
            if case .heard(let words, _) = event {
                heardAt = .now
                // Even a request ending in a tentative no is speech, before there is anything to show.
                if let word = words.first { firstWord?(word.text); firstWord = nil }
            }
            (brain.sinceHeard, brain.presses) = ((.now - heardAt) / .seconds(1), hands.presses)
            let used = brain.used
            let effects = brain.handle(event)
            working(brain.isWorking)
            if brain.used != used, isTalking { Task { [ears, turn, used = brain.used] in await ears.forget(before: used, for: turn) } }
            switch event {
            // With music on, the same words are heard again and again.
            case .heard(let words, _):
                if !words.isEmpty, words.map(\.text) != lastWords { stayAwake() }
                lastWords = words.map(\.text)
            case .typed: stayAwake()
            default: break
            }
            for effect in effects { carryOut(effect) }
            let words = brain.sentence, line = brain.heard
            diary.shows(words, for: brain.request)
            if brain.isAtRest {
                patience = endsAfter
                if !wasAtRest { diary.write("over") }
                diary.turnPage()
            }
            wasAtRest = brain.isAtRest
            if brain.isTheirTurn != isTheirTurn {
                isTheirTurn = brain.isTheirTurn
                tell(.theirTurn(isTheirTurn))
            }
            if !isTheirTurn, line != shown || words != sentence {
                // Only the last new word starts the wait. A change of spelling or punctuation can be the very same hearing.
                if case .heard = event, !sentence.isEmpty, Speech.plain(sentence) != Speech.plain(words) { waits.end(tell) }
                (shown, sentence) = (line, words)
                if !shown.isEmpty { waits.warned = false }
                tell(.heard(shown, sentence: sentence))
            }
            if case .letGo = event {
                isOver = true
                if waits.speech { tellLoading() }
            }
            if isOn { waits.update(brain, tell: tell) }
            if isOver, !isLeaving, brain.isAtRest {
                isLeaving = true
                let wait = hadTrouble ? Self.lastWarning : waits.warned ? .seconds(Gate.noteFor) : Self.lastLook
                Task { [events, turn] in
                    try? await Task.sleep(for: wait)
                    events.yield(.leave(turn))
                }
            }
        }
    }

    /// When the answer comes right away, skip the flash in between.
    private func working(_ waits: Bool) {
        if !waits {
            work?.cancel()
            work = nil
            if isWorking { isWorking = false; tell(.working(false)) }
        } else if work == nil {
            work = Task {
                do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
                guard !Task.isCancelled else { return }
                isWorking = true
                tell(.working(true))
            }
        }
    }

    private func tellLoading() {
        guard isOn else { return }
        let picking = switch pickerState { case .ready, .failed: false; case .resting, .loading: !brain.isAlone }
        (waits.speech, waits.picking, waits.fresh) = (isTalking && !earsAreReady && !isOver, picking, picking && !picker.isPrepared(for: brain.apps))
        tell(.loading(speech: waits.speech, picking: picking))
        waits.update(brain, tell: tell)
    }

    private func fail(_ trouble: Trouble) {
        waits.end(tell)
        waits.warned = true
        working(false)
        hadTrouble = true
        diary.write("trouble \(.plain("\(trouble)"))", story: "said: \(Diary.words(trouble))")
        tell(.trouble(trouble, at: nil))
    }

    private func stayAwake(for time: Duration? = nil) {
        activity += 1
        Task { [events, activity, patience] in
            try? await Task.sleep(for: time ?? patience)
            events.yield(.idle(activity))
        }
    }

    /// A question that nobody answers goes away again.
    private func giveUp(on question: Int, after time: Duration) {
        Task { [events] in
            try? await Task.sleep(for: time)
            events.yield(.unanswered(question))
        }
    }

    private func carryOut(_ effect: Brain.Effect) {
        diary.write(effect, for: brain.request)
        switch effect {
        case .read(let screen): if !brain.isAlone { picker.read(screen) }
        case .ask(let ask): picker.ask(ask)
        case .point(let control): tell(.point(control))
        case .allDone: tell(.allDone)
        case .perform(let step) where step.action == .answer:
            (waits.answering, waits.wrote) = (false, false)
            stayAwake()
            tell(.doing(step))
            Task { [run] in
                let outcome = await answer(step, run)
                guard run == self.run, isOn else { return }
                stayAwake()
                events.yield(.brain(.acted(step.id, outcome)))
            }
        case .perform(let step):
            waits.end(tell)
            stayAwake()
            if case .open = step.action { picker.drop() }
            tell(.doing(step))
            Task { [run, asked = brain.screen] in
                await stepAside(step)
                guard run == self.run, isOn else { return }
                // They said yes to deleting one thing. If another one is selected by now, that yes was about something else. While they hold Command or
                // Shift they may still be selecting.
                var isStillMeant = true
                if step.selection != nil {
                    await hands.waitForKeys(run: run)
                    isStillMeant = await eyes.look().hasSameTarget(as: asked, for: step)
                }
                // The brain doesn't hear about every text that changes, so the last reading is newer than what it knows.
                before = eyes.latest ?? brain.screen
                let outcome = isStillMeant ? await hands.perform(step, run: run) : .changed
                guard run == self.run, isOn else { return }
                tell(.did(step, outcome))
                if let line = hands.gaveUpAt { diary.write("gave up at line \(line) of Hands") }
                if let button = hands.closed { diary.write("closed what lay on top with \(.name(button, .button))", story: "closed what lay on top with \(.name(button, .button))") }
                events.yield(.brain(.acted(step.id, outcome)))
            }
        case .settle(let wait, let step):
            if let ahead = brain.whileSettling { picker.prepareRest(ahead) }
            Task { [eyes, events, before] in
                let screen = await eyes.settle(wait, since: before) { events.yield(.brain(.screen($0, after: nil))) }
                events.yield(.brain(.screen(screen, after: step)))
            }
        case .question(let question):
            waits.end(tell)
            questions += 1
            tell(.question(question))
            giveUp(on: questions, after: { if case .sure = question { sureWithin } else { chooseWithin } }())
        case .questionGone:
            questions += 1
            tell(.questionGone)
        case .note(let note):
            waits.end(tell)
            waits.warned = true
            tell(.note(note))
        case .trouble(let trouble, let control):
            waits.end(tell)
            waits.warned = true
            hadTrouble = true
            tell(.trouble(trouble, at: control, on: trouble == .signIn ? brain.screen.site : nil))
            if trouble == .signIn {
                patience = Self.signsInWithin
                stayAwake()
            }
        case .end: end()
        }
    }

    // MARK: Answers

    /// Answers a question from what the window in front says, and nothing else. They can read along while it is written.
    private func answer(_ step: Step, _ run: Int) async -> Outcome {
        // The card and the first words have to arrive in order with what the picker is still reading.
        let tell: @Sendable (News) -> Void = { [events] in events.yield(.answer($0, run)) }
        // While it is only looked for here, nobody hears of that before there is an answer.
        let start = ContinuousClock.now, isNew = brain.hasJustOpened, isShown = Shown(!step.isTry)
        let before = brain.hasAnswered ? answered : nil
        var seen: (lines: [String], since: ContinuousClock.Instant) = ([], start), read: Excerpt?, title = "", last: String?, offersSearch = false
        repeat {
            let page = await eyes.text()
            guard run == self.run, isOn else { return .failed(.cannotAnswer) }
            let excerpt = page.map { Excerpt(of: $0, for: step.name, after: before?.asked, selected: $0.selected ?? eyes.latest?.selected) }, lines = excerpt?.lines ?? []
            if lines != seen.lines { seen = (lines, .now) }
            // A page with results comes in pieces, and what they want to know may be in the last one.
            if isNew, lines.isEmpty || .now - start < Self.waitsForStill && (.now - seen.since < Self.isStillAfter || eyes.latest?.isLoading ?? false) {
                try? await Task.sleep(for: .milliseconds(100))
                continue
            }
            if step.isTry, let page, brain.canOfferSearch(for: step.name, in: page) {
                // They can choose to look up their own question without waiting for a guess about which button to use.
                picker.drop()
                (read, title, last, offersSearch) = (excerpt, page.title, Reply.missing, true)
                break
            }
            // When nothing has come in since it was read, that was all.
            guard let page, let excerpt, !lines.isEmpty, lines != read?.lines else { break }
            // Without a single word of the question in here, there can't be an answer to it.
            guard !step.isTry || Excerpt.mayAnswer(step.name, in: page) else { break }
            if read == nil, !step.isTry { tell(.answer("", about: page.title, isWhole: false, from: excerpt.source())) }
            (read, title) = (excerpt, page.title)
            last = await write(step, page, excerpt, after: before, isShown)
            guard run == self.run, isOn else { return .failed(.cannotAnswer) }
            guard let last, Reply.isMissing(last) else { break }
        } while isNew && .now - start < Self.fillsWithin

        guard let last else { return .failed(.cannotAnswer) }
        let isMissing = Reply.isMissing(last)
        guard !step.isTry || !isMissing || offersSearch else { return .failed(.cannotAnswer) }
        // There is nothing to look up when they want to hear in short what it says here, nor when it comes from the web already. And nobody else knows what "what
        // about Friday" is about. What the model has put into the question from the screen stays here.
        let isForTheWeb = !brain.hasLookedUp && !Speech.wantsToBeTold(step.name) && !Speech.asksOn(step.name) && !Speech.asksAboutSomebody(step.name) && brain.isTheirs(step.name)
        // Nobody has seen anything of a short one like "It doesn't." until now, and without a beginning there is no card for it.
        if isShown.comesUp() { tell(.answer("", about: title, isWhole: false, from: read?.source() ?? .all)) }
        tell(.answer(last, about: title, isWhole: true, lookUp: isMissing && isForTheWeb ? step.name : nil, from: read?.source(of: last) ?? .all))
        answered = Reply.Answered(asked: step.name, answer: last)
        return .done
    }

    /// Whether the card for an answer is there yet. The pieces of it come from the thread of the model.
    private final class Shown: Sendable {
        private let isOn: Mutex<Bool>
        init(_ isOn: Bool) { self.isOn = Mutex(isOn) }
        /// Says whether it still has to come up, and takes it that it does.
        func comesUp() -> Bool { isOn.withLock { isOn in defer { isOn = true }; return !isOn } }
    }

    /// Has the model write one. Nobody sees "It doesn't" before it is clear how that goes on, and that this is the last word on it.
    private func write(_ step: Step, _ page: WindowText, _ excerpt: Excerpt, after before: Reply.Answered?, _ isShown: Shown) async -> String? {
        let lines = excerpt.lines, request = brain.request
        // It was looked for here first, and then there was nowhere else to look. Who asks the same again later wants to hear it again, and "today" may be another day.
        if let told, told.request == request, told.question == step.name, told.lines == lines, told.last == before { return told.answer }
        // The instructions are in English, and so is the day.
        let start = ContinuousClock.now, day = Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day().year().locale(Locale(identifier: "en_US")))
        let answer = await picker.reply(to: step.name, from: page.title, lines, on: day, after: before, isGuess: step.isTry) { [events, run] text in
            guard !Reply.mayBeMissing(text) else { return }
            if isShown.comesUp() { events.yield(.answer(.answer("", about: page.title, isWhole: false, from: excerpt.source()), run)) }
            events.yield(.answer(.answer(text, about: page.title, isWhole: false), run))
        }
        // The log only says how much it was, because this is what a window of theirs says.
        let count = { (text: String) in text.split(whereSeparator: \.isWhitespace).count }
        diary.write("answered in \(count(answer ?? "")) words\(answer.map(Reply.isMissing) ?? false ? ", it isn't there" : "") from \(lines.map(count).reduce(0, +)) of \(page.lines.map { count($0.words) }.reduce(0, +)) in \(Diary.share((.now - start) / .seconds(1))) s")
        told = answer.map { (request, step.name, lines, before, $0) }
        return answer
    }
}
