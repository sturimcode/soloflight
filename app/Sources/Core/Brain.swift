/// Follows a session from the first word to the last step and decides everything along the way.
///
/// A request is everything somebody says until it is done. After every word and after every step the model gets the same question: what is
/// the next thing to use? Its answer is a step, "all done", or that it could be several things. What happens then is decided in here: do it
/// now, wait for more words, or ask.
///
/// It takes events and returns what should happen. It never waits, looks or listens itself, so every rule can be tested without a screen,
/// a microphone or a model.
public struct Brain: Sendable {
    public indirect enum Event: Sendable {
        /// The window in front was read. `after` is the step it has stopped changing after, when that is why it was read.
        case screen(Screen, after: Int?)
        /// Everything heard lately, and the moment the hearing ended.
        case heard([Word], at: Double)
        /// Quiet for this many seconds. 0 means the person is talking again.
        case quiet(Double)
        case picked(Pick)
        /// The model couldn't answer this one.
        case unanswered(Ask)
        /// The model can't answer anything right now, and trying again on its own wouldn't help.
        case helpless(Trouble)
        case acted(Int, Outcome)
        /// The text in the field so far. Nothing happens before Return.
        case typed(String), entered
        /// The shortcut is held down, or it isn't after all. Until then nothing is done, because Option or Command makes something else of every press.
        case held(Bool)
        /// They let go of the shortcut they held down while talking, so that was everything.
        case letGo
        /// They chose one of the things the app asked about. When it only asked about one, 0 is a yes.
        case chose(Int)
        /// They want none of them.
        case refused
        /// They pressed the button for looking up on the web what a window didn't say.
        case lookUp(String)
    }

    public indirect enum Effect: Sendable, Equatable {
        /// Have the model read this, so it is ready when the words come.
        case read(Screen)
        case ask(Ask)
        /// The control this is probably about.
        case point(Control?)
        case perform(Step)
        case allDone
        /// Read the screen again until it shows what this step did.
        case settle(Wait, after: Int)
        case question(Question), questionGone
        /// Nothing came of the words so far. They can still finish the sentence.
        case note(Trouble)
        /// `at` is the control it is about, so it can be said right there.
        case trouble(Trouble, at: Control?)
        /// The person is done.
        case end
    }

    public indirect enum Phase: Sendable, Equatable { case listening, acting(Step), asking(Question) }

    private struct Did: Sendable {
        var step: Step
        /// The words it was done for.
        var said: String
        /// A remainder can justify a return to the same control only once.
        var rest: String?
        /// The part this step took care of, when that is known without guessing at what is left.
        var first: String? = nil
        /// The window right before it, and once that has settled, right after it.
        var before: Screen
        var after: Screen? = nil
        /// What puts it back, when something does.
        var undo: Action? = nil
        /// What the app's Undo said while the field it wrote in was still open. That is about the letters, and not yet about what the app has done with them.
        var undoOfLetters: String? = nil
        /// How often they had pressed something when it began.
        var presses = 0
        /// What it selected something for, and the words that was meant by.
        var goal: (pick: Option, ask: Ask)? = nil
        /// The same once it is selected, when the model wasn't sure enough of the command to go straight on.
        var ready: (action: Action, said: String)? = nil
        /// How often they had changed their mind by then.
        var changes = 0
        /// When they said the no this step is putting right. The hearing may change before it finishes.
        var regretAt: Double?
    }

    /// `question` is the one that was open when somebody began to type this. What they had begun before can't be the answer to it.
    private struct Line: Sendable { var text: String, isDone: Bool, question: Int? }

    /// What the words after a question come down to: one of the things it asked about, or something else, which may just be a no.
    private enum Reply { case option(Int), other }

    /// More steps than this for one request mean that it is going in circles.
    static let mostSteps = 8
    /// Nobody can have seen a question sooner than this many seconds after it came up.
    static let glance = 0.25
    /// How often in a row a question to the model may be dropped for the same one about a newer screen. On a page that never stops changing, every answer
    /// would come too late otherwise.
    static let mostDropped = 2
    /// For how many seconds after a step a lone "no, wait" is about it.
    static let regretWithin = 10.0

    public private(set) var phase = Phase.listening
    @Outside public private(set) var screen = Screen(version: 0)
    public var apps: [String]
    /// Without the model, only what somebody says word for word can be done. That is enough to try it out while the model is still being downloaded.
    public var isAlone = false

    /// Everything heard lately. The first `start` words have been dealt with.
    private var words: [Word] = []
    private var start = 0
    /// Those words, or the last ones from before when they are no longer in `words`.
    private var taken: [Word] = []
    /// Once a request ends in a pause, even a new division of the sound before that pause belongs to it.
    private var heardThrough = 0.0
    /// A shorter hearing can turn an order about somebody else into one about the selected row.
    private var beforeCut: [String]?
    /// When somebody was answering a question of ours. Those words aren't part of the request.
    private var answers: [ClosedRange<Double>] = []
    /// The model needs these words until it has acted on the answer.
    private var explanations: [ClosedRange<Double>] = []
    /// A correction up to here was about the question, even while the model reconsiders it.
    private var answeredThrough: Double?
    /// A pause after a comma can settle the choice before the reason for it has been heard.
    private var explainingFrom: (end: Double, chose: Bool)?
    public private(set) var now = 0.0
    /// How many seconds ago that was. `now` only moves while somebody talks, and a slow app or a slow answer can take long after that.
    public var sinceHeard = 0.0
    /// How often they have pressed a key or a button of the mouse so far, except for what went to this app. What is different while this stays the same is no doing of theirs.
    public var presses = 0
    /// Everything up to this moment has been dealt with.
    public var used: Double { taken.last?.end ?? 0 }

    /// The request: its number, its words, and what has been done for it.
    public private(set) var request = 0
    private var meant = Speech.Wish(words: "")
    private var text: String { meant.words }
    private var done: [Did] = []
    /// The check mark can come before the model has had its last look.
    private var marked: [String] = []
    /// The request before this one. "No, the other one" only makes sense together with it.
    private var last: (said: String, done: [Did], wrote: [String], own: String, earlier: Earlier?)?
    /// What the first step was asked with, before it could make a selection of its own.
    @Apart private var earlier: Earlier?
    /// What has been written for this one, also when it was taken back again. "Make that two pairs" is about that.
    private var wrote: [String] = []
    /// The field may be gone by the time they finish the sentence.
    private var passwords: [String] = []
    /// When the newest step was done. Nil once there has been a request that led to nothing since then.
    private var lastStep: Double?
    /// What "and the receipt too" meant when it was looked at together with the request before.
    private var full: (of: String, words: String)?
    /// That, with whatever they have added since then. Nil when their own words are enough, or when they are different ones by now.
    private var inFull: String? { full.flatMap { text.hasPrefix($0.of) ? $0.words + text.dropFirst($0.of.count) : nil } }
    /// The words that got another look together with the request before.
    private var leans: String?
    /// The words that were looked at once more because what they mean may not be here at all.
    private var seeks: String?
    /// The first of several things they want, when it is already clear that nothing leads there from here while they are still talking.
    private var notEarly: String?
    /// The words that wait until they have signed in, since when, and the page that has asked for it.
    private var waits: String?, waitsSince = 0.0
    @Outside private var waitsOn = Screen(version: 0)
    /// The question that the window has been read for already, without finding the answer.
    private var tried: (question: String, steps: Int, mark: Double)?
    /// Whether it asks before it types something into their browser. With `never` it still does when the words aren't theirs.
    public enum Asking: Sendable { case never, once, always }
    /// The app says that it can't go online, and then something it does looks something up all the same. So the first time it asks, and explains.
    public var asksBeforeWeb = Asking.never
    /// What the model gets to hear.
    private var meaning: String { inFull ?? text }

    @Apart private var asked: Ask?
    /// What the model had no answer to.
    @Apart private var unanswered: Ask?
    @Apart private var pick: Pick?
    /// Counts up whenever there is something else to choose from. `askedOn` is what the newest question is about.
    @Outside private var askedOn = Screen(version: 0)
    /// The destination was settled before they switched windows. Read the new one if they say something else.
    private var readLater = false
    private var look = 0, dropped = 0
    /// How many answers in a row were about a page when only part of it was known, and whether the newest was about one that was still on its way.
    private var glimpses = 0, wasLoading = false
    /// How many answers in a row saw nothing to do.
    private var endings = 0
    private var noted: [String]?
    /// How many answers there have been to the same words since the last step.
    private var rounds = 0
    /// What they chose when they were asked which one.
    @Apart private var chosen: Option?
    /// What they said no to. It isn't offered again before something else has been done.
    @Apart private var refused: Step?
    private var silence = 0.0, isHeld = false
    /// The first hearing that would throw away the request or put a step back.
    private var change: (words: [String], at: Double)?
    private var isChanging: Bool { change.map { now - $0.at < 0.18 } ?? false }
    private var pointed: Int?

    private var steps = 0, retries = 0
    /// The step that was done once more, because nothing had come of it.
    private var again: Int?
    @Apart private var doing: Did?
    /// What was just put back, until the next step.
    @Apart private var undone: Did?
    private var tookBackAt: Double?
    /// The step came from plain code that knew all of the words, so nothing is left to do after it.
    private var isWhole = false
    /// What was just put back is only half of what they mean: the name of a folder, and the new folder is still there.
    private var isHalf = false
    /// When the last question was asked, or the last step began. What was said since then may be the answer.
    private var mark = 0.0
    /// How many questions there have been, and from when on somebody can say yes to the last one.
    private var questions = 0, answerableFrom = 0.0
    private var lastCard: Question?
    private var spelling = Spelling()
    /// Something was done and the screen isn't still yet. `seen` is how it has looked since then.
    private var settling = false
    @Apart private var seen: Screen?
    private var typing = false, entered = false
    /// Return was pressed, so the next letter starts a new line. Earlier lines of the same request are kept here.
    private var isNewLine = false, linesBefore: [Word] = []
    /// What was typed while the last request was still being done, or a question was open. The last one may still be growing.
    private var lines: [Line] = []

    /// `old` is the session before this one. Counting on from there keeps its late answers out of this one. `remembers` is for a session that
    /// starts right after the last: whoever holds the keys down for every sentence still means the one before when they say "no, the other one".
    public init(apps: [String] = [], after old: Brain? = nil, remembers: Bool = false) {
        self.apps = apps
        (request, steps) = ((old?.request ?? -1) + 1, old?.steps ?? 0)
        if remembers, let old {
            last = old.done.isEmpty ? old.last : (old.meaning, old.done, old.wrote, old.text, old.earlier)
            lastStep = old.lastStep.map { _ in 0 }
        }
    }

    /// They can go on speaking while the screen settles, before it is time to reconsider the request.
    private var toShow: String { settling && !marked.isEmpty ? wish.words : text }

    private func sameWords(_ a: String, _ b: String) -> Bool { a == b || Speech.plain(a) == Speech.plain(b) }

