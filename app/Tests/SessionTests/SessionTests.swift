import Core
import Foundation
import Picker
import Synchronization
import Testing
@testable import Session

/// Eyes that see one window and hands that only write down what they were told.
private final class Pretend: Watching, Acting {
    let gaveUpAt: Int? = nil, presses = 0
    static let screen = Screen(version: 1, app: "Mail", bundle: "mail", windowID: 1, controls: [
        Control(id: 1, kind: .button, name: "Archive"), Control(id: 2, kind: .button, name: "Reply"), Control(id: 3, kind: .button, name: "Send")])
    private struct State { var lines: [String]?, answers: [String] = [], sources: [Source] = [], troubles: [Trouble] = [], sites: [String] = [], turns: [Bool] = [], screen = Pretend.screen, runs = 0, done: [(Step, Int)] = [], isHeld = false, waiting = 0, questions: [Question] = [], gone = 0, order: [String] = [], ended: [Int] = [], askedAt: ContinuousClock.Instant?, loudest: Float = 0, isListening = false }
    private let state = Mutex(State())

    /// What they see.
    var screen: Screen { get { state.withLock { $0.screen } } set { state.withLock { $0.screen = newValue } } }
    func watch(_ changed: @escaping @Sendable (Screen) -> Void) { changed(screen) }
    func look() async -> Screen {
        state.withLock { $0.order.append("look") }
        return screen
    }
    var latest: Screen? { screen }
    func settle(_ wait: Wait, since before: Screen, meanwhile: @Sendable (Screen) -> Void) async -> Screen { screen }
    func canUse(_ id: Int) -> Bool? { nil }
    /// What is written in the window.
    var lines: [String]? { get { state.withLock { $0.lines } } set { state.withLock { $0.lines = newValue } } }
    func text() async -> WindowText? { lines.map { WindowText(app: "Mail", title: "Harbor Guide", lines: $0.enumerated().map { WindowText.Line($1, pieces: [.init($1, box: Box(x: 0, y: Double($0) * 20, width: 300, height: 16))]) }) } }
    func others() -> Open.List { ([], false) }
    func files(named words: String) -> [String]? { nil }
    func textNow() -> WindowText? { nil }
    func isWord(_ word: String) -> Bool { true }
    func stop(waits: Bool) {}

    func begin() -> Int { state.withLock { $0.runs += 1; return $0.runs } }
    func waitForKeys(run: Int) async { state.withLock { $0.order.append("keys") } }
    func perform(_ step: Step, run: Int) async -> Outcome {
        state.withLock {
            $0.done.append((step, run))
            $0.order.append("step")
        }
        return .done
    }
    func cancel() {}

    /// While this is on, a step gets as far as the moment right before it is done.
    var isHeld: Bool { get { state.withLock { $0.isHeld } } set { state.withLock { $0.isHeld = newValue } } }
    func stepAside() async {
        state.withLock { $0.waiting += 1 }
        while isHeld { try? await Task.sleep(for: .milliseconds(2)) }
        state.withLock { $0.waiting -= 1 }
    }

    var waiting: Int { state.withLock { $0.waiting } }
    let working = Mutex<[Bool]>([])
    let notes = Mutex<[Trouble]>([])
    let heard = Mutex<(line: String, sentence: String)>(("", ""))
    let completed = Mutex<[String]>([])
    private let waits = Mutex<[(WaitingFor?, Double?)]>([])
    var reasons: [WaitingFor?] { waits.withLock { $0.map(\.0) } }
    var seconds: Double? { waits.withLock { $0.last?.1 } }
    var done: [Action] { state.withLock { $0.done.map(\.0.action) } }
    var runs: [Int] { state.withLock { $0.done.map(\.1) } }
    var questions: [Question] { state.withLock { $0.questions } }
    /// How many questions have gone away, and what the last step was preceded by.
    var gone: Int { state.withLock { $0.gone } }
    var order: [String] { state.withLock { $0.order } }
    var ended: [Int] { state.withLock { $0.ended } }
    /// Every piece of an answer that was shown. A whole one ends with a full stop of its own.
    var answers: [String] { state.withLock { $0.answers } }
    /// Where they came from, as far as that could be told at the beginning and at the end.
    var sources: [Source] { state.withLock { $0.sources } }
    var troubles: [Trouble] { state.withLock { $0.troubles } }
    /// Where it said that they would sign in.
    var sites: [String] { state.withLock { $0.sites } }
    /// When it began to be up to them, and when it was over.
    var turns: [Bool] { state.withLock { $0.turns } }
    /// The loudest sound that was heard.
    var loudest: Float { state.withLock { $0.loudest } }
    var isListening: Bool { state.withLock { $0.isListening } }
    /// How long the last question has been there.
    var sinceAsked: Duration { state.withLock { $0.askedAt.map { .now - $0 } ?? .zero } }
    func hear(_ news: Session.News) {
        if case .allDone = news { completed.withLock { $0.append(heard.withLock { $0.line }) } }
        if case .heard(let words, let sentence) = news { heard.withLock { $0 = (words, sentence) } }
        if case .note(let note) = news { notes.withLock { $0.append(note) } }
        if case .waits(let reason, let seconds) = news { waits.withLock { $0.append((reason, seconds)) } }
        if case .working(let yes) = news { working.withLock { $0.append(yes) } }
        if case .question(let question) = news {
            state.withLock {
                $0.questions.append(question)
                $0.askedAt = .now
            }
        }
        if case .questionGone = news { state.withLock { $0.gone += 1 } }
        if case .answer(let text, let title, let isWhole, let lookUp, let source) = news {
            state.withLock {
                $0.answers.append("\(title): \(text)\(isWhole ? " (whole)" : "")\(lookUp.map { ", look up \($0)" } ?? "")")
                if text.isEmpty || isWhole { $0.sources.append(source) }
            }
        }
        if case .trouble(let trouble, _, let site) = news {
            state.withLock {
                $0.troubles.append(trouble)
                if let site { $0.sites.append(site) }
            }
        }
        if case .theirTurn(let isTheirs) = news { state.withLock { $0.turns.append(isTheirs) } }
        if case .ended(let number) = news { state.withLock { $0.ended.append(number) } }
        if case .level(let level) = news { state.withLock { $0.loudest = max($0.loudest, level) } }
        if case .listening(let isListening) = news { state.withLock { $0.isListening = isListening } }
    }
}

/// A model that takes every request for a question about the window, unless it is told what to do with it, and writes the same answer to all of them.
private final class Answering: Choosing {
    private struct State { var isHeld = false, drops = 0, asked: [String] = [], needs = "", says = "At six on Fridays.", picks: Action?, isLoading = false, isReading = false, waits: Ask? }
    private let state = Mutex(State())
    private let tell: @Sendable (Picker.News) -> Void
    init(_ tell: @escaping @Sendable (Picker.News) -> Void) { self.tell = tell }
    let isPrepared = true
    func isPrepared(for list: [String]) -> Bool { isPrepared }
    let preparations = Mutex(0)
    func prepare() { preparations.withLock { $0 += 1 } }

    /// While this is on, it doesn't get any further than the first words.
    var isHeld: Bool { get { state.withLock { $0.isHeld } } set { state.withLock { $0.isHeld = newValue } } }
    var drops: Int { state.withLock { $0.drops } }
    /// What it was asked, with everything it had to go on.
    var asked: [String] { state.withLock { $0.asked } }

    /// While this is on, it is still reading its instructions. What it is asked meanwhile it answers afterwards.
    var isLoading: Bool {
        get { state.withLock { $0.isLoading } }
        set {
            let waits = state.withLock { state in
                defer { (state.isLoading, state.waits) = (newValue, nil) }
                return state.waits
            }
            tell(.state(newValue ? .loading : .ready))
            if !newValue, let waits { ask(waits) }
        }
    }