    /// The words the app is working on now, for showing on screen. A password shows as dots.
    public var heard: String {
        let text = toShow, shown = sentence
        // Several steps can start with the very same hearing. Their known prefixes still tell them apart.
        let current = if case .acting = phase { doing } else { settling ? done.last : nil }
        if let current, let through = current.first, shown == text, sameWords(current.said, text) {
            let previous = done.last { $0.step.id < current.step.id }
            if through != current.said || previous?.first != previous?.said, let end = Passage.find(through, in: text) {
                let part = text[..<(through == current.said ? text.endIndex : end.upperBound)]
                if let first = previous?.first, first != through, let place = Passage.find(first, in: part) {
                    let tail = part[place.upperBound...].drop { $0.isWhitespace || ",.!?;:…".contains($0) }
                    let words = tail.split(separator: " ").drop { ["and", "then"].contains($0.lowercased()) }.joined(separator: " ")
                    if !words.isEmpty { return words.prefix(1).uppercased() + words.dropFirst() }
                }
                if through != current.said { return String(part) }
            }
        }
        guard let i = done.lastIndex(where: { !sameWords($0.said, text) }) else { return shown }
        let last = done[i]
        guard last.goal == nil, Speech.goesOn(text, from: last.said),
              let place = Passage.find(last.said, in: text), Speech.plain(String(text[..<place.lowerBound])).isEmpty else { return shown }
        let rest = String(text[place.upperBound...].drop { $0.isWhitespace || ",.!?;:…".contains($0) })
        guard !Speech.asksNothing(rest) else { return shown }
        // The step can have begun with two requests already in the same hearing.
        var part = last.said
        for _ in done[..<i] {
            let first = Speech.first(of: part)
            if first == part { break }
            part = String(part.dropFirst(first.count).drop(while: \.isWhitespace))
        }
        guard Speech.first(of: part) == part else { return shown }
        // A password can straddle the cut. Only show words that were visible in the whole sentence.
        let words = shown.hasSuffix(rest) ? rest : hidingPasswords(in: rest)
        guard shown.hasSuffix(words) else { return shown }
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// Practice and the list of recent requests still need the whole sentence.
    package var sentence: String {
        let text = toShow
        guard !text.isEmpty else { return "" }
        // An answer about the first half of a password cannot hide the second half.
        if screen.focus.flatMap(screen.control)?.isSecret == true || text.lowercased().contains("password") && screen.controls.contains(where: \.isSecret) {
            let picked = pick.flatMap { $0.ask.said == text ? written(by: $0.action) : nil }
            let rest = (picked ?? passwords.last).flatMap { text.firstRange(of: $0) }.map { text[$0.upperBound...] } ?? text[...]
            if let space = rest.lastIndex(of: " ") {
                let before = String(rest[..<space])
                if Speech.dictates(before) || Speech.plain(before).contains("put") { return Speech.dots }
            }
        }
        return hidingPasswords(in: text)
    }

    private func hidingPasswords(in words: String) -> String {
        var shown = words
        for password in passwords { shown = Speech.hide(password, in: shown) }
        if let action = pick?.action, let written = written(by: action), isForPassword(action), !passwords.contains(written) {
            shown = Speech.hide(written, in: shown)
        }
        return shown
    }
    public var likely: Action? { pick?.action }
    /// A line still in the field can be for the next request already.
    package var isTyping: Bool { typing && (!entered || lines.last?.isDone == false) }
    /// A guess about the beginning of a sentence says nothing about whether the rest is decided.
    package var needsQuiet: Bool { !typing && !entered && !isHeld && silence < Gate.pause && asked != nil && pick?.ask == asked && pick?.action != .finished }
    /// The model also guesses at unfinished sentences and while an answer is being looked for on the page.
    package var needsPick: Bool {
        guard let asked, asked != pick?.ask, asked != unanswered, !isChanging, !isToLookHere else { return false }
        return entered || !Speech.isUnfinished(text)
    }
    package var settlingAfter: Action? { settling ? done.last?.step.action : nil }
    /// The next window isn't known yet. The words and the steps already are.
    package var whileSettling: Ask? {
        guard settling, !isAlone, !isWhole, let did = done.last, did.step.id == steps, did.goal == nil else { return nil }
        // A shortcut after an exact opening will be resolved on the new screen without the picker.
        if let first = did.first, text.hasPrefix(first), did.step.action.leaves {
            let next = Speech.plain(String(text.dropFirst(first.count))).drop { $0 == "and" || $0 == "then" }
            if Common.match(Array(next)) != nil { return nil }
        }
        return Ask(request: request, said: meaning, done: told(done))
    }
    /// Nothing is left to do, to ask or to find out. While they sign in, a "no" to somebody else doesn't end it.
    public var isAtRest: Bool { phase == .listening && !settling && text.isEmpty && waits == nil && !isChanging }
    /// They have to sign in. Until they have, nothing but a "stop" counts.
    public var isTheirTurn: Bool { waits != nil }
    public var isAsking: Bool { if case .asking = phase { true } else { false } }
    /// Reading ahead or guessing while they speak doesn't mean we have taken the request yet.
    package var isWorking: Bool {
        guard !isHeld, !isChanging, !isTheirTurn, !isAsking, !settling, entered || !typing && silence >= Gate.pause && Gate.isOver(text, silence: silence) else { return false }
        if case .acting = phase { return true }
        guard !Speech.asksNothing(text), !isRegretted, !leftAfterNote else { return false }
        return screen.version == 0 || screen.isPartial || !isAlone && (isToLookHere || asked != pick?.ask && asked != unanswered)
    }

    /// Whether they are answering right now, or still hold the shortcut to do it.
    public var isAnswering: Bool {
        let isTyping = lines.last.map { !$0.isDone && !$0.text.isEmpty && $0.question == questions } ?? false
        return isAsking && (isHeld || isTyping || silence < Gate.patience && words.contains { $0.start >= mark - 0.1 })
    }

    /// A typed request is on its way. The next one has to wait until it is done.
    private var isBusy: Bool { typing && (entered || phase != .listening || settling) }

    public mutating func handle(_ event: Event) -> [Effect] {
        let hasWaited = waits != nil
        // A key in the app's own field is only known to be one a moment after it was pressed.
        keepUp()
        var effects = respond(to: event)
        while let line = nextLine() { effects += isAsking ? reply(line.text) : type(line.text) + (line.isDone ? enter() : []) }
        // The windows in front of them while they signed in were nobody's business. From here on the one that is there now is what it is about.
        return hasWaited && waits == nil && effects.last != .end ? [.read(screen)] + effects : effects
    }

    /// While a question is open, that is the answer to it, and everything typed before that has to wait. A "stop" is about what is being done right now.
    private mutating func nextLine() -> Line? {
        let next = isAsking ? lines.firstIndex { $0.isDone && $0.question == questions } : isBusy ? lines.firstIndex { $0.isDone && Speech.ends($0.text) != nil } : lines.indices.first
        return next.map { lines.remove(at: $0) }
    }

    private mutating func respond(to event: Event) -> [Effect] {
        switch event {
        case .screen(let new, let step): return see(new, after: step)
        case .heard(let new, let time):
            // When the keys are held again for an answer, the microphone starts anew and doesn't have the request any more. It never had one that was typed.
            if isAsking, !new.contains(where: { $0.start < mark }) { linesBefore = words.filter { $0.start < mark } }
            (now, typing, entered) = (time, false, false)
            // Whoever talks has left the field, and what they had begun to type there is gone.
            if lines.last?.isDone == false { lines.removeLast() }
            let all = linesBefore + new
            if readLater, phase == .listening, pick != nil {
                // The ears may have dropped the request before this one.
                let rest = all.dropFirst(Hearing.count(of: taken, in: all))
                if Speech.plain(Self.text(Array(rest))) == Speech.plain(Self.text(Array(words[start...]))) { return [] }
            }
            hold(all)
            return isAsking ? hear() : consider()
        case .quiet(let seconds):
            silence = seconds
            if isChanging, seconds >= Gate.pause { return consider() }
            return isAsking ? hear() : act()
        case .picked(let new): return take(new)
        case .unanswered(let ask):
            guard phase == .listening || isLooking, ask == asked else { return [] }
            // It gets another chance when the screen is still.
            if settling { asked = nil } else { unanswered = ask }
            return act()
        case .helpless(let trouble):
            guard phase == .listening || isLooking, asked != nil else { return [.trouble(trouble, at: nil)] }
            phase = .listening
            return fail(trouble)
        case .acted(let id, let outcome): return finish(id, outcome)
        case .typed(let new):
            // Whoever begins the next request instead of signing in has left it at that.
            if waits != nil, !new.isEmpty { return close(unfinished: true) + type(new) }
            guard isBusy || isAsking || !lines.isEmpty else { return type(new) }
            var line = Line(text: new, isDone: false, question: isAsking ? questions : nil)
            if let last = lines.last, !last.isDone {
                lines.removeLast()
                // Wherever somebody changes a line, its beginning or its end stays. When neither does, it is a new one.
                if !last.text.isEmpty, !new.isEmpty, last.text.first == new.first || last.text.last == new.last { line.question = last.question }
            }
            lines.append(line)
            return []
        case .entered:
            guard isBusy || isAsking || !lines.isEmpty else { return enter() }
            if lines.last?.isDone == false { lines[lines.count - 1].isDone = true } else { lines.append(Line(text: "", isDone: true, question: isAsking ? questions : nil)) }
            return []
        case .held(let isDown):
            isHeld = isDown
            return isAsking ? hear() : act()
        case .letGo:
            (isHeld, entered) = (false, true)
            if isChanging { return consider() }
            guard isAsking else { return act() }
            silence = max(silence, Gate.patience)
            return hear()
        case .chose(let n):
            guard case .asking(let question) = phase else { return [] }
            switch question {
            case .sure(let step, _):
                guard n == 0 else { return [] }
                skipAnswer(to: question)
                return [.questionGone] + perform(step)
            case .which(let options, _):
                guard options.indices.contains(n) else { return [] }
                skipAnswer(to: question)
                return [.questionGone] + choose(options[n])
            }
        case .refused:
            guard isAsking else { return [] }
            phase = .listening
            // A no said together with the click belongs to it.
            let isNew = isTalking && !Speech.afterCorrection(words.suffix(newWords)).isEmpty
            let effects = close(before: isNew ? newWords : 0, unfinished: true)
            if isNew { answeredThrough = words.last?.end }
            return [.questionGone] + effects + consider()
        case .lookUp(let said): return lookUp(said)
        }
    }

    /// What was said since the question isn't part of the request. But somebody can also click while they are in the middle of saying something else.
    private mutating func skipAnswer(to question: Question) {
        let since = words.filter { $0.start >= mark - 0.1 }
        if isTalking, case .other = spokenReply(since, to: question) {
            let rest = Self.text(since)
            if Speech.isUnfinished(rest) || Safety.refuses(rest) && !Speech.isCorrection(rest) || Speech.standsAlone(rest) { return }
        }
        if case .sure(let step, _) = question, Safety.confirms(Self.text(since), step) {
            answers.append((mark - 0.1)...max(mark, now, since.last?.end ?? 0))
        } else { answers.append(answerTime(since)) }
    }

    private func answerTime(_ since: [Word]) -> ClosedRange<Double> {
        let first = Speech.first(of: Self.text(since), isAnswer: true).split(separator: " ").count
        let end = first > 0 && first < since.count ? max(mark - 0.1, since[first].start.nextDown) : max(mark, now, since.last?.end ?? 0)
        return (mark - 0.1)...end
    }

    // MARK: Words

    private static func text(_ words: [Word]) -> String { words.map(\.text).joined(separator: " ") }

    /// The words of this request.
    private var said: [Word] {
        let all = words[start...].filter { word in !answers.contains { $0.contains(word.start) } }
        guard let (end, chose) = explainingFrom, !typing, let i = all.firstIndex(where: { $0.start > end }), all[i].start - end < Gate.patience else { return all }
        // A new sentence after the reason is still a request. Only a comma can carry the reason across a short pause.
        let j = all.indices.dropFirst(i + 1).first {
            let before = all[$0 - 1]
            return all[$0].start - before.end >= (before.text.hasSuffix(",") ? Gate.patience : Gate.pause)
        } ?? all.count
        let tail = Self.text(Array(all[i..<j]))
        guard Speech.isReason(tail, afterChoice: chose) else { return all }
        if let next = newOrder(in: all[i..<j]) { return Array(all[..<i] + next + all[j...]) }
        let first = Speech.first(of: tail, isAnswer: true).split(separator: " ").count
        return Array(all[..<i] + all[min(j, i + first)...])
    }

    /// A change of mind can end an explanation even when the ears put no stop between them.
    private func newOrder(in reason: ArraySlice<Word>) -> [Word]? {
        guard let i = reason.lastIndex(where: { Speech.plain($0.text).first.map(Speech.noes.contains) == true }) else { return nil }
        let next = Speech.afterCorrection(Array(reason[i...]))
        return Speech.standsAlone(Self.text(next), on: screen) ? next : nil
    }

    private func content(_ words: ArraySlice<Word>) -> [String] {
        words.flatMap { Speech.plain($0.text) }.filter { $0 == "all" || !Speech.empty.contains($0) && !Speech.filler.contains($0) && !Speech.isHum($0) }
    }

    private mutating func hold(_ new: [Word]) {
        // The pause from before new words says nothing about them, and the ears only say afterwards that somebody is talking again.
        let heard = Self.text(new), before = Self.text(words)
        var from = Hearing.count(of: taken, in: new, before: words[start...].first)
        // Moving a word 0.15 seconds each way can round the same endpoint in opposite directions.
        while !typing, from < new.count, new[from].end <= heardThrough.nextUp { from += 1 }
        if heard != before {
            // "Archive Tovi, please" can become "archive please", then "Archive." Only a change of substance can clear the doubt.
            if !typing, beforeCut != nil || start < words.count && !heard.hasPrefix(before + " ") {
                let old = beforeCut ?? content(words[start...]), next = content(new[from...])
                beforeCut = old.count > next.count && old.starts(with: next) ? old : nil
            } else { beforeCut = nil }
            silence = 0
            if readLater { forgetAnswers() }
        }
        (words, start) = (new, from)
        // The same words, heard better. While somebody goes on talking, it can also be only the first of them, and the others are as old as before.
        let isCut = start == words.count && start < taken.count && zip(words, taken).allSatisfy { abs($0.start - $1.start) < 0.4 }
        if start > 0 { taken = Array(words[..<start]) + (isCut ? taken[start...] : []) }
    }

    /// Somebody says something while a question is open. Nothing happens before they have stopped for a moment.
    private mutating func hear() -> [Effect] {
        guard case .asking(let question) = phase, silence > 0, !isHeld else { return [] }
        let since = words.filter { $0.start >= mark - 0.1 }
        guard let first = since.first else { return [] }
        let reply = spokenReply(since, to: question)
        // After an aside that didn't answer the card, a clear order can still stand on its own.
        if reply == nil, case .sure = question, let i = since.indices.dropFirst().last(where: {
            since[$0].start - since[$0 - 1].end >= Gate.pause && Speech.standsAlone(Self.text(Array(since[$0...])))
        }), Speech.couldHoldMore(Self.text(Array(since[..<i]))) {
            return follow(.other, Array(since[i...]))
        }
        if case .sure = question, case .option = reply, first.start < answerableFrom {
            // They were still talking when it came up, so they can't have meant this. They have to say it once more.
            skipAnswer(to: question)
            mark = now
            return []
        }
        if case .option = reply { explainingFrom = (now, true) }
        else if reply != nil, let last = since.last, last.text.contains(",") { explainingFrom = (now, !Speech.isCorrection(last.text)) }
        return follow(reply, since)
    }

    private func spokenReply(_ words: [Word], to question: Question) -> Reply? {
        let said = spelling.fix(Self.text(words))
        guard case .which(let options, _) = question else { return meaning(of: said, after: question) }
        return meaning(of: Spelling(options.map(\.called)).fix(said), after: question)
    }

    /// Nil when it isn't meant for the app.
    private func meaning(of words: String, after question: Question) -> Reply? {
        if isAnswering, words.last == ",", Speech.asksNothing(words) { return nil }
        if Speech.declinesChoices(Speech.plain(words)) { return .other }
        switch question {
        case .sure(let step, let lost):
            // Where nothing can be lost, the card asks for no more than a yes.
            let isHarmless = lost == nil && Safety.level(of: step.action, on: screen) != .asks
            // A yes before a comma cannot confirm a different order that follows it.
            if Safety.confirms(words, step) || (typing || isHarmless) && Speech.agrees(words, to: Safety.names(of: step)) { return .option(0) }
            // "Send it, and then copy" names the action and explicitly puts another one after it.
            let first = Speech.first(of: words, isAnswer: true)
            if first != words, Speech.plain(String(words.dropFirst(first.count))).drop(while: { $0 == "and" }).first == "then",
               Safety.confirms(first, step) { return .option(0) }
            // Whatever else can be heard in the room is not a yes, and no reason to drop the question either.
            return typing || Safety.refuses(words) || Speech.isCorrection(words) || Speech.standsAlone(words, on: screen) || Safety.isAbout(words, step) ? .other : nil
        case .which(let options, _):
            // "No, the second one" and "the first, no, the second" both choose the second. A yes is no wish by itself, but it is an answer.
            let said = Speech.first(of: words, isAnswer: true)
            if said != words, Speech.asksNothing(said) { return .other }
            let names = options.map(\.called), yes = names.count == 1 ? Speech.choice(said, among: names) : nil
            if let n = Speech.choice(Speech.wish(in: Speech.afterCorrection(said)).words, among: names) ?? yes { return .option(n) }
            return Speech.asksNothing(words) && !typing ? nil : .other
        }
    }

    private mutating func follow(_ reply: Reply?, _ since: [Word]) -> [Effect] {
        guard let reply else { return [] }
        if case .option(let n) = reply { return respond(to: .chose(n)) }
        let said = Self.text(since)
        let order = since.drop { Speech.plain($0.text).allSatisfy { Speech.noes.contains($0) || Speech.filler.contains($0) } }
        if let action = Common.match(Speech.plain(Self.text(Array(order)))), action == .key("undo") || action == .key("back") {
            phase = .listening
            return [.questionGone] + close(before: order.count, unfinished: true) + consider()
        }
        let rest = Speech.afterCorrection(since)
        // "The one from Theo" says more about the same thing. A plain no ends it, and so does a whole new request.
        let request = Self.text(rest)
        if case .asking(let question) = phase, let step = question.only, Safety.refuses(said), Safety.confirms(request, step) {
            phase = .listening
            return [.questionGone] + close(unfinished: true)
        }
        guard rest.isEmpty || Speech.standsAlone(request, on: screen) || Speech.declinesChoices(Speech.plain(said)) && (Speech.startsWish(Speech.plain(request)[...]) || Speech.onlyAsks(request)) else {
            if case .asking(let question) = phase, Safety.refuses(said) || Speech.isCorrection(said) { refused = question.only }
            answeredThrough = max(now, since.last?.end ?? now)
            // "Save it first" is a wish too, even though "it" needs the words before.
            if !Speech.startsWish(Speech.plain(request)[...]) {
                let span = answerTime(since)
                // A name or number can settle a choice. What explains it isn't another destination for the model.
                if let i = rest.firstIndex(where: { $0.text.contains(",") && !Speech.isCorrection($0.text) }), i + 1 < rest.count, rest[i + 1].start <= span.upperBound,
                   case let tail = Self.text(Array(rest[(i + 1)...])), !Speech.asksNothing(tail) {
                    // A later hearing can divide the words differently. Keep a known reason with the answer it explains.
                    if Speech.isReason(tail) {
                        if let next = newOrder(in: rest[(i + 1)...]) { return follow(.other, next) }
                        explanations.append(span)
                        answers.append(rest[i + 1].start...span.upperBound)
                    } else {
                        explainingFrom = (rest[i].end, true)
                        explanations.append(span.lowerBound...max(span.lowerBound, rest[i].end))
                    }
                } else { explanations.append(span) }
            }
            phase = .listening
            return [.questionGone] + consider()
        }
        phase = .listening
        // A stop already in the queue was for the request behind the card. It predates this new order.
        if !rest.isEmpty { lines.removeAll { $0.isDone && Speech.ends($0.text) != nil } }
        let effects = close(before: min(rest.count, order.count), unfinished: true)
        // A no the ears add while hearing the reply again still belongs to the question.
        if !typing, !rest.isEmpty { answeredThrough = rest.first?.start }
        return [.questionGone] + effects + consider()
    }

    private mutating func choose(_ option: Option) -> [Effect] {
        (phase, chosen, entered) = (.listening, option, entered || typing)
        // What to write was clear, and now they have said where.
        if let place = option.place { return begin(option.action, pick?.name ?? option.name, goal: pick?.goal, place: place) }
        if option.action == .answer { return answer() }
        // The answer was about this one, so it is known already how far or which words.
        if let pick, pick.name == option.name, pick.action.control == option.action.control, pick.action.doesSomething { return begin(pick.action, pick.name, goal: pick.goal, place: pick.place) }
        // The question was what a command is for, so there is no doubt about the command any more. One of the choices may have been to do it right away.
        if var goal = pick?.goal, let pick, pick.options.allSatisfy({ $0.selects || $0.action == goal.action }), option.selects {
            goal.sure = 1
            return begin(option.action, option.name, goal: goal)
        }
        // Otherwise that is still open for some things, and so is the way to something that is gray.
        let isUsable = option.action.control.map { screen.control($0)?.isEnabled ?? false } ?? true
        let target = option.action == .type("") ? .type : option.action.control.map(Page.Target.control)
        return isUsable && Lesson.detail(of: target, on: screen) == nil ? begin(option.action, option.name, goal: pick?.goal) : ask() + point()
    }

    // MARK: Typing

    private mutating func type(_ new: String) -> [Effect] {
        if !typing { (words, start, linesBefore) = ([], 0, []) }
        if isNewLine || words.isEmpty { now = max(used, words.last?.end ?? 0) + 10 }
        // The only thing that comes in while it is busy is a "stop", and that belongs to the same request.
        if isBusy { (linesBefore, mark) = (words, now) }
        (typing, isNewLine) = (true, false)
        hold(linesBefore + line(new))
        return consider()
    }

    /// Typed words get times too, one a second.
    private func line(_ text: String) -> [Word] { text.split(separator: " ").enumerated().map { Word(String($1), now + Double($0), now + Double($0) + 0.5) } }

    private mutating func enter() -> [Effect] {
        // Also when nothing is left of the line, because it was a "never mind".
        isNewLine = true
        guard typing, !said.isEmpty else { return [] }
        entered = true
        return act()
    }

    /// What was typed as the answer to a question.
    private mutating func reply(_ text: String) -> [Effect] {
        guard case .asking(let question) = phase else { return [] }
        guard !Speech.plain(text).isEmpty else {
            // Return on its own is too easily pressed twice to be a yes to something that can't be taken back, or to one of several things.
            if case .which(let options, _) = question, options.count == 1 { return respond(to: .chose(0)) }
            return []
        }
        now = (words.last?.end ?? now) + 10
        mark = now
        let new = line(text)
        (words, linesBefore, entered, isNewLine) = (words + new, words + new, true, true)
        return follow(meaning(of: text, after: question), new)
    }

    /// The words have been said already, for a request that is over. Whatever has begun since then comes to an end for this.
    private mutating func lookUp(_ said: String) -> [Effect] {
        let effects = (isAsking ? [.questionGone] : []) + close(unfinished: true)
        (phase, settling, lines, isNewLine) = (.listening, false, [], true)
        now = max(used, words.last?.end ?? 0) + 10
        (words, start, linesBefore, typing) = ([], 0, [], true)
        hold(line(said))
        (meant, entered, isWhole) = (Speech.Wish(words: said), true, true)
        let next = begin(.go(.web(said)), Door.web(said).name, isPressed: true)
        return effects + next
    }

    // MARK: Asking the model

    private func isAnotherWindow(_ screen: Screen) -> Bool { screen.bundle != askedOn.bundle || screen.windowID != askedOn.windowID }

    /// After a note the sentence is still open, but what they said in one window isn't a request in the next.
    private var leftAfterNote: Bool {
        guard let noted, !typing, done.isEmpty, isAnotherWindow(screen) else { return false }
        return Speech.plain(Self.text(said)) == noted
    }

    /// Works out what to do again, after new words or on a new screen.
    private mutating func consider() -> [Effect] {
        // While a step is still showing what it did, the next one is already thought about. Nothing is done before the screen is still.
        guard phase == .listening, !settling || seen != nil && !isWhole && done.last?.goal == nil else { return [] }
        if leftAfterNote { return act() }
        let new = wish
        // A no at the end of a longer hearing may be gone a moment later. Keep the request and any answer to it, but don't act on either yet.
        // More words after the same change of mind count as hearing it again.
        if !typing, !entered, silence < Gate.pause, new.changes > 0, new.words.isEmpty || regrets(new) {
            let heard = Speech.plain(Self.text(said))
            if change.map({ !heard.starts(with: $0.words) }) ?? true { change = (heard, now) }
            if isChanging { return [] }
        } else { change = nil }
        meant = new
        // Nobody has to think about what they say to somebody else meanwhile.
        if waits != nil { return act() }
        // Until something is put back, the window isn't the one that they mean.
        let isTooSoon = Speech.asksNothing(text) || isRegretted || !done.isEmpty && instantWish != nil
        if isTooSoon { (pick, asked) = (nil, nil) }
        let effects = isTooSoon ? [] : ask()
        return settling ? effects : effects + point() + act()
    }

    /// What they want by now, and what they have taken back.
    private var wish: Speech.Wish {
        let said = self.said
        let all = typing ? Self.text(said) : spelling.fix(Self.text(said))
        // A step picked for the whole hearing already took its final correction into account.
        if !typing, done.last.map({ !sameWords($0.said, all) }) == true || Speech.isCorrection(all) || undone != nil {
            let phrase = lastPhrase(in: said)
            if phrase.startIndex > 0, case let tail = Self.text(Array(phrase)), Speech.isCorrection(tail),
               var next = Speech.wish(in: tail, after: done.last?.said ?? Self.text(Array(said.prefix(phrase.startIndex))), wrote: wrote),
               next.isCertain, Speech.standsAlone(Self.text(said.suffix(next.since))) {
                // The last phrase starts its count at zero. A step may already have answered an earlier correction.
                if let did = done.last, did.changes > 0 {
                    next.changes += Speech.wish(in: Self.text(Array(said.prefix(phrase.startIndex))), wrote: wrote).changes
                }
                next.words = Self.text(said.suffix(next.since))
                return next
            }
        }
        // "No, the other one" right after a step is still about the request it was for.
        if let last, done.isEmpty ? isAboutLastStep : meant.corrects, let wish = Speech.wish(in: all, after: last.said, wrote: last.wrote), isClear(wish) { return wish }
        let wish = Speech.wish(in: all, wrote: wrote)
        return isClear(wish) || done.allSatisfy { isPart($0) } ? wish : Speech.Wish(words: all)

        func isPart(_ did: Did) -> Bool { Speech.goesOn(wish.words, from: did.said) }
        // Nobody can tell whether "no, that's fine" is about what was done, and "never mind" may be about the box in front. Then the model sees all of it.
        func isClear(_ wish: Speech.Wish) -> Bool { wish.isCertain && (!wish.words.isEmpty || undo != nil || !screen.hasBox) }
    }

    /// Whether the last step was for something they have taken back since. That is put back first, and then everything goes on as if they had never said it.
    private var isRegretted: Bool { regrets(meant) }
    private func regrets(_ wish: Speech.Wish, includingFirstHalf: Bool = false) -> Bool {
        guard let did = latest, done.isEmpty && undone == nil ? wish.corrects : wish.changes > did.changes, !isReply else { return false }
        if undo == nil {
            // After navigation the new request can start here, once the old one is over. An edit has to come out first.
            if onlyLedSomewhere(did) {
                guard !done.isEmpty, wish.isCertain else { return false }
            } else if did.undo == nil {
                switch did.step.action { case .set, .type: break; default: return false }
            }
        }
        let at = changeTime(wish)
        if let answeredThrough, at <= answeredThrough { return false }
        if !includingFirstHalf, let tookBackAt, at <= tookBackAt + 0.3 { return false }
        return !Speech.goesOn(wish.words, from: did.said) && !Self.isStillWanted(did.step, of: did.said, in: wish.words, isFirst: done.count == 1, from: did.before)
    }

    /// Whether a step was for a part of the request that has stayed the same. "Make that two pairs" is about what goes on the list, and not about the list that is open by then.
    static func isStillWanted(_ step: Step, of old: String, in new: String, isFirst: Bool, from screen: Screen) -> Bool {
        // The words in a text can be anywhere in the request, so a text always comes out before the new one goes in.
        if case .type = step.action { return false }
        let same = Speech.unchanged(from: old, to: new).joined(separator: " ")
        guard !same.isEmpty else { return false }
        // It goes by what they called it. When it doesn't, the first step is for the first thing they want, unless they were there already.
        let own = Clues.things(in: old).filter { Clues.areAny($0, in: step.name) }
        return own.isEmpty ? isFirst && !Clues.areAny(same, in: screen.app + " " + screen.window) : own.allSatisfy { Clues.areAny($0, in: same) }
    }

    private func changeTime(_ wish: Speech.Wish) -> Double {
        let cue = said.dropLast(wish.since)
        // "No" can turn into "no wait". A later "no" has its own start.
        if let no = cue.lastIndex(where: { Speech.plain($0.text).first.map(Speech.noes.contains) ?? false }),
           no + 1 == cue.endIndex || Speech.ends(Self.text(Array(cue[no...]))) == .step { return cue[no].start }
        return cue.last?.start ?? now
    }

    private var alreadyTookBack: Bool {
        guard let tookBackAt, meant.changes > 0 else { return false }
        return changeTime(meant) <= tookBackAt + 0.3
    }

    private mutating func ask() -> [Effect] {
        guard !isAlone else { return [] }
        // Whoever corrects the last request means that one, so it is mentioned once: as done, or as taken back.
        let isUndone = last?.done.isEmpty ?? true, withdrawn = meant.corrects && !isUndone ? "" : meant.withdrawn
        // A second "a bit more" still means more of what came before the first one.
        let earlier: Earlier? = if let last, !meant.corrects || !isUndone {
            Speech.plain(text) == Speech.plain(last.own) ? last.earlier : Earlier(said: last.said, did: told(last.done).joined(separator: ", "), since: selectedSince(last.done))
        } else { nil }
        if done.isEmpty { self.earlier = earlier }
        var before = [earlier].compactMap(\.self)
        if !withdrawn.isEmpty { before.append(Earlier(said: withdrawn)) }
        let first = firstWish, said = first ?? meaning
        let counted = Page.counted(in: said, on: screen, after: done.map { ($0.before, [$0.step.control?.name].compactMap(\.self) + $0.step.about) })
        let canTakeBack = (done.isEmpty || hasAnotherWish) && undo != nil && !alreadyTookBack
        var new = Ask(request: request, said: said, counted: counted, done: told(done), before: before, canTakeBack: canTakeBack, chosen: chosen?.name, besides: refused.map { [$0] } ?? [], isTyped: typing, look: look)
        (new.over, new.came, new.gone) = (repeated, came, gone)
        new.hasAnotherWish = hasAnotherWish
        // In a whole text there is always room for more.
        if !new.hasAnotherWish { new.filled = Set(done.compactMap { filled(by: $0.step) }.filter { !$0.isText }.map(\.id)) }
        if screen.focus.flatMap(screen.control)?.isText == true {
            new.wrote = done.map(\.step).filter { $0.windowID == screen.windowID && ($0.control ?? $0.focus)?.isText == true }.compactMap { written(by: $0.action) }
        }
        if let did = done.last, let ready = did.ready, ready.said == meaning, isSelected(by: did.step) { new.ready = ready.action }
        new.confirm = unconfirmed ?? screen.equals(after: done.map(\.step))
        if leans == text { new.leansOn = earlier }
        (new.seeks, new.ways, new.isToWrite) = (seeks == first ?? text, done.map(\.step.action).filter { if case .open = $0 { true } else { $0.door != nil } }, isToWrite)
        if inFull != nil { new.own = [text, earlier?.said ?? ""].joined(separator: " ") }
        // Once the next wish begins, the app name is complete. No need to wait for the picker in the window they are leaving.
        if let first, !screen.isPartial, screen.version > 0, case .open(let app) = Names.instant(first, on: screen, apps: apps) {
            (asked, askedOn, pick) = (new, screen, Pick(new, .open(app: app), sure: 1, name: "open \(app)"))
            return []
        }
        guard new != asked else { return [] }
        if let same = rewritten(for: new) {
            (asked, askedOn, pick) = (new, screen, same)
            return []
        }
        if let asked, pick?.ask != asked, new.isSame(as: asked) {
            // Only the screen is different, and there is no answer yet. What came out of sight or in the menus can wait for it: mostly it isn't needed.
            guard screen.version != askedOn.version, dropped < Self.mostDropped else { return [] }
            dropped += 1
        } else { dropped = 0 }
        (asked, askedOn) = (new, screen)
        if readLater {
            readLater = false
            return [.read(screen), .ask(new)]
        }
        return [.ask(new)]
    }

    /// They only want other words where some were just put back. Where those go is known already, so nobody has to wait until the model has thought about it once more.
    private func rewritten(for new: Ask) -> Pick? {
        guard let did = undone, let words = written(by: did.step.action), let field = did.step.field, did.before.control(field) != nil, let now = screen.control(field),
              // Everything has to be the way it was.
              screen.windowID == did.before.windowID, screen.hasSameText(in: field, as: did.before), !did.step.action.usesKeyboard || did.before.hasSameFocus(as: screen),
              !now.isText || did.step.place.spot != .cursor || did.before.cursor == screen.cursor,
              let better = Speech.rewritten(words, from: did.said, to: new.said) else { return nil }
        let text = Written.text(better, into: now, for: new), action: Action = if case .set(let id, _) = did.step.action { .set(id, text) } else { .type(text) }
        var pick = Pick(new, action, sure: 1, name: did.step.name, options: [Option(did.step.name, action, control: did.step.control, sure: 1, place: did.step.place)])
        pick.place = did.step.place
        return pick
    }

    /// What they have selected by hand since the app was done. "Archive this" is about that, and not about what was opened for them before.
    private func selectedSince(_ done: [Did]) -> [String] {
        guard let did = done.last else { return [] }
        // When they stopped before the window was still, nobody has seen yet what the step selected. One that was about a row selected that.
        let after = did.after.map { $0.selection } ?? (did.step.control?.kind == .row ? [] : did.before.selection)
        let ours = Set(after.map(\.id) + done.compactMap(\.step.control?.id))
        return screen.selection.filter { !ours.contains($0.id) }.map(\.name)
    }

    /// Whatever the model answers from here on to an older question is about something that isn't there any more.
    private mutating func forgetAnswers() { (pick, asked, look, glimpses) = (nil, nil, look + 1, 0) }

    /// Whether what an answer is about is there, and is what it was when the question was put. What they want may still lie behind something.
    private func isStill(_ id: Int?) -> Bool {
        let find = { (screen: Screen) in screen.control(id ?? -1) ?? screen.behind.first { $0.id == id } }
        return id == nil || find(screen).map { now in find(askedOn).map(now.isSame) ?? true } ?? false
    }

    /// What the steps so far were done with and isn't there any more: the folder that is open now, the message that is in the trash, "Play" when it says "Pause".
    private var gone: [String] {
        var names: [String] = []
        for step in done.map(\.step) {
            if let old = step.control, !((screen.control(old.id) ?? screen.behind.first { $0.id == old.id })?.isSame(as: old) ?? false) { names.append(Page.named(step.name, old.kind)) }
            names += step.about.filter { name in !screen.controls.contains { $0.name == name } }
        }
        return names.enumerated().filter { !names[..<$0].contains($1) }.map(\.element)
    }

    /// What has the same name as a step and only came up with it, like the "Print" in the box that "Print…" opens. That is a step to come, and not the same
    /// one again.
    private var came: Set<Int> {
        var out: Set<Int> = []
        for did in done {
            guard let old = did.step.control, ![.dialog, .menu].contains(old.part) else { continue }
            let words = Speech.plain(old.name), known = Set((did.before.controls + did.before.behind).map(\.id)), isOther = screen.windowID != did.before.windowID
            out.formUnion(screen.controls.filter { (isOther || [.dialog, .menu].contains($0.part)) && !known.contains($0.id) && Speech.plain($0.name) == words }.map(\.id))
        }
        return out
    }

    /// The button of a box that this request has brought up and filled in: "make it 800 pixels wide" is only done once its OK has been pressed. In a box that
    /// was there already, they may only have wanted the words in it.
    private var unconfirmed: Int? {
        guard let button = screen.mainButton.flatMap(screen.control), button.isEnabled, Safety.onlyEnds(button), let before = done.first?.before,
              before.control(button.id) == nil, !before.behind.contains(where: { $0.id == button.id }) else { return nil }
        let hasFilledIn = done.map(\.step).contains { step in
            guard let control = step.control ?? step.focus, screen.control(control.id)?.part == .dialog else { return false }
            return switch step.action {
            case .set, .type: true
            case .press: control.kind == .menu
            default: false
            }
        }
        return hasFilledIn ? button.id : nil
    }

    /// What isn't done once more, unless they want it more than once. "A bit bigger" would never end, because nothing on the screen says that it is big enough
    /// now. When they ask for one thing after the other, both can start the same way: "a folder for the photos, and one for the tickets".
    private var repeated: [Step] {
        if followUp == .again { return [] }
        let steps = done.map(\.step), way = steps.last { $0.action.door != nil }
        // Wherever it has taken them, they are still there some steps later.
        return steps.filter { step in
            if let reached = reachedCount(for: step) { return reached }
            if step.setsState {
                guard !hasAnotherWish else { return false }
                if step.field != nil { return filled(by: step) != nil }
                return step.windowID == screen.windowID && step.control?.kind != .row
            }
            guard !Speech.couldHoldMore(text) || step.id == steps.last?.id || step.id == way?.id else { return false }
            // An app is only opened once, whatever they count in it.
            switch step.action { case .open, .go: return true; default: break }
            return switch step.action {
            case .press, .double, .key, .scroll, .window: !Speech.asksForSeveral(text, besides: [step.name])
            default: false
            }
        }
    }

    /// Count presses, not values. A slider set to twice its width needs only one step.
    private func reachedCount(for step: Step) -> Bool? {
        guard !step.action.leaves, !step.setsState || step.control?.kind == .checkbox, let count = Speech.repetitions(text) else { return nil }
        // "Show the grid and zoom in twice" counts zooms, not switch presses.
        if let control = step.control, control.kind == .checkbox, Speech.couldHoldMore(text) {
            let parts = Speech.plain(text).split(whereSeparator: Speech.joins.contains)
            let name = Speech.plain(control.name)
            guard parts.contains(where: { $0.contains(where: name.contains) && Speech.repetitions($0.joined(separator: " ")) == count }) else { return nil }
        }
        return done.count { $0.step.action.repeats(step.action) } >= count
    }

    /// The field a step wrote in, as long as it still holds those words. When a message has been sent it is empty again, and the next one can go there.
    private func filled(by step: Step) -> Control? {
        guard let words = written(by: step.action), let field = step.field.flatMap(screen.control), Arrival.isIn(screen.text(in: field), words) else { return nil }
        // After one search the next one goes into the same field.
        return field.looksUp && Speech.looksUpMore(text, after: words) ? nil : field
    }

    /// Whether it only reads the window for now. Nothing in it changes with that, so what the model says meanwhile still counts.
    private var isLooking: Bool { if case .acting(let step) = phase { step.isTry } else { false } }

    private mutating func take(_ new: Pick) -> [Effect] {
        guard !readLater, let asked, phase == .listening || isLooking, new.ask.request == request, new.ask.done == asked.done, new.ask.look == asked.look, new.ask.chosen == asked.chosen else { return [] }
        // An answer to fewer words than there are by now still says where this is going, and what to do first when the rest is a second step.
        guard new.ask == asked || pick?.ask != asked else { return [] }
        // Right after a step, something can be gray for only a moment.
        let isTooEarly = settling && new.goal != nil && !Option(new.name, new.action, control: new.action.control.flatMap(screen.control), sure: 1).selects
        guard !isTooEarly, isStill(new.action.control), isStill(new.goal?.action.control), !new.action.usesKeyboard || askedOn.hasSameFocus(as: screen) else {
            // It is asked again right away if there is something new to say about the screen, and otherwise when there is.
            self.asked = nil
            return settling || isLooking || asked.look == look ? [] : ask()
        }
        var new = new
        new.options.removeAll { !isStill($0.action.control) }
        let isAgain = pick?.ask.isSame(as: new.ask) ?? false
        endings = new.action.doesSomething ? 0 : (isAgain ? endings : 0) + 1
        rounds = (isAgain ? rounds : 0) + 1
        glimpses = askedOn.isPartial ? glimpses + 1 : 0
        (pick, wasLoading) = (new, askedOn.isLoading)
        guard !settling, !isLooking, !isChanging else { return [] }
        let effects = point() + act()
        // If the screen has changed in the meantime and this wasn't good enough, it is asked about the way it is now.
        return phase == .listening && !text.isEmpty && waits == nil ? effects + ask() : effects
    }

    private mutating func point() -> [Effect] {
        let id = isToLookHere ? nil : pick.flatMap { $0.sure >= 0.35 ? $0.action.control : nil }
        guard id != pointed else { return [] }
        pointed = id
        return [.point(id.flatMap(screen.control))]
    }

    // MARK: Deciding

    private mutating func act() -> [Effect] {
        guard phase == .listening, !settling, !isHeld, !isChanging, !said.isEmpty, entered || !typing else { return [] }
        if leftAfterNote { return entered || silence >= Gate.forget ? close(unfinished: true) : [] }
        if let effects = decide() { return effects }
        // Half a sentence often has no answer. That only counts once they have said all of it.
        if let asked, asked == unanswered, entered || silence >= Gate.patience { return fail(.didNotWork) }
        // Words that led to nothing shouldn't end up in the next request. But when something has turned up since the last answer, that gets another look first. Long
        // after their last word, a longer request may still be under way. On a page that never stops changing, one more look has to be enough.
        // A lone "yes" asks for nothing, so there is no answer to wait for.
        return silence >= Gate.forget && !entered && !screen.isPartial && pick?.ask == asked && (asked.map { $0.look == look } ?? true || rounds > 1) ? close(unfinished: true) : []
    }

    /// What to do with the words and the answer there are now. Nil means that it is too early to tell.
    private mutating func decide() -> [Effect]? {
        // Without optimization each half keeps so many values around that both together, with what they call, need more stack than a thread has.
        switch decideBeforeAnAnswer() {
        case .settled(let effects): effects
        case .open(let isOver): decideWithTheAnswer(isOver)
        }
    }

    private enum Early { case settled([Effect]?), open(isOver: Bool) }

    /// What the words, the window and the time tell by themselves.
    private mutating func decideBeforeAnAnswer() -> Early {
        if isRegretted {
            // It goes back while they are still saying what they want instead. After a lone "no" there is time for "the third one".
            return .settled(entered || meant.since > 1 || silence >= (meant.since == 0 ? Gate.patience : Gate.pause) ? regret() : nil)
        }
        if waits != nil { return .settled(whileTheySignIn()) }
        // Only an answer about these words can settle an unlikely ending. A guess of "nothing" cannot.
        let sure: Double = if let pick, pick.ask == asked, pick.action.doesSomething || pick.action == .answer || !done.isEmpty && !Speech.couldHoldMore(text) { pick.sure } else { 0 }
        let isOver = entered || Gate.isOver(text, silence: silence, sure: sure)
        if isOver {
            // As long as it only looks here nothing is done, but a "stop" since then is about that.
            if done.isEmpty, tried != nil, Speech.ends(Self.text(said.filter { $0.start >= mark - 0.1 })) == .request { return .settled(close()) }
            // Only what is about the app itself is decided without the model.
            if let effects = end(after: Self.text(said.filter { done.isEmpty || $0.start >= mark - 0.1 })) { return .settled(effects) }
            if Speech.asksNothing(text) { return .settled(entered ? close() : nil) }
            // A button with the same name in the new window can't take the place of a destination they already gave us.
            if readLater, let pick, pick.ask == asked, pick.action.leaves {
                let risk = Safety.level(of: pick.action, on: screen)
                guard Gate.verdict(pick.sure, risk, about: pick.ask.said, words: meaning, silence: silence, finished: entered) == .act else { return .settled(nil) }
                return .settled(carryOut(pick))
            }
            // Whoever says exactly what something is called gets exactly that, right away.
            if let next = instantWish, done.isEmpty || entered || Gate.isOver(next.words, silence: silence) {
                let named = next.action
                isWhole = next.through == nil
                return .settled(named == .key("undo") && undo != nil ? begin(.takeBack, Page.takeBack) : begin(named, named.control.flatMap(screen.control)?.name ?? "", first: next.through))
            }
            // When they name the app to go to first, nothing in the one they are leaving needs to be read.
            if !isAlone, !screen.isPartial, screen.version > 0, let first = opening, case .open(let app) = Names.instant(first, on: screen, apps: apps) {
                return .settled(begin(.open(app: app), "open \(app)", first: first))
            }
            // Nor is it clear before the window has been read.
            if isAlone, screen.version > 0, !screen.isPartial, entered || silence >= Gate.patience { return .settled(fail(.notYet)) }
            // Reading the window changes nothing. So whatever else there is to do about a question, the answer is looked for right in front of them first.
            if !isAlone, isToLookHere, entered || silence >= Gate.patience { return .settled(lookHere()) }
        }
        if isAlone { return .settled(nil) }
        if isToLookHere { return .settled(nil) }
        return .open(isOver: isOver)
    }

    private mutating func decideWithTheAnswer(_ isOver: Bool) -> [Effect]? {
        guard let pick, pick.action.control.map({ screen.control($0) != nil }) ?? true else { return nil }
        // What they want may have turned up here while the model was looking elsewhere.
        if pick.action.leaves, pick.ask.look != look, pick.ask != asked || rounds == 1 { return nil }
        // The list has been sorted anew since, and the third one is another one now.
        if let asked, !pick.ask.counted.allSatisfy({ old in asked.counted.allSatisfy { $0.words != old.words || $0 == old } }) { return nil }
        // Where a list ends is only known when what is out of sight has been read, too. The same goes for results that begin below everything a page shows first.
        if screen.isPartial, Speech.countsFromTheEnd(text) || screen.controls.contains(where: \.isWeb) && pick.ask.counted.count < Speech.ranks(in: text).count { return nil }
        // On a page that never stops changing, every answer is about a moment ago. What it wants to use is still there, but what it hasn't seen may be what
        // they mean. So there it takes two answers in a row to find nothing.
        let isNewest = pick.ask == asked && (asked?.look == look || endings > 1), isPatient = entered || isOver && silence >= Gate.patience
        // As long as more may turn up, nothing is called impossible, and nobody has to choose from half of what there is.
        let isCurrent = isNewest && !screen.isPartial
        if let first = firstWish, pick.ask.said == first { return goAhead(first, pick, isNewest, isOver) }
        // Before it asks them or stops, the words get another look together with the request before. That takes a moment, so it begins as soon as they pause.
        if isOver, isNewest, mayLean, pick.isAtALoss(on: screen) {
            leans = text
            return ask()
        }
        if leans == text, pick.ask.leansOn == nil { return nil }
        // What was left has been to see this page, and here it is, however much of it is still on its way. In a list of what a search has found, everything is called like that.
        if isOver, pick.ask.said == text, let rest = pick.rest, let step = done.last?.step, !step.isOnlyFound, Clues.isShown(rest, in: screen.window), !Speech.wantsToKnow(rest) { return close() }
        // Nobody but them can get past a page that asks for a password. What they want can still be there as well, by a name that they said. But its fields and buttons
        // are for getting in, and while they are at it, whatever is said is for somebody else.
        if let signIn, pick.action == .finished || getsIn(pick.action) || !Clues.areAny(text, in: pick.name) {
            guard isOver, isCurrent else { return nil }
            (waits, waitsSince, waitsOn) = (text, words.last?.end ?? now, screen)
            answerableFrom = now + sinceHeard + Self.glance
            return [.trouble(.signIn, at: signIn)]
        }
        let isClear = pick.isCertain(on: screen)
        if isOver, isNewest, let nothing = pick.nothing, !hasAnotherWish, nothing >= Gate.nothingLeft || !pick.isMoreLeft && !isClear { return close() }
        // It has got them somewhere, they still want to know something, and nothing there is surely the way to it. So what has come up is read for it.
        if isOver, isCurrent, isPatient, !isClear, let question = pick.rest, isToRead(question) { return lookHere(for: question) }
        // It may be in another app, on the web or in their files. That is looked into before anybody is asked or told that it can't be found.
        if isOver, isNewest, maySeek, pick.mayBeElsewhere(on: screen, isMeant: entered && done.isEmpty) {
            seeks = text
            return ask()
        }
        if seeks == text, !pick.ask.seeks { return nil }
        // It isn't in the window, nor does it look as if it was somewhere else, and nothing here is surely the way to it. So that is the answer.
        if entered, isQuestion, pick.sure < Gate.enough(.waits) || !pick.action.doesSomething || goesAstray(pick), !pick.action.leaves, !pick.options.contains(where: \.action.leaves) { return isCurrent ? answer() : nil }
        // "I can't help with that" is an answer like any other. When it is only a guess, there may be something they could mean.
        func say(_ trouble: Trouble) -> [Effect] { pick.sure >= Gate.enough(.waits) ? fail(trouble, at: closest(to: pick)) : askWhich(pick, orSay: .notUnderstood) }
        switch pick.action {
        case .finished:
            // They may already be talking again by the time the answer comes. It only settles the words it was for.
            if !isOver, isCurrent, pick.ask.look == look, pick.ask.said == text, pick.name == Page.allDone, pick.sure >= Gate.enough(.waits),
               pick.rest == nil, !pick.isMoreLeft, !mayLean, unconfirmed == nil, !Speech.isUnfinished(text),
               let i = done.indices.last, Speech.goesOn(text, from: done[i].said) {
                // An exact command may still be waiting for its last words or for the pause.
                if let next = nextWish {
                    if Speech.isLikelyAStart(next.words) || Names.instant(next.words, on: screen, apps: apps, afterStep: true) != nil { return nil }
                    let start = Speech.plain(next.words).filter { !Common.skip.contains($0) }.joined(separator: " ") + " "
                    if Common.phrases.keys.contains(where: { $0.hasPrefix(start) }) { return nil }
                }
                done[i].first = text
            }
            guard isNewest, isOver else { return nil }
            // It has got them somewhere, but what else they want isn't there. Without a word it would look as if this was all.
            if pick.rest != nil, pick.name == Page.nothing {
                guard isCurrent, isPatient else { return nil }
                if pick.sure < Gate.enough(.waits) { return askWhich(pick) }
                return canSayNothingFits ? fail(.notFound, at: closest(to: pick)) : nil
            }
            if !done.isEmpty, isCurrent || !Speech.couldHoldMore(text) {
                // A box that this request has brought up and filled in isn't left standing there without a word.
                guard let button = unconfirmed.flatMap(screen.control) else {
                    // It doesn't know how to go on, only that something is left. Without a word it would look as if this was all.
                    guard pick.isMoreLeft || pick.sure < Gate.surely && hasAnotherWish else { return close() }
                    return isCurrent && isPatient ? askWhich(pick, orSay: doors.isEmpty ? .cannotGoOn : .notFound) : nil
                }
                let press = Option(button.name, .press(button.id), control: button, sure: pick.sure)
                // "Make it 800 pixels wide" is one wish, and the box was only on the way to it. In "open the size box and make it 800 pixels wide" that is
                // all they may want for now.
                if !Speech.couldHoldMore(text), Gate.verdict(pick.sure, Safety.level(of: press.action, on: screen), about: pick.ask.said, words: meaning, silence: silence, finished: entered) == .act {
                    return isCurrent ? begin(press.action, press.name) : nil
                }
                return ask(.which([press], goal: nil))
            }
            guard isCurrent else { return nil }
            let trouble = pick.name == Page.allDone ? Trouble.doneAlready : .notUnderstood
            if typing { return say(trouble) }
            if entered || silence >= Gate.doubt, pick.sure < Gate.enough(.waits), (pick.options.first?.sure ?? 0) >= Gate.worthAsking { return askWhich(pick) }
            // Adding a few words to the same request needs no second note. A new wish after a change of mind needs its own answer.
            if let noted, noted == Speech.plain(Self.text(said)) || !Speech.isCorrection(lastWords) || !Speech.standsAlone(Speech.afterCorrection(lastWords)) { return entered ? close(unfinished: true) : nil }
            // They may be talking to somebody else, or about to say more. A guess about an earlier window doesn't count even on a page that keeps changing.
            guard done.isEmpty, canSayNothingFits, pick.ask.look == look, pick.ask.said == meaning,
                  pick.name == Page.nothing || pick.name == Page.allDone else { return entered ? say(trouble) : nil }
            noted = Speech.plain(Self.text(said))
            return [.note(trouble)] + (entered || silence >= Gate.forget ? close(unfinished: true) : [])
        case .answer:
            guard isCurrent, isPatient else { return nil }
            // "Find Moby Dick" asks for nothing that could be read out.
            guard pick.sure >= Gate.enough(Speech.wantsToKnow(text) || Speech.wantsToKnow(pick.rest ?? "") ? .free : .waits) else { return askWhich(pick, orSay: .notUnderstood) }
            return answer()
        case .askWhich: return isCurrent && isPatient ? askWhich(pick) : nil
        default: break
        }
        // People pause in the middle of what they dictate.
        if written(by: pick.action) != nil, !isPatient { return nil }
        // They have chosen this, or what it leads to. When that is gone the model takes something else, and that is only a guess again.
        if let chosen = pick.ask.chosen, [pick.name, pick.goal?.name].contains(chosen) { return begin(pick.action, pick.name, goal: pick.goal, place: pick.place) }
        // What they have named isn't here, and where it is hasn't been asked yet.
        if pick.namesNothingHere, !pick.ask.seeks, maySeek { return nil }
        let risk = Safety.level(of: pick.action == .takeBack ? undo ?? .takeBack : pick.action, on: screen)
        switch Gate.verdict(pick.sure, risk, about: pick.ask.said, words: meaning, silence: silence, finished: entered) {
        case .wait: return nil
        case .act where isTooEarly(for: pick): return nil
        case .act: return carryOut(pick)
        case .ask:
            // What has turned up since may be just what they want, so the model gets to see it first. On a page that never stops changing, once has to be enough.
            return screen.isPartial || pick.ask != asked || glimpses == 1 && asked?.look != look ? nil : askWhich(pick)
        }
    }

    /// Whether something of its own has been said since the last step. The model isn't always sure that all is done, and then this needs an answer. The end of a phrase
    /// that the step didn't wait for needs none.
    private var hasAnotherWish: Bool { followUp != nil }
    private enum FollowUp { case again, other }
    private var followUp: FollowUp? {
        guard let did = done.last, did.said != text || did.first.map({ $0 != text }) == true else { return nil }
        let phrase = lastPhrase(in: said, before: mark)
        // A choice can be followed by more words in the same answer, before the step itself starts.
        let end = answers.last?.upperBound ?? mark
        guard phrase.startIndex > 0 || (phrase.first?.start ?? 0) >= end, phrase.contains(where: { $0.end > end }) else { return nil }
        let next = Self.text(Array(phrase))
        if !typing, sameWords(next, did.said) || Speech.asksAgain(next) { return .again }
        return Speech.beginsAnew(next) ? .other : nil
    }

    private mutating func carryOut(_ pick: Pick) -> [Effect] {
        let onlySelects = Option(pick.name, pick.action, control: pick.action.control.flatMap(screen.control), sure: 1).selects
        let ranks = Speech.ranks(in: text), isMeant = ranks.count == 1 && pick.action.control.flatMap(screen.control).map { Page.isMeant($0, by: ranks[0], in: text) } ?? false
        let counted = isMeant ? [ranks[0].words, ranks[0].thing] : pick.ask.counted.filter { $0.control != nil && $0.control == pick.action.control }.map(\.words)
        // The answer to "open the browser" can arrive on "and", before the next wish has a verb.
        let first = done.isEmpty && pick.goal == nil && pick.ask.said != text && Names.instant(pick.ask.said, on: screen, apps: apps) == pick.action ? pick.ask.said : nil
        isWhole = first == nil && pick.goal == nil && !onlySelects && (!Speech.couldHoldMore(text, around: Page.plain(pick.name)) && Names.isAll(text, Page.plain(pick.name), counted: counted) || wantsOnly(pick.action) || isQuestion && pick.asksThere(on: screen))
        return begin(pick.action, pick.name, goal: pick.goal, place: pick.place, first: first)
    }

    /// Whether what they want may be on the part of a page that is still missing, so that this is only what comes closest to it so far. When a request has led there, what is
    /// left of it is about the page, and hardly about the buttons that the browser has around it.
    private func isTooEarly(for pick: Pick) -> Bool {
        guard screen.isLoading || wasLoading && pick.ask.look != look else { return false }
        return pick.sure < Gate.surely || !done.isEmpty && !pick.action.leaves && !(pick.action.control.flatMap(screen.control)?.isWeb ?? false)
    }

    /// The first thing they want, once they have gone on with the next one: "open my Fernwork" of "open my Fernwork and go to". Getting there and reading what is there
    /// takes seconds, so that is looked for while they are still talking. Typed words all come at once, and with the keys held down nothing can be done yet.
    private var firstWish: String? { typing || entered || isHeld ? nil : opening }

    private var opening: String? {
        guard done.isEmpty, chosen == nil, inFull == nil, case let first = Speech.first(of: text), first != text, first != notEarly,
              // "When does it open" opens nothing, and only the model knows what a "stop" at the end is about.
              !Speech.wantsToKnow(first), !Safety.refuses(String(text.dropFirst(first.count))) else { return nil }
        return Speech.wantsOpen(first) ? first : nil
    }

    private var instantWish: (words: String, through: String?, action: Action)? {
        guard chosen == nil, let next = nextWish, !Speech.wantsToBeTold(next.words),
              let action = Names.instant(next.words, on: screen, apps: apps, afterStep: !done.isEmpty) else { return nil }
        return (next.words, next.through, action)
    }

    private var nextWish: (words: String, through: String?)? {
        guard let did = done.last else { return (text, nil) }
        guard let first = did.first, let after = did.after ?? (settling ? seen : nil), !did.step.isOnlyFound, did.goal == nil,
              screen.version > 0, !screen.isPartial, !screen.isLoading, !screen.hasBox, !Safety.isSigningIn(on: screen),
              inFull == nil, refused == nil, undone == nil, did.changes == 0, meant.changes == 0, !meant.corrects else { return nil }
        switch did.step.action {
        case .open(let app): guard isInFront(app) else { return nil }
        case .go(.window(let window)): guard window.isInFront(on: screen) else { return nil }
        case .takeBack: return nil
        default: guard after.bundle == screen.bundle, after.windowID == screen.windowID else { return nil }
        }
        // The hearing may have changed while the window was opening.
        guard Speech.goesOn(text, from: first), first == did.said || Speech.goesOn(text, from: did.said), let place = Passage.find(first, in: text) else { return nil }
        let tail = text[place.upperBound...].drop(while: \.isWhitespace)
        // "Next" can belong to the name that follows, as in "Next Page".
        let all = Speech.plain(String(tail))
        var rest = all.drop { $0 == "and" || $0 == "then" }
        if rest.starts(with: ["after", "that"]) { rest = rest.dropFirst(2) }
        // The pause that was enough to start the last step needn't have left a full stop.
        guard rest.count < all.count || tail.first.map(".,;:!?".contains) == true
            || Speech.goesOn(first, from: did.said) && (Speech.startsWish(all[...]) || all.count == 1 && sameWords(lastWords, String(tail))) else { return nil }
        let words = rest.joined(separator: " ")
        guard !Safety.refuses(words), !Speech.isCorrection(words) else { return nil }
        // With several wishes in one breath, keep the whole prefix through this one for the next window.
        if let joint = rest.firstRange(of: ["and", "then"]), Speech.startsWish(rest[joint.upperBound...]),
           !Names.namesSomething(words, on: screen), Names.instant(words, on: screen, apps: apps, afterStep: true) == nil {
            let next = rest[..<joint.lowerBound].joined(separator: " ")
            return (next, first + " " + all[..<joint.lowerBound].joined(separator: " "))
        }
        return (words, nil)
    }

    /// Goes to where the first thing is. When it is in this window, or nobody knows where, there is nothing to gain, and what they say next may make it clearer.
    private mutating func goAhead(_ first: String, _ pick: Pick, _ isNewest: Bool, _ isOver: Bool) -> [Effect]? {
        if !pick.ask.seeks, seeks == first || !isNewest { return nil }
        if !pick.ask.seeks, doors.count < Door.most, pick.mayBeElsewhere(on: screen, isMeant: false) {
            seeks = first
            return ask()
        }
        let risk = Safety.level(of: pick.action, on: screen)
        if pick.action.leaves, pick.sure >= Gate.enough(risk) {
            // What changes something, or leaves the Mac, waits until they are done talking.
            return risk == .free || isOver ? begin(pick.action, pick.name, first: first) : nil
        }
        notEarly = first
        return ask()
    }

    /// What they want to know is what is left of the request, in words that need nothing from before.
    private mutating func answer() -> [Effect] {
        isWhole = !Speech.couldHoldMore(text) || isQuestion
        return begin(.answer, pick?.rest ?? pick?.inFull ?? text)
    }

    /// They want to know something, and nothing else.
    private var isQuestion: Bool {
        guard done.isEmpty, chosen == nil else { return false }
        // Without marks in between, a question mark belongs to the last phrase. "It's dark ... could you brighten it?" is still an order.
        let question = text.last == "?" && !Speech.couldHoldMore(text) ? lastWords : text
        return Speech.onlyAsks(question, continuing: asksOn)
    }
    /// Whether the last thing they got was an answer, and whether this goes on from it. Only the window in front of them can tell what "what about Friday" means.
    package var hasAnswered: Bool { (done.isEmpty || Speech.asksOn(text)) && last?.done.last?.step.action == .answer }
    private var asksOn: Bool { hasAnswered && Speech.asksOn(text) }
    /// Whether nobody has looked yet if the window says it. Whoever wants to hear all of it in short gets that anyway.
    private var isToLookHere: Bool {
        guard isQuestion, isUnread(for: text), !Speech.wantsToBeTold(text), Speech.backTo(text) == nil else { return false }
        // A word problem belongs to the calculator. Reading its buttons first would delay the sum.
        return !Speech.couldHoldMore(text) || Keypad(screen) == nil || Speech.isOneQuestion(text)
    }

    /// A whole question about something neither written nor named here can go on the card as it was asked.
    /// Anything they point at, add to or correct still needs the usual choice of what to do.
    package func canOfferSearch(for question: String, in page: WindowText) -> Bool {
        guard isLooking, isWorking, isQuestion, question == Self.text(said), !page.isPartial, !screen.isLoading, screen.version > 0,
              !screen.isCovered, Keypad(screen) == nil, Speech.isOneQuestion(question), !Speech.goesOn(question), !Speech.saysHere(question),
              !Speech.wantsToBeTold(question), Set(Speech.plain(question)).isDisjoint(with: ["my", "our", "mine", "ours"]), !Safety.refuses(question) else { return false }
        return Clues(question, among: Clues.Words(screen, apps: apps).with([page.title]), apps: apps).isElsewhere && !Excerpt.mayAnswer(question, in: page)
    }

    /// The same for what is left to find out after a step. Every step may have brought up what has the answer.
    private func isToRead(_ question: String) -> Bool {
        isUnread(for: question) && Speech.onlyAsks(question) && !Speech.wantsToBeTold(question)
            && !done.contains { $0.step.action == .answer && question.hasPrefix($0.step.name) }
    }
    private func isUnread(for question: String) -> Bool { tried.map { ($0.question, $0.steps) != (question, done.count) } ?? true }

    /// Reads the window for the answer, before it does anything that would take them away from it.
    private mutating func lookHere(for question: String? = nil) -> [Effect] {
        let question = question ?? text
        tried = (question, done.count, mark)
        steps += 1
        var step = Step(id: steps, action: .answer, name: question, bundle: screen.bundle, windowID: screen.windowID)
        step.isTry = true
        (doing, isWhole) = (Did(step: step, said: text, before: screen), true)
        return perform(step)
    }

    /// "Does he need a parking spot" is about somebody in front of them. A link to another page that says nothing about any of it is only a guess at where that could be.
    private func goesAstray(_ pick: Pick) -> Bool {
        guard Speech.asksAboutSomebody(text), pick.sure < Gate.surely, case .press(let id) = pick.action, let link = screen.control(id), link.leadsOn else { return false }
        return !Clues.areAny(text, in: link.name)
    }

    /// "And the receipt too" goes on from the request before once the receipt is selected, and nothing else has been done with it. Whoever says a lot says
    /// all of it. At the very first step their own words come first.
    private var mayLean: Bool {
        guard inFull == nil, leans != text, !done.isEmpty, let earlier = asked?.before.first, !earlier.did.isEmpty, Speech.plain(text).count <= 25 else { return false }
        return done.allSatisfy { Option($0.step.name, $0.step.action, control: $0.step.control, sure: 1).selects }
    }

    /// Two tries are enough. Whoever hasn't got there by then has to be told so.
    private var maySeek: Bool { seeks != text && doors.count < Door.most && !asksOn && !Speech.saysHere(Speech.first(of: text)) }
    /// The ways it has taken to somewhere else for this request.
    private var doors: [Door] { done.compactMap(\.step.action.door) }
    /// Whether they have said all of this themselves, now or for the request before.
    package func isTheirs(_ words: String) -> Bool { Self.areTheirs(words, text, done + (last?.done ?? [])) }
    private static func areTheirs(_ words: String, _ text: String, _ done: [Did]) -> Bool { Clues.hasNothingBesides(([text] + done.map(\.said)).joined(separator: " "), in: words) }
    /// Whether this request has looked something up already.
    package var hasLookedUp: Bool { done.contains(where: \.step.looksUp) }
    /// Whether the last step has opened what is in front now. Then more of it may still come in.
    package var hasJustOpened: Bool { done.last.map { wait(after: $0.step, on: $0.before).forSomethingNew } ?? false }

    /// Whether the last step has put the keyboard into a field, and nothing of theirs is in there yet.
    private var isToWrite: Bool {
        guard let did = done.last, written(by: did.step.action) == nil, let field = screen.focus.flatMap(screen.control) else { return false }
        return field.kind == .field && did.before.focus != field.id
    }

    /// "Stop" and "never mind" are about the app itself. Nil when these words are about something else.
    private mutating func end(after newest: String) -> [Effect]? {
        switch Speech.ends(newest) {
        case .session: return close(unfinished: true) + [.end]
        case .request where !done.isEmpty: return close(unfinished: true)
        case .step where !done.isEmpty || isAboutLastStep:
            if isReply || alreadyTookBack { return close(unfinished: true) }
            // There may be more to come.
            guard entered || silence >= Gate.patience else { return [] }
            if [.takeBack, .answer].contains(latest?.step.action) { return close(unfinished: true) }
            // "No, don't send it yet": nothing was sent, and the words can stay. That is no request of its own, so "make that Saturday" is still about what was written.
            if let did = latest, let words = written(by: did.step.action), Speech.canStay(newest, after: did.said, wrote: words) {
                let isOver = done.isEmpty, before = (last, lastStep)
                (meant, full) = (Speech.Wish(words: did.said), nil)
                let effects = close(unfinished: true)
                if isOver { (last, lastStep) = before }
                return effects
            }
            // A letter can end in "no wait", so that isn't taken for a change of mind. But once the letter is written, it is one.
            if undo != nil {
                isWhole = true
                return begin(.takeBack, Page.takeBack)
            }
            // Nobody knows how to take it back. If there is a box in front, they may mean that.
            return screen.hasBox ? nil : fail(.cannotUndo, at: lastPlace)
        default: return nil
        }
    }

    // MARK: Signing in

    /// The page that a password gets them past may be on another site, and what they say meanwhile is for somebody else. Only a "stop" counts, and only after a pause.
    private mutating func whileTheySignIn() -> [Effect] {
        if waits != text, entered || silence >= Gate.patience || Gate.isOver(text, silence: silence) {
            let phrase = lastPhrase(in: said), newest = Self.text(Array(phrase))
            if Speech.plain(newest) == ["cancel"] { return close(unfinished: true) }
            // Only somebody who could have seen the prompt can be asking us to wait for them to sign in.
            if (phrase.first?.start ?? now) < answerableFrom || !Speech.asksToWait(newest), let effects = end(after: newest) { return effects }
            waits = text
        }
        return goInside()
    }

    /// They are in when nothing asks for a password any more. In another app or another tab they only look for it, or for the code.
    private mutating func goInside() -> [Effect] {
        guard screen.bundle == waitsOn.bundle, Trail.isSameTab(waitsOn, screen), Safety.signIn(on: screen) == nil,
              // Half of what they are saying right now would be left over, and it may turn out to be a "stop".
              entered || newWords == 0 || !isHeld && silence >= Gate.patience else { return [] }
        forgetAnswers()
        // None of it is part of the request. What the ears haven't understood yet still can be.
        answers.append(waitsSince...max(waitsSince, words.last?.end ?? 0))
        (waits, settling, seen) = (nil, true, screen)
        // What comes after that page may still be on its way.
        return [.settle(Wait(seconds: 3, forSomethingNew: true), after: steps)]
    }

    /// What they have said since they were quiet for a moment, or since they heard that they have to sign in.
    private var lastWords: String { Self.text(Array(lastPhrase(in: said))) }

    /// A step can start halfway through the next sentence. Only a gap between words can divide the two.
    private func lastPhrase(in said: [Word], before time: Double = .infinity) -> ArraySlice<Word> {
        let goesOn = (said.last?.end ?? 0) > mark
        let start = said.indices.dropFirst().last {
            let before = said[$0 - 1], after = said[$0]
            return before.end <= time && after.start - before.end >= (goesOn && before.end <= mark ? Gate.pause : Gate.patience)
                || waits != nil && before.start < waitsSince && after.start >= waitsSince
        }
        return said[(start ?? 0)...]
    }

    /// The page for signing in that the last step has brought up, on the way to something that isn't here. Many sites only ask once somebody wants to see more.
    private var signIn: Control? { doors.isEmpty || done.last.map { Safety.signIn(on: $0.before) != nil } ?? true ? nil : Safety.signIn(on: screen) }

    /// Whether this fills in or sends off something, and doesn't only lead on.
    private func getsIn(_ action: Action) -> Bool { action.usesKeyboard || [.field, .button, .checkbox].contains(action.control.flatMap(screen.control)?.kind) }

    /// Whether they wanted to get there, and nothing else. In a window that is open a question still has to find its answer.
    private func wantsOnly(_ action: Action) -> Bool {
        if case .press(let id) = action, screen.control(id)?.kind == .field { return !Speech.couldHoldMore(text) && (!Speech.dictates(text) || Speech.asksForKeyboard(text)) }
        guard case .go(let door) = action, Clues.areAll(text, in: door.name), !Speech.couldHoldMore(text, around: door.name) else { return false }
        if case .web = door { return true }
        return !Speech.wantsToKnow(text)
    }

    /// "No, wait!" right after a step means that step. Later it may be meant for somebody else in the room.
    private var isAboutLastStep: Bool { lastStep.map { typing || (said.first?.start ?? now) - $0 < Self.regretWithin } ?? false }

    /// Whether a step only became possible through the one before it, like the name for a folder that was just made.
    private func isNeeded(_ first: Did, for did: Did) -> Bool {
        guard let control = did.step.control ?? did.step.focus else { return false }
        return first.before.control(control.id) == nil && !first.before.behind.contains { $0.id == control.id }
    }

    private mutating func cannotUndo(_ correction: Speech.Wish?) -> [Effect] {
        guard let correction, let old = latest, onlyLedSomewhere(old), Speech.standsAlone(Self.text(said.suffix(correction.since))) else {
            return fail(.cannotUndo, at: lastPlace)
        }
        latest?.undo = nil
        return close(before: correction.since, unfinished: true) + consider()
    }

    /// Puts back what the last step did.
    private mutating func regret() -> [Effect] {
        guard undo != nil else { return cannotUndo(meant) }
        // It was over already, so it goes on where it was.
        if done.isEmpty, let old = last {
            (done, earlier) = (old.done, old.earlier)
            last?.done = []
        }
        // If the first word of a refusal disappears, its last word is still the same refusal.
        let at = said.dropLast(meant.since).last?.start ?? now, effects = begin(.takeBack, Page.takeBack)
        doing?.regretAt = at
        return effects
    }

    private var canSayNothingFits: Bool { entered || Gate.canSayNothingFits(text, silence: silence) }

    private mutating func askWhich(_ pick: Pick, orSay trouble: Trouble? = nil) -> [Effect] {
        let new = pick.options.filter { !alreadySet($0.action) }
        let best = new.first?.sure ?? 0, options = Array(new.filter { $0.sure >= 0.1 && $0.sure >= best / 4 }.prefix(3))
        guard let first = options.first, best >= Gate.worthAsking else {
            // "That is gray" is only worth hearing about something they may really want.
            let wish = pick.goal.flatMap { $0.sure >= Gate.worthAsking ? $0.control : nil }, blocked = wish.flatMap { control in !control.isEnabled || screen.behind.contains { $0.id == control.id } ? control : nil }
            if let blocked { return fail(.grayedOut, at: blocked) }
            // Whoever has been taken somewhere else for it has to hear that it isn't there either.
            guard trouble != nil || done.isEmpty || !doors.isEmpty || hasAnotherWish else { return close(unfinished: true) }
            guard canSayNothingFits else { return [] }
            return fail(trouble ?? .notFound, at: trouble == .cannotGoOn ? lastPlace : closest(to: pick))
        }
        // One risky thing needs only one question.
        if options.count == 1, Safety.level(of: first.action, on: screen) == .asks { return begin(first.action, first.name) }
        return ask(.which(options, goal: pick.goal))
    }

    private mutating func ask(_ question: Question) -> [Effect] {
        if let pick, pick.nothing != nil, !pick.isMoreLeft, !hasAnotherWish { return close(unfinished: true) }
        // They tried to clarify. If that still leaves the same choice, tell them instead of asking it again.
        if let lastCard, question.repeats(lastCard) { return fail(.notUnderstood) }
        lastCard = question
        // The next answer may have a reason of its own. Keep the part we set aside for the previous choice out of both answers.
        if let end = explainingFrom?.end, let through = answeredThrough, end < through, !said.contains(where: { $0.start > end && $0.start <= through }) {
            answers.append(end.nextUp...through)
            explainingFrom = nil
        }
        // Typed words get times that lie ahead. Whatever comes after the last of them is the answer.
        now = max(now, words.last?.end ?? now)
        (phase, mark, pointed) = (.asking(question), now, question.control?.id)
        (questions, answerableFrom) = (questions + 1, now + sinceHeard + Self.glance)
        return (question.control.map { [.point($0)] } ?? []) + [.question(question)]
    }

    // MARK: Doing

    private func alreadySet(_ action: Action) -> Bool {
        guard !done.isEmpty, !hasAnotherWish else { return false }
        if action == .takeBack || action == .key("undo") { return pick?.action == action }
        return done.contains { did in
            let step = did.step
            guard step.setsState, step.windowID == screen.windowID, step.bundle == screen.bundle else { return false }
            if step.field != nil, filled(by: step) == nil { return false }
            switch action {
            case .select, .key("select all"): return step.action.usesKeyboard && step.field == nil && step.focus?.id == screen.focus
            case .type: return step.field == screen.focus && step.field != nil
            case .set, .press:
                guard let control = action.control.flatMap(screen.control) else { return false }
                if step.control == nil && step.field == nil { return false }
                return (step.control ?? step.focus)?.isSame(as: control) == true
            default: return false
            }
        }
    }

    /// Whether what is left can be about something this request has already set. Asked what is left, the model often names the step it has just taken, and a switch would go
    /// straight back. That needs words for it: "off and on again", or another wish in front of this one, as in "show the grid, then hide it".
    private func asksForMore(_ action: Action, _ rest: String?) -> Bool {
        guard let rest, case .set(let id, let way) = action, ["on", "off"].contains(way) else { return rest != nil }
        guard Speech.couldHoldMore(text) else { return false }
        if let named = Names.instant(rest, on: screen)?.control, named != id { return false }
        let words = Speech.plain(text)
        return words.contains(way) || Speech.plain(rest).first.flatMap(words.lastIndex(of:)).map { Speech.startsWish(words[..<$0]) } ?? false
    }

    /// `goal` is what this step is only the way to. Then it is the app's own idea, and nothing somebody wrote may get lost through it.
    private mutating func begin(_ action: Action, _ name: String, goal: Option? = nil, place: Place? = nil, isPressed: Bool = false, first: String? = nil, isRestOfWay: Bool = false) -> [Effect] {
        // What they wanted to open may not have come to the front, and a key goes to whatever is there.
        if action.usesKeyboard, let last = done.last?.step {
            switch last.action {
            case .open(let app) where !isInFront(app): return fail(.cannotGoOn, at: lastPlace)
            case .go(.window(let window)) where !window.isInFront(on: screen): return fail(.cannotGoOn, at: lastPlace)
            default: break
            }
        }
        let repeats = done.filter { $0.step.action.repeats(action) }
        let rest = pick?.rest.flatMap { words in done.contains(where: { sameWords($0.rest ?? $0.said, words) }) ? nil : words }
        // A changed switch is evidence of the first press. Only another wish or an outstanding count can call for a second.
        if repeats.first.flatMap({ reachedCount(for: $0.step) }) ?? (alreadySet(action) && !asksForMore(action, rest) || repeats.contains { $0.before.showsTheSame(as: screen) }) {
            switch followUp {
            case .again: break
            case .other: return fail(.cannotGoOn, at: lastPlace)
            case nil: return close(unfinished: Speech.couldHoldMore(text))
            }
        }
        guard done.count < Self.mostSteps else { return fail(.tooManySteps, at: action.control.flatMap(screen.control) ?? lastPlace) }
        guard let real = action == .takeBack ? undo : action else { return close(unfinished: true) }
        steps += 1
        if let words = pick?.inFull { full = (text, words) }
        (leans, seeks) = (nil, nil)
        // Whoever goes back from a page for signing in doesn't want to get in any more.
        if action == .takeBack { waits = nil }
        // The button means the same in every app, also in one that has only just come to the front.
        var step = Step(id: steps, action: real, control: real.control.flatMap(screen.control), name: Page.plain(name), bundle: isPressed ? "" : screen.bundle, windowID: screen.windowID)
        step.isRestOfWay = isRestOfWay
        let rows = rows(of: step)
        (step.about, step.row, step.isPressed) = (rows.map(\.name), rows.first(where: \.isSeen), isPressed)
        if real.usesKeyboard { step.focus = screen.focus.flatMap(screen.control) }
        // In a shell there is only one place to write.
        if written(by: real) != nil, let field = step.field.flatMap(screen.control), field.isText, !screen.isShell { (step.place, step.lineKey) = (place ?? .cursor, Safety.lineKey(in: field, on: screen)) }
        // The words can be there several times, and only what they said tells which they mean.
        if case .select(let words) = real, let text = screen.writing {
            step.place.near = Place(.instead(words)).settled(by: asked?.said ?? self.text, in: text, cursor: screen.cursor?.lowerBound).near
            step.goes = goal.map { Safety.deletes($0.action, on: screen) } ?? false
        }
        var did = Did(step: step, said: text, before: screen)
        did.rest = rest
        did.first = first ?? (isWhole ? text : nil)
        (did.step.action, did.changes) = (action, meant.changes)
        if let goal, let asked, Option(name, action, control: step.control, sure: 1).selects { did.goal = (goal, asked) }
        doing = did

        // Closing something can lose words. That is asked about when closing it is only on the way to what they want, and when the words are from this very request.
        let ours = Set(done.compactMap { did in written(by: did.step.action) == nil ? nil : (did.step.control ?? did.step.focus)?.id })
        let lost = Safety.closes(real, on: screen) ? writing.first { goal != nil || ours.contains($0.id) } : nil
        // What they have taken back still says what they are talking about: "four shelves instead of three, no wait, make it five".
        let ever = [meant.withdrawn, asked?.said ?? text].joined(separator: " ")
        let isGuess = if chosen?.place == nil, let new = written(by: real), let field = step.field.flatMap(screen.control) { step.place.isGuess(from: ever, writing: new, in: field, on: screen) } else { false }
        // Only their own words leave the Mac without a question. What the model makes of a request can have names from the screen in it. And our bar has the keyboard again
        // after every step, so what is typed there with a page for signing in in front may be their password.
        let isNew = if case .go(.web(let words)) = real, !isPressed { asksBeforeWeb != .never || typing && Safety.isSigningIn(on: screen) || chosen == nil && !Self.areTheirs(words, meant.words, done + (last?.done ?? [])) } else { false }
        // Asked to put a file into a folder, the model can take "Move to Trash", because nothing else there begins with "Move". What nobody has asked for is at most a question.
        // "The old one too" has no verb of its own, and then the one before it counts.
        let wish = asked?.said ?? text, isOwn = Speech.startsWish(Speech.plain(wish).drop { Speech.filler.contains($0) || Speech.isHum($0) })
        let isUnasked = chosen == nil && Safety.takesAway(real, on: screen) && !Safety.wantsGone(isOwn ? wish : [last?.said ?? "", wish].joined(separator: " "))
        guard lost != nil || isGuess || isNew || isUnasked || beforeCut != nil && !rows.isEmpty || Safety.level(of: real, on: screen) == .asks else { return perform(step) }
        step.selection = screen.selection.map(\.id)
        return ask(.sure(step, loses: lost))
    }

    private mutating func perform(_ step: Step) -> [Effect] {
        if let words = written(by: step.action), isForPassword(step.action), !passwords.contains(words) { passwords.append(words) }
        if case .go(.web) = step.action, !step.isPressed, asksBeforeWeb == .once { asksBeforeWeb = .never }
        let presses = presses
        (phase, mark) = (.acting(step), now)
        doing?.presses = presses
        return [.perform(step)]
    }

    private mutating func finish(_ id: Int, _ outcome: Outcome) -> [Effect] {
        guard case .acting(let step) = phase, step.id == id, let did = doing else { return [] }
        phase = .listening
        if did.step.action == .takeBack, outcome != .done { return cannotUndo(did.regretAt == nil ? nil : wish) }
        // It isn't in this window, and nothing has happened. So it goes on with what it had in mind.
        if step.isTry, outcome != .done {
            // The last step still owes them an answer to what they said after it.
            if !done.isEmpty, let tried { mark = tried.mark }
            (doing, isWhole) = (nil, false)
            return consider()
        }
        var wait = Wait(seconds: 0.35), effects: [Effect] = []
        // It was pressed once more because nothing had come of it. When it is gone now, the first time has worked after all, and the page is on its way.
        switch again == id && outcome == .changed ? .done : outcome {
        case .done:
            if !explanations.isEmpty {
                // When a revision turned the answer into an independent correction, hiding just the correction would revive the old order.
                if !typing, meant.isCertain, meant.changes > 0, text == Self.text(said.suffix(meant.since)), Speech.standsAlone(text),
                   let first = said.suffix(meant.since).first, let answeredThrough, first.start <= answeredThrough {
                    if let from = said.first, first.start > from.start { answers.append(from.start...first.start.nextDown) }
                } else { answers += explanations }
                explanations = []
                answeredThrough = nil
            }
            if let at = did.regretAt {
                tookBackAt = at
                // As if they had never said it. When there is nothing they want instead, that is all.
                let old = done.removeLast()
                // Opening the result can borrow the search's way back. Taking that way back retires both steps.
                if old.step.isRestOfWay, let undo = old.undo, let search = done.last, search.step.action.door != nil,
                   search.undo == undo, Speech.standsAlone(Self.text(said.suffix(meant.since))) { done.removeLast() }
                (undone, isWhole) = (old, text.isEmpty)
                isHalf = done.last.map { isNeeded($0, for: old) } ?? false
                // The earlier steps still count, but none of them was for the new request.
                if !isHalf, !text.isEmpty, let prior = done.last, !Speech.goesOn(text, from: prior.said) {
                    last = (prior.said, done, wrote, prior.said, earlier)
                    done = []
                }
            } else {
                undone = nil
                // Nothing can be taken back twice.
                if did.step.action == .takeBack { latest?.undo = nil }
                done.append(did)
                if let words = written(by: step.action) { wrote.append(words) }
                // Most of what is looked up leads to a list. Only the page can tell, but until it is there, the model may as well think so.
                if case .go(.web(let words)) = step.action { done[done.count - 1].step.isOnlyFound = !Clues.isPlace(words, in: did.said) }
                if isLastStep { effects = markDone() }
            }
            (retries, refused, lastStep) = (0, nil, now + sinceHeard)
            lastCard = nil
            wait = self.wait(after: step, on: did.before)
        // The screen moved on between choosing and pressing. Look again and decide again, with the same words.
        case .changed, .failed(.grayedOut), .failed(.covered):
            guard retries < 2 else {
                let trouble = if case .failed(let trouble) = outcome { trouble } else { Trouble.didNotWork }
                return fail(trouble, at: place(of: step), before: newWords) + consider()
            }
            (retries, isWhole) = (retries + 1, false)
        case .failed(let trouble): return fail(trouble, at: place(of: step), before: newWords) + consider()
        }
        forgetAnswers()
        (chosen, settling, seen) = (nil, true, nil)
        return effects + [.settle(wait, after: id)]
    }

    /// Only for the check mark. The model still gets the same look at what is left.
    private var isLastStep: Bool {
        guard let did = done.last, did.goal == nil, sameWords(text, wish.words) else { return false }
        let step = did.step
        if step.looksUp, step.isPressed || Speech.wantsToKnow(text) { return false }
        switch step.action {
        case .go(.web), .go(.files): return false
        default: break
        }
        if isWhole { return true }
        guard case .press = step.action, let name = step.control?.name, !name.hasSuffix("…"), !name.hasSuffix("...") else { return false }
        return !Speech.couldHoldMore(text) && Names.rest(of: text, besides: name).isEmpty
    }

    /// How long it takes until a step shows what it did. The next one is only chosen after that, or it would be about a page that is on its way out.
    private func wait(after step: Step, on before: Screen) -> Wait {
        let short = Wait(seconds: 0.35), long = Wait(seconds: 3, forSomethingNew: true)
        // Not everybody has a fast connection, and a site can take its time to answer. When the page is there, nobody waits any longer.
        let page = Wait(seconds: 3, forSomethingNew: true, atMost: 15)
        switch step.action {
        case .open(let app): return app == before.app ? short : long
        case .go(let door): return door.isWeb ? Wait(seconds: 6, forSomethingNew: true, forAPage: true, atMost: 15) : long
        // Nothing changes when something is read out.
        case .answer: return Wait(seconds: 0)
        case .double: return long
        // What a page has found is another page.
        case .set where step.looksUp && step.control?.isWeb ?? false: return page
        // In a document it starts a new line. Anywhere else it sends or looks something up.
        case .key("return"):
            let field = before.focus.flatMap(before.control)
            return field?.isText == true ? short : field?.isWeb == true ? page : long
        case .press:
            guard let control = step.control else { return short }
            if control.kind == .link { return control.isCurrentPage ? short : control.leadsOn ? page : long }
            return Wait(seconds: 1, forSomethingNew: control.kind == .tab || control.kind == .row && control.part == .sidebar)
        case .key, .keys: return Wait(seconds: 1)
        default: return short
        }
    }

    private var waitsToLeave: Bool {
        guard phase == .listening, !settling, !typing, !isHeld, !entered, !isChanging, waits == nil, !isRegretted, !isToLookHere,
              let pick, pick.ask == asked, pick.ask.said == meaning, pick.goal == nil, pick.action.leaves, pick.isCertain(on: screen),
              !Gate.isOver(text, silence: silence) else { return false }
        return readLater || !isTooEarly(for: pick) && !(maySeek && pick.mayBeElsewhere(on: screen, isMeant: false))
    }

    private mutating func see(_ new: Screen, after step: Int?) -> [Effect] {
        // What to do about it is only decided once this window's part of the stack is free again.
        let (effects, goesOn) = takeIn(new, after: step)
        return goesOn ? effects + consider() : effects
    }

    /// Everything a new window changes, and whether there is anything to decide now.
    private mutating func takeIn(_ new: Screen, after step: Int?) -> ([Effect], goesOn: Bool) {
        // An older step may have taken so long to settle that the next one is on its way.
        let old = screen, settled = settling && step == steps
        readLater = isAnotherWindow(new) && waitsToLeave
        // A change of focus can discard the guess before the password was written.
        if old.focus.flatMap(old.control)?.isSecret == true, new.focus.flatMap(new.control)?.isSecret != true, sentence == Speech.dots {
            if !passwords.contains(text) { passwords.append(text) }
        } else if let action = pick?.action, isForPassword(action), (action.control ?? new.focus).flatMap(new.control)?.isSecret != true,
                  let value = written(by: action), !passwords.contains(value) { passwords.append(value) }
        screen = new
        if var did = latest {
            let isOpen = did.step.field.map { new.control($0) != nil } ?? false, isSameWindow = new.bundle == old.bundle && new.windowID == old.windowID
            // The field closes once the app has taken the words over, and that belongs to the step.
            let hasClosed = !isOpen && isSameWindow && did.step.field.map { old.control($0) != nil } ?? false
            if isOpen { did.undoOfLetters = new.undo }
            // Some apps take a second to say what their Undo is for now. That is about this step if it says so, or if nobody has done anything else since.
            // For a new name it comes in two goes: first for the letters, and once the field has closed for the name.
            let isLate = did.after.map { after in
                // Finder has nothing to take back for a moment, until it is done with moving a file.
                let isFirst = after.undo == nil || after.undo == did.before.undo, isForLetters = !isOpen && did.undoOfLetters != nil && after.undo == did.undoOfLetters
                return after.undo != new.undo && (isFirst && did.step.isNamed(in: new.undo) || (isFirst && presses == did.presses || isForLetters) && after.holdsTheSame(as: new))
            } ?? false
            if isLate || did.after == nil { did.undo = undo(of: did) }
            else if case .go(let door) = did.step.action, let after = did.after, did.before.app == new.app, did.before.windowID == new.windowID,
                    door.isWeb || !did.before.address.isEmpty || !new.address.isEmpty {
                if Trail.isSameTab(after, new) { (did.undo, did.after) = (undo(of: did), new) }
                else { did.undo = nil }
            }
            if isLate || (did.after == nil ? settled : hasClosed) { did.after = new }
            // A page that is still on its way has no address yet, so in a browser that can come out later too.
            if case .go(let door) = did.step.action, settled || !settling && new.bundle == old.bundle, door.isWeb ? !new.address.isEmpty : settled { did.step.isOnlyFound = door.onlyFound(on: new) }
            latest = did
            keepUp()
            // They are on the site now.
            if settled, did.step.isRestOfWay, done.count > 1 { done[done.count - 2].step.isOnlyFound = false }
        }
        if old.version != new.version || old.bundle != new.bundle { spelling = Spelling(new.controls.filter(\.isSeen).map(\.name)) }
        if readLater { return ([], false) }
        let moved = old.bundle != new.bundle || old.windowID != new.windowID || old.dialog != new.dialog
            || old.controls.contains { $0.part == .menu } != new.controls.contains { $0.part == .menu }
        let gone = { (id: Int?) in id.map { id in !(new.control(id).flatMap { now in old.control(id).map(now.isSame) } ?? false) } ?? false }
        // Words that were meant for one field aren't meant for another.
        let hasLeft = !old.hasSameFocus(as: new), isAstray = hasLeft && pick?.action.usesKeyboard ?? false
        // Right after a step, anything that is different may be what the step did. Later only something else to choose from matters.
        let isNews = settling && seen.map { !$0.looksLike(new) || $0.window != new.window } ?? false
        if moved || isAstray || isNews || gone(pick?.action.control) { forgetAnswers() } else if hasLeft || !old.offersTheSame(as: new) { look += 1 }
        if settling { seen = new }
        if settled { settling = false }
        if waits != nil, phase == .listening { return (goInside(), false) }
        if case .asking(let question) = phase {
            let hasMoved = { (asked: Control?) in asked.map { asked in new.control(asked.id).map { !$0.isInSameLine(as: asked) } ?? false } ?? false }
            let isOther = switch question {
            case .sure(let step, _): gone(step.action.control) || hasMoved(step.control) || !new.hasSameTarget(as: old, for: step)
            case .which(let options, _): options.contains { gone($0.action.control) || hasMoved($0.control) || hasLeft && $0.action.usesKeyboard }
            }
            // Never leave a question open about something that is no longer there, or a yes to it would hit something else.
            if moved || isOther {
                phase = .listening
                // What wasn't meant for the app after a pause is forgotten together with the question.
                guard case .which = question else {
                    let rest = isTalking ? newWords : 0
                    let effects = close(before: rest, unfinished: true)
                    if rest > 0 { answeredThrough = words.last?.end }
                    return ([.read(new), .questionGone] + effects, true)
                }
                if newWords > 0 {
                    answeredThrough = words.last?.end
                    explanations.append(answerTime(words.suffix(newWords)))
                }
                forgetAnswers()
                return ([.questionGone, .read(new)], true)
            }
        }
        if settled, phase == .listening, let effects = pressAgain() ?? goOn() { return ([.read(new)] + effects, false) }
        if !settling, phase == .listening, let effects = openSite() { return ([.read(new)] + effects, false) }
        if settled, isHalf, let first = done.last {
            isHalf = false
            // The app may say only now what its Undo is for. When nothing of that step is left, it is about something older.
            let isLeft = new.controls.contains { control in control.isSeen && !first.before.controls.contains { $0.name == control.name && $0.kind == control.kind } }
            if isLeft, undo(of: first) == .key("undo") {
                (done[done.count - 1].undo, done[done.count - 1].after) = (.key("undo"), new)
                if text.isEmpty, regrets(meant, includingFirstHalf: true) { return ([.read(new)] + regret(), false) }
            }
        }
        if settling, isWhole, done.last?.step.action.leaves == true, isLastStep {
            return ([.read(new)] + markDone(), false)
        }
        if settled, isWhole, phase == .listening {
            isWhole = false
            // The ears can revise a question while it is being answered. A separate order after it still stands on its own.
            if !typing, done.last?.step.action == .answer {
                let next = lastPhrase(in: said, before: mark)
                if next.startIndex > 0, let first = next.first, first.start >= mark - 0.1, Speech.standsAlone(Self.text(Array(next)), on: screen) {
                    return ([.read(new)] + close(before: next.count, unfinished: true), true)
                }
            }
            // "Open my Fernwork" isn't done with a page that only lists what goes by that name. "When does it open" is a question like any other.
            let wanted = wish
            if sameWords(text, wanted.words), undone == nil || !regrets(wanted), Speech.wantsToKnow(text) || !(done.last?.step.isOnlyFound ?? false && Speech.wantsOpen(text)) {
                // All of a question was looked up, so the answer is somewhere in what came back.
                guard let step = done.last?.step, step.looksUp, step.isPressed || Speech.wantsToKnow(text) else { return ([.read(new)] + close(), false) }
                isWhole = true
                return ([.read(new)] + begin(.answer, text), false)
            }
        }
        return ([.read(new)], true)
    }

    /// They want to be on a site, and the browser has only looked for its name. What goes by that name in the list it came back with is the site, so that is still the
    /// same step for them. The list can take a second or two to fill in.
    private mutating func openSite() -> [Effect]? {
        guard let did = done.last, did.step.isOnlyFound, !did.step.isPressed, case .go(.web(let name)) = did.step.action, let link = Page.found(name, on: screen),
              // By now they may have said "no wait", or "hold on".
              case let wanted = wish.words, Clues.isPlace(name, in: wanted), !Safety.refuses(wanted), Speech.ends(Self.text(said.filter { $0.start >= mark - 0.1 })) == nil else { return nil }
        isWhole = wantsOnly(did.step.action)
        let first = did.first ?? Speech.first(of: did.said)
        let exact = Names.instant(first, on: screen) == .press(link.id)
        let effects = begin(.press(link.id), link.name, isRestOfWay: true)
        doing?.first = exact ? first : nil
        return effects
    }

    /// While a page is still being put together, a click can go past what was there a moment ago. Then everything looks the same seconds later, and the link is still there.
    private mutating func pressAgain() -> [Effect]? {
        guard let did = done.last, again != did.step.id, text == did.said, case .press(let id) = did.step.action, let link = did.step.control, link.leadsOn, screen.control(id)?.isSame(as: link) ?? false,
              (screen.version, screen.window, screen.address) == (did.before.version, did.before.window, did.before.address),
              Speech.ends(Self.text(said.filter { $0.start >= mark - 0.1 })) == nil, Speech.goesOn(wish.words, from: text) else { return nil }
        (again, doing) = (did.step.id, done.removeLast())
        doing?.after = nil
        return perform(did.step)
    }

    /// What it has done, in the words that the model knows.
    private func told(_ done: [Did]) -> [String] { done.filter { !$0.step.isRestOfWay }.map { Lesson.did($0.step) } }

    /// The last step only selected what a command is for. It was said already which one, so nobody has to be asked again.
    private mutating func goOn() -> [Effect]? {
        guard let did = done.last, let goal = did.goal, isSelected(by: did.step), text == wish.words, goal.ask.said == text else { return nil }
        (done[done.count - 1].goal, done[done.count - 1].ready) = (nil, (goal.pick.action, meaning))
        // Selecting was right either way, but not this. Now that it is done, the model may well be surer.
        guard goal.pick.sure >= Gate.enough(Safety.level(of: goal.pick.action, on: screen)) else { return nil }
        // On or off, or how far, is still open for some things. A command that was gray in the menus may have been waiting for just this selection, and what
        // the menus say can come a little later than the window. The app is asked in the moment of pressing it anyway.
        let target = goal.pick.action.control.map(Page.Target.control)
        let isReady = goal.pick.action.control.map { id in screen.control(id).map { ($0.isEnabled || $0.kind == .command) && goal.pick.control.map($0.isSame) ?? true } ?? false } ?? true
        guard isReady, Lesson.detail(of: target, on: screen) == nil else {
            chosen = goal.pick
            return nil
        }
        let new = ask()
        guard case .ask(let ask)? = new.first else { return nil }
        pick = Pick(ask, goal.pick.action, sure: goal.pick.sure, name: goal.pick.name, options: [goal.pick])
        return point() + act()
    }

    private func isSelected(by step: Step) -> Bool {
        switch step.action {
        case .key("select all"): screen.isAllSelected
        case .select(let words): Passage.isSelected(words, in: screen.selected ?? "")
        default: step.control.flatMap { screen.control($0.id) }?.isChosen ?? false
        }
    }

    // MARK: Endings

    /// How many words there are since the last question or step began.
    private var newWords: Int { typing ? 0 : words.count { $0.start >= mark - 0.1 } }
    /// Some apps show their windows through a helper: "Steam Helper".
    private func isInFront(_ app: String) -> Bool { screen.app == app || Clues.areAll(app, in: screen.app) }

    /// They are in the middle of a sentence, and nobody has looked at it yet.
    private var isTalking: Bool { newWords > 0 && (isHeld || silence == 0) }

    private mutating func markDone() -> [Effect] {
        guard let last = done.last, last.step.action != .answer, !lines.contains(where: { !$0.text.isEmpty }) else { return [] }
        switch last.step.action {
        case .open(let app): guard screen.windowID != 0, isInFront(app) else { return [] }
        case .go(.window(let window)): guard screen.windowID != 0, window.isInFront(on: screen) else { return [] }
        default: break
        }
        let words = Speech.plain(text)
        guard !words.isEmpty, words != marked else { return [] }
        marked = words
        return [.allDone]
    }

    /// This request is over. What comes next is a new one, and so are the last `rest` words.
    private mutating func close(before rest: Int = 0, unfinished: Bool = false) -> [Effect] {
        let effects = unfinished ? [] : markDone()
        marked = []
        let had = pointed != nil
        // Taking something back still belongs to the request it was about.
        for i in done.indices { done[i].changes = 0 }
        let words = text.isEmpty ? meant.withdrawn : meaning, own = text.isEmpty ? words : text
        if let old = last, done.first?.step.action == .takeBack {
            last = (old.said + " " + words, old.done + done, old.wrote + wrote, old.own + " " + own, old.earlier)
        } else if !done.isEmpty || text.isEmpty && !words.isEmpty { last = (words, done, wrote, own, earlier) }
        if done.isEmpty { lastStep = nil }
        // When a reply starts a new request, a target lost from that reply is still missing.
        beforeCut = rest > 0 ? beforeCut.map { Array($0.dropFirst(content(self.words[start...].dropLast(rest)).count)) } : nil
        if !self.words.isEmpty {
            start = self.words.count - rest
            taken = Array(self.words[..<start])
            // The pause can arrive without another hearing. Only the silence beside the last word belongs to it.
            heardThrough = !typing && rest == 0 && silence > 0 ? max(answeredThrough ?? 0, taken.last!.end + min(silence, Gate.pause)) : 0
        }
        request += 1
        lastCard = nil
        (noted, earlier) = (nil, nil)
        passwords = []
        explanations = []
        answeredThrough = nil
        change = nil
        (meant, done, wrote, pick, asked, chosen, refused, pointed, retries) = (Speech.Wish(words: ""), [], [], nil, nil, nil, nil, nil, 0)
        // Once the keys are up, no pause comes any more. That goes for the words that are left, too.
        (entered, isWhole, linesBefore, answers, full, leans, seeks, waits, tried, notEarly, undone) = (entered && rest > 0, false, [], [], nil, nil, nil, nil, nil, nil, nil)
        return effects + (had ? [.point(nil)] : [])
    }

    private mutating func fail(_ trouble: Trouble, at control: Control? = nil, before rest: Int = 0) -> [Effect] {
        // When there is something to say about a control, the drop stays there.
        close(before: rest, unfinished: true).filter { control == nil || $0 != .point(nil) } + [.trouble(trouble, at: control)]
    }

    // MARK: Facts

    // A note stands beside what it is about: what the app has tried to use, where it had got to, or what comes closest to their words. When none of that is in the
    // window, the pill says it.

    /// What a step uses, as it is now. For letters and keys that is what they happen to, or else what had the keyboard.
    private func place(of step: Step) -> Control? {
        (step.control ?? step.row ?? step.focus).flatMap { old in (screen.control(old.id) ?? screen.behind.first { $0.id == old.id }).flatMap { $0.isSame(as: old) ? $0 : nil } }
    }
    private var lastPlace: Control? { latest.flatMap { place(of: $0.step) } }

    /// What they want when only the way to it isn't clear, or else the likeliest thing that has something of theirs in its name. Without that it says little: there is
    /// a likeliest thing for what isn't here at all, too, like the "Archive" button for "archive the one from Nina". And when it is sure that they mean nothing here,
    /// the same word is chance: "I'm not restarting anything" is no wish for "Restart". When they may want to write, it is the field with the keyboard.
    private func closest(to pick: Pick) -> Control? {
        if let goal = pick.goal, goal.sure >= Gate.worthAsking, let control = goal.control { return control }
        let isLost = pick.sure < Gate.enough(.waits)
        return pick.options.firstAnswer { option in
            if case .type = option.action { return option.sure >= 0.1 ? screen.focus.flatMap(screen.control) : nil }
            return option.control.flatMap { isLost && $0.isSeen && $0.kind != .command && Clues.areAny(pick.ask.said, in: $0.name) ? $0 : nil }
        }
    }

    /// What it happens to, for the question before it and for saying what was done: the rows that are selected. Those in a list come before those in a sidebar.
    private func rows(of step: Step) -> [Control] {
        guard Safety.hitsSelection(step, on: screen) else { return [] }
        let rows = screen.selection, inside = rows.filter { $0.part != .sidebar }
        return inside.isEmpty ? rows : inside
    }

    /// The fields in front that something is written in.
    private var writing: [Control] {
        let isBox = screen.controls.contains { $0.part == .dialog }
        return screen.controls.filter { $0.kind == .field && !$0.value.isEmpty && !$0.looksUp && (!isBox || $0.part == .dialog) }
    }

    /// The text an action would write.
    private func written(by action: Action) -> String? {
        switch action {
        case .type(let text): text
        case .set(let id, let text): screen.control(id)?.kind == .field ? text : nil
        default: nil
        }
    }

    private func isForPassword(_ action: Action) -> Bool { written(by: action) != nil && (action.control ?? screen.focus).flatMap(screen.control)?.isSecret == true }

    /// The last step, also when that was all of the request before.
    private var latest: Did? {
        get { done.last ?? last?.done.last }
        set {
            guard let newValue else { return }
            if let i = done.indices.last { done[i] = newValue } else if let i = last?.done.indices.last { last?.done[i] = newValue }
        }
    }

    /// TextEdit says just "Undo" first, and up to two seconds later "Undo Typing". Nobody has touched anything since the step, so that is the app's own doing, and it's
    /// still about the step.
    private mutating func keepUp() {
        guard var did = latest, let after = did.after, let title = screen.undo, title != after.undo, presses == did.presses, after.holdsTheSame(as: screen) else { return }
        (did.undo, did.after) = (undo(of: did), screen)
        latest = did
    }

    private var isReply: Bool { answeredThrough.map { changeTime(meant) <= $0 } ?? false }

    /// What takes back the last step. Only while it would still do exactly that.
    private var undo: Action? {
        guard !isReply, let did = latest, let undo = did.undo, let after = did.after else { return nil }
        switch undo { case .open, .go: return undo; default: break }
        if undo == .key("escape"), !screen.hasBox { return nil }
        // If the app's Undo says something else by now, they have done something themselves since. That goes for its first name, too, when they have touched something.
        guard screen.windowID == after.windowID, after.undo == nil && presses == did.presses || screen.undo == after.undo else { return nil }
        // It says "Undo Typing" about their own letters too, and takes out all of them at once.
        if let field = did.step.field, let words = written(by: did.step.action), let then = after.control(field).map(after.text), screen.control(field) != nil, !screen.hasSameText(in: field, as: after),
           Arrival.isIn(then, words) || then.contains(words) { return nil }
        // And it is about where the keyboard is. In another field that can be something they have written there since.
        if let field = did.step.field, let now = screen.focus.flatMap(screen.control), now.kind == .field, now.id != field, !now.value.isEmpty, now.id != after.focus || !screen.hasSameText(in: now.id, as: after) { return nil }
        // A page has one Undo for all of its fields, and never says what it is about.
        if undo == .key("undo"), presses != did.presses, screen.controls.contains(where: { $0.kind == .field && $0.isWeb && !screen.hasSameText(in: $0.id, as: after) }) { return nil }
        if let id = undo.control {
            guard let target = screen.control(id), target.isEnabled, after.control(id).map(target.isSame) == true else { return nil }
        }
        return undo
    }

    private func onlyLedSomewhere(_ did: Did) -> Bool {
        if did.step.action.leaves { return true }
        switch did.step.action { case .press, .double: break; default: return false }
        guard let control = did.step.control else { return false }
        switch control.kind {
        case .link: return !control.isActing
        case .tab: return true
        case .row: return control.holds || did.after?.control(control.id) == nil
        default: return false
        }
    }

    private func back(inBrowser: Bool) -> Action? {
        func usable(_ c: Control) -> Bool {
            c.isEnabled && (!inBrowser || !c.isWeb) && [.button, .command].contains(c.kind) && Speech.plain(c.name) == ["back"]
        }
        return (screen.controls.first(where: usable) ?? screen.commands.first(where: usable)).map { .press($0.id) }
    }

    /// What puts back what a step did, going by the window before and after it. Nil when nobody can tell.
    private func undo(of did: Did) -> Action? {
        // Opening the site was only the rest of the way there, so all of it goes back.
        if did.step.isRestOfWay, let undo = (done.isEmpty ? last?.done ?? [] : done).dropLast().last?.undo { return undo }
        let before = did.before, isSameWindow = before.bundle == screen.bundle && before.windowID == screen.windowID
        switch did.step.action {
        case .scroll(.down): return .scroll(.up)
        case .scroll(.up): return .scroll(.down)
        case .open, .go:
            if before.app != screen.app { return apps.contains(before.app) ? .open(app: before.app) : nil }
            guard case .go(let door) = did.step.action else { return nil }
            if door.isWeb || !before.address.isEmpty || !screen.address.isEmpty {
                let title = Trail.title(of: before)
                if !title.isEmpty, let tab = screen.controls.first(where: {
                    $0.kind == .tab && !$0.isWeb && !$0.isChosen && $0.isEnabled && ($0.name == before.window || Names.areSame($0.name, title))
                }) { return .go(.window(Open(app: before.app, title: tab.name))) }
                // A search can take the place of an empty tab.
                return isSameWindow && (before.window != screen.window || before.address != screen.address) ? back(inBrowser: true) : nil
            }
            guard !before.window.isEmpty, before.window != screen.window else { return nil }
            return .go(.window(Open(app: before.app, title: before.window)))
        case .type, .key("paste"), .key("cut"): return .key("undo")
        case .key("undo"): return .key("redo")
        case .takeBack, .scroll, .window, .select, .keys, .finished, .askWhich, .answer: return nil
        case .set(let id, _):
            guard let control = before.control(id) else { return nil }
            return control.kind == .field ? .key("undo") : control.value.isEmpty ? nil : .set(id, control.value)
        case .press, .double, .key: break
        }
        // It opened a box or a menu, and Escape closes those without doing anything.
        if before.bundle == screen.bundle, !before.hasBox, screen.hasBox { return .key("escape") }
        guard isSameWindow else { return nil }
        // The app's own Undo says what it would take back. If that is something else than before, it is this step. But every note, file or tab can have an Undo of its own, and
        // after opening one that is about what they did there themselves.
        let leftRow = did.step.control.map { $0.kind == .row && (screen.control($0.id) == nil || before.window != screen.window || before.address != screen.address) } ?? false
        // A row can disappear because it was archived in place. Opening it instead brings up another view with its own Undo.
        let opens = did.step.control.map { control in
            if leftRow {
                if case .double = did.step.action { return true }
                return control.holds || before.window != screen.window || before.address != screen.address
            }
            return control.kind == .link || [.row, .tab].contains(control.kind) && screen.control(control.id)?.isChosen == true
        } ?? false
        if let title = screen.undo, title != before.undo, !opens { return .key("undo") }
        guard let control = did.step.control else { return nil }
        // "Undo Rotate" may have said the same before. The second time it is still about Rotate Left.
        if did.step.isNamed(in: screen.undo) { return .key("undo") }
        guard !before.looksLike(screen) else { return nil }
        // One of several was chosen, so choose the one from before.
        if case .press = did.step.action, [.tab, .row, .option].contains(control.kind), control.part != .menu,
           let old = before.controls.first(where: { $0.isChosen && $0.kind == control.kind && $0.part == control.part && $0.id != control.id }) {
            if let target = screen.control(old.id), target.isEnabled, target.isSame(as: old) { return .press(old.id) }
            if control.kind == .tab, control.part == .tabs, !screen.address.isEmpty { return back(inBrowser: true) }
        }
        // It led somewhere, so go back, in apps that have a way back. A row that is still there led nowhere: a song that plays, for example.
        guard control.kind == .link || leftRow else { return nil }
        return back(inBrowser: false)
    }
}