    func wake() { tell(.state(isLoading ? .loading : .ready)) }
    func progress(_ progress: Picker.Progress) { tell(.progress(progress)) }
    func ready() { tell(.state(.ready)) }
    var pending: Ask? { state.withLock { $0.waits } }
    var isReading: Bool { get { state.withLock { $0.isReading } } set { state.withLock { $0.isReading = newValue } } }
    func fail() { tell(.state(.failed(.noMemory))) }
    func use(_ active: Bool) {}
    func rest() async {}
    func read(_ screen: Screen) {}
    func prepareRest(_ ask: Ask) {}
    /// Once something has been done, nothing is left to do.
    func ask(_ ask: Ask) {
        if state.withLock({ state in state.isLoading ? { state.waits = ask; return true }() : false }) { return }
        tell(.picked(ask.done.isEmpty ? Pick(ask, picks ?? .answer, sure: 0.9, name: picks == nil ? "just a question" : "Archive") : Pick(ask, .finished, sure: 0.9, name: "all done")))
    }
    /// What the window has to say before it knows the answer, and what it would do about everything.
    var needs: String { get { state.withLock { $0.needs } } set { state.withLock { $0.needs = newValue } } }
    /// What it writes when it knows the answer.
    var says: String { get { state.withLock { $0.says } } set { state.withLock { $0.says = newValue } } }
    var picks: Action? { get { state.withLock { $0.picks } } set { state.withLock { $0.picks = newValue } } }
    func reply(to said: String, from title: String, _ lines: [String], on day: String, after last: Reply.Answered?, isGuess: Bool, hears: @escaping @Sendable (String) -> Void) async -> String? {
        // Only what comes after it has begun can stop it.
        let before = state.withLock { state in
            state.asked.append("\(said) | \(title) | \(lines.joined(separator: " / "))\(last.map { " | \($0.asked) -> \($0.answer)" } ?? "")")
            return state.drops
        }
        while isLoading || isReading, drops == before { try? await Task.sleep(for: .milliseconds(2)) }
        let knows = needs.isEmpty || lines.contains { $0.contains(needs) }, says = says
        for piece in knows ? [String(says.prefix(6))] : ["It", "It doesn't s"] { hears(piece) }
        while isHeld, drops == before { try? await Task.sleep(for: .milliseconds(2)) }
        return drops > before ? nil : knows ? says : "It doesn't say."
    }
    func drop() { state.withLock { $0.drops += 1; $0.waits = nil } }
}

/// There is no model here. Whoever types exactly what a button is called doesn't need one.
@Suite struct SessionTests {
    /// A session with a model that answers questions about the window.
    private func answering(_ pretend: Pretend, remembersFor: Duration = .seconds(120), endsAfter: Duration = Session.idleFor) -> (session: Session, model: Answering) {
        var model: Answering!
        let session = Session(speech: URL(filePath: "/nowhere"), eyes: pretend, hands: pretend, log: nil, sureWithin: .seconds(10), chooseWithin: .seconds(20), remembersFor: remembersFor, endsAfter: endsAfter, apps: { [] }, asksBeforeWeb: { .never },
                              stepAside: { _ in await pretend.stepAside() }, tell: { pretend.hear($0) }) { tell in
            model = Answering(tell)
            return model
        }
        return (session, model)
    }

    /// The picking model is still being downloaded. What somebody says word for word is done all the same, and the rest gets an answer that helps.
    @Test func itCanBeTriedOutBeforeTheModelIsThere() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), session = Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend, tell: { pretend.hear($0) })
        await session.start(.typing, alone: true)
        await enter("Archive.", session)
        #expect(await wait { pretend.done == [.press(1)] })
        await enter("make some room", session)
        #expect(await wait { !pretend.troubles.isEmpty })
        #expect(pretend.troubles == [.notYet] && pretend.done == [.press(1)])
        // Whoever waits for the model hears that it isn't there, every time they ask.
        for _ in 0..<2 { #expect(await session.wakePicker() == .noModel) }
        #expect(pretend.troubles == [.notYet])
        // With the next one the model is needed again.
        await session.stop()
        await session.start(.typing)
        #expect(await wait { pretend.troubles.last == .noModel })
    }

    /// What they say is only for that window then. Another app would come up in front of it.
    @Test func whileItIsTriedOutNoOtherAppIsOpened() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), session = Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend, apps: { ["Safari"] }, tell: { pretend.hear($0) })
        await session.start(.typing, alone: true)
        await enter("open Safari", session)
        #expect(await wait { !pretend.troubles.isEmpty || !pretend.done.isEmpty })
        #expect(pretend.troubles == [.notYet] && pretend.done.isEmpty)
    }

    @Test func whoeverWaitsForTheModelHearsWhenItIsReady() async {
        let (session, _) = answering(Pretend())
        for _ in 0..<2 { #expect(await session.wakePicker() == nil) }
    }

    @Test func aSessionGoesBeforePreparation() async {
        let (session, model) = answering(Pretend())
        await session.preparePicker()
        await session.start(.typing)
        await session.preparePicker()
        #expect(model.preparations.withLock { $0 } == 1)
        await session.stop()
    }

    @Test func oneWaitFromReturnToTheDecisionAndAnotherForTheNewApp() async throws {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        model.picks = .open(app: "Safari")
        await session.start(.typing)
        await session.type("bring up my browser")
        #expect(pretend.reasons.isEmpty)
        await session.enter()
        #expect(await wait { pretend.reasons.last == .action })
        model.progress(.reading(.instructions, left: 3200, tokens: 160, seconds: 1))
        #expect(await wait { pretend.reasons.last == .instructions })
        let lesson = try #require(pretend.seconds)
        #expect(lesson >= 20 && lesson < 25)
        model.ready()
        model.progress(.reading(.window("Mail"), left: 800))
        #expect(await wait { pretend.reasons.last == .reading("Mail") })
        let reading = try #require(pretend.seconds)
        #expect(reading >= 5 && reading < 8)
        model.progress(.windows(true))
        model.progress(.reading(.window("Mail"), left: 0))
        #expect(await wait { pretend.reasons.last == .windows && (pretend.seconds ?? 10) < 3 })
        model.progress(.windows(false))
        #expect(await wait { pretend.reasons.last == .decision })
        pretend.isHeld = true
        model.isLoading = false
        #expect(await wait { pretend.waiting == 1 })
        #expect(pretend.reasons.suffix(2) == [nil, .app("Safari")] && pretend.seconds == nil)
        pretend.screen = Screen(version: 2, app: "Safari", bundle: "browser", windowID: 2)
        pretend.isHeld = false
        #expect(await wait { pretend.done == [.open(app: "Safari")] && pretend.reasons.last == .some(nil) })
        await session.stop()
    }

    @Test func aStopTroubleOrAQuestionEndsTheWaitBeforeAnythingElse() async {
        for end in 0...2 {
            let pretend = Pretend(), (session, model) = answering(pretend)
            model.isLoading = true
            await session.start(.typing)
            await enter("get this on its way", session)
            #expect(await wait { pretend.reasons.last == .action })
            switch end {
            case 0: await session.stop()
            case 1:
                model.fail()
                #expect(await wait { !pretend.troubles.isEmpty })
            default:
                model.picks = .press(3)
                model.isLoading = false
                #expect(await wait { !pretend.questions.isEmpty })
            }
            #expect(pretend.reasons.last == .some(nil))
            model.progress(.reading(.window("Mail"), left: 999))
            model.isLoading = false
            _ = await session.wakePicker()
            #expect(pretend.reasons.last == .some(nil))
            await session.stop()
        }
    }

    @Test func theyCanTypeTheNextRequestWhileTheFirstOneWaits() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        await session.start(.typing)
        await enter("put it away", session)
        #expect(await wait { pretend.reasons.last == .action })
        await session.type("and")
        #expect(pretend.reasons.last == .some(nil))
        await session.stop()
    }

    @Test func aShorterLineStillBelongsToTheWholeRequest() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        func speak(_ session: isolated Session) {
            session.start(.talking, sound: AsyncStream { $0.finish() })
            session.take(.earsAreReady)
            session.take(.picker(.ready))
            session.take(.brain(.screen(Pretend.screen, after: nil)))
            let first = [Word("put", 0, 0.2), Word("away", 0.3, 0.5)]
            session.take(.brain(.heard(first, at: 0.5)))
            guard let ask = model.pending else { Issue.record("No question"); return }
            session.take(.brain(.picked(Pick(ask, .press(1), sure: 0.99, name: "Archive"))))
            session.take(.brain(.quiet(Gate.patience)))
            let words = first + [Word("and", 1.2, 1.4), Word("reply", 1.5, 1.8)]
            session.take(.brain(.quiet(0)))
            session.take(.brain(.heard(words, at: 1.8)))
            session.take(.brain(.acted(1, .done)))
            session.take(.brain(.screen(Pretend.screen, after: 1)))
            #expect(pretend.heard.withLock { $0.line } == "And reply")
            #expect(pretend.heard.withLock { $0.sentence } == "put away and reply")
            #expect(pretend.reasons.last == .decision)
            session.take(.brain(.heard(words + [Word("now", 1.9, 2.1)], at: 2.1)))
            #expect(pretend.reasons.suffix(2) == [nil, .decision])
            #expect(model.pending?.said == "put away and reply now")
        }
        await speak(session)
        await session.stop()
        #expect(await session.recent.first?.title == "put away and reply now")
    }

    @Test func theLastNewWordStartsTheWaitWithWhatIsStillToRead() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        func speak(_ session: isolated Session) {
            session.start(.talking, sound: AsyncStream { $0.finish() })
            session.take(.earsAreReady)
            session.take(.brain(.screen(Pretend.screen, after: nil)))
            session.take(.picker(.ready))
            let words = [Word("put", 0, 0.2), Word("away", 0.3, 0.5)]
            session.take(.brain(.heard(words, at: 0.5)))
            #expect(pretend.reasons.last == .decision)
            session.take(.progress(.reading(.window("Mail"), left: 960, tokens: 160, seconds: 1), .now))
            let before = pretend.reasons
            session.take(.brain(.heard([Word("Put", 0, 0.2), Word("away.", 0.4, 0.6)], at: 0.7)))
            #expect(pretend.reasons == before)
            session.take(.brain(.heard(words + [Word("both", 1, 1.2)], at: 1.3)))
            #expect(pretend.reasons == before + [nil, .reading("Mail")])
            #expect(pretend.seconds == 7)
            session.take(.progress(.reading(.window("Mail"), left: 0), .now))
            session.take(.brain(.heard(words + [Word("everything", 1, 1.3)], at: 1.5)))
            #expect(pretend.reasons.suffix(3) == [.decision, nil, .decision])
        }
        await speak(session)
        await session.stop()
    }

    @Test func onlyAnOpenQuestionCanBeWaitingForADecision() {
        var brain = Brain(), waits = Waits(keepsTimes: false)
        let pretend = Pretend()
        func send(_ event: Brain.Event) -> Ask? {
            let effects = brain.handle(event)
            waits.update(brain, tell: pretend.hear)
            for case .ask(let ask) in effects { return ask }
            return nil
        }
        _ = send(.screen(Pretend.screen, after: nil))
        _ = send(.heard([Word("thanks", 0, 0.4)], at: 0.5))
        #expect(waits.current == nil)
        _ = send(.quiet(Gate.forget))
        let words = [Word("open", 5, 5.2), Word("the", 5.3, 5.5)]
        _ = send(.heard(words, at: 5.6))
        _ = send(.quiet(Gate.doubt))
        #expect(waits.current == nil)
        guard let ask = send(.heard(words + [Word("letters", 7, 7.3)], at: 7.4)) else { Issue.record("No question"); return }
        #expect(waits.current == .decision)
        _ = send(.picked(Pick(ask, .finished, sure: 0.9, name: Page.nothing)))
        #expect(waits.current == nil)
        _ = send(.quiet(Gate.patience))
        waits.timing.progress(.reading(.window("Mail"), left: 640), at: .now)
        waits.update(brain, estimate: true, tell: pretend.hear)
        #expect(waits.current == nil)
        guard let next = send(.heard(words + [Word("pictures", 7, 7.4)], at: 7.5)) else { Issue.record("No next question"); return }
        #expect(waits.current == .reading("Mail"))
        _ = send(.unanswered(next))
        #expect(waits.current == nil)
    }

    @Test func aNoteEndsTheWaitWithoutEndingTheRequest() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        func speak(_ session: isolated Session) {
            session.start(.talking, sound: AsyncStream { $0.finish() })
            session.take(.earsAreReady)
            session.take(.picker(.ready))
            session.take(.brain(.screen(Pretend.screen, after: nil)))
            let words = [Word("move", 0, 0.2), Word("mountains", 0.3, 0.5)]
            session.take(.brain(.heard(words, at: 0.5)))
            session.take(.brain(.quiet(Gate.doubt)))
            guard let ask = model.pending else { Issue.record("No question"); return }
            session.take(.brain(.picked(Pick(ask, .finished, sure: 0.9, name: Page.nothing))))
            #expect(pretend.reasons.suffix(2) == [.decision, nil])
            #expect(pretend.notes.withLock { $0 } == [.notUnderstood])
            #expect(pretend.troubles.isEmpty && pretend.questions.isEmpty && pretend.ended.isEmpty)
            session.take(.brain(.heard(words + [Word("closer", 2, 2.3)], at: 2.4)))
            #expect(model.pending?.request == ask.request && model.pending?.said == "move mountains closer")
            #expect(pretend.reasons.last == .decision)
        }
        await speak(session)
        await session.stop()
    }

    @Test func lettingGoLeavesEnoughTimeToReadTheNote() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        func speak(_ session: isolated Session) {
            // Give it the words and the last pause directly so it doesn't try to load a speech model.
            session.start(.typing)
            session.take(.brain(.screen(Pretend.screen, after: nil)))
            session.take(.brain(.heard([Word("move", 0, 0.2), Word("mountains", 0.3, 0.5)], at: 0.5)))
            guard let ask = model.pending else { Issue.record("No question"); return }
            session.take(.brain(.picked(Pick(ask, .finished, sure: 0.9, name: Page.nothing))))
            session.take(.brain(.quiet(Gate.doubt)))
            session.take(.brain(.letGo))
        }
        let start = ContinuousClock.now
        await speak(session)
        #expect(pretend.notes.withLock { $0 } == [.notUnderstood])
        #expect(await wait { pretend.ended == [0] })
        #expect(ContinuousClock.now - start >= .seconds(4))
        await session.stop()
    }

    @Test func aPickOnlyWaitsForQuietWhenItIsForTheseWords() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        func speak(_ session: isolated Session) {
            session.start(.talking, sound: AsyncStream { $0.finish() })
            session.take(.earsAreReady)
            session.take(.picker(.loading))
            #expect(!pretend.reasons.contains(.action))
            session.take(.brain(.screen(Pretend.screen, after: nil)))
            session.take(.picker(.ready))
            let words = [Word("put", 0, 0.2), Word("away", 0.2, 0.5)]
            session.take(.brain(.heard(words, at: 0.5)))
            guard let ask = model.pending else { Issue.record("No question"); return }
            session.take(.brain(.picked(Pick(ask, .press(1), sure: 0.95, name: "Archive"))))
            #expect(pretend.reasons.last == .quiet && pretend.seconds == nil)
            session.take(.brain(.heard(words + [Word("both", 0.6, 0.9)], at: 1)))
            #expect(pretend.reasons.last != .quiet)
        }
        await speak(session)
        await session.stop()
    }

    /// Setup can still be loading speech while the person has gone on to type.
    @Test func aSpeechFailureDoesNotInterruptTyping() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        await session.start(.typing)
        await enter("put this away", session)
        #expect(await wait { pretend.working.withLock { $0 == [true] } })
        #expect(await session.wake(all: false) == false)
        model.picks = .press(1)
        model.isLoading = false
        #expect(await wait { pretend.done == [.press(1)] })
        #expect(pretend.troubles.isEmpty)
        await session.stop()
    }

    @Test func aLateFailureDoesNotCallBackSomebodyWhoStopped() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        model.isLoading = true
        await session.start(.typing)
        await enter("get this on its way", session)
        #expect(await wait { pretend.working.withLock { $0 == [true] } })
        await session.stop()
        model.fail()
        model.isLoading = false
        _ = await session.wakePicker()
        #expect(pretend.working.withLock { $0 == [true, false] } && pretend.ended == [0])
        pretend.lines = ["Harbor Guide", "Fridays 9 to 6"]
        await session.start(.typing, as: 1)
        await enter("when does it close", session)
        #expect(await wait { pretend.answers.last == "Harbor Guide: At six on Fridays. (whole)" })
        #expect(pretend.troubles.isEmpty && pretend.done.isEmpty && model.asked.count == 1)
        await session.stop()
    }

    @Test func aQuestionIsAnsweredFromTheWindow() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        pretend.lines = ["Harbor Guide", "Fridays 9 to 6"]
        await session.start(.typing)
        await enter("when does it close", session)
        #expect(await wait { pretend.answers.last == "Harbor Guide: At six on Fridays. (whole)" })
        // First that it is reading, then the words as they come. Nothing is pressed for it.
        #expect(pretend.answers == ["Harbor Guide: ", "Harbor Guide: At six", "Harbor Guide: At six on Fridays. (whole)"] && pretend.done.isEmpty)
        #expect(model.asked == ["when does it close | Harbor Guide | Harbor Guide / Fridays 9 to 6"])
        // Where it comes from is only known at the end.
        #expect(pretend.sources == [.open, .spot(Spot([.init("Fridays 9 to 6", box: Box(x: 0, y: 20, width: 300, height: 16))], others: [Box(x: 0, y: 0, width: 300, height: 16)]))])
        // And then it is ready for the next one.
        await enter("and on Mondays", session)
        #expect(await wait { model.asked.count == 2 })
        await session.stop()
    }

    @Test func aPageOnlyHasABarUntilTheFirstWords() async throws {
        let pretend = Pretend(), (session, model) = answering(pretend)
        pretend.lines = ["Fridays 9 to 6"]
        (model.isReading, model.isHeld) = (true, true)
        await session.start(.typing)
        await enter("when does it close", session)
        #expect(await wait { model.asked.count == 1 && pretend.reasons.last == .answer })
        model.progress(.reading(.answer, left: 960, tokens: 160, seconds: 1))
        #expect(await wait { (pretend.seconds ?? 0) >= 6 })
        #expect(try #require(pretend.seconds) < 8)
        model.isReading = false
        #expect(await wait { pretend.answers.count == 2 })
        #expect(pretend.reasons.last == .some(nil))
        model.progress(.reading(.answer, left: 0))
        model.isHeld = false
        #expect(await wait { pretend.answers.count == 3 })
        #expect(pretend.reasons.last == .some(nil))
        await session.stop()
    }

    @Test func escStopsAnAnswer() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        pretend.lines = ["Fridays 9 to 6"]
        model.isHeld = true
        await session.start(.typing)
        await enter("when does it close", session)
        #expect(await wait { pretend.answers.count == 2 })
        await session.stop()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.drops == 1 && pretend.answers.last == "Harbor Guide: At six" && pretend.troubles.isEmpty)
    }

    @Test func aWindowWithoutAnyTextHasNoAnswers() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        await session.start(.typing)
        await enter("when does it close", session)
        #expect(await wait { pretend.troubles == [.cannotAnswer] })
        #expect(pretend.answers.isEmpty && model.asked.isEmpty)
        await session.stop()
    }

    /// Nobody sees half of an "It doesn't say", and with that comes a way to look it up. When they want to hear in short what it says here, there is none.
    @Test func whatTheWindowDoesNotSayCanBeLookedUp() async {
        for (said, end) in [("when does it close", ", look up when does it close"), ("summarize this", ""), ("when does she close it", "")] {
            let pretend = Pretend(), (session, model) = answering(pretend)
            (pretend.lines, model.needs) = (["Harbor Guide", "It closes early"], "9 to 6")
            await session.start(.typing)
            await enter(said, session)
            #expect(await wait { pretend.answers.count == 2 })
            #expect(pretend.answers == ["Harbor Guide: ", "Harbor Guide: It doesn't say. (whole)\(end)"] && model.asked.count == 1)
            #expect(pretend.sources == [said == "summarize this" ? .all : .open, .all])
            await session.stop()
        }
    }

    /// "What about Friday" needs the question before it, and only there is no way to look it up. After anything else but an answer there is none.
    @Test func theNextQuestionKnowsTheOneBefore() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        pretend.lines = ["Harbor Guide", "It closes on Fridays, 9 to 6"]
        await session.start(.typing)
        await enter("when does it close", session)
        #expect(await wait { pretend.answers.count { $0.contains("(whole)") } == 1 })
        model.needs = "Monday"
        await enter("what about Monday", session)
        #expect(await wait { pretend.answers.count { $0.contains("(whole)") } == 2 })
        #expect(model.asked.last?.hasSuffix("9 to 6 | when does it close -> At six on Fridays.") == true && pretend.answers.last == "Harbor Guide: It doesn't say. (whole)", "\(model.asked) \(pretend.answers)")
        model.picks = .press(1)
        await enter("put this away", session)
        #expect(await wait { pretend.done == [.press(1)] })
        (model.picks, model.needs) = (nil, "")
        await enter("when does it close", session)
        #expect(await wait { pretend.answers.count { $0.contains("(whole)") } == 3 })
        #expect(model.asked.last == "when does it close | Harbor Guide | Harbor Guide / It closes on Fridays, 9 to 6", "\(model.asked)")
        await session.stop()
    }

    /// What it would press is only pressed when the window doesn't say it, and nobody hears of the looking.
    @Test func theWindowIsReadBeforeAnythingIsPressed() async {
        for (lines, isHere, isAsked) in [(["Harbor Guide", "It closes on Fridays, 9 to 6"], true, true), (["Harbor Guide", "It closes early"], false, true), (["Harbor Guide"], false, false), (nil, false, false)] {
            let pretend = Pretend(), (session, model) = answering(pretend)
            (pretend.lines, model.needs, model.picks) = (lines, "9 to 6", .press(1))
            await session.start(.typing)
            await enter("when does it close", session)
            #expect(await wait { isHere ? pretend.answers.count == 3 : !pretend.done.isEmpty })
            #expect(pretend.answers == (isHere ? ["Harbor Guide: ", "Harbor Guide: At six", "Harbor Guide: At six on Fridays. (whole)"] : []) && pretend.done == (isHere ? [] : [.press(1)]), "\(lines ?? []): \(pretend.done) \(pretend.troubles)")
            #expect(model.asked.count == (isAsked ? 1 : 0) && pretend.troubles.isEmpty, "\(lines ?? [])")
            await session.stop()
        }
    }

    /// There is no letter in "$4.", and "It doesn't." begins like the answer that says nothing.
    @Test(arguments: [("what does a bicycle cost", "$4."), ("when does it start", "10:30."), ("does a bicycle need a seat", "It doesn't.")]) func theShortestAnswersAreAnswersToo(_ said: String, _ says: String) async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        (pretend.lines, model.says, model.picks) = (["Harbor Guide", "It starts at 10:30", "A bicycle costs $4 and doesn't need a seat"], says, .press(1))
        await session.start(.typing)
        await enter(said, session)
        #expect(await wait { !pretend.done.isEmpty || pretend.answers.last?.contains("(whole)") ?? false })
        #expect(pretend.answers.last == "Harbor Guide: \(says) (whole)" && pretend.done.isEmpty && pretend.sources.last != .all, "\(pretend.answers) \(pretend.done) \(pretend.sources)")
        #expect(pretend.answers.first == "Harbor Guide: ", "Without a beginning there is no card for it.")
        await session.stop()
    }

    /// They have closed the card and ask the same again, at once or much later. It may be another day by then, so what it said before doesn't count any more.
    @Test func whoAsksTheSameAgainGetsAnAnswerAgain() async {
        for (remembersFor, stops) in [(Duration.zero, true), (.seconds(120), false)] {
            let pretend = Pretend(), (session, model) = answering(pretend, remembersFor: remembersFor)
            pretend.lines = ["Harbor Guide", "It closes on Fridays, 9 to 6"]
            for n in 1...4 {
                if stops || n == 1 { await session.start(.typing) }
                await enter("when does it close", session)
                #expect(await wait { pretend.answers.count { $0.contains("(whole)") } == n })
                #expect(model.asked.count == n && pretend.answers.count == 3 * n && pretend.answers.suffix(3).first == "Harbor Guide: ", "\(remembersFor), \(n): \(pretend.answers)")
                if stops { await session.stop() }
            }
            await session.stop()
        }
    }

    @Test func aQuestionAboutNothingHereCanBeLookedUpBeforeTheModelIsReady() async {
        let pretend = Pretend(), (session, model) = answering(pretend), said = "Is the aquarium open?"
        pretend.screen.isPartial = true
        (pretend.lines, model.isLoading) = (["Morning tides"], true)
        await session.start(.typing)
        await enter(said, session)
        #expect(await wait { pretend.answers.last?.hasSuffix(", look up \(said)") == true }, "\(pretend.answers)")
        #expect(pretend.done.isEmpty && model.asked.isEmpty)
        pretend.screen.isPartial = false
        pretend.lines = ["Aquarium opening hours", "Fridays 9 to 6"]
        model.isLoading = false
        await session.lookUp(said, andLeaves: false)
        #expect(await wait { pretend.answers.last?.hasSuffix("At six on Fridays. (whole)") == true })
        #expect(pretend.done == [.go(.web(said))] && model.asked.count == 1)
        await session.stop()
    }

    @Test func aQuestionAboutSomethingHereStillGetsAChoiceOfSteps() async {
        for said in ["Where is my reservation?", "Is the archive open?", "Is the harbor open?", "Is it open?"] {
            let pretend = Pretend(), (session, model) = answering(pretend)
            (pretend.lines, model.picks, model.needs) = (["Morning tides"], .press(1), "Not here")
            await session.start(.typing)
            await enter(said, session)
            #expect(await wait { !pretend.done.isEmpty || !pretend.answers.isEmpty })
            #expect(pretend.done == [.press(1)] && pretend.answers.isEmpty, "\(said) \(pretend.answers)")
            await session.stop()
        }
    }

    /// The button starts everything by itself, also when nothing was going on. A page with results comes in pieces, and the first one may not have it yet.
    @Test func whatTheyWantLookedUpIsAnsweredFromTheWeb() async {
        for (isFound, leaves) in [(true, true), (false, false)] {
            let pretend = Pretend(), (session, model) = answering(pretend), said = "when does it close"
            (pretend.lines, model.needs, model.isHeld) = (["Results", "All about closing"], "9 to 6", true)
            await session.start(.typing, as: 7)
            await session.lookUp(said, andLeaves: leaves)
            #expect(await wait { model.asked.count == 1 })
            #expect(pretend.done == [.go(.web(said))] && pretend.questions.isEmpty)
            if isFound { pretend.lines = ["Results", "All about closing", "It closes on Fridays, 9 to 6"] }
            model.isHeld = false
            #expect(await wait { pretend.answers.last?.contains("(whole)") ?? false })
            // It has just been looked up, so there is no button for that.
            #expect(pretend.answers.last == (isFound ? "Harbor Guide: At six on Fridays. (whole)" : "Harbor Guide: It doesn't say. (whole)") && model.asked.count == (isFound ? 2 : 1), "\(pretend.answers)")
            #expect(await wait { pretend.ended == (leaves ? [7] : []) })
            await session.stop()
        }
    }

    /// The button belongs to the question on the card. The answer to a newer one that is still being written doesn't come up any more.
    @Test func theButtonEndsAnAnswerThatIsStillBeingWritten() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        (pretend.lines, model.isHeld) = (["Harbor Guide", "It closes on Fridays, 9 to 6"], true)
        await session.start(.typing)
        await enter("when does it close", session)
        #expect(await wait { model.asked.count == 1 })
        await session.lookUp("who runs it", andLeaves: false)
        #expect(await wait { model.asked.count == 2 })
        model.isHeld = false
        #expect(await wait { pretend.answers.last?.contains("(whole)") ?? false })
        #expect(pretend.done == [.go(.web("who runs it"))] && model.asked.last?.hasPrefix("who runs it") == true && pretend.answers.count { $0.contains("(whole)") } == 1)
        await session.stop()
    }

    @Test func theOrbWorksOnlyWhileSomebodyWaits() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        (model.isLoading, model.picks) = (true, .press(3))
        await session.start(.typing)
        await session.type("get this on its way")
        try? await Task.sleep(for: .milliseconds(100))
        #expect(pretend.working.withLock { $0.isEmpty })
        await session.enter()
        #expect(await wait { pretend.working.withLock { $0 == [true] } })
        model.isLoading = false
        #expect(await wait { !pretend.questions.isEmpty })
        #expect(pretend.working.withLock { $0 == [true, false] })
        await session.stop()
        await session.start(.typing)
        await enter("archive", session)
        #expect(await wait { pretend.done == [.press(1)] })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(pretend.working.withLock { $0 == [true, false] })
        await session.stop()
    }

    /// Somebody asks something and starts anew before the answer is there. It doesn't come up on top of the new request.
    @Test func aNewStartEndsAnAnswerThatIsStillBeingWritten() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        (pretend.lines, model.isHeld) = (["Harbor Guide", "It closes on Fridays, 9 to 6"], true)
        await session.start(.typing)
        await enter("when does it close", session)
        #expect(await wait { model.asked.count == 1 })
        await session.start(.typing)
        #expect(model.drops == 1)
        await session.stop()
    }

    /// Right after an update the model reads its instructions afresh, and that takes longer than anybody keeps quiet. What they have asked for still gets its answer.
    @Test func nobodysTimeRunsOutWhileTheModelGetsReady() async {
        let pretend = Pretend(), (session, model) = answering(pretend, endsAfter: .milliseconds(500))
        (pretend.lines, model.isLoading) = (["Harbor Guide", "It closes on Fridays, 9 to 6"], true)
        await session.start(.typing)
        await enter("when does it close", session)
        try? await Task.sleep(for: .milliseconds(1300))
        #expect(pretend.ended.isEmpty && pretend.answers.isEmpty, "\(pretend.ended) \(pretend.answers) \(model.asked)")
        model.isLoading = false
        #expect(await wait { pretend.answers.last == "Harbor Guide: At six on Fridays. (whole)" }, "\(pretend.answers)")
        // Afterwards it ends by itself like always, and also while it loads when nobody wants anything.
        #expect(await wait { pretend.ended == [0] })
        model.isLoading = true
        await session.start(.typing, as: 1)
        #expect(await wait { pretend.ended == [0, 1] })
    }

    /// The model may get ready right before their time is up. Then there is still enough of it left for the answer.
    @Test func theirTimeStartsAfreshOnceTheModelIsReady() async {
        let pretend = Pretend(), (session, model) = answering(pretend, endsAfter: .seconds(2))
        (pretend.lines, model.isLoading, model.isHeld) = (["Harbor Guide", "It closes on Fridays, 9 to 6"], true, true)
        await session.start(.typing)
        await enter("when does it close", session)
        try? await Task.sleep(for: .milliseconds(1200))
        model.isLoading = false
        try? await Task.sleep(for: .milliseconds(1300))
        #expect(pretend.ended.isEmpty)
        model.isHeld = false
        #expect(await wait { pretend.answers.last == "Harbor Guide: At six on Fridays. (whole)" }, "\(pretend.answers)")
        #expect(await wait { pretend.ended == [0] })
    }

    /// Finding a password can take minutes. What somebody says or types meanwhile doesn't shorten that, and afterwards everything is as before.
    @Test func nobodyIsHurriedWhileTheySignIn() async {
        let pretend = Pretend(), (session, model) = answering(pretend)
        (model.picks, pretend.isHeld) = (.go(.web("Larkspur")), true)
        await session.start(.typing)
        #expect(await session.patience == Session.idleFor)
        await enter("open my Larkspur and show me the invoices", session)
        #expect(await wait { pretend.waiting == 1 })
        pretend.screen = Screen(version: 2, app: "Safari", bundle: "safari", windowID: 2, controls: [Control(id: 9, kind: .field, name: "Password", isSecret: true)])
        pretend.screen.address = "https://login.larkspur.com/in"
        pretend.isHeld = false
        #expect(await wait { pretend.troubles == [.signIn] && pretend.turns == [true] } && pretend.sites == ["larkspur.com"])
        await session.type("where did I put that")
        #expect(await wait { pretend.turns == [true, false] })
        #expect(await session.patience == Session.signsInWithin)
        await session.stop()
        #expect(await session.patience == Session.idleFor)
    }

    private func session(_ pretend: Pretend, log: URL? = nil, sureWithin: Duration = .seconds(10), remembersFor: Duration = .seconds(120)) -> Session {
        let nowhere = URL(filePath: "/nowhere")
        return Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend, log: log, sureWithin: sureWithin, remembersFor: remembersFor, stepAside: { _ in await pretend.stepAside() }, tell: { pretend.hear($0) })
    }

    private func enter(_ text: String, _ session: Session) async {
        await session.type(text)
        await session.enter()
    }

    /// Waits until it is true, but never for long.
    private func wait(_ isTrue: () -> Bool) async -> Bool {
        for _ in 0..<2000 where !isTrue() { try? await Task.sleep(for: .milliseconds(2)) }
        return isTrue()
    }

    @Test func theMarkComesBeforeTheWordsGoAndLeavesOnlyTheTimeInTheLog() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let pretend = Pretend(), session = session(pretend, log: file)
        await session.start(.typing, alone: true)
        await enter("archive", session)
        #expect(await wait { !pretend.done.isEmpty && pretend.heard.withLock { $0.line.isEmpty } })
        await session.stop()
        #expect(pretend.completed.withLock { $0 == ["archive"] })
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { $0.contains("all done") }
        #expect(lines.count == 1 && lines.first?.hasSuffix("all done") == true)
        #expect(!lines.contains { $0.contains("archive") })
        #expect(Session.lastLook == .seconds(1.6))
    }

    @Test func aStepThatWaitsWhenSomebodyPressesEscIsNeverDone() async {
        let pretend = Pretend(), session = session(pretend)
        pretend.isHeld = true
        await session.start(.typing)
        await enter("archive", session)
        #expect(await wait { pretend.waiting == 1 })
        await session.stop()
        // They start again right away, before the old step has got any further.
        await session.start(.typing)
        await enter("reply", session)
        #expect(await wait { pretend.waiting == 2 })
        pretend.isHeld = false
        #expect(await wait { !pretend.done.isEmpty })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(pretend.done == [.press(2)] && pretend.runs == [2])
        await session.stop()
    }

    @Test func nobodyIsTooLateWhileTheyHoldTheShortcut() async {
        for _ in 0..<5 {
            let pretend = Pretend(), session = session(pretend, sureWithin: .seconds(2))
            await session.start(.typing)
            await enter("send", session)
            #expect(await wait { !pretend.questions.isEmpty })
            await session.hold(true)
            // On a busy Mac the test itself can be too late. That says nothing about the app.
            guard pretend.sinceAsked < .seconds(1) else {
                await session.stop()
                continue
            }
            try? await Task.sleep(for: .seconds(2.4))
            #expect(pretend.gone == 0)
            await session.hold(false)
            #expect(await wait { pretend.gone == 1 } && pretend.done.isEmpty)
            return await session.stop()
        }
        Issue.record("This Mac was too busy five times in a row.")
    }

    /// When one ends by itself in the moment the next one starts, nobody may take that for the end of the new one.
    @Test func saysWhichOneIsOver() async {
        let pretend = Pretend(), session = session(pretend)
        await session.start(.typing, as: 1)
        await session.stop()
        await session.start(.typing, as: 2)
        await session.start(.typing, as: 3)
        await session.stop()
        await session.stop()
        #expect(pretend.ended == [1, 3])
    }

    @Test func theNextCleanRequestIsShownEvenWhenTheAppRemembers() async {
        for remembersFor in [Duration.seconds(120), .zero] {
            let file = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString).txt")
            defer { try? FileManager.default.removeItem(at: file) }
            func text() -> String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
            let pretend = Pretend(), session = session(pretend, log: file, remembersFor: remembersFor)
            pretend.screen.controls.append(Control(id: 4, kind: .field, name: "Password", isSecret: true))
            await session.start(.typing)
            await enter("reply", session)
            #expect(await wait { pretend.done.count == 1 && text().contains("  over") })
            await session.stop()
            pretend.screen = Pretend.screen
            await session.start(.typing)
            await session.take(.brain(.screen(pretend.screen, after: nil)))
            await enter("archive", session)
            #expect(await wait { pretend.done.count == 2 })
            await session.stop()
            #expect(!text().contains("typed \"reply\"") && text().contains("typed 1 words") && text().contains("typed \"archive\""))
        }
    }

    /// Somebody turns the log on while they use it. Nobody knows what was on the screen before.
    @Test func aLogThatBeginsInTheMiddleHasNoWords() async {
        let file = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let pretend = Pretend(), session = session(pretend)
        await session.start(.typing)
        await session.write(to: file)
        await enter("archive", session)
        #expect(await wait { pretend.done.count == 1 })
        await session.stop()
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        #expect(text.contains("typed 1 words") && !text.contains("typed \"archive\""))
    }

    /// So that somebody can report what went wrong. Nothing is written into a file for that.
    @Test func whatTheyWantedLastStaysInMemory() async throws {
        let pretend = Pretend(), session = session(pretend)
        await session.start(.typing)
        await enter("reply", session)
        #expect(await wait { pretend.done.count == 1 })
        await enter("archive", session)
        #expect(await wait { pretend.done.count == 2 })
        // It asks about this one, and they stop it instead.
        await enter("send", session)
        #expect(await wait { !pretend.questions.isEmpty })
        await session.stop()
        let recent = await session.recent
        try #require(recent.map(\.title) == ["send", "archive", "reply"])
        // There is no model here, and it says so as well.
        #expect(recent.map { Report(about: $0).happened.replacing("\n- said: no model", with: "") } == ["In Mail:\n- asked if this is all right: pressed \"Send\"\n- was stopped before it was done", "In Mail:\n- pressed \"Archive\"", "In Mail:\n- pressed \"Reply\""])
        // Being there without saying anything takes nobody's place.
        await session.start(.typing)
        await session.stop()
        #expect(await session.recent.map(\.title) == ["send", "archive", "reply"])
    }

    /// Whoever holds Command may be selecting something else, so what is selected only counts once the key is up.
    @Test func whatTheySaidYesToIsCheckedAfterTheKeysAreUp() async {
        let pretend = Pretend(), session = session(pretend)
        await session.start(.typing)
        await enter("send", session)
        #expect(await wait { !pretend.questions.isEmpty })
        await session.answer(0, to: pretend.questions[0])
        #expect(await wait { !pretend.done.isEmpty })
        #expect(pretend.order.suffix(3) == ["keys", "look", "step"])
        await session.stop()
    }

    @Test func theLastLookCanFindAnotherRowUnderTheSameNumber() async throws {
        let pretend = Pretend(), session = session(pretend)
        var page = Pretend.screen
        var row = Control(id: 4, kind: .row, name: "Tovi")
        row.isChosen = true
        page.controls.append(row)
        pretend.screen = page
        await session.start(.typing)
        await enter("send", session)
        let asked = await wait { !pretend.questions.isEmpty }
        try #require(asked)
        page.controls[3].name = "Kelo"
        pretend.screen = page
        await session.answer(0, to: pretend.questions[0])
        let acted = await wait { !pretend.done.isEmpty || pretend.questions.count > 1 || !pretend.troubles.isEmpty }
        await session.stop()
        #expect(acted && pretend.done.isEmpty)
    }

    /// The card can change in the moment between seeing it and clicking on it.
    @Test func aClickOnlyAnswersTheQuestionThatIsOpen() async {
        let pretend = Pretend(), session = session(pretend)
        await session.start(.typing)
        await enter("send", session)
        #expect(await wait { !pretend.questions.isEmpty })
        let other = Question.which([Option("Archive", .press(1), sure: 0.5), Option("Reply", .press(2), sure: 0.4)])
        await session.answer(0, to: other)
        await session.answer(nil, to: other)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(pretend.done.isEmpty)
        await session.answer(0, to: pretend.questions[0])
        #expect(await wait { pretend.done == [.press(3)] })
        await session.stop()
    }

    /// Somebody presses the shortcut and at once again. The microphone must not open after it was closed, because then nothing would show that it is on.
    @Test func nothingIsHeardAfterAStop() async {
        let pretend = Pretend()
        var all: [(Session, AsyncStream<[Float]>.Continuation)] = []
        for _ in 0..<100 {
            let session = session(pretend), (sound, play) = AsyncStream<[Float]>.makeStream()
            await session.start(.talking, sound: sound)
            await session.stop()
            all.append((session, play))
        }
        try? await Task.sleep(for: .milliseconds(200))
        for (_, play) in all { play.yield([Float](repeating: 0.5, count: 1600)) }
        try? await Task.sleep(for: .milliseconds(200))
        #expect(pretend.loudest == 0)
    }

    /// The ears send a zero when they have closed the microphone.
    @Test func theMicrophoneClosesBeforeTheSessionEnds() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), order = Mutex<[String]>([])
        let session = Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend) { news in
            if case .level(let level) = news { order.withLock { $0.append(level == 0 ? "closed" : "sound") } }
            if case .ended = news { order.withLock { $0.append("ended") } }
        }
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.talking, alone: true, sound: sound)
        play.yield([Float](repeating: 0.5, count: 1600))
        #expect(await wait { order.withLock { $0.last == "sound" } })
        await session.stop()
        #expect(await wait { order.withLock { $0.count == 4 } })
        #expect(order.withLock { $0 == ["closed", "sound", "closed", "ended"] })
        play.finish()
    }

    @Test(arguments: [false, true]) func theFourTimesForSoundCountFromTheSameStart(byKey: Bool) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let session = session(Pretend(), log: file)
        func listen(_ session: isolated Session) {
            let start = ContinuousClock.now
            session.start(.talking, sound: AsyncStream { $0.finish() }, pressed: byKey ? start - .milliseconds(120) : nil)
            session.take(.closed(1, since: start))
            // The headset took over before the first device gave any sound.
            session.take(.started(asked: start + .milliseconds(50), at: start + .milliseconds(200)))
            for _ in 0..<2 {
                session.take(.started(asked: start + .milliseconds(300), at: start + .milliseconds(400)))
                session.take(.open(true, start + .milliseconds(830)))
                session.take(.open(false, start + .seconds(1)))
            }
            session.take(.firstHearing(0.31))
        }
        await listen(session)
        await session.stop()
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        let sound = lines.filter { $0.contains("first sound") }
        let expected = byKey ? "first sound after 0.95 s, began after 0.12 s, asked after 0.17 s, started after 0.52 s"
                             : "first sound after 0.83 s, began after 0.00 s, asked after 0.05 s, started after 0.40 s"
        #expect(sound.count == 1 && sound[0].hasSuffix(expected))
        #expect(lines.contains { $0.hasSuffix("first hearing took 0.31 s") })
    }

    @Test(arguments: [false, true]) func onlyTheKindOfSilentMicrophoneGoesInTheLog(tookOver: Bool) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: file) }
        let session = session(Pretend(), log: file)
        await session.start(.talking, sound: AsyncStream { $0.finish() })
        await session.take(.silent(.bluetooth, after: 0.65, builtIn: tookOver))
        await session.stop()
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { $0.contains("microphone silent") }
        let outcome = tookOver ? "built-in took over" : "no takeover"
        let matches = lines.count == 1 && lines[0].hasSuffix("bluetooth microphone silent for 0.65 s, \(outcome)")
        #expect(matches)
    }

    @Test func theLoadingEstimateUsesTheAppsJustListed() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), calls = Mutex(0), first = Mutex<Int?>(nil)
        let session = Session(speech: nowhere, model: nowhere, saved: nowhere, eyes: pretend, hands: pretend, apps: {
            calls.withLock { $0 += 1 }
            return ["Gallery"]
        }) { news in
            if case .loading = news { first.withLock { if $0 == nil { $0 = calls.withLock(\.self) } } }
        }
        await session.start(.typing)
        await session.stop()
        #expect(first.withLock(\.self) == 1)
    }

    @Test func soundDoesNotWaitForTheListOfApps() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), arrived = DispatchGroup()
        arrived.enter()
        let session = Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend, apps: {
            #expect(arrived.wait(timeout: .now() + 2) == .success)
            return []
        }) { news in
            if case .level(let level) = news, level > 0 { arrived.leave() }
        }
        let sound = AsyncStream<[Float]> { play in
            play.yield([Float](repeating: 0.2, count: 1600))
            play.finish()
        }
        await session.start(.talking, sound: sound)
        await session.stop()
    }

    @Test func listeningShowsAtTheFirstSoundEvenWhileListingApps() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), listening = DispatchGroup()
        listening.enter()
        let session = Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend, apps: {
            #expect(listening.wait(timeout: .now() + 2) == .success)
            return []
        }) { news in
            if case .listening(true) = news { listening.leave() }
        }
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        play.yield([Float](repeating: 0, count: 160))
        await session.start(.talking, sound: sound)
        await session.stop()
        play.finish()
    }

    @Test func anotherStartWaitsForItsOwnFirstSound() async {
        let pretend = Pretend(), session = session(pretend)
        let (old, first) = AsyncStream<[Float]>.makeStream(), (new, second) = AsyncStream<[Float]>.makeStream()
        await session.start(.talking, as: 1, alone: true, sound: old)
        first.yield([Float](repeating: 0, count: 160))
        #expect(await wait { pretend.isListening })
        await session.start(.talking, as: 2, alone: true, sound: new)
        #expect(!pretend.isListening)
        first.yield([Float](repeating: 0.5, count: 1600))
        first.finish()
        second.yield([Float](repeating: 0, count: 160))
        #expect(await wait { pretend.isListening })
        #expect(pretend.loudest == 0)
        await session.stop()
        second.finish()
    }

    @Test func lettingGoBeforeSoundEndsTheSpeechWait() async {
        let pretend = Pretend(), session = session(pretend)
        func release(_ session: isolated Session) {
            session.start(.talking, alone: true, sound: AsyncStream { $0.finish() })
            #expect(pretend.reasons.last == .speech(afterUpdate: false))
            session.take(.closed(1, since: .now))
            session.take(.ears(.letGo))
            #expect(pretend.reasons.last == .some(nil))
        }
        await release(session)
        await session.stop()
    }

    /// A headset can take two seconds to give its first sound, and nobody hears what is said before that.
    @Test func itListensFromTheFirstSoundOn() async {
        let pretend = Pretend(), session = session(pretend), (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.talking, sound: sound)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!pretend.isListening)
        play.yield([Float](repeating: 0, count: 160))
        #expect(await wait { pretend.isListening })
        // They put on another one, and it takes a while again.
        play.yield([])
        #expect(await wait { !pretend.isListening })
        play.yield([Float](repeating: 0, count: 160))
        #expect(await wait { pretend.isListening })
        await session.start(.typing)
        #expect(!pretend.isListening)
        await session.stop()
    }

    @Test func evenAHeldNoEndsTheWaitForTyping() async {
        let pretend = Pretend(), session = session(pretend), spoke = Mutex(false)
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.talking, alone: true, sound: sound) { _ in spoke.withLock { $0 = true } }
        await session.take(.brain(.heard([], at: 0.2)))
        #expect(spoke.withLock { !$0 })
        // The speech model finished loading after all three words.
        await session.take(.brain(.heard([Word("archive", 0.2, 0.5), Word("this", 0.5, 0.7), Word("no", 0.7, 0.9)], at: 1)))
        #expect(spoke.withLock { $0 })
        await session.stop()
        play.finish()
    }

    /// The key went down while the card was still visible, but the session ended before the order arrived.
    @Test func holdingAgainCannotReopenAnEndedSession() async {
        let pretend = Pretend(), (session, _) = answering(pretend, endsAfter: .milliseconds(300))
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.typing, as: 1, alone: true)
        await enter("send", session)
        #expect(await wait { !pretend.questions.isEmpty })
        #expect(await wait { pretend.ended == [1] })
        await session.listenAgain(1, sound: sound)
        await session.stop()
        #expect(pretend.ended == [1])
        play.finish()
    }

    /// A failure already on the way from the old microphone can arrive before the notice that it closed.
    @Test func aLateMicrophoneFailureBelongsToTheOldTurn() async {
        let pretend = Pretend(), session = session(pretend)
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        func startAgain(_ session: isolated Session) {
            session.start(.talking, as: 2, alone: true, sound: sound)
            session.take(.trouble(.micBusy))
        }
        await startAgain(session)
        #expect(!pretend.troubles.contains(.micBusy))
        await session.stop()
        play.finish()
    }

    /// The picker has gone to sleep since the last request. The ears are ready as soon as they say so.
    @Test func wakingThePickerDoesNotKeepThemFromSpeaking() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), waiting = Mutex<[Bool]>([])
        let session = Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend) { news in
            if case .loading(let speech, true) = news { waiting.withLock { $0.append(speech) } }
            pretend.hear(news)
        }
        func start(_ session: isolated Session) {
            session.start(.talking, sound: AsyncStream { $0.finish() })
            #expect(pretend.reasons.last == .speech(afterUpdate: false))
            session.take(.picker(.loading))
            session.take(.earsAreReady)
            #expect(pretend.reasons.last == .some(nil))
            session.start(.typing)
            #expect(waiting.withLock { $0 == [true, true, false, false] })
        }
        await start(session)
        await session.stop()
    }

    @Test func aFailedSpeechLoadStopsTurningTheOrb() async {
        let pretend = Pretend(), nowhere = URL(filePath: "/nowhere"), loading = Mutex<[Bool]>([])
        let session = Session(speech: nowhere, model: nowhere, eyes: pretend, hands: pretend) { item in
            if case .loading(let speech, let picking) = item { loading.withLock { $0.append(speech || picking) } }
            pretend.hear(item)
        }
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.talking, alone: true, sound: sound)
        #expect(await wait { pretend.troubles.contains(.noModel) })
        #expect(loading.withLock { $0.first == true && $0.last == false })
        await session.stop()
        play.finish()
    }

    /// A model error says nothing about whether sound is still arriving.
    @Test func aSpeechErrorCannotSayAnOpenMicrophoneIsOff() async {
        let pretend = Pretend(), session = session(pretend)
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.talking, alone: true, sound: sound)
        #expect(await wait { pretend.troubles.contains(.noModel) })
        play.yield([Float](repeating: 0, count: 160))
        #expect(await wait { pretend.isListening })
        await session.take(.trouble(.noModel))
        play.yield([Float](repeating: 0.5, count: 1600))
        #expect(await wait { pretend.loudest > 0 })
        #expect(pretend.isListening)
        await session.stop()
        play.finish()
    }

    /// They type a request and want to say the answer. Everything on the screen starts anew for that, so the card has to come up again, and it still goes away.
    @Test func theQuestionComesBackForWhoeverTalksAfterTyping() async {
        let pretend = Pretend(), session = session(pretend, sureWithin: .seconds(8)), (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.typing)
        await enter("send", session)
        #expect(await wait { !pretend.questions.isEmpty })
        await session.type("ye")
        await session.start(.talking, sound: sound)
        #expect(await wait { pretend.questions.count == 2 })
        #expect(pretend.questions.first == pretend.questions.last && pretend.gone == 0)
        var isGone = false
        for _ in 0..<4 where !isGone { isGone = await wait { pretend.gone == 1 } }
        #expect(isGone && pretend.done.isEmpty)
        await session.stop()
        play.finish()
    }

    /// Without a microphone or a speech model it hears nobody, so it must not go on as if it did.
    @Test func itEndsWhenItCannotHear() async {
        let pretend = Pretend(), session = session(pretend), (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.talking, as: 1, sound: sound)
        try? await Task.sleep(for: Session.lastWarning)
        #expect(await wait { pretend.ended == [1] })
        play.finish()
    }

    /// Nobody can say the answer any more, but the card is still there to click on.
    @Test func aQuestionStaysWhenItCannotHear() async {
        let pretend = Pretend(), session = session(pretend), (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.typing)
        await enter("send", session)
        #expect(await wait { !pretend.questions.isEmpty })
        await session.start(.talking, as: 1, sound: sound)
        await session.wake(all: false)
        try? await Task.sleep(for: Session.lastWarning + .milliseconds(200))
        #expect(pretend.ended.isEmpty && pretend.gone == 0)
        await session.answer(0, to: pretend.questions[0])
        #expect(await wait { pretend.done == [.press(3)] && pretend.ended == [1] })
        play.finish()
    }

    /// A microphone can also go away while a long text is being typed. That must not stop in the middle.
    @Test func itFinishesTheStepWhenItCannotHear() async {
        let pretend = Pretend(), session = session(pretend), (sound, play) = AsyncStream<[Float]>.makeStream()
        await session.start(.typing)
        await enter("send", session)
        #expect(await wait { !pretend.questions.isEmpty })
        await session.start(.talking, as: 1, sound: sound)
        pretend.isHeld = true
        await session.answer(0, to: pretend.questions[0])
        #expect(await wait { pretend.waiting == 1 })
        await session.wake(all: false)  // There is no speech model here, so this is how it finds out.
        try? await Task.sleep(for: Session.lastWarning + .milliseconds(200))
        pretend.isHeld = false
        #expect(await wait { pretend.done == [.press(3)] })
        #expect(await wait { pretend.ended == [1] })
        play.finish()
    }
}
