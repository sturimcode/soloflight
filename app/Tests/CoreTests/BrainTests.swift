import Testing
@testable import Core

/// Plays a person, a screen and a model, so whole conversations can be tested without any of them.
struct Scene {
    /// One answer of the model: what to do, how sure it is, and what else it could be.
    struct Answer {
        var action: Action, sure: Double, goal: Option?, others: [(Action, Double)], over: Double?
        /// `over` is how likely it finds it that nothing is left to do.
        init(_ action: Action, _ sure: Double = 0.9, goal: Option? = nil, or others: [(Action, Double)] = [], over: Double? = nil) {
            (self.action, self.sure, self.goal, self.others, self.over) = (action, sure, goal, others, over)
        }
        static func `do`(_ action: Action) -> Answer { Answer(action) }
        static let allDone = Answer(.finished)
        /// It finds nothing at all here.
        static let atALoss = Answer(.askWhich, 0.2)
    }

    var brain: Brain
    /// Where the words go that it writes, and what it chooses from when it isn't sure of that.
    var place: Place?, places: [Option] = []
    var clock = 0.0
    var words: [Word] = []
    var effects: [Brain.Effect] = [], events: [Brain.Event] = []
    /// What was really done, in order.
    var done: [Step] = []
    /// The questions that the window has the answer to, and those it was read for without anybody knowing that.
    var says: Set<String> = [], tries: [String] = []
    /// What the model says to these words: the first one before anything is done, the next after one step, and so on. After the last one it says "all done".
    var answers: [String: [Answer]]
    /// What it says when they chose something themselves and it only has to say how. By name, and without an entry it is what was offered.
    var how: [String: Action] = [:]
    /// Where it says something is that isn't here. Without an entry it is here after all.
    var elsewhere: [String: Answer] = [:]
    /// Requests with a name in them that shows nowhere here.
    var namesNothing: Set<String> = []
    /// How much speaks for something in the window, whatever it is.
    var fitsHere: [String: Double] = [:]
    /// What it says is left of a request after a step.
    var rests: [String: String] = [:]
    /// Requests of which it only says that something is left after a step.
    var hasMore: Set<String> = []
    /// What it makes of words that lean on the request before. Without an entry they are enough on their own.
    var inFull: [String: String] = [:]
    var asks: [Ask] = []
    var screens: [Screen]
    /// While this is on, steps take until `finishSteps`.
    var isSlow = false
    var waiting: [Step] = []
    /// While this is on, the model takes until `answer`.
    var isThinking = false
    /// While this is on, the screen only comes when the test sends it.
    var isSettling = false
    var outcome = Outcome.done
    /// What the app says is gray in the moment of using it.
    var refuses: [Action] = []

    /// After every step the next screen shows up. The last one stays.
    init(_ screens: [Screen], _ answers: [String: [Answer]] = [:], after old: Brain? = nil) {
        brain = Brain(apps: ["Safari", "Notes"], after: old, remembers: old != nil)
        (self.screens, self.answers) = (screens, answers)
        send(.screen(screens[0], after: nil))
    }

    func name(of action: Action) -> String {
        switch action {
        case .finished: Page.allDone
        case .takeBack: Page.takeBack
        case .key(let key): "key \(key)"
        case .open(let app): "open \(app)"
        default: action.control.flatMap(brain.screen.control)?.name ?? "\(action)"
        }
    }

    func pick(for ask: Ask) -> Pick {
        if ask.leansOn != nil, let full = inFull[ask.said] {
            var again = ask
            (again.said, again.leansOn) = (full, nil)
            var pick = pick(for: again)
            (pick.ask, pick.inFull) = (ask, full)
            return pick
        }
        let list = answers[ask.said] ?? [], found = ask.seeks ? elsewhere[ask.said] : nil
        guard found != nil || ask.done.count < list.count else { return Pick(ask, .finished, sure: 0.9, name: ask.done.isEmpty ? Page.nothing : Page.allDone) }
        let one = found ?? list[ask.done.count], all = [(one.action, one.sure)] + one.others
        if let chosen = ask.chosen { return Pick(ask, how[chosen] ?? all.first { name(of: $0.0) == chosen }!.0, sure: 0.5, name: chosen) }
        var pick = Pick(ask, one.action, sure: one.sure, name: name(of: one.action), goal: one.goal,
                        options: all.filter { $0.0.doesSomething || $0.0 == .answer && Speech.wantsToKnow(ask.said) }.map { Option(name(of: $0.0), $0.0, control: $0.0.control.flatMap(brain.screen.control), sure: $0.1) })
        (pick.place, pick.namesNothingHere) = (place, ask.done.isEmpty && namesNothing.contains(ask.said))
        pick.fitsHere = fitsHere[ask.said] ?? 0
        if !ask.done.isEmpty, let rest = rests[ask.said] {
            pick.rest = rest
            if pick.action == .finished { pick.name = Page.nothing }
        }
        if !ask.done.isEmpty { pick.nothing = hasMore.contains(ask.said) ? 0 : one.over }
        if !places.isEmpty { pick.options = places }
        return pick
    }

    /// What follows from an event waits its turn, the way it does in the app.
    mutating func send(_ event: Brain.Event) {
        events.append(event)
        guard events.count == 1 else { return }
        while let next = events.first {
            guard asks.count < 300 else { Issue.record("it asks forever"); return }
            let (new, effects) = withRoom { [brain] in
                var brain = brain
                let effects = brain.handle(next)
                return (brain, effects)
            }
            brain = new
            for effect in effects { follow(effect) }
            events.removeFirst()
        }
    }

    private mutating func follow(_ effect: Brain.Effect) {
        effects.append(effect)
        switch effect {
        case .ask(let ask):
            asks.append(ask)
            if !isThinking { send(.picked(pick(for: ask))) }
        case .perform(let step) where step.isTry && !says.contains(step.name):
            tries.append(step.name)
            if isSlow { waiting.append(step) } else { send(.acted(step.id, .failed(.cannotAnswer))) }
        case .perform(let step):
            done.append(step)
            if isSlow { waiting.append(step) } else { send(.acted(step.id, refuses.contains(step.action) ? .failed(.grayedOut) : outcome)) }
        case .settle(_, let step) where !isSettling:
            if screens.count > 1 { screens.removeFirst() }
            send(.screen(screens[0], after: step))
        default: break
        }
    }

    mutating func answer() {
        isThinking = false
        if let ask = asks.last { send(.picked(pick(for: ask))) }
    }

    mutating func finishSteps() {
        isSlow = false
        while let step = waiting.first {
            waiting.removeFirst()
            send(.acted(step.id, step.isTry && !says.contains(step.name) ? .failed(.cannotAnswer) : outcome))
        }
    }

    /// Types a line and presses Return.
    mutating func enter(_ text: String) {
        for n in text.indices { send(.typed(String(text[...n]))) }
        send(.entered)
    }

    /// Says words one by one, heard five times a second like the real thing. `gap` is the pause before them.
    mutating func say(_ text: String, gap: Double = 0.1) {
        clock += gap
        send(.quiet(0))
        for word in text.split(separator: " ") {
            words.append(Word(String(word), clock, clock + 0.25))
            clock += 0.3
            send(.heard(words, at: clock))
        }
    }

    /// The same sentence heard once more, with other words or at other times. Each word starts 0.3 s after the one before, `late` seconds late.
    mutating func hearAgain(_ text: String, from start: Double, late: Double = 0) {
        words = text.split(separator: " ").enumerated().map { Word(String($1), start + Double($0) * 0.3 + late, start + Double($0) * 0.3 + 0.25 + late) }
        send(.heard(words, at: clock))
    }

    /// Says it with the shortcut held down. The microphone starts anew for that and only hears these words, and at first none of them.
    mutating func hold(_ text: String) {
        (words, clock) = ([], max(clock, brain.now) + 1)
        for event in [Brain.Event.held(true), .heard([], at: clock)] { send(event) }
        say(text)
        for event in [Brain.Event.held(false), .quiet(1.2), .letGo] { send(event) }
    }

    mutating func pause(_ seconds: Double = 1) {
        for mark in [Gate.pause, Gate.patience, Gate.doubt, Gate.forget] where seconds >= mark {
            send(.heard(words, at: clock + mark))
            send(.quiet(mark))
        }
        clock += seconds
    }

    var actions: [Action] { done.map(\.action) }
    var completions: Int { effects.count { $0 == .allDone } }
    /// The questions about what comes after the first step.
    var ahead: [Ask] { asks.filter { $0.done.count == 1 } }
    var troubles: [Trouble] { effects.compactMap { if case .trouble(let trouble, _) = $0 { trouble } else { nil } } }
    var notes: [Trouble] { effects.compactMap { if case .note(let note) = $0 { note } else { nil } } }
    /// What each of the notes stands beside. Nil is the pill.
    var stands: [Control?] { effects.compactMap { if case .trouble(_, let control) = $0 { .some(control) } else { nil } } }
    var questions: [Question] { effects.compactMap { if case .question(let question) = $0 { question } else { nil } } }
}

extension Control {
    func with(_ change: (inout Control) -> Void) -> Control {
        var out = self
        change(&out)
        return out
    }
}

extension Screen {
    /// The same window a moment later.
    func after(_ change: (inout Screen) -> Void) -> Screen {
        var out = self
        out.version += 1
        change(&out)
        return out
    }

    subscript(id: Int) -> Control {
        get { control(id)! }
        set { if let i = controls.firstIndex(where: { $0.id == id }) { controls[i] = newValue } else if let i = commands.firstIndex(where: { $0.id == id }) { commands[i] = newValue } }
    }
}

@Suite struct BrainTests {
    static let inbox = Screen(version: 1, app: "Mail", bundle: "mail", windowID: 1, controls: [
        Control(id: 1, kind: .tab, name: "Inbox", part: .sidebar), Control(id: 2, kind: .tab, name: "Drafts", part: .sidebar), Control(id: 3, kind: .button, name: "Archive"),
        Control(id: 4, kind: .button, name: "Send"), Control(id: 5, kind: .row, name: "Nora Patel, Kitchen quote"), Control(id: 6, kind: .row, name: "Theo Lindqvist, Saturday hike"),
        Control(id: 7, kind: .checkbox, name: "Wi-Fi", value: "off"), Control(id: 8, kind: .checkbox, name: "Bluetooth", value: "off"), Control(id: 9, kind: .slider, name: "Volume", value: "50"),
    ])
    static let drafts = inbox.after { $0.controls = $0.controls.filter { $0.kind != .row } + [Control(id: 15, kind: .row, name: "Unfinished letter")] }

    // MARK: When to act

    @Test func theEndOfASentenceCanBePartOfTheSelection() {
        var page = Screen(version: 1, bundle: "notes", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Note").with { $0.isText = true }], focus: 1)
        page.text = "Lift the lid. Let the steam out."
        for request in ["Select the bit about the lid including its full stop.", "Mark the opening line, keep the full stop", "Highlight up through the first full stop"] {
            var scene = Scene([page], [request: [.init(.select("Lift the lid"), 0.88)]])
            scene.say(request)
            scene.pause(Gate.forget)
            #expect(scene.actions == [.select("Lift the lid")], "\(request) \(scene.asks.last?.said ?? "") \(scene.effects.suffix(3))")
        }
    }

    @Test func onlyAnAndLetsItActWhileTheyStillTalk() {
        var scene = Scene([Self.inbox, Self.drafts], ["go to the unsent ones": [.do(.press(2))], "go to the unsent ones and open the top one": [.do(.press(2)), .do(.double(15))]])
        scene.say("go to the unsent ones")
        #expect(scene.actions.isEmpty && scene.effects.contains(.point(Self.inbox.control(2))))
        scene.say("and")
        #expect(scene.actions == [.press(2)])
        scene.say("open the top one")
        #expect(scene.actions == [.press(2)])
        scene.pause()
        #expect(scene.actions == [.press(2), .double(15)])
    }

    @Test func whatChangesSomethingWaitsForThePause() {
        var scene = Scene([Self.inbox], ["get this one out of here": [.do(.press(3))], "get this one out of here and": [.do(.press(3))]])
        scene.say("get this one out of here and")
        #expect(scene.actions.isEmpty)
        scene.say("then")
        scene.pause(4)
        // "And then" is no end, so nothing happens until they say more or it is forgotten.
        #expect(scene.actions.isEmpty)
        scene = Scene([Self.inbox], ["get this one out of here": [.do(.press(3))]])
        scene.say("get this one out of here")
        #expect(scene.actions.isEmpty)
        scene.pause(0.3)
        #expect(scene.actions == [.press(3)])
    }

    @Test func changingSomethingNeedsABetterAnswerThanShowingSomething() {
        for (action, sure, isDone) in [(Action.press(2), 0.6, true), (.press(2), 0.5, false), (.press(3), 0.6, false), (.press(3), 0.72, true)] {
            var scene = Scene([Self.inbox], ["the thing over there": [.init(action, sure)]])
            scene.say("the thing over there")
            scene.pause(0.6)
            #expect(scene.actions == (isDone ? [action] : []) && scene.questions.count == (isDone ? 0 : 1), "\(action) \(sure)")
        }
    }

    @Test func aSentenceThatMayGoOnGetsMoreTime() {
        var scene = Scene([Self.inbox], ["play": [.do(.press(5))], "play the kitchen thing": [.do(.press(6))], "I want this": [.do(.press(5))]])
        scene.say("play")
        scene.pause(0.6)
        #expect(scene.actions.isEmpty)
        scene.say("the kitchen thing", gap: 0.3)
        scene.pause(0.3)
        #expect(scene.actions == [.press(6)])
        scene.say("I want this", gap: 1)
        scene.pause(0.3)
        #expect(scene.actions.count == 1)
        scene.pause(0.6)
        #expect(scene.actions == [.press(6), .press(5)])
    }

    @Test func dictationSurvivesAShortPause() {
        for write in [{ Action.type($0) }, { Action.set(20, $0) }] as [(String) -> Action] {
            let note = Self.inbox.after { $0.controls.append(Control(id: 20, kind: .field, name: "Note")) }
            var scene = Scene([note], ["type dear Theo": [.do(write("dear Theo"))], "type dear Theo thanks for the gift": [.do(write("dear Theo thanks for the gift"))]])
            scene.say("type dear Theo")
            scene.pause(0.45)
            #expect(scene.actions.isEmpty)
            scene.say("thanks for the gift", gap: 0)
            scene.pause()
            #expect(scene.actions == [write("dear Theo thanks for the gift")])
        }
    }

    @Test func lettingGoOfTheShortcutEndsTheRequest() {
        // "Open the first" usually goes on, but not when the person has let go of the keys.
        var scene = Scene([Self.inbox], ["open the first": [.do(.press(5))]])
        scene.say("open the first")
        scene.pause(0.6)
        #expect(scene.actions.isEmpty && !scene.brain.isAtRest)
        scene.send(.letGo)
        #expect(scene.actions == [.press(5)] && scene.brain.isAtRest)
    }

    /// The shortcut has Control and Option in it, and those make something else of every press.
    @Test func nothingIsDoneWhileTheShortcutIsHeldDown() {
        let said = "open the trip and archive it"
        var scene = Scene([Self.inbox], [said: [.do(.press(1)), .do(.press(2))]])
        scene.send(.held(true))
        scene.say(said)
        scene.pause(4)
        #expect(scene.actions.isEmpty && scene.brain.phase == .listening)
        // It is known by then what to do.
        #expect(scene.brain.likely == .press(1))
        scene.send(.letGo)
        #expect(scene.actions == [.press(1), .press(2)] && scene.brain.isAtRest)
        // It was only a short press.
        scene = Scene([Self.inbox], [said: [.do(.press(1)), .do(.press(2))]])
        scene.send(.held(true))
        scene.say(said)
        scene.pause(1)
        scene.send(.held(false))
        #expect(scene.actions == [.press(1), .press(2)])
    }

    @Test func anAnswerThatComesAfterTheySaidMoreIsNotDone() {
        var scene = Scene([Self.inbox], ["open the kitchen": [.do(.press(5))], "open the hike": [.do(.press(6))]])
        scene.say("open the")
        scene.isThinking = true
        scene.say("kitchen")
        let old = scene.pick(for: scene.asks.last!)
        scene.say("no the hike")
        scene.send(.picked(old))
        #expect(scene.effects.last == .point(Self.inbox.control(5)))
        scene.pause()
        #expect(scene.actions.isEmpty)
        scene.answer()
        #expect(scene.actions == [.press(6)])
    }

    // MARK: Several steps

    @Test func doesASecondStepOnTheNewScreen() {
        var scene = Scene([Self.inbox, Self.drafts], ["look at my drafts and open the top one": [.do(.press(2)), .do(.double(15))]])
        scene.say("look at my drafts and open the top one")
        scene.pause()
        #expect(scene.actions == [.press(2), .double(15)] && scene.brain.isAtRest)
        #expect(scene.asks.last?.done == ["pressed \"Drafts\"", "opened \"Unfinished letter\""])
    }

    /// "Open the Nora one" is done once that is open. The model isn't asked what comes next, so it can't find something in there to open as well.
    @Test func whatTheyNamedIsAllTheyWant() {
        func steps(_ said: String, _ first: Action = .double(5)) -> [Action] {
            var scene = Scene([Self.inbox, Self.drafts], [said: [.do(first), .do(.double(15))]])
            scene.say(said)
            scene.pause(4)
            return scene.actions
        }
        #expect(steps("open the Nora one please") == [.double(5)] && steps("can you show me Nora Patel's") == [.double(5)])
        // Here there may be more to do: it says so, one of the words is about something else, or the row was only selected.
        #expect(steps("open the Nora one and the letter") == [.double(5), .double(15)] && steps("open the letter from Nora") == [.double(5), .double(15)])
        #expect(steps("open the Nora one", .press(5)) == [.press(5), .double(15)])
        // Counting to it says as much as its name, as long as that is the one it opened.
        #expect(steps("open the second one", .double(6)) == [.double(6)] && steps("okay, open the last one please", .double(6)) == [.double(6)])
        #expect(steps("open the second one and the letter", .double(6)) == [.double(6), .double(15)])
        // It may have opened another one, but there is nothing to go on for after that either.
        #expect(steps("open the second one") == [.double(5)])
    }

    @Test func aSecondStepSaidAfterTheFirstWasDone() {
        var scene = Scene([Self.inbox, Self.drafts], ["and then open the top one": [.do(.double(15))]])
        scene.say("open drafts")
        scene.pause(0.3)
        #expect(scene.actions == [.press(2)] && scene.brain.isAtRest)
        scene.say("and then open the top one", gap: 0.2)
        scene.pause()
        #expect(scene.actions == [.press(2), .double(15)])
        #expect(scene.asks.last { $0.done.isEmpty }?.before == [Earlier(said: "open drafts", did: "pressed \"Drafts\"")])
    }

    @Test func workingBeginsWhenTheyFinishSpeaking() {
        var scene = Scene([Self.inbox], ["archive this": [.do(.press(3))]])
        scene.isThinking = true
        scene.say("archive this")
        #expect(!scene.brain.isWorking)
        scene.send(.held(true))
        scene.pause()
        #expect(!scene.brain.isWorking)
        scene.send(.held(false))
        #expect(scene.brain.isWorking)
        scene.send(.quiet(0))
        #expect(!scene.brain.isWorking)
        scene.send(.quiet(1))
        scene.isSlow = true
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(scene.brain.isWorking && !scene.waiting.isEmpty)
        scene.isSettling = true
        scene.finishSteps()
        #expect(!scene.brain.isWorking)
    }

    @Test func aPauseSettlesANoEvenWithoutAnotherHearing() {
        var scene = Scene([Self.inbox])
        scene.isThinking = true
        scene.say("archive this no")
        #expect(!scene.brain.isAtRest)
        scene.send(.quiet(Gate.pause))
        #expect(scene.brain.isAtRest && !scene.brain.isWorking && scene.actions.isEmpty)
    }

    @Test func aNoByItselfStillWorksAtTheFirstUsualPause() {
        let on = Self.inbox.after { $0[7].value = "on" }
        var scene = Scene([Self.inbox, on], ["flip the wireless switch": [.do(.set(7, "on"))]])
        scene.say("flip the wireless switch")
        scene.pause()
        scene.say("no", gap: 1)
        scene.send(.quiet(Gate.patience))
        #expect(scene.actions == [.set(7, "on"), .set(7, "off")])
    }

    /// A stray no can disappear on the very next hearing. Until then it must neither end the request nor let an answer to the old words through.
    @Test func aNoAtTheEndCanStillChange() {
        let said = "show the drafts and find the receipts"
        var scene = Scene([Self.inbox, Self.drafts], [said: [.do(.press(2)), .do(.double(15))]])
        scene.isThinking = true
        scene.say(said)
        scene.pause(0.6)
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        let request = scene.brain.request, next = scene.asks.last!
        scene.hearAgain(said + " but no", from: 0.1)
        #expect(!scene.brain.isAtRest && scene.brain.heard == said && scene.brain.request == request)
        scene.send(.picked(scene.pick(for: next)))
        scene.send(.screen(Self.drafts, after: nil))
        #expect(scene.actions == [.press(2)] && !scene.brain.isAtRest)
        scene.clock += 1
        scene.hearAgain(said, from: 0.1)
        scene.isThinking = false
        scene.pause()
        #expect(scene.actions == [.press(2), .double(15)] && scene.brain.isAtRest)
    }

    @Test func oneHearingCannotPutSomethingBack() {
        let on = Self.inbox.after { $0[7].value = "on" }
        var scene = Scene([Self.inbox, on], ["flip the wireless switch": [.do(.set(7, "on"))]])
        scene.say("flip the wireless switch")
        scene.pause()
        scene.clock += 1
        scene.hearAgain("no turn on the other one", from: 3)
        #expect(scene.actions == [.set(7, "on")])
        scene.clock += 0.25
        scene.hearAgain("No, turn on the other one.", from: 3)
        #expect(scene.actions == [.set(7, "on"), .set(7, "off")])
    }

    @Test func whatTheyTakeBackIsNotDone() {
        var scene = Scene([Self.inbox], ["archive this": [.do(.press(3))]])
        scene.say("archive this no wait")
        #expect(scene.brain.heard == "")
        scene.pause(4)
        #expect(scene.actions.isEmpty && scene.questions.isEmpty && scene.troubles.isEmpty && scene.asks.allSatisfy { !$0.said.contains("wait") })
        scene.say("drafts", gap: 1)
        #expect(scene.asks.last?.before == [Earlier(said: "archive this")])
        scene.pause()
        #expect(scene.actions == [.press(2)])
        // With a Return it is over at once.
        scene = Scene([Self.inbox], ["archive this": [.do(.press(3))]])
        scene.enter("archive this, no wait")
        #expect(scene.actions.isEmpty && scene.brain.isAtRest)
        scene.enter("drafts")
        #expect(scene.actions == [.press(2)])
    }

    @Test func theModelHearsWhatTheyWantAndWhatTheyTookBack() {
        var scene = Scene([Self.inbox], ["get this out of my way": [.do(.press(3))]])
        scene.say("open the kitchen one no wait get this out of my way")
        #expect(scene.brain.heard == "get this out of my way" && scene.asks.last?.before == [Earlier(said: "open the kitchen one")])
        scene.pause()
        #expect(scene.actions == [.press(3)] && scene.brain.isAtRest)
        // Two requests later that is long forgotten.
        scene.say("my kitchen", gap: 1)
        #expect(scene.asks.last?.before.contains { $0.did.isEmpty } == false)
    }

    /// What they want instead is heard while the step is still being done. When nobody can tell what they want, the model has to hear all of it.
    @Test func aCorrectionAfterAStep() {
        var scene = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5))], "open the hike": [.do(.press(5)), .do(.press(6))]])
        scene.isSlow = true
        scene.say("open the kitchen one")
        scene.pause(0.3)
        scene.say("no the hike")
        scene.finishSteps()
        scene.pause()
        #expect(scene.actions == [.press(5), .press(6)] && scene.brain.isAtRest)
        scene = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5))]])
        scene.isSlow = true
        scene.say("open the kitchen one")
        scene.pause(0.3)
        scene.say("really, no, that's fine")
        scene.finishSteps()
        #expect(scene.asks.last.map { $0.said == "open the kitchen one really, no, that's fine" && $0.done.count == 1 } == true)

        scene = Scene([Self.inbox], ["see the kitchen one": [.do(.press(5))], "see the kitchen one and open my drafts": [.do(.press(5)), .do(.press(2))]])
        scene.say("see the kitchen one and")
        #expect(scene.actions == [.press(5)])
        scene.say("open the inbox no my drafts")
        #expect(scene.brain.heard == "Open my drafts")
        #expect(scene.asks.last?.said == "see the kitchen one and open my drafts")
        scene.pause()
        #expect(scene.actions == [.press(5), .press(2)] && scene.brain.isAtRest)
    }

    @Test func whatTheySayWhileItIsBusyBelongsToTheSameRequest() {
        var scene = Scene([Self.inbox, Self.drafts], ["look at my drafts": [.do(.press(2))], "look at my drafts and open the top one": [.do(.press(2)), .do(.double(15))]])
        scene.isSlow = true
        scene.say("look at my drafts")
        scene.pause(0.3)
        scene.say("and open the top one")
        scene.finishSteps()
        #expect(scene.actions == [.press(2)])
        #expect(scene.brain.heard == "And open the top one")
        #expect(scene.asks.last?.said == "look at my drafts and open the top one")
        scene.pause()
        #expect(scene.actions == [.press(2), .double(15)])
    }

    @Test func aWholeStepIsDoneBeforeTheScreenSettles() {
        var scene = Scene([Self.inbox])
        scene.isSettling = true
        scene.hold("open my drafts")
        #expect(scene.actions == [.press(2)] && scene.completions == 1)
        scene.send(.screen(Self.drafts, after: 1))
        #expect(scene.brain.isAtRest && scene.completions == 1)
        scene.isSettling = false
        scene.enter("open my drafts")
        #expect(scene.completions == 2)
    }

    @Test func openingAnAppIsDoneAsSoonAsItHasAWindowInFront() {
        let window = Screen(version: 3, app: "Pineglass", bundle: "pineglass", windowID: 6)
        for already in [false, true] {
            var scene = Scene([already ? window : Self.inbox])
            scene.brain.apps = [window.app]
            scene.isSettling = true
            scene.enter("Open Pineglass.")
            #expect(scene.actions == [.open(app: window.app)])
            #expect(scene.completions == (already ? 1 : 0))
            if !already {
                scene.send(.screen(Self.inbox, after: nil))
                #expect(scene.completions == 0)
                scene.send(.screen(window.after { $0.windowID = 0 }, after: nil))
                #expect(scene.completions == 0)
            }
            scene.send(.screen(window.after { $0.isLoading = true }, after: nil))
            #expect(scene.completions == 1 && !scene.brain.isAtRest)
            scene.send(.screen(window, after: 1))
            #expect(scene.completions == 1 && scene.brain.isAtRest)
        }
    }

    @Test func switchingWindowsIsDoneOnlyWhenTheRightOneIsInFront() {
        let wanted = Open(app: "Pineglass", title: "Cloudreed"), go = Action.go(.window(wanted))
        let window = Screen(version: 2, app: wanted.app, window: wanted.title, windowID: 2)
        let other = window.after { $0.window = "Brook" }
        for arrives in [false, true] {
            let said = "Go to Cloudreed."
            var scene = Scene([Self.inbox], [said: [.do(go)]])
            scene.isSettling = true
            scene.enter(said)
            #expect(scene.actions == [go] && scene.completions == 0)
            scene.send(.screen(other, after: nil))
            scene.send(.screen(window.after { $0.windowID = 0 }, after: nil))
            #expect(scene.completions == 0)
            if arrives { scene.send(.screen(window, after: nil)) }
            #expect(scene.completions == (arrives ? 1 : 0))
            scene.send(.screen(arrives ? window : other, after: 1))
            #expect(scene.completions == (arrives ? 1 : 0))
        }
    }

    @Test func onlyNewWordsKeepAnArrivalFromFinishingTheRequest() {
        let window = Screen(version: 2, app: "Pineglass", bundle: "pineglass", windowID: 2)
        for more in [false, true] {
            var scene = Scene([Self.inbox])
            scene.brain.apps = [window.app]
            (scene.isThinking, scene.isSettling) = (true, true)
            scene.say("Open Pineglass.")
            scene.pause(Gate.pause)
            if more { scene.say("Scroll down.") } else { scene.hearAgain("open pineglass", from: 0.1) }
            scene.pause(Gate.pause)
            scene.send(.screen(window, after: nil))
            #expect(scene.completions == (more ? 0 : 1))
            scene.send(.screen(window, after: 1))
            if more {
                #expect(scene.actions == [.open(app: window.app), .scroll(.down)])
                scene.send(.screen(window, after: 2))
            }
            #expect(scene.brain.isAtRest && scene.completions == 1)
        }
    }

    @Test func aSearchIsDoneWhenItsResultsSettle() {
        let said = "find my cloudreed", results = Self.results("cloudreed")
        for search in [Action.go(.web("cloudreed")), .go(.files("cloudreed"))] {
            var scene = Scene([Self.inbox], [said: [.do(search)]])
            scene.isSettling = true
            scene.enter(said)
            #expect(scene.actions == [search] && scene.completions == 0)
            scene.send(.screen(results, after: nil))
            #expect(scene.completions == 0)
            scene.send(.screen(results, after: 1))
            #expect(scene.completions == 1 && scene.brain.isAtRest)
        }
    }

    @Test func aNameCanBeEnoughForTheMarkButTheModelStillGetsAsked() {
        for suffix in ["", "…", "..."] {
            let screen = Self.inbox.after { $0.controls.append(Control(id: 20, kind: .button, name: "Sort Messages" + suffix)) }
            var scene = Scene([screen], ["sort": [.do(.press(20))]])
            scene.isSettling = true
            scene.enter("sort")
            #expect(scene.actions == [.press(20)])
            #expect(scene.completions == (suffix.isEmpty ? 1 : 0))
            scene.isThinking = true
            scene.send(.screen(screen, after: 1))
            #expect(scene.ahead.count == 1 && !scene.brain.isAtRest)
            scene.answer()
            #expect(scene.brain.isAtRest && scene.completions == 1)
        }
    }

    @Test func bothPartsInOneBreathGetOneMarkAtTheEnd() {
        let line = "look at my drafts and open the top one"
        var scene = Scene([Self.inbox, Self.drafts], [line: [.do(.press(2)), .do(.double(15))]])
        scene.isSettling = true
        scene.enter(line)
        #expect(scene.completions == 0 && scene.actions == [.press(2)])
        scene.send(.screen(Self.drafts, after: 1))
        #expect(scene.completions == 0 && scene.actions == [.press(2), .double(15)])
        scene.send(.screen(Self.drafts, after: 2))
        #expect(scene.completions == 1 && scene.brain.isAtRest)
    }

    @Test func aSecondStepForTheSameWordsDoesNotMarkThemTwice() {
        let screen = Self.inbox.after { $0.controls.append(Control(id: 20, kind: .button, name: "Sort Messages")) }
        var scene = Scene([screen], ["sort": [.do(.press(20)), .do(.press(3))]])
        scene.enter("sort")
        #expect(scene.actions == [.press(20), .press(3)] && scene.brain.isAtRest)
        #expect(scene.completions == 1)
    }

    @Test func wordsAddedWhileTheScreenSettlesReplaceTheMarkedOnes() {
        let line = "Open my drafts. Open the top one."
        var scene = Scene([Self.inbox, Self.drafts], [line: [.do(.press(2)), .do(.double(15))]])
        scene.isSettling = true
        scene.say("Open my drafts.")
        scene.pause()
        #expect(scene.completions == 1)
        scene.say("Open the top one.")
        #expect(scene.brain.heard == "Open the top one.")
        scene.send(.screen(Self.drafts, after: 1))
        scene.pause()
        #expect(scene.actions == [.press(2), .double(15)] && scene.completions == 1)
        scene.hearAgain(String(line.dropLast()), from: 0.1)
        #expect(scene.brain.heard == "Open the top one")
        scene.send(.screen(Self.drafts, after: 2))
        scene.pause()
        #expect(scene.brain.isAtRest && scene.completions == 2)
    }

    @Test func moreWordsDuringAStepWaitForTheirOwnTurn() {
        let line = "Open my drafts. Open the top one."
        var scene = Scene([Self.inbox, Self.drafts], [line: [.do(.press(2)), .do(.double(15))]])
        scene.isSlow = true
        scene.say("Open my drafts.")
        scene.pause()
        scene.say("Open the top one.")
        scene.finishSteps()
        #expect(scene.actions == [.press(2)] && scene.completions == 0)
        #expect(scene.brain.heard == "Open the top one.")
        scene.isSettling = true
        scene.pause()
        #expect(scene.actions == [.press(2), .double(15)] && scene.completions == 0)
        #expect(scene.brain.heard == "Open the top one." && scene.brain.sentence == line)
        scene.send(.screen(Self.drafts, after: 2))
        #expect(scene.brain.isAtRest && scene.completions == 1)
    }

    @Test func aSearchStillHasToOpenTheSiteOrGiveTheAnswer() {
        let name = Self.site.window, web = Action.go(.web(name))
        for said in ["open my " + name, "show me " + name] {
            var scene = Scene([Self.inbox], [said: [.init(.finished, 0.5)]])
            scene.elsewhere = [said: .do(web)]
            scene.isSettling = true
            scene.enter(said)
            #expect(scene.actions == [web] && scene.completions == 0)
            scene.send(.screen(Self.results(name, [name, "Other"]), after: 1))
            #expect(scene.actions == [web, .press(60)] && scene.completions == 1)
            #expect(scene.done.map(\.isRestOfWay) == [false, true])
            scene.send(.screen(Self.site, after: 2))
            #expect(scene.completions == 1 && scene.brain.isAtRest)
        }

        var scene = Scene([Self.inbox, Self.site])
        scene.send(.lookUp("when does it open"))
        #expect(scene.actions == [.go(.web("when does it open")), .answer])
        #expect(scene.brain.isAtRest && scene.completions == 0)
    }

    @Test func failureOrStoppingAfterAStepDoesNotMeanAllDone() {
        let line = "look at my drafts and open the top one"
        for stop in [false, true] {
            var scene = Scene([Self.inbox, Self.drafts], [line: [.do(.press(2)), .do(.double(15))]])
            scene.isSlow = true
            scene.say(line)
            scene.pause()
            if stop { scene.say("stop") }
            scene.send(.acted(1, .done))
            if stop { scene.pause(2) } else { scene.send(.acted(2, .failed(.didNotWork))) }
            #expect(scene.brain.isAtRest && scene.completions == 0)
            #expect(scene.actions.count == (stop ? 1 : 2))
            #expect(scene.troubles == (stop ? [] : [.didNotWork]))
        }
    }

    @Test func onlyWhatTheyAddedShowsAfterAStep() {
        var scene = Scene([Self.inbox, Self.drafts], ["Open Chrome.": [.do(.open(app: "Chrome"))]])
        scene.isSlow = true
        scene.say("Open Chrome.")
        scene.pause()
        let request = scene.brain.request
        scene.say("make a new tab.")
        #expect(scene.brain.heard == "Open Chrome.")
        scene.isThinking = true
        scene.finishSteps()
        #expect(scene.brain.heard == "Make a new tab.")
        for first in ["Open Chrome,", "open CHROME", "Open Chrome ,"] {
            scene.hearAgain(first + " make a new tab.", from: 0.1)
            #expect(scene.brain.heard == "Make a new tab.")
        }
        #expect(scene.brain.request == request)
        for line in ["Open Chrome", "Open Chrome please", "Open Chrome, thanks.", "Open chromed tabs", "Open Safari, make a new tab.", "First open Chrome and read"] {
            scene.hearAgain(line, from: 0.1)
            #expect(scene.brain.heard == line)
        }
    }

    @Test func allTheWordsStayWhenTheySaidBothStepsAtOnce() {
        let line = "look at my drafts and open the top one"
        var scene = Scene([Self.inbox, Self.drafts], [line: [.do(.press(2)), .do(.double(15))]])
        scene.isSlow = true
        scene.say(line)
        scene.pause()
        scene.isThinking = true
        scene.finishSteps()
        #expect(scene.actions == [.press(2)] && scene.brain.heard == line)
    }

    @Test func addingWordsDoesNotHideAnUnfinishedSecondStep() {
        let line = "look at my drafts and open the top one"
        var scene = Scene([Self.inbox, Self.drafts], [line: [.do(.press(2)), .do(.double(15))]])
        scene.isSlow = true
        scene.say(line)
        scene.pause()
        scene.say("and read it")
        scene.isThinking = true
        scene.finishSteps()
        #expect(scene.actions == [.press(2)])
        #expect(scene.brain.heard.contains("open the top one and read it"))
        #expect(scene.brain.sentence == line + " and read it")
    }

    @Test func aLongerTimeIsNotANewRequest() {
        var scene = Scene([Self.inbox], ["set the alarm for 7": [.do(.press(2))]])
        scene.isSlow = true
        scene.say("set the alarm for 7")
        scene.pause()
        scene.isThinking = true
        scene.hearAgain("set the alarm for 7:30 tomorrow", from: 0.1)
        scene.finishSteps()
        #expect(scene.actions == [.press(2)])
        #expect(scene.brain.heard == "set the alarm for 7:30 tomorrow")
    }

    @Test func theLastFinishedStepSaysWhereTheNewWordsBegin() {
        let first = "look at my drafts", both = first + " and open the top one"
        var scene = Scene([Self.inbox, Self.drafts], [first: [.do(.press(2))], both: [.do(.press(2)), .do(.double(15))]])
        scene.isSlow = true
        scene.say(first)
        scene.pause()
        scene.say("and open the top one")
        scene.finishSteps()
        scene.isSlow = true
        scene.pause()
        scene.say("read it")
        scene.isThinking = true
        scene.finishSteps()
        #expect(scene.actions == [.press(2), .double(15)])
        #expect(scene.brain.heard == "Read it")
        #expect(scene.asks.last?.said == both + " read it")
    }

    /// A step fails, or what a question was about goes away, and they are in the middle of the next sentence. "And don't" must not get lost.
    @Test func aSentenceThatHasBegunWhenItFailsIsNotCutInTwo() {
        var scene = Scene([Self.inbox], ["look at my drafts": [.do(.press(2))], "archive it": [.do(.press(3))]])
        (scene.isSlow, scene.outcome) = (true, .failed(.didNotWork))
        scene.say("look at my drafts")
        scene.pause()
        scene.say("and don't")
        scene.finishSteps()
        #expect(scene.troubles == [.didNotWork])
        scene.say("archive it")
        scene.pause()
        #expect(scene.actions == [.press(2)] && !scene.asks.contains { $0.said == "archive it" })

        scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)], "archive it": [.do(.press(3))]])
        scene.say("get this email on its way")
        scene.pause()
        scene.say("no and don't", gap: 1)
        scene.send(.screen(Self.inbox.after { $0.controls.removeAll { $0.id == 4 } }, after: nil))
        #expect(!scene.brain.isAsking)
        scene.say("archive it")
        scene.pause()
        #expect(scene.actions.isEmpty && !scene.asks.contains { $0.said == "archive it" })
    }

    /// They click while they are saying something else. If only the end of it counted, "and don't archive it" would archive it.
    @Test func aClickInTheMiddleOfASentenceDoesNotCutItInTwo() {
        let yes = Brain.Event.chose(0), first = "get this email on its way"
        for (click, start, rest, last) in [(yes, "and don't", "archive it", first + " and don't archive it"), (.refused, "delete the", "kitchen one", "delete the kitchen one"),
                                           // These are answers as well, and belong to the click.
                                           (yes, "send", "it", first + " it"), (.refused, "no", "thanks", first)] {
            var scene = Scene([Self.inbox], [first: [.init(.press(4), 0.95)], "archive it": [.do(.press(3))]])
            scene.say(first)
            scene.pause(3)
            scene.say(start)
            scene.send(click)
            scene.say(rest)
            scene.pause()
            #expect(!scene.actions.contains(.press(3)) && scene.asks.last?.said == last, "\(start)")
        }
    }

    /// Whatever they said while the step was on its way is the next request then. When the keys are up already, no pause tells that it is complete.
    @Test func whatTheySaidWhileAStepFailedComesNext() {
        for isHeld in [false, true] {
            var scene = Scene([Self.inbox], ["look at my drafts": [.do(.press(2))]])
            (scene.isSlow, scene.outcome) = (true, .failed(.didNotWork))
            scene.say("look at my drafts")
            scene.pause()
            scene.say("and what about the purple one")
            if isHeld { for event in [Brain.Event.quiet(1.2), .letGo] { scene.send(event) } }
            scene.finishSteps()
            #expect(scene.asks.last?.said == "and what about the purple one" && scene.asks.last?.done == [])
            #expect(scene.troubles == [.didNotWork] && scene.brain.isAtRest == isHeld)
            #expect(scene.notes == (isHeld ? [.notUnderstood] : []))
        }
    }

    @Test func forgettingAnUnfinishedSentenceDoesNotMarkItDone() {
        var scene = Scene([Self.inbox, Self.drafts], ["go to the unsent ones": [.do(.press(2))]])
        scene.say("go to the unsent ones and")
        scene.pause(Gate.doubt)
        #expect(scene.actions == [.press(2)] && !scene.brain.isAtRest && scene.completions == 0)
        scene.send(.quiet(Gate.forget))
        #expect(scene.brain.isAtRest && scene.completions == 0)
    }

    @Test(arguments: [Action.askWhich, .takeBack, .press(2)])
    func anUnfinishedSecondStepDoesNotMarkTheRequestDone(_ next: Action) {
        let said = "look at my drafts and open one"
        var scene = Scene([Self.inbox], [said: [.do(.press(2)), .do(next)]])
        scene.enter(said)
        #expect(scene.actions == [.press(2)] && scene.ahead.last?.canTakeBack == false)
        #expect(scene.brain.isAtRest && scene.questions.isEmpty && scene.troubles.isEmpty)
        #expect(scene.completions == 0)
    }

    @Test func theSameStepAgainOnTheSameScreenIsTheEnd() {
        var scene = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5)), .do(.press(5)), .do(.press(5))]])
        scene.say("open the kitchen one")
        scene.pause()
        #expect(scene.actions == [.press(5)] && scene.brain.isAtRest && scene.troubles.isEmpty)
        #expect(scene.completions == 1)
    }

    @Test func theSameStepAgainIsFineWhenItDoesSomething() {
        let player = (0..<3).map { n in Self.inbox.after { ($0.version, $0.controls) = (n + 1, [Control(id: 1, kind: .button, name: "Next"), Control(id: 2, kind: .link, name: "Song \(n)")]) } }
        var scene = Scene(player, ["skip two songs": [.do(.press(1)), .do(.press(1))]])
        scene.say("skip two songs")
        scene.pause()
        #expect(scene.actions == [.press(1), .press(1)])
    }

    /// 100 on a calculator: the second zero is the same button in the same window, and only the text in the display is another one.
    @Test func theSameButtonTwiceIsFineWhenTheDisplayChanges() {
        let keys = [Control(id: 1, kind: .button, name: "1"), Control(id: 2, kind: .button, name: "0")]
        for (texts, wanted) in [([1, 2, 3, 4], [Action.press(1), .press(2), .press(2)]), ([1, 1, 1, 1], [.press(1), .press(2)])] {
            var scene = Scene(texts.map { text in Self.inbox.after { ($0.version, $0.controls, $0.texts) = (1, keys, text) } }, ["one hundred": [.do(.press(1)), .do(.press(2)), .do(.press(2))]])
            scene.say("one hundred")
            scene.pause()
            #expect(scene.actions == wanted && scene.brain.isAtRest && scene.troubles.isEmpty)
        }
    }

    /// What this request has written into a text, and only that.
    @Test func whatItHasWrittenIsTold() {
        let note = Screen(version: 1, bundle: "notes", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Note").with { $0.isText = true }, Control(id: 2, kind: .button, name: "Pin")], focus: 1)
        var scene = Scene([note, note.after { $0[1].value = "milk" }], ["write milk and then pin it": [.do(.type("milk")), .do(.press(2))], "and eggs": [.do(.type("eggs"))]])
        scene.enter("write milk and then pin it")
        #expect(scene.asks.map(\.wrote).first == [] && scene.asks.last?.wrote == ["milk"] && scene.asks.last?.done.count == 2)
        scene.enter("and eggs")
        #expect(scene.asks.last { $0.done.isEmpty }?.wrote == [] && scene.asks.last?.wrote == ["eggs"])
    }

    @Test func itSelectsWhatTheCommandIsForAndGoesStraightOn() {
        let files = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .row, name: "Invoice"), Control(id: 2, kind: .row, name: "Invoice (old)"), Control(id: 3, kind: .field, name: "Search")],
                           commands: [Control(id: 9, kind: .command, name: "Compress", part: .menuBar)])
        let chosen = files.after { $0[2].isChosen = true }, compress = Option("File > Compress", .press(9), control: files[9], sure: 0.8)
        var scene = Scene([files, chosen], ["zip the old one": [Scene.Answer(.press(2), 0.8, goal: compress)]])
        scene.say("zip the old one")
        scene.pause()
        #expect(scene.actions == [.press(2), .press(9)])
        // The model was asked once for both steps, and then whether that was all.
        #expect(scene.asks.last?.done.count == 2 && !scene.asks.contains { $0.done.count == 1 })

        // It wasn't selected after all, so everything is open again.
        scene = Scene([files, files.after { $0[1].isChosen = true }], ["zip the old one": [Scene.Answer(.press(2), 0.8, goal: compress)]])
        scene.say("zip the old one")
        scene.pause()
        #expect(scene.actions == [.press(2)] && scene.asks.contains { $0.done.count == 1 })

        // Sure enough to select it, but not to change a file. Now that it is selected, the model is asked again.
        let maybe = Scene.Answer(.press(2), 0.6, goal: Option("File > Compress", .press(9), control: files[9], sure: 0.6))
        scene = Scene([files, chosen], ["zip the old one": [maybe, .do(.press(9))]])
        scene.say("zip the old one")
        scene.pause()
        #expect(scene.actions == [.press(2), .press(9)] && scene.asks.contains { $0.done.count == 1 })
        // What it is for is settled by then, as long as they say nothing more and nothing else gets selected.
        #expect(scene.asks.allSatisfy { $0.ready == ($0.done.count == 1 ? .press(9) : nil) })
        scene = Scene([files, chosen], ["zip the old one": [maybe]])
        scene.enter("zip the old one")
        scene.say("no, the other one")
        #expect(scene.asks.contains { $0.ready == .press(9) } && scene.asks.last?.ready == nil && scene.asks.last?.said != "zip the old one")
        scene = Scene([files, files.after { $0[1].isChosen = true }], ["zip the old one": [maybe]])
        scene.enter("zip the old one")
        #expect(scene.asks.count > 1 && scene.asks.allSatisfy { $0.ready == nil })
    }

    /// "Rename" is gray as long as nothing is selected, and what the menus say can come later than the window.
    @Test func aCommandThatWaitedForTheSelectionIsUsedStraightAway() {
        let files = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .row, name: "Invoice"), Control(id: 2, kind: .row, name: "Receipt")], commands: [Control(id: 9, kind: .command, name: "Rename", part: .menuBar).with { $0.isEnabled = false }])
        let chosen = files.after { $0[2].isChosen = true }, rename = Option("File > Rename", .press(9), control: files[9], sure: 0.8)
        var scene = Scene([files, chosen], ["rename the receipt": [Scene.Answer(.press(2), 0.8, goal: rename)]])
        scene.enter("rename the receipt")
        #expect(scene.actions == [.press(2), .press(9)] && !scene.asks.contains { $0.done.count == 1 })

        // By then it may say what it is about.
        let named = chosen.after { ($0[9].name, $0[9].isEnabled) = ("Rename “Receipt”", true) }
        scene = Scene([files, named], ["rename the receipt": [Scene.Answer(.press(2), 0.8, goal: rename)]])
        scene.enter("rename the receipt")
        #expect(scene.actions == [.press(2), .press(9)] && !scene.asks.contains { $0.done.count == 1 })

        // It is still gray in the moment of pressing it. Then everything is open again.
        scene = Scene([files, chosen], ["rename the receipt": [Scene.Answer(.press(2), 0.8, goal: rename), .do(.press(1))]])
        scene.refuses = [.press(9)]
        scene.enter("rename the receipt")
        #expect(scene.actions == [.press(2), .press(9), .press(1)] && scene.troubles.isEmpty)

        // The same with a line in a list, whose number is part of what is selected then.
        var note = files.after { $0.controls = [Control(id: 1, kind: .field, name: "Body", value: "3 eggs").with { $0.isText = true }] }
        (note.focus, note.text) = (1, "3\teggs\nham")
        let line = note.after { $0.selected = "3\teggs" }
        scene = Scene([note, line], ["bold for the eggs": [Scene.Answer(.select("eggs"), 0.8, goal: rename)]])
        scene.enter("bold for the eggs")
        #expect(scene.actions == [.select("eggs"), .press(9)] && !scene.asks.contains { $0.done.count == 1 })

        // A button in the window says itself whether it can be used.
        let page = files.after { $0.controls.append(Control(id: 5, kind: .button, name: "Send").with { $0.isEnabled = false }) }
        scene = Scene([page, page.after { $0[2].isChosen = true }], ["send the receipt": [Scene.Answer(.press(2), 0.8, goal: Option("Send", .press(5), control: page[5], sure: 0.8))]])
        scene.enter("send the receipt")
        #expect(scene.actions == [.press(2)] && scene.asks.contains { $0.done.count == 1 })
    }

    @Test func itThinksAboutTheNextStepWhileTheScreenSettles() {
        let steps = [Scene.Answer.do(.press(5)), .do(.press(6))], before = Self.inbox, after = before.after { $0.controls.append(Control(id: 20, kind: .button, name: "Reply")) }
        var scene = Scene([before], ["both of them": steps])
        scene.isSettling = true
        scene.enter("both of them")
        #expect(scene.actions == [.press(5)] && scene.ahead.isEmpty)
        // Nothing has changed so far. The question is asked and answered, but nothing is done yet, and the pointer stays where it is.
        scene.send(.screen(before, after: nil))
        #expect(scene.actions == [.press(5)] && scene.ahead.count == 1 && !scene.effects.contains(.point(before[6])))
        scene.send(.screen(before, after: 1))
        #expect(scene.actions == [.press(5), .press(6)] && scene.ahead.count == 1)

        // Something came after all, so the first answer is worth nothing, not even when it comes late.
        scene = Scene([before], ["both of them": steps])
        scene.isSettling = true
        scene.enter("both of them")
        scene.isThinking = true
        scene.send(.screen(before, after: nil))
        scene.send(.screen(after, after: 1))
        #expect(scene.ahead.count == 2 && scene.ahead[0] != scene.ahead[1])
        scene.send(.picked(Pick(scene.ahead[0], .press(1), sure: 0.99, name: "Inbox")))
        #expect(scene.actions == [.press(5)])
        scene.answer()
        #expect(scene.actions == [.press(5), .press(6)])

        // Neither is one that had come already.
        scene = Scene([before], ["both of them": steps])
        scene.isSettling = true
        scene.enter("both of them")
        scene.isThinking = true
        scene.send(.screen(before, after: nil))
        scene.send(.picked(Pick(scene.ahead[0], .press(1), sure: 0.99, name: "Inbox")))
        scene.send(.screen(after, after: nil))
        scene.send(.screen(after, after: 1))
        #expect(scene.actions == [.press(5)] && scene.ahead.count == 2)
        scene.answer()
        #expect(scene.actions == [.press(5), .press(6)])
    }

    @Test func aFailedThoughtAheadGetsAnotherChance() {
        var scene = Scene([Self.inbox], ["both of them": [.do(.press(5)), .do(.press(6))]])
        scene.isSettling = true
        scene.enter("both of them")
        scene.isThinking = true
        scene.send(.screen(Self.inbox, after: nil))
        scene.send(.unanswered(scene.ahead[0]))
        #expect(scene.troubles.isEmpty)
        scene.send(.screen(Self.inbox, after: 1))
        #expect(scene.ahead.count == 2)
        scene.answer()
        #expect(scene.actions == [.press(5), .press(6)])
    }

    @Test func nothingIsThoughtAheadWhenItIsClearWhatComesNext() {
        let files = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .row, name: "Invoice"), Control(id: 2, kind: .row, name: "Old draft")],
                           commands: [Control(id: 9, kind: .command, name: "Compress", part: .menuBar)])
        let compress = Option("File > Compress", .press(9), control: files[9], sure: 0.9)
        var scene = Scene([files], ["zip the old one": [Scene.Answer(.press(2), 0.9, goal: compress)]])
        scene.isSettling = true
        scene.enter("zip the old one")
        scene.send(.screen(files, after: nil))
        #expect(scene.actions == [.press(2)] && scene.ahead.isEmpty)
        scene.send(.screen(files.after { $0[2].isChosen = true }, after: 1))
        #expect(scene.actions == [.press(2), .press(9)] && scene.ahead.isEmpty)
    }

    @Test func saysSoWhenThereIsNoWayAndWhenTheModelFails() {
        let files = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .row, name: "Invoice")], commands: [Control(id: 9, kind: .command, name: "Rename", part: .menuBar)])
        var gray = files
        gray[9].isEnabled = false
        var scene = Scene([gray], ["call it something else": [Scene.Answer(.askWhich, 0.8, goal: Option("File > Rename", .press(9), control: gray[9], sure: 0.8))]])
        scene.say("call it something else")
        scene.pause()
        #expect(scene.troubles == [.grayedOut] && scene.actions.isEmpty)

        // Without an answer they would wait for ever. One to older words doesn't matter any more.
        scene = Scene([files])
        scene.isThinking = true
        scene.say("rename it")
        scene.pause()
        guard scene.asks.count > 1, let last = scene.asks.last else { Issue.record("nothing was asked"); return }
        scene.send(.unanswered(scene.asks[0]))
        #expect(scene.troubles.isEmpty)
        scene.send(.unanswered(last))
        #expect(scene.troubles == [.didNotWork])
    }

    /// The rest of the sentence would be a request of its own then: "don't open the" and "kitchen one".
    @Test func noAnswerToHalfASentenceIsNotTheEnd() {
        var scene = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5))]])
        scene.isThinking = true
        scene.say("open the")
        scene.send(.unanswered(scene.asks.last!))
        #expect(scene.troubles.isEmpty)
        scene.isThinking = false
        scene.say("kitchen one")
        scene.pause()
        #expect(scene.actions == [.press(5)] && scene.troubles.isEmpty)
        // They stop there.
        scene.isThinking = true
        scene.say("and open the", gap: 1)
        scene.send(.unanswered(scene.asks.last!))
        scene.pause()
        #expect(scene.troubles == [.didNotWork] && scene.brain.isAtRest)
    }

    @Test func withoutAModelItSaysWhy() {
        var scene = Scene([Self.inbox])
        scene.isThinking = true
        scene.say("archive this")
        scene.send(.helpless(.noMemory))
        #expect(scene.troubles == [.noMemory] && scene.actions.isEmpty)
        // It is over. Saying more starts again.
        scene.send(.helpless(.noMemory))
        #expect(scene.troubles == [.noMemory, .noMemory])
        let count = scene.asks.count
        scene.say("archive this please")
        #expect(scene.asks.count > count)
    }

    @Test func whichOneIsTheCommandFor() {
        let files = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .row, name: "Invoice"), Control(id: 2, kind: .row, name: "Invoice (old)")], commands: [Control(id: 9, kind: .command, name: "Compress", part: .menuBar)])
        let compress = Option("File > Compress", .press(9), control: files[9], sure: 0.9)
        var scene = Scene([files, files.after { $0[2].isChosen = true }], ["zip the invoice": [Scene.Answer(.press(1), 0.45, goal: compress, or: [(.press(2), 0.44)])]])
        scene.say("zip the invoice")
        scene.pause()
        guard case .which(let options, let goal)? = scene.questions.last else { Issue.record("no question"); return }
        #expect(options.map(\.name) == ["Invoice", "Invoice (old)"] && goal?.name == "File > Compress" && scene.actions.isEmpty)
        scene.send(.chose(1))
        #expect(scene.actions == [.press(2), .press(9)])
        // It may not be for one of them at all. Then the command itself is one of the choices.
        for (choice, steps) in [("Invoice (old)", [Action.press(2), .press(9)]), ("Compress", [.press(9)])] {
            scene = Scene([files, files.after { $0[2].isChosen = true }], ["zip it": [Scene.Answer(.press(9), 0.4, goal: compress, or: [(.press(1), 0.2), (.press(2), 0.2)])]])
            scene.say("zip it")
            scene.pause()
            guard case .which(let options, _)? = scene.questions.last, let i = options.firstIndex(where: { $0.name == choice }) else { Issue.record("no question"); return }
            scene.send(.chose(i))
            #expect(scene.actions == steps, "\(choice)")
        }
    }

    @Test func theLastStepIsOnlyOfferedAgainWhenTheyWantItMoreThanOnce() {
        let bigger = (0..<3).map { n in Self.inbox.after { ($0.version, $0.controls) = (n + 1, [Control(id: 1, kind: .button, name: "Bigger"), Control(id: 2, kind: .row, name: "Notes"), Control(id: 3, kind: .menu, name: "Size", value: "\(n + 12)")]) } }
        var scene = Scene(bigger, ["a bit bigger": [.do(.press(1))], "three times bigger": [.do(.press(1))], "the notes": [.do(.press(2))]])
        scene.say("a bit bigger")
        scene.pause()
        #expect(scene.asks.last?.done.count == 1 && scene.asks.last?.over.map(\.action) == [.press(1)])
        scene.say("three times bigger", gap: 1)
        scene.pause()
        #expect(scene.asks.last?.done.count == 1 && scene.asks.last?.over == [])
        // A row that is selected can still be opened.
        scene.say("the notes", gap: 1)
        scene.pause()
        #expect(scene.asks.last?.done.count == 1 && scene.asks.last?.over == [])
    }

    /// "Fill this in, Dana, 555 0142": the name is in its field, so the number doesn't go there.
    @Test func nothingIsWrittenWhereTheirWordsAlreadyAre() {
        let form = Screen(version: 1, bundle: "web", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Name"), Control(id: 2, kind: .field, name: "Phone"), Control(id: 3, kind: .field, name: "Notes").with { $0.isText = true }])
        let one = form.after { $0[1].value = "Dana" }, two = one.after { $0[2].value = "(555) 0142" }, sent = two.after { $0[1].value = "" }
        func last(_ said: String, _ screens: [Screen], _ steps: [Action]) -> Ask? {
            var scene = Scene(screens, [said: steps.map { .do($0) }])
            scene.enter(said)
            return scene.asks.last { $0.done.count == steps.count }
        }
        let first = last("put Dana in there", [form, one], [.set(1, "Dana")])
        #expect(first?.filled == [1] && first?.over.map(\.action) == [.set(1, "Dana")])
        // When there may be more to come, only the last step counts as over. The fields are still taken.
        let both = last("fill this in, Dana, 555 0142", [form, one, two], [.set(1, "Dana"), .set(2, "555 0142")])
        #expect(both?.filled == [1, 2] && both?.over.map(\.field) == [1, 2])
        // A message that has been sent has left its field.
        let empty = last("send Dana and then 555 0142", [form, one, sent], [.set(1, "Dana"), .set(2, "555 0142")])
        #expect(empty?.filled == [2])
        // In a whole text there is always room for more.
        let text = last("write call Dana in the notes", [form, form.after { $0[3].value = "Call Dana." }], [.set(3, "Call Dana")])
        #expect(text?.filled == [] && text?.over.count == 1)
    }

    /// "Make it 800 pixels wide" is only done once the OK of the box it brought up has been pressed.
    @Test func aBoxItHasFilledInWaitsForItsButton() {
        let picture = Screen(version: 1, bundle: "pictures", windowID: 1, controls: [Control(id: 1, kind: .button, name: "Adjust Size")]), said = "make it 800 pixels wide"
        func box(_ width: String, _ unit: String = "inches", isReady: Bool = true) -> Screen {
            var screen = Screen(version: 2, bundle: "pictures", windowID: 2, controls: [
                Control(id: 2, kind: .field, name: "Width", value: width, part: .dialog), Control(id: 3, kind: .menu, name: "Unit", value: unit, part: .dialog),
                Control(id: 4, kind: .button, name: "OK", part: .dialog).with { $0.isEnabled = isReady }], dialog: "Image Dimensions")
            screen.mainButton = 4
            return screen
        }
        /// The button it is waiting for: before the first step, after it, after the next one.
        func waits(_ screens: [Screen], _ steps: [Action]) -> [Int?] {
            var scene = Scene(screens, [said: steps.map { .do($0) }])
            scene.enter(said)
            return (0...steps.count).map { n in scene.asks.last { $0.said == said && $0.done.count == n }?.confirm }
        }
        #expect(waits([picture, box("5"), box("800")], [.press(1), .set(2, "800")]) == [nil, nil, 4])
        #expect(waits([picture, box("5"), box("5", "pixels")], [.press(1), .press(3)]) == [nil, nil, 4])
        // Something is still missing in it.
        #expect(waits([picture, box("5"), box("800", isReady: false)], [.press(1), .set(2, "800")]) == [nil, nil, nil])
        // This button would do more than end it.
        func printing(_ screen: Screen) -> Screen { screen.after { $0.controls[2].name = "Print" } }
        #expect(waits([picture, printing(box("1")), printing(box("2"))], [.press(1), .set(2, "2")]) == [nil, nil, nil])
        // It was there already, and they may only want the number in it. Also when something else was in front of it.
        #expect(waits([box("5"), box("800")], [.set(2, "800")]) == [nil, nil])
        var hint = Screen(version: 1, bundle: "pictures", windowID: 3, controls: [Control(id: 9, kind: .button, name: "Got It", part: .dialog)])
        hint.behind = box("5").controls
        #expect(waits([hint, box("5"), box("800")], [.press(9), .set(2, "800")]) == [nil, nil, nil])
        // Nothing has been filled in there: that was in the window next to it, or it was only a button.
        func beside(_ screen: Screen, _ title: String) -> Screen {
            var screen = screen
            screen.controls.append(Control(id: 5, kind: .field, name: "Title", value: title))
            return screen
        }
        #expect(waits([beside(picture, ""), beside(picture, "Harbor"), beside(box("5"), "Harbor")], [.set(5, "Harbor"), .press(1)]) == [nil, nil, nil])
        var swap = box("5")
        swap.controls.append(Control(id: 6, kind: .button, name: "Swap", part: .dialog))
        #expect(waits([picture, swap, swap.after { $0.controls[0].value = "7" }], [.press(1), .press(6)]) == [nil, nil, nil])
    }

    /// "Seven times eight" is only done once somebody has pressed the button that works it out.
    @Test func aSumWaitsForItsEquals() {
        func keys(_ names: [String]) -> Screen { Screen(version: 1, bundle: "calculator", windowID: 1, controls: names.enumerated().map { Control(id: $0 + 1, kind: .button, name: $1) }) }
        /// The button it is waiting for: before the first step, and after each one.
        func waits(_ screen: Screen, _ presses: [Int]) -> [Int?] {
            var scene = Scene([screen], ["seven times eight": presses.map { .do(.press($0)) }])
            scene.enter("seven times eight")
            return (0...presses.count).map { n in scene.asks.last { $0.done.count == n }?.confirm }
        }
        #expect(waits(keys(["7", "8", "Multiply", "Equals"]), [1, 3, 2, 4]) == [nil, nil, 4, 4, nil])
        #expect(waits(keys(["7", "8", "×", "="]), [1, 3, 2]) == [nil, nil, 4, 4])
        // Nothing to work out, or nothing that could do it.
        #expect(waits(keys(["Bold", "Italic", "Multiply", "Equals"]), [1, 2]) == [nil, nil, nil])
        #expect(waits(keys(["7", "8", "Multiply", "Call"]), [1, 2, 3]) == [nil, nil, nil, nil])
        var gray = keys(["7", "8", "Multiply", "Equals"])
        gray.controls[3].isEnabled = false
        #expect(waits(gray, [1, 3, 2]) == [nil, nil, nil, nil])
    }

    /// The picker says it in one go, and then it is one step, however many keys it takes.
    @Test func aWholeSumIsOneStep() {
        let names = (0...9).map(String.init) + ["Multiply", "Subtract", "Equals"]
        let calculator = Screen(version: 1, bundle: "calculator", windowID: 1, controls: names.enumerated().map { Control(id: $0 + 1, kind: .button, name: $1) })
        let sum = Action.keys([8, 11, 9, 13]), more = Action.keys([12, 7, 13])
        var scene = Scene([calculator], ["seven times eight": [.do(sum)], "and take away six": [.do(more)], "seven times eight and then subtract": [.do(sum), .do(.press(12))]])
        scene.enter("seven times eight")
        #expect(scene.actions == [sum] && scene.brain.isAtRest && scene.troubles.isEmpty)
        // Nothing is left to press, and the model hears what was entered.
        let last = scene.asks.last { $0.done.count == 1 }
        #expect(last?.confirm == nil && last?.done == ["pressed \"\(scene.done[0].name)\""])
        // The same sum once more is no mistake, and the next one knows about it.
        scene.enter("seven times eight")
        #expect(scene.asks.last { $0.said == "seven times eight" && $0.done.isEmpty }?.before == [])
        scene.enter("and take away six")
        #expect(scene.actions == [sum, sum, more] && scene.troubles.isEmpty)
        #expect(scene.asks.last { $0.said == "and take away six" }?.before.last?.did == "pressed \"\(scene.done[0].name)\"")
        scene.enter("seven times eight and then subtract")
        #expect(scene.actions == [sum, sum, more, sum, .press(12)] && scene.troubles.isEmpty)
        // An "and" may be in the middle of a number, so it waits until they have finished.
        var spoken = Scene([calculator], ["a hundred": [.do(.keys([2, 1, 1]))], "a hundred and": [.do(.keys([2, 1, 1]))], "a hundred and eight times seven": [.do(.keys([2, 1, 9, 11, 8, 13]))]])
        spoken.say("a hundred and eight times seven")
        #expect(spoken.actions.isEmpty)
        spoken.pause()
        #expect(spoken.actions == [.keys([2, 1, 9, 11, 8, 13])])
    }

    /// The model may call it done all the same. Then somebody has to say what becomes of the box, unless it was only on the way to a single wish.
    @Test func aBoxItHasFilledInIsNeverJustLeftThere() {
        let picture = Screen(version: 1, bundle: "pictures", windowID: 1, controls: [Control(id: 1, kind: .button, name: "Adjust Size")]), filled: [Action] = [.press(1), .set(2, "800")]
        func box(_ width: String, _ says: String = "Size", isPartial: Bool = false) -> Screen {
            var screen = Screen(version: 2, bundle: "pictures", windowID: 2, controls: [Control(id: 2, kind: .field, name: "Width", value: width, part: .dialog), Control(id: 4, kind: .button, name: "OK", part: .dialog)], dialog: says)
            (screen.mainButton, screen.isPartial) = (4, isPartial)
            return screen
        }
        func scene(_ said: String, _ sure: Double = 0.9, last: Screen? = nil) -> Scene {
            var scene = Scene([picture, box("5"), last ?? box("800"), picture], [said: filled.map { .do($0) } + [.init(.finished, sure)]])
            scene.enter(said)
            return scene
        }
        for (answer, presses) in [("yes", true), ("no", false)] {
            var longer = scene("open the size box and put 800 in the width")
            #expect(longer.questions.count == 1 && longer.done.map(\.action) == filled)
            #expect(longer.completions == 0)
            longer.enter(answer)
            #expect(longer.done.map(\.action) == filled + (presses ? [.press(4)] : []) && longer.questions.count == 1, "\(answer)")
            #expect(longer.completions == (presses ? 1 : 0))
        }
        for said in ["make it 800 pixels wide", "okay, make it 800 pixels wide, please"] {
            let one = scene(said)
            #expect(one.questions.isEmpty && one.done.map(\.action) == filled + [.press(4)] && one.brain.isAtRest, "\(said)")
        }
        // It isn't sure that this is all, or the box says that its button does more than close it.
        #expect(scene("make it 800 pixels wide", 0.6).questions.count == 1 && scene("make it 800 pixels wide", 0.6).done.map(\.action) == filled)
        let warned = scene("make it 800 pixels wide", last: box("800", "This can't be undone. Are you sure you want to resize 40 photos?"))
        #expect(warned.questions.count == 1 && warned.done.map(\.action) == filled)
        // There may be more in the box than it has seen so far.
        var early = scene("make it 800 pixels wide", last: box("800", isPartial: true))
        #expect(early.questions.isEmpty && early.done.map(\.action) == filled)
        early.send(.screen(box("800").after { $0.version = 9 }, after: nil))
        #expect(early.questions.isEmpty && early.done.map(\.action) == filled + [.press(4)])
    }

    /// "Dana?" "Yes."
    @Test(arguments: [("yes", true), ("yeah, that one", true), ("ok", true), ("Dana", true), ("no", false), ("no, not that", false)])
    func aSingleChoiceTakesAYes(_ answer: String, _ isYes: Bool) {
        let list = Screen(version: 1, bundle: "mail", windowID: 1, controls: [Control(id: 1, kind: .button, name: "Dana"), Control(id: 2, kind: .button, name: "Theo")])
        func answered(_ give: (inout Scene) -> Void) -> [Action] {
            var scene = Scene([list], ["the one from yesterday": [.init(.press(1), 0.45)]])
            give(&scene)
            return scene.done.map(\.action)
        }
        #expect(answered { $0.enter("the one from yesterday"); $0.enter(answer) } == (isYes ? [.press(1)] : []))
        #expect(answered { $0.say("the one from yesterday"); $0.pause(1.2); $0.say(answer, gap: 1); $0.pause(1.2) } == (isYes ? [.press(1)] : []))
    }

    @Test func anAppIsOnlyOpenedOnceWhateverTheyCountInIt() {
        let said = "open Notes and write down 12 plus 30"
        var scene = Scene([Self.inbox, Screen(version: 1, bundle: "notes", windowID: 9, controls: [Control(id: 50, kind: .button, name: "New Note")])], [said: [.do(.open(app: "Notes"))]])
        scene.enter(said)
        #expect(scene.asks.last?.done.count == 1 && scene.asks.last?.over.map(\.action) == [.open(app: "Notes")])
    }

    /// Two searches in one request go into the same field.
    @Test func afterOneSearchComesTheNext() {
        func page(_ value: String, _ first: String = "Sale") -> Screen {
            Screen(version: 1, bundle: "shop", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Search", value: value), Control(id: 2, kind: .link, name: first), Control(id: 3, kind: .button, name: "Back")])
        }
        let said = "search for shoes and then search for hats"
        var both = Scene([page(""), page("shoes"), page("hats")], [said: [.do(.set(1, "shoes")), .do(.set(1, "hats"))]])
        both.enter(said)
        #expect(both.actions == [.set(1, "shoes"), .set(1, "hats")])
        #expect(both.asks.filter { $0.said == said }.map { [$0.done.count, $0.over.count, $0.filled.count] } == [[0, 0, 0], [1, 0, 0], [2, 1, 1]])
        // There is something in between.
        let long = "search for shoes, open the first one, go back and search for hats"
        var scene = Scene([page(""), page("shoes"), page("shoes", "Red ones"), page("shoes"), page("hats")], [long: [.do(.set(1, "shoes")), .do(.press(2)), .do(.press(3)), .do(.set(1, "hats"))]])
        scene.enter(long)
        #expect(scene.actions.last == .set(1, "hats") && scene.actions.count == 4)
        // One search is enough, and whoever still wants it has got it.
        let one = "search for shoes and open the first one"
        var single = Scene([page(""), page("shoes")], [one: [.do(.set(1, "shoes"))]])
        single.enter(one)
        #expect(single.asks.last?.over.count == 1 && single.asks.last?.filled == [1])
    }

    @Test func itGivesUpInsteadOfGoingInCircles() {
        let screens = (0..<20).map { n in Self.inbox.after { $0.version = n + 1; $0[9].value = "\(n)" } }
        var scene = Scene(screens, ["keep going": Array(repeating: .do(.press(3)), count: 20)])
        scene.say("keep going")
        scene.pause()
        #expect(scene.actions.count == Brain.mostSteps && scene.troubles == [.tooManySteps])
    }

    @Test func aSureEndAfterAStepNeedsNoAlternatives() {
        let said = "take me to the unfinished letters"
        for others in [[], [(Action.double(15), 0.95), (.open(app: "Inkloom"), 0.8)]] {
            var scene = Scene([Self.inbox, Self.drafts], [said: [.do(.press(2)), .init(.finished, 0.85, or: others)]])
            scene.enter(said)
            #expect(!scene.ahead.isEmpty && scene.actions == [.press(2)])
            #expect(scene.completions == 1 && scene.questions.isEmpty && scene.troubles.isEmpty && scene.brain.isAtRest)
        }
    }

    @Test func aWeakIdeaForAnotherStepIsNotDone() {
        // They only asked for one thing, and it is done.
        var scene = Scene([Self.inbox, Self.drafts], ["look at my drafts": [.do(.press(2)), .init(.double(15), 0.4, over: 0.2)], "look at my drafts and open one": [.do(.press(2)), .init(.double(15), 0.4, over: 0.2)]])
        scene.say("look at my drafts")
        scene.pause()
        #expect(scene.actions == [.press(2)] && scene.questions.isEmpty && scene.brain.isAtRest)
        // It isn't, when there is much more to say for another step than for being done.
        var half = Scene([Self.inbox, Self.drafts], ["read me my drafts": [.do(.press(2)), .init(.double(15), 0.4, over: 0.049)]])
        half.say("read me my drafts")
        half.pause()
        #expect(half.actions == [.press(2)] && half.questions.count == 1)
        // A conjunction by itself is no reason to ask.
        scene.say("look at my drafts and open one", gap: 1)
        scene.pause()
        #expect(scene.questions.isEmpty && scene.brain.isAtRest)
    }

    /// Somebody archives a mail, and then says something that leans on that.
    private func afterArchiving(_ answers: [String: [Scene.Answer]], _ inFull: [String: String]) -> Scene {
        var scene = Scene([Self.inbox], answers.merging(["archive the kitchen one": [.do(.press(5)), .do(.press(3))]]) { a, _ in a })
        scene.inFull = inFull
        scene.say("archive the kitchen one")
        scene.pause(1)
        #expect(scene.actions == [.press(5), .press(3)] && scene.brain.isAtRest)
        scene.done = []
        return scene
    }

    /// "And the hike too" only says what it is about. What to do with it is in the request before.
    @Test func whatLeansOnTheRequestBefore() {
        let hike = [Scene.Answer.do(.press(6)), .do(.press(3))], full = ["and the hike too": "archive the hike"]
        var scene = afterArchiving(["and the hike too": [.do(.press(6))], "archive the hike": hike, "and drafts as well": [.do(.press(2))]], full)
        scene.say("and the hike too", gap: 0.5)
        #expect(scene.asks.allSatisfy { $0.leansOn == nil })
        scene.pause(1)
        #expect(scene.actions == [.press(6), .press(3)] && scene.brain.isAtRest && scene.troubles.isEmpty)
        // It only asks once, and what comes next leans on what these words meant.
        #expect(scene.asks.filter { $0.leansOn != nil }.map(\.leansOn) == [Earlier(said: "archive the kitchen one", did: "pressed \"Nora Patel, Kitchen quote\", pressed \"Archive\"")])
        #expect(scene.asks.last?.said == "archive the hike" && scene.asks.last?.own == "and the hike too archive the kitchen one")
        scene.say("and drafts as well", gap: 0.5)
        #expect(scene.asks.last?.before == [Earlier(said: "archive the hike", did: "pressed \"Theo Lindqvist, Saturday hike\", pressed \"Archive\"")] && scene.asks.last?.own == nil)

        // What it means can say which one by counting.
        scene = afterArchiving(["and the hike too": [.do(.press(6))], "archive the second one": hike], ["and the hike too": "archive the second one"])
        scene.say("and the hike too", gap: 0.5)
        scene.pause(1)
        #expect(scene.actions == [.press(6), .press(3)] && scene.asks.last?.counted.isEmpty == false)

        // Nothing else comes to mind than the very thing that is selected, or it is only a guess.
        for second in [Scene.Answer(.press(6)), .init(.press(4), 0.5)] {
            scene = afterArchiving(["and the hike too": [.do(.press(6)), second], "archive the hike": hike], full)
            scene.screens = [scene.brain.screen, Self.inbox.after { $0.controls[5].isChosen = true }]
            scene.say("and the hike too", gap: 0.5)
            scene.pause(1)
            #expect(scene.actions == [.press(6), .press(3)] && scene.asks.last?.said == "archive the hike")
        }

        // While they are still talking, more may come.
        scene = afterArchiving(["and the hike": [.do(.press(6))], "and the hike too": [.do(.press(6))], "and the hike too please": [.do(.press(6))]], [:])
        scene.isSlow = true
        scene.say("and the hike", gap: 0.5)
        scene.pause(0.3)
        scene.say("too")
        scene.finishSteps()
        scene.say("please")
        scene.pause(1)
        #expect(scene.asks.filter { $0.leansOn != nil }.map(\.said) == ["and the hike too please"] && scene.actions == [.press(6)])

        // They only want to see it, and that is what their words say.
        scene = afterArchiving(["show me the hike": [.do(.press(6))]], [:])
        scene.say("show me the hike", gap: 0.5)
        scene.pause(1)
        #expect(scene.actions == [.press(6)] && scene.brain.isAtRest && scene.asks.filter { $0.leansOn != nil }.count == 1)
    }

    /// Looking at both requests takes the model a moment. Until then it isn't over, and nobody gets asked anything.
    @Test func waitsForWhatItMeans() {
        for second in [Scene.Answer.allDone, .init(.press(4), 0.5, or: [(.press(3), 0.4)])] {
            var scene = afterArchiving(["and the hike too": [.do(.press(6)), second], "archive the hike": [.do(.press(6)), .do(.press(3))]], ["and the hike too": "archive the hike"])
            scene.isSlow = true
            scene.say("and the hike too", gap: 0.5)
            scene.pause(0.3)
            (scene.isThinking, scene.isSlow) = (true, false)
            scene.finishSteps()
            scene.send(.picked(scene.pick(for: scene.asks.last!)))
            scene.pause(1)
            #expect(scene.asks.last?.leansOn != nil && scene.actions == [.press(6)] && scene.questions.isEmpty && !scene.brain.isAtRest)
            scene.answer()
            #expect(scene.actions == [.press(6), .press(3)] && scene.brain.isAtRest)
        }
    }

    @Test func whatDoesNotLeanOnTheRequestBefore() {
        func asks(_ first: String?, _ steps: [Scene.Answer], _ said: String = "do that for me", inFull: [Scene.Answer] = []) -> Int {
            var scene = Scene([Self.inbox], [said: steps, "something else": inFull])
            scene.inFull = [said: "something else"]
            if let first {
                scene.say(first)
                scene.pause(4)
            }
            scene.say(said, gap: 0.5)
            scene.pause(1)
            return scene.asks.count { $0.leansOn != nil }
        }
        #expect(asks("drafts", [.do(.press(6))]) == 1)
        // Nothing was asked for before, or they took it back.
        #expect(asks(nil, [.do(.press(6))]) == 0 && asks("drafts never mind", [.do(.press(6))]) == 0)
        // It is in full already, and that was only about selecting something too.
        #expect(asks("drafts", [.do(.press(6))], inFull: [.do(.press(6)), .do(.press(5))]) == 1)
        // More was done than selecting something.
        #expect(asks("drafts", [.do(.press(3))]) == 0)
        // Nothing was done yet. Then their own words are better than a guess.
        #expect(asks("drafts", [.init(.press(6), 0.4, or: [(.press(5), 0.3)])]) == 0 && asks("drafts", []) == 0)
        // Whoever says that much says all of it.
        #expect(asks("drafts", [.do(.press(6))], Array(repeating: "hike", count: 25).joined(separator: " ")) == 1)
        #expect(asks("drafts", [.do(.press(6))], Array(repeating: "hike", count: 26).joined(separator: " ")) == 0)
    }

    /// What they add after that comes after what it meant.
    @Test func goingOnAfterWhatLeans() {
        let hike = [Scene.Answer.do(.press(6)), .do(.press(3))]
        /// The mail has just been selected and is being archived.
        func start(_ answers: [String: [Scene.Answer]]) -> (Scene, said: Double) {
            var scene = afterArchiving(answers.merging(["and the hike too": [.do(.press(6))], "archive the hike": hike]) { a, _ in a }, ["and the hike too": "archive the hike"])
            let said = scene.clock + 0.5
            scene.isSlow = true
            scene.say("and the hike too", gap: 0.5)
            scene.pause(0.3)
            scene.send(.acted(scene.waiting.removeFirst().id, .done))
            #expect(scene.actions == [.press(6), .press(3)] && scene.waiting.count == 1)
            return (scene, said)
        }
        var (scene, _) = start(["archive the hike and then open drafts": hike + [.do(.press(2))]])
        scene.say("and then open drafts")
        scene.finishSteps()
        scene.pause(1)
        #expect(scene.actions == [.press(6), .press(3), .press(2)] && scene.asks.last?.said == "archive the hike and then open drafts")
        // The same words after another request mean something else.
        scene.inFull = ["and the hike too": "drag the hike to drafts"]
        scene.answers["drag the hike to drafts"] = [.do(.press(6)), .do(.press(2))]
        scene.done = []
        scene.say("and the hike too", gap: 0.5)
        scene.pause(1)
        #expect(scene.actions == [.press(6), .press(2)])

        // They are heard differently once more, and then it is something else that they mean.
        let said: Double
        (scene, said) = start(["and the bike too": hike + [.do(.press(2))]])
        scene.hearAgain("and the bike too", from: said)
        scene.finishSteps()
        scene.pause(1)
        #expect(scene.actions == [.press(6), .press(3), .press(2)] && scene.asks.last?.said == "and the bike too" && scene.asks.last?.own == nil)
    }

    @Test func onlyTheirOwnWordsAreTyped() {
        var ask = Ask(request: 1, said: "write that we will be there at 7:30")
        #expect(ask.isTheirs("we will be there at 7:30"))
        ask.own = "and that we'll be there at seven thirty write dinner at eight"
        #expect(!ask.isTheirs("we will be there at 7:30") && ask.isTheirs("Dinner at seven thirty") && ask.isTheirs("we'll be there"))
    }

    @Test func theSameCommandTwiceIsDoneTwice() {
        var scene = Scene([Self.inbox], ["a bit more": [.do(.scroll(.down))]])
        scene.say("scroll down")
        scene.pause(1)
        scene.say("scroll down", gap: 0.5)
        scene.pause(1)
        scene.say("a bit more", gap: 0.5)
        scene.pause(1)
        #expect(scene.actions == [.scroll(.down), .scroll(.down), .scroll(.down)])
        #expect(scene.asks.last { $0.said == "a bit more" }?.before == [Earlier(said: "scroll down", did: "scrolled down")])
    }

    @Test func aSecondFollowUpStillHasADirection() throws {
        let page = Screen(version: 1, windowID: 1), more = "a bit more"
        var scene = Scene([page], [more: [.do(.scroll(.down))]])
        for words in ["scroll down", more, more] {
            scene.say(words, gap: 0.5)
            scene.pause()
        }
        let followUps = scene.asks.filter { $0.said == more && $0.done.isEmpty }
        let first = try #require(followUps.first)
        let last = try #require(followUps.last)
        #expect(first.request != last.request)
        #expect(first.before == [Earlier(said: "scroll down", did: "scrolled down")])
        #expect(last.before == first.before)
    }

    @Test func whatItSelectedForThemWasNotSelectedBeforeTheyAsked() throws {
        let list = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .row, name: "Chapter")])
        let said = "show the next one"
        var scene = Scene([list, list, list.after { $0[1].isChosen = true }], [said: [.do(.press(1))]])
        scene.enter("scroll down")
        scene.enter(said)
        let first = try #require(scene.asks.first { $0.said == said })
        #expect(scene.actions == [.scroll(.down), .press(1)] && scene.brain.isAtRest)
        scene.send(.typed(said))
        let again = try #require(scene.asks.last)
        #expect(again.request != first.request && again.before == first.before)
    }

    @Test func theyCanAskAgainForWhatTheyTookBack() {
        var scene = Scene([Self.inbox])
        scene.enter("archive this, no wait")
        #expect(scene.actions.isEmpty && scene.brain.isAtRest)
        scene.send(.typed("archive this"))
        #expect(scene.asks.last?.before == [])
    }

    @Test func takingBackAStepDoesNotTakeBackWhatCameBeforeIt() throws {
        let on = Self.inbox.after { $0[7].value = "on" }, said = "put the wireless on"
        var scene = Scene([Self.inbox, Self.inbox, on, Self.inbox], [said: [.do(.set(7, "on"))]])
        scene.enter("scroll down")
        scene.enter(said)
        let first = try #require(scene.asks.first { $0.said == said })
        scene.enter("never mind")
        #expect(scene.actions == [.scroll(.down), .set(7, "on"), .set(7, "off")])
        scene.send(.typed(said))
        #expect(scene.asks.last?.before == first.before)
    }

    /// They stop just after the step, before the window is still.
    @Test func theSameFollowUpInAnotherSessionStillKnowsWhatCameFirst() {
        var scene = Scene([Self.inbox], ["a bit more": [.do(.scroll(.down))]])
        scene.enter("scroll down")
        scene.isSettling = true
        scene.enter("a bit more")
        #expect(scene.actions == [.scroll(.down), .scroll(.down)])
        var next = Scene([Self.inbox], after: scene.brain)
        next.say("A bit more.")
        #expect(next.asks.last?.before == [Earlier(said: "scroll down", did: "scrolled down")])
    }

    /// They repeat their own words, even when the model has put them another way.
    @Test func theSameWordsLeanOnTheSameRequest() throws {
        let said = "and the hike too", full = "archive the hike"
        var scene = afterArchiving([said: [.do(.press(6))], full: [.do(.press(6)), .do(.press(3))]], [said: full])
        scene.say(said)
        scene.pause()
        let first = try #require(scene.asks.last { $0.leansOn != nil })
        let own = try #require(scene.asks.last?.own)
        scene.say(said)
        scene.pause()
        let again = try #require(scene.asks.last { $0.leansOn != nil })
        #expect(again.request != first.request && again.leansOn == first.leansOn)
        #expect(scene.asks.last?.own == own)
    }

    /// They put the letter back the way it was and ask for the change once more.
    @Test(arguments: [false, true]) func theSameWordsAreANewRequest(inAnotherSession: Bool) {
        var letter = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Letter", value: "oak").with { $0.isText = true }], focus: 1)
        letter.text = "oak"
        let changed = letter.after { ($0[1].value, $0.text, $0.undo) = ("pine", "pine", "Undo Typing") }
        let said = "in the letter change oak to pine", again = inAnotherSession ? "In the letter, change oak to pine." : said
        var scene = Scene([letter, changed], [said: [.do(.type("pine"))]])
        scene.place = Place(.instead("oak"))
        scene.say(said)
        scene.pause()
        #expect(scene.actions == [.type("pine")] && scene.brain.isAtRest)
        if inAnotherSession {
            scene = Scene([letter, changed], after: scene.brain)
        } else {
            scene.screens = [letter, changed]
            scene.send(.screen(letter, after: nil))
        }
        scene.answers[again] = [.do(.type("pine"))]
        scene.place = Place(.instead("oak"))
        scene.say(again, gap: inAnotherSession ? 0.1 : 60)
        #expect(scene.asks.last?.said == again && scene.asks.last?.before == [])
        scene.pause()
        #expect(scene.actions == Array(repeating: .type("pine"), count: inAnotherSession ? 1 : 2) && scene.brain.isAtRest)
        scene.say("no wait")
        scene.pause()
        #expect(scene.actions.last == .key("undo"))
    }

    /// Even after a selection, the same words need no help from the request before.
    @Test func nextThreeTimes() {
        let list = Screen(version: 1, controls: [Control(id: 1, kind: .row, name: "Chapter")])
        var scene = Scene([list], ["Next": [.do(.press(1))]])
        for _ in 0..<3 {
            scene.say("Next")
            scene.pause()
            #expect(scene.brain.isAtRest)
        }
        #expect(scene.actions == [.press(1), .press(1), .press(1)])
        #expect(scene.asks.allSatisfy { $0.before.isEmpty && $0.leansOn == nil })
        for words in ["again", "and the next one"] {
            var more = scene
            more.say(words)
            #expect(more.asks.last?.before == [Earlier(said: "Next", did: "pressed \"Chapter\"")])
        }
    }

    @Test func theNextStepWaitsUntilThisOneShows() {
        func wait(_ screen: Screen, _ action: Action) -> Wait? {
            var scene = Scene([screen], ["do the thing now": [.do(action)]])
            scene.enter("do the thing now")
            return scene.effects.compactMap { if case .settle(let wait, _) = $0 { wait } else { nil } }.first
        }
        let page = Self.inbox.after { $0.controls.append(Control(id: 21, kind: .link, name: "Weather")) }
        #expect(wait(page, .press(21))?.forSomethingNew == true && wait(page, .double(5))?.forSomethingNew == true && wait(page, .open(app: "Safari"))?.forSomethingNew == true)
        #expect(wait(page, .press(3)) == Wait(seconds: 1) && wait(page, .set(9, "20")) == Wait(seconds: 0.35))
        #expect(wait(page, .press(2)) == Wait(seconds: 1, forSomethingNew: true))
        // Only what leads to another page may take long, and only as long as the browser says that it is waiting.
        let leading = page.after { $0.controls[$0.controls.count - 1].leadsOn = true }
        #expect(wait(page, .press(21))?.atMost == 0 && wait(leading, .press(21))?.atMost == 15 && wait(page, .open(app: "Safari"))?.atMost == 0)
    }

    // MARK: Changes of mind

    @Test func aCorrectionKnowsWhatItCorrects() {
        var scene = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5))], "open the one from Theo": [.do(.press(6))]])
        scene.say("open the kitchen one")
        scene.pause(0.6)
        scene.say("no the one from Theo", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(5), .press(6)])
        #expect(scene.asks.last { $0.done.isEmpty }?.before == [Earlier(said: "open the kitchen one", did: "pressed \"Nora Patel, Kitchen quote\"")])
        // "Sorry" is enough when what follows makes no sense on its own.
        scene = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5))], "open the hike": [.do(.press(6))]])
        scene.say("open the kitchen one")
        scene.pause(4)
        scene.say("sorry the hike")
        scene.pause()
        #expect(scene.actions == [.press(5), .press(6)])
    }

    /// The app opened one mail for them, then they clicked another. "Archive this" is about that one.
    @Test func itIsToldWhatTheySelectedThemselvesSince() {
        func selecting(_ ids: Int...) -> (Screen) -> Screen { { $0.after { for i in $0.controls.indices { $0.controls[i].isChosen = ids.contains($0.controls[i].id) } } } }
        let opened = selecting(5)(Self.inbox), theo = "Theo Lindqvist, Saturday hike"
        for (select, since) in [(selecting(6), [theo]), (selecting(5, 6), [theo]), (selecting(5), []), (selecting(), [])] {
            var scene = Scene([Self.inbox, opened], ["open the kitchen one": [.do(.press(5))]])
            scene.say("open the kitchen one")
            scene.pause()
            #expect(scene.actions == [.press(5)] && scene.brain.isAtRest)
            scene.send(.screen(select(opened), after: nil))
            scene.say("archive this", gap: 2)
            #expect(scene.asks.last?.before == [Earlier(said: "open the kitchen one", did: "pressed \"Nora Patel, Kitchen quote\"", since: since)])
        }
        // They stopped it before the window was still, and began again on another one.
        for (action, since) in [(Action.press(5), [theo]), (.press(3), [])] {
            var first = Scene([selecting(6)(Self.inbox)], ["do that for me": [.do(action)]])
            first.isSettling = true
            first.say("do that for me")
            first.pause()
            var second = Scene([selecting(6)(Self.inbox)], after: first.brain)
            second.say("archive this", gap: 2)
            #expect(second.asks.last?.before.first?.since == since)
        }
    }

    @Test func aSessionRightAfterTheLastOneStillKnowsIt() {
        var first = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5))]])
        first.say("open the kitchen one")
        first.send(.letGo)
        var second = Scene([Self.inbox], ["open the other one": [.do(.press(6))]], after: first.brain)
        second.say("no the other one")
        second.send(.letGo)
        #expect(second.actions == [.press(6)] && second.asks[0].before.map(\.said) == ["open the kitchen one"])
        #expect(second.done[0].id > first.done[0].id)
        let forgetful = Brain(after: first.brain)
        #expect(forgetful.isAtRest)
    }

    @Test func aWrongSwitchIsFlippedBack() {
        let on = Self.inbox.after { $0[7].value = "on" }, other = Self.inbox.after { $0[8].value = "on" }
        var scene = Scene([Self.inbox, on, Self.inbox, other], ["put the wireless on": [.do(.set(7, "on"))], "no bluetooth": [.do(.takeBack), .do(.set(8, "on"))]])
        scene.say("put the wireless on")
        scene.pause(0.6)
        scene.say("no bluetooth", gap: 0.7)
        scene.pause()
        #expect(scene.actions == [.set(7, "on"), .set(7, "off"), .set(8, "on")])
        #expect(scene.asks.last?.done.first == "took that back")
    }

    @Test func aWrongTextIsTakenOutBeforeTheRightOneGoesIn() {
        var scene = Scene([Self.inbox], ["type hello Nora": [.do(.type("hello Nora"))], "type hello Maya": [.do(.type("hello Maya"))]])
        scene.say("type hello Nora")
        scene.pause()
        scene.say("no type hello Maya", gap: 0.7)
        scene.pause()
        #expect(scene.actions == [.type("hello Nora"), .key("undo"), .type("hello Maya")])
    }

    /// "Make that two pairs" is about the words that were just written. So those go, and all of it is written again.
    @Test func makeThatTwoWritesItAgain() {
        let said = "type swimming goggles because I forget those", then = "type two pairs of swimming goggles because I forget those"
        let all: [Action] = [.type("swimming goggles"), .key("undo"), .type("two pairs of swimming goggles")]
        var scene = Scene([Self.inbox], [said: [.do(.type("swimming goggles"))], then: [.do(.type("two pairs of swimming goggles"))]])
        scene.say(said)
        scene.pause()
        scene.say("Actually make that two pairs.", gap: 0.7)
        scene.pause()
        #expect(scene.actions == all, "\(scene.actions)")
        // The same as a request of its own, and with keys instead of a voice.
        scene = Scene([Self.inbox], [said: [.do(.type("swimming goggles"))], then: [.do(.type("two pairs of swimming goggles"))]])
        for line in [said, "actually make that two pairs"] { scene.enter(line) }
        #expect(scene.actions == all, "\(scene.actions)")
    }

    /// Where the first ones went is where the others go. The model has said so once, so nobody waits for it again, unless something there isn't the way it was.
    @Test func otherWordsGoStraightToTheSamePlace() {
        let said = "add swimming goggles because I forget those", then = "add two pairs of swimming goggles because I forget those", line = Place(.end, isLine: true)
        var list = Screen(version: 1, app: "TextEdit", bundle: "editor", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: "Passport Sunglasses").with { $0.isText = true }], focus: 1)
        (list.text, list.cursor) = ("Passport\nSunglasses", 0..<0)
        func with(_ text: String, cursor: Int, _ version: Int) -> Screen {
            var screen = list
            (screen.version, screen.text, screen.cursor, screen.controls[0].value) = (version, text, cursor..<cursor, text.split(separator: "\n").joined(separator: " "))
            return screen
        }
        let written = with("Passport\nSunglasses\nSwimming goggles", cursor: 36, 2), all: [Action] = [.type("swimming goggles"), .key("undo"), .type("two pairs of swimming goggles")]
        for (place, text, cursor, isStraight) in [(line, "Passport\nSunglasses", 0, true), (line, "Passport\nSunglasses", 19, true), (.cursor, "Passport\nSunglasses", 0, true), (.cursor, "Passport\nSunglasses", 19, false), (line, "Passport", 8, false)] {
            for isTyped in [false, true] {
                var scene = Scene([list, written, with(text, cursor: cursor, 3), with(text + "\nTwo pairs of swimming goggles", cursor: 40, 4)], [said: [.do(.type("swimming goggles"))], then: [.do(.type("two pairs of swimming goggles"))]])
                scene.place = place
                if isTyped {
                    for line in [said, "actually make that two pairs"] { scene.enter(line) }
                } else {
                    scene.say(said)
                    scene.pause()
                    scene.say("Actually make that two pairs.", gap: 0.7)
                    scene.pause()
                }
                #expect(scene.actions == all && scene.done.last?.place == place && scene.brain.isAtRest, "\(place) \(scene.actions)")
                #expect(scene.asks.contains { $0.said == then && $0.done.isEmpty } != isStraight, "\(place) at \(cursor) in \(text)")
            }
        }
    }

    /// What it would do to take back a step, going by the window before and after it. What it looks like later is something they have done themselves.
    private func undo(_ action: Action, _ before: Screen, _ after: Screen, later: Screen? = nil) -> Action? {
        var scene = Scene([before, after], ["please do that thing": [.do(action)], "take that back": [.do(.takeBack)]])
        scene.enter("please do that thing")
        if let later {
            scene.brain.presses += 1
            scene.send(.screen(later, after: nil))
        }
        scene.enter("take that back")
        #expect(scene.asks.last { $0.said == "take that back" && $0.done.isEmpty }?.canTakeBack == (scene.actions.count > 1))
        return scene.actions.count > 1 ? scene.actions[1] : nil
    }

    @Test func itTakesBackOnlyWhatItKnowsHowTo() {
        let plain = Self.inbox, undoable = plain.after { ($0.undo, $0.controls) = ("Undo Archive", $0.controls.filter { $0.id != 5 }) }
        #expect(undo(.press(3), plain, undoable) == .key("undo"))
        // Nothing says how this could be undone.
        #expect(undo(.press(3), plain, plain.after { $0.controls.remove(at: 4) }) == nil)
        // Its Undo is still about something from before.
        let typing = plain.after { $0.undo = "Undo Typing" }
        #expect(undo(.press(3), typing, typing.after { $0.controls.remove(at: 4) }) == nil)
        // They have written something themselves since.
        #expect(undo(.press(3), plain, undoable, later: undoable.after { $0.undo = "Undo Typing" }) == nil)
        #expect(undo(.set(9, "80"), plain, plain.after { $0[9].value = "80" }) == .set(9, "50"))
        #expect(undo(.scroll(.down), plain, plain) == .scroll(.up))
        #expect(undo(.scroll(.bottom), plain, plain) == nil)
        #expect(undo(.type("hi"), plain, plain) == .key("undo"))
        // They have typed on right behind it. For the app that is one and the same.
        let notes = ["", "hi", "hi there"].enumerated().map { n, text in
            Screen(version: n, bundle: "notes", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Note", value: text).with { $0.isText = true }], focus: 1).after { $0.undo = n > 0 ? "Undo Typing" : nil }
        }
        #expect(undo(.type("hi"), notes[0], notes[1]) == .key("undo"))
        #expect(undo(.type("hi"), notes[0], notes[1], later: notes[2]) == nil)
    }

    @Test func rotatingTwiceIsUndoneTwice() {
        let picture = Screen(version: 1, bundle: "preview", windowID: 1, controls: [Control(id: 1, kind: .button, name: "Rotate Left")]).after { $0.undo = "Undo Rotate" }
        #expect(undo(.press(1), picture, picture) == .key("undo"))
    }

    @Test func goingBackIsTheWayItCame() {
        let inbox = Self.inbox.after { $0[1].isChosen = true }, drafts = Self.drafts.after { $0[2].isChosen = true }
        #expect(undo(.press(2), inbox, drafts) == .press(1))
        let page = Screen(version: 1, bundle: "web", windowID: 1, controls: [Control(id: 1, kind: .button, name: "Back", part: .toolbar), Control(id: 2, kind: .link, name: "Weather")])
        #expect(undo(.press(2), page, page.after { $0.controls.removeLast() }) == .press(1))
        // A song in a list plays, but it leads nowhere.
        let songs = page.after { $0.controls.append(Control(id: 3, kind: .row, name: "Low Tide")) }
        #expect(undo(.double(3), songs, songs.after { $0.controls.append(Control(id: 4, kind: .button, name: "Pause")) }) == nil)
        #expect(undo(.double(3), songs, page) == .press(1))
        var notes = inbox.after { ($0.app, $0.bundle, $0.windowID) = ("Notes", "notes", 9) }
        #expect(undo(.open(app: "Notes"), inbox, notes) == nil)  // Mail isn't on this Mac's list of apps.
        var scene = Scene([inbox.after { $0.app = "Safari" }, notes], ["take that back": [.do(.takeBack)]])
        scene.enter("open notes")
        notes.app = "Safari"
        scene.enter("take that back")
        #expect(scene.actions == [.open(app: "Notes"), .open(app: "Safari")])
    }

    /// Every note, file or tab can have an Undo of its own. After opening one that is about what they did there themselves.
    @Test func theUndoOfWhatWasOpenedIsTheirs() {
        for (before, after) in [(nil, "Undo Typing"), ("Undo Typing", "Undo Paste"), ("Undo Typing", "Undo Close Tab")] as [(String?, String)] {
            let inbox = Self.inbox.after { $0[1].isChosen = true; $0.undo = before }, drafts = Self.drafts.after { $0[2].isChosen = true; $0.undo = after }
            #expect(undo(.press(2), inbox, drafts) == .press(1), "\(after)")
            var scene = Scene([inbox, drafts, inbox], ["show me the unsent ones": [.do(.press(2))], "open the kitchen quote": [.do(.press(5))]])
            scene.enter("show me the unsent ones")
            scene.enter("no, open the kitchen quote")
            #expect(scene.actions == [.press(2), .press(1), .press(5)], "\(after): \(scene.actions)")
        }
    }

    /// Some apps only say a second later what their Undo is for now. By then the request may be over.
    /// After the step they have done something themselves, and Undo is about that.
    @Test func whatTheyDidThemselvesIsNotTakenBack() {
        var notes = Screen(version: 1, bundle: "notes", windowID: 1, controls: [Control(id: 1, kind: .row, name: "Budget"), Control(id: 2, kind: .row, name: "Tickets"), Control(id: 3, kind: .button, name: "Share Note")])
        notes.undo = "Undo Move"
        let renamed = notes.after { $0[2].name = "Train tickets"; $0.undo = "Undo Rename" }, deleted = notes.after { $0.controls.remove(at: 0); $0.undo = "Undo Delete Note" }
        for now in [renamed, deleted] {
            var scene = Scene([notes], ["give this to the others": [.do(.press(3))]])
            scene.enter("give this to the others")
            scene.send(.screen(now, after: nil))
            scene.enter("no wait")
            #expect(scene.actions == [.press(3)], "\(now.undo!)")
        }
        // Undo said the same before, and it wasn't about the step then either.
        notes.undo = "Undo Delete Note"
        var scene = Scene([notes], ["give this to the others": [.do(.press(3))]])
        scene.enter("give this to the others")
        scene.enter("no wait")
        #expect(scene.actions == [.press(3)])
    }

    @Test func openingARowDoesNotOwnTheUndoInsideIt() {
        let page = Self.inbox.after {
            $0.controls = [Control(id: 10, kind: .button, name: "Back"), Control(id: 11, kind: .field, name: "Text", value: "Hello")]
            $0.undo = "Undo Typing"
        }
        var scene = Scene([Self.inbox, page], ["open Nora": [.do(.double(5))]])
        scene.enter("open Nora")
        scene.enter("no wait")
        #expect(scene.actions == [.double(5), .press(10)])
    }

    /// They move something on a slide with the mouse, and only the app's Undo tells about that.
    @Test func whatTheyMovedWithTheMouseIsNotTakenBack() {
        for (before, touches) in [(nil, 0), (nil, 1), ("Undo Paste", 0), ("Undo Paste", 1)] as [(String?, Int)] {
            let slide = Screen(version: 1, app: "Slides", bundle: "slides", windowID: 1, controls: [Control(id: 1, kind: .button, name: "Show Grid")]).after { $0.undo = before }
            var scene = Scene([slide], ["can you show me the grid": [.do(.press(1))]])
            scene.enter("can you show me the grid")
            scene.brain.presses += touches
            scene.send(.screen(slide.after { ($0.version, $0.undo) = (2, "Undo Move") }, after: nil))
            scene.enter("no wait")
            #expect(scene.actions == (touches > 0 ? [.press(1)] : [.press(1), .key("undo")]), "\(before ?? "none"), \(touches): \(scene.actions)")
        }
        // The same after writing something. Before that there was nothing to take back.
        for (undo, touches, isOurs) in [("Undo Typing", 0, true), ("Undo Move", 1, false), (nil, 1, true)] as [(String?, Int, Bool)] {
            let empty = Screen(version: 1, app: "Slides", bundle: "slides", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Title").with { $0.isText = true }], focus: 1), full = empty.after { ($0.version, $0[1].value) = (2, "Our trip") }
            var scene = Scene([empty, full], ["write our trip": [.do(.type("our trip"))]])
            scene.enter("write our trip")
            scene.brain.presses += touches
            scene.send(.screen(full.after { ($0.version, $0.undo) = (3, undo) }, after: nil))
            scene.enter("no wait")
            #expect(scene.actions == (isOurs ? [.type("our trip"), .key("undo")] : [.type("our trip")]), "\(undo ?? "none"), \(touches): \(scene.actions)")
        }
    }

    /// Asked to put a file into a folder, the model once took the only command that begins with "Move", and that was "Move to Trash".
    @Test func nothingGoesToTheTrashUnasked() {
        for name in ["Move to Trash", "Delete", "Delete File", "Trash Item", "In den Papierkorb legen", "Placer dans la corbeille", "\u{30B4}\u{30DF}\u{7BB1}\u{306B}\u{5165}\u{308C}\u{308B}", "L\u{F6}schen"] {
            let files = Screen(version: 1, bundle: "files", windowID: 1, controls: [Control(id: 1, kind: .row, name: "Budget"), Control(id: 2, kind: .row, name: "Tickets"), Control(id: 3, kind: .command, name: name)])
            let less = files.after { ($0.version, $0.controls) = (2, $0.controls.filter { $0.id != 1 }) }
            for words in ["move the budget into tickets", "put the budget with the tickets", "drop the budget into tickets", "toss the budget in with the tickets", "I am done with the budget",
                          "don't delete the budget, just move it into tickets", "move the budget into tickets without deleting it", "move the budget to tickets instead of deleting it"] {
                var scene = Scene([files, less], [words: [.do(.press(3))]])
                scene.enter(words)
                #expect(scene.actions.isEmpty && scene.questions.count == 1, "\(words), \(name): \(scene.actions), \(scene.questions.count)")
                // Once they have agreed, it does it and doesn't ask again.
                scene.enter("yes")
                #expect(scene.actions == [.press(3)], "yes to \(name) after \(words)")
            }
            for words in ["throw the budget away", "get rid of the budget", "delete the budget", "put the budget in the trash", "toss the budget", "take the budget out", "the budget can go", "wirf das Budget in den Papierkorb"] {
                var scene = Scene([files, less], [words: [.do(.press(3))]])
                scene.enter(words)
                #expect(scene.actions == [.press(3)] && scene.questions.isEmpty, "\(words), \(name): \(scene.actions), \(scene.questions.count)")
            }
        }
        // "The other one too" is still about throwing things away.
        let files = Screen(version: 1, bundle: "files", windowID: 1, controls: [Control(id: 1, kind: .row, name: "Budget"), Control(id: 2, kind: .row, name: "Old budget"), Control(id: 3, kind: .command, name: "Move to Trash")])
        let less = files.after { ($0.version, $0.controls) = (2, $0.controls.filter { $0.id != 1 }) }, none = files.after { ($0.version, $0.controls) = (3, $0.controls.filter { $0.id == 3 }) }
        for (next, isAsked) in [("the old one too", false), ("and the old one", false), ("move the old one into tickets", true), ("now put the old one into tickets", true)] {
            var scene = Scene([files, less, none], ["throw the budget away": [.do(.press(3))], next: [.do(.press(3))]])
            scene.enter("throw the budget away")
            scene.enter(next)
            #expect(scene.actions == (isAsked ? [.press(3)] : [.press(3), .press(3)]) && scene.questions.count == (isAsked ? 1 : 0), "\(next): \(scene.actions), \(scene.questions.count)")
        }
    }

    @Test func anUndoThatComesLateIsStillAboutTheStep() {
        var page = Screen(version: 1, bundle: "write", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Text", value: "Hi"), Control(id: 2, kind: .button, name: "Rounder")], focus: 1)
        (page[1].isText, page.undo) = (true, "Undo Paste")
        let late = page.after { ($0.version, $0.undo) = (1, "Undo Corner Radius") }
        for (action, id) in [(Action.press(2), "make the edges softer"), (.type("hello"), "put a greeting there")] {
            var scene = Scene([page], [id: [.do(action)]])
            scene.enter(id)
            #expect(scene.actions == [action] && scene.brain.isAtRest)
            scene.send(.screen(late, after: nil))
            scene.enter("not like that")
            #expect(scene.asks.last?.canTakeBack == true, "\(id)")
            // By now they have written something themselves, and Undo is about that.
            scene.send(.screen(late.after { ($0[1].value, $0.undo) = ("Hi there", "Undo Typing") }, after: nil))
            scene.enter("and not like this")
            #expect(scene.asks.last?.canTakeBack == false, "\(id)")
        }
        // For a new name it comes in two goes: for the letters while the field is open, and for the name once it has closed. After that it is about something else.
        let naming = Screen(version: 1, bundle: "files", windowID: 1, controls: [Control(id: 1, kind: .row, name: "untitled folder"), Control(id: 2, kind: .field, name: "Name", value: "untitled folder")], focus: 2).after { $0.undo = "Undo New Folder" }
        let letters = naming.after { ($0.version, $0[2].value, $0.undo) = (2, "Receipts", "Undo Typing") }
        let closed = letters.after { ($0.version, $0.controls, $0.focus) = (3, [Control(id: 1, kind: .row, name: "Receipts")], nil) }, renamed = closed.after { $0.undo = "Undo Rename" }
        // In another window it is about something else too.
        let other = Screen(version: 4, bundle: "files", windowID: 2, controls: [Control(id: 9, kind: .row, name: "Photos")]).after { $0.undo = "Undo Rename" }
        for (later, isOurs) in [([closed, renamed], true), ([closed, renamed.after { $0[1].isChosen = true }], false), ([closed, renamed, closed.after { $0.undo = "Undo Move" }], false), ([other], false)] {
            var scene = Scene([naming, letters], ["call it Receipts": [.do(.set(2, "Receipts"))]])
            scene.enter("call it Receipts")
            scene.brain.presses += 1
            for new in later { scene.send(.screen(new, after: nil)) }
            scene.enter("not like that")
            #expect(scene.actions == [.set(2, "Receipts")] && scene.asks.last?.canTakeBack == isOurs, "\(later.map(\.undo))")
        }
        // Before the entry, other small things are brought up to date: how many files there are, and what can be done with them. The entry may even name the step.
        let files = Screen(version: 1, bundle: "files", windowID: 1, controls: [Control(id: 1, kind: .row, name: "Budget"), Control(id: 2, kind: .row, name: "Tickets"), Control(id: 3, kind: .button, name: "Move to Trash"),
                                                                              Control(id: 4, kind: .button, name: "2 files")]).after { $0.undo = "Undo Rename" }
        let less = files.after { ($0.version, $0.controls) = (2, $0.controls.filter { $0.id != 1 }) }, told = less.after { ($0[4].name, $0[3].isEnabled) = ("1 file", false) }
        for (undo, isTheirs) in [("Undo Move of Budget", false), ("Undo Delete", false), ("Undo Typing", true)] {
            var scene = Scene([files, less], ["get rid of the budget": [.do(.press(3))]])
            scene.enter("get rid of the budget")
            for new in [told, told.after { $0.undo = undo; if isTheirs { $0[2].value = "Hi" } }] { scene.send(.screen(new, after: nil)) }
            scene.enter("oh no, I need that")
            #expect(scene.actions == [.press(3)] && scene.asks.last?.canTakeBack == !isTheirs, "\(undo)")
        }
        // For a moment there may be nothing to take back at all. Then what comes next is about the step, unless they have done something themselves.
        for (undo, isTheirs) in [("Undo Move of Budget", false), ("Undo Delete", false), ("Undo Typing", true)] {
            var scene = Scene([files, less.after { $0.undo = nil }], ["get rid of the budget": [.do(.press(3))]])
            scene.enter("get rid of the budget")
            scene.send(.screen(told.after { $0.undo = undo; if isTheirs { $0[2].value = "Hi" } }, after: nil))
            scene.enter("oh no, I need that")
            #expect(scene.asks.last?.canTakeBack == !isTheirs, "\(undo) after nothing")
        }
        // It says what the step was, so it doesn't matter what else is new.
        var named = Scene([files, less], ["get rid of the budget": [.do(.press(3))]])
        named.enter("get rid of the budget")
        named.send(.screen(told.after { ($0[2].value, $0.undo) = ("Shared", "Undo Move of Budget") }, after: nil))
        named.enter("oh no, I need that")
        #expect(named.asks.last?.canTakeBack == true)
        // They were quicker than the entry. Nobody knows any more whose it is.
        var scene = Scene([page], ["make the edges softer": [.do(.press(2))]])
        scene.enter("make the edges softer")
        scene.send(.screen(late.after { $0[1].value = "Hi there" }, after: nil))
        scene.enter("not like that")
        #expect(scene.asks.last?.canTakeBack == false)
    }

    /// TextEdit says just "Undo" at first, and a second or two later "Undo Typing". As long as they have touched nothing since the step, that is still about the step.
    @Test func anUndoWithAnotherNameIsStillAboutTheStep() {
        let said = "add swimming goggles because I forget those", then = "add two pairs of swimming goggles because I forget those", all: [Action] = [.type("swimming goggles"), .key("undo"), .type("two pairs of swimming goggles")]
        let list = Screen(version: 1, app: "TextEdit", bundle: "editor", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: "Passport").with { $0.isText = true }], focus: 1)
        let bare = list.after { ($0.version, $0[1].value, $0.undo) = (2, "Passport Swimming goggles", "Undo") }, named = bare.after { $0.undo = "Undo Typing" }
        let other = named.after { $0[1].value = "Passport Swimming goggles Hat" }
        for (later, touches, isOurs) in [([named], 0, true), ([named], -1, true), ([named], 1, false), ([bare.after { $0.undo = nil }, named], 0, true), ([other], 0, false), ([other], 1, false), ([bare], 1, true)] {
            for isTyped in [false, true] {
                var scene = Scene([list, bare, list.after { $0.version = 3 }, named.after { ($0.version, $0[1].value) = (4, "Passport Two pairs of swimming goggles") }], [said: [.do(.type("swimming goggles"))], then: [.do(.type("two pairs of swimming goggles"))]])
                if isTyped { scene.enter(said) } else { scene.say(said); scene.pause() }
                #expect(scene.actions == [.type("swimming goggles")])
                scene.brain.presses += touches
                for new in later { scene.send(.screen(new, after: nil)) }
                if touches < 0 { scene.brain.presses -= touches }
                if isTyped { scene.enter("actually make that two pairs") } else { scene.say("Actually make that two pairs.", gap: 0.7); scene.pause() }
                #expect((scene.actions == all) == isOurs && scene.actions.contains(.key("undo")) == isOurs, "\(later.map(\.undo)) after \(touches): \(scene.actions)")
            }
        }
    }

    /// While somebody goes on talking, the ears only tell the words that two hearings agree on. That can be fewer than a moment before, and the last of them can be another one.
    @Test func aShorterHearingDoesNotBringDoneWordsBack() {
        for kept in 0...3 {
            for (more, moved) in [("", 0.0), ("s", 0), ("", 0.24), ("", 0.32), ("", -0.24)] {
                var scene = Scene([Self.inbox], ["open the kitchen quote": [.do(.press(5))], "archive the one from Theo": [.do(.press(3))]])
                scene.say("open the kitchen quote")
                scene.pause(0.6)
                #expect(scene.actions == [.press(5)] && scene.brain.isAtRest)
                var few = Array(scene.words.prefix(kept))
                if let last = few.last { few[kept - 1] = Word(last.text + more, last.start + moved, last.end + moved + (more.isEmpty ? 0 : 0.08)) }
                scene.say("archive the", gap: 0.25)
                scene.send(.heard(few, at: scene.clock + 0.1))
                scene.say("one from Theo")
                scene.pause()
                #expect(scene.asks.last { $0.done.isEmpty }?.said == "archive the one from Theo", "after \(kept) of the old words, \(more) \(moved)")
            }
        }
    }

    /// The list of controls only has the first 200 letters of a text. What comes after them counts just as much.
    @Test func whatTheyWroteInALongTextIsNotTakenBack() {
        func letter(_ more: String, _ undo: String?, _ version: Int) -> Screen {
            let text = String(repeating: "We had a good time at the lake, and the kids want to go back. ", count: 6) + more
            var screen = Screen(version: version, app: "TextEdit", bundle: "editor", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: String(text.prefix(200))).with { $0.isText = true }], focus: 1)
            (screen.text, screen.cursor, screen.undo) = (text, text.utf16.count..<text.utf16.count, undo)
            return screen
        }
        let said = "write see you on Friday", first = letter("", nil, 1), words = "See you on Friday"
        // They have typed on by hand. Or another program has put something there, and macOS counts no key for that.
        for (undo, more, later, presses) in [("Undo Typing", " or at the party", "Undo Typing", 16), ("Undo", ". Bring the red tent.", "Undo Paste", 0)] {
            for then in ["no wait", "actually make that Sunday"] {
                var scene = Scene([first, letter(words, undo, 2), first], [said: [.do(.type("see you on Friday"))]])
                scene.enter(said)
                scene.brain.presses += presses
                scene.send(.screen(letter(words + more, later, 3), after: nil))
                scene.enter(then)
                #expect(scene.actions.first == .type("see you on Friday") && !scene.actions.contains(.key("undo")), "\(later), \(then): \(scene.actions)")
            }
        }
        // Without that it is taken back, in a long text too.
        for then in ["no wait", "actually make that Sunday"] {
            var scene = Scene([first, letter(words, "Undo", 2), first], [said: [.do(.type("see you on Friday"))]])
            scene.enter(said)
            scene.send(.screen(letter(words, "Undo Typing", 2), after: nil))
            scene.enter(then)
            #expect(scene.actions.prefix(2) == [.type("see you on Friday"), .key("undo")] && scene.actions.dropFirst(2) == (then == "no wait" ? [] : [.type("see you on Sunday")]), "\(then): \(scene.actions)")
        }
        // They go on in another field by hand, and the app's Undo has the same name for that.
        func mail(_ subject: String, _ body: String, focus: Int, _ undo: String?, _ version: Int) -> Screen {
            Screen(version: version, app: "Mail", bundle: "mail", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Subject", value: subject), Control(id: 2, kind: .field, name: "Body", value: body).with { $0.isText = true }], focus: focus).after { $0.undo = undo }
        }
        for (action, body, isOurs) in [(Action.type("dinner on Friday"), "Hello Nora", false), (.set(1, "dinner on Friday"), "Hello Nora", false), (.type("dinner on Friday"), "", true)] {
            let said = "write dinner on Friday in the subject", first = mail("", "", focus: 1, nil, 1)
            var scene = Scene([first, mail("Dinner on Friday", "", focus: 1, "Undo Typing", 2), first], [said: [.do(action)]])
            scene.enter(said)
            scene.brain.presses += 13
            scene.send(.screen(mail("Dinner on Friday", body, focus: 2, "Undo Typing", 3), after: nil))
            scene.enter("no wait")
            #expect(scene.actions.contains(.key("undo")) == isOurs, "\(body): \(scene.actions)")
        }
        // A step that showed nothing, and then they write themselves.
        var scene = Scene([first], ["do that for me": [.do(.press(1))]])
        scene.enter("do that for me")
        scene.brain.presses += 2
        scene.send(.screen(letter("Hi", "Undo Typing", 2), after: nil))
        scene.enter("no wait")
        #expect(scene.actions == [.press(1)], "\(scene.actions)")
    }

    /// Many apps make curly quotes and long dashes of ours. Their own words after them stay all the same.
    @Test func whatTheyWroteAfterACurlyQuoteIsNotTakenBack() {
        func note(_ text: String, _ undo: String?, _ version: Int) -> Screen {
            var screen = Screen(version: version, app: "TextEdit", bundle: "editor", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: text).with { $0.isText = true }], focus: 1)
            (screen.text, screen.cursor, screen.undo) = (text, text.utf16.count..<text.utf16.count, undo)
            return screen
        }
        for (words, shown) in [("I'll be there at 7", "I\u{2019}ll be there at 7"), ("see you at 7 -- or 8", "See you at 7 \u{2014} or 8"), ("bring the \"big\" tent", "Bring the \u{201C}big\u{201D} tent"), ("\u{1F389}", "\u{1F389}")] {
            for more in [" with Nora", ""] {
                var scene = Scene([note("", nil, 1), note(shown, "Undo Typing", 2), note("", nil, 1)], ["write " + words: [.do(.type(words))]])
                scene.enter("write " + words)
                scene.brain.presses += more.count
                scene.send(.screen(note(shown + more, "Undo Typing", 3), after: nil))
                scene.enter("no wait")
                #expect(scene.actions == [.type(words)] + (more.isEmpty ? [.key("undo")] : []), "\(shown + more): \(scene.actions)")
            }
        }
    }

    /// In a browser Undo is just called "Undo". They have filled in the subject by hand and come back to the text, or typed on after something was pasted.
    @Test func whatTheyWroteOnAPageIsNotTakenBack() {
        func mail(_ subject: String, _ body: String, focus: Int, _ version: Int) -> Screen {
            Screen(version: version, app: "Google Chrome", bundle: "chrome", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Subject", value: subject).with { $0.isWeb = true },
                                                                                                     Control(id: 2, kind: .field, name: "Body", value: body).with { ($0.isText, $0.isWeb) = (true, true) }], focus: focus).after { ($0.undo, $0.text) = ("Undo", focus == 2 ? body : subject) }
        }
        for (said, action) in [("write see you on Friday", Action.type("see you on Friday")), ("paste that here", .key("paste"))] {
            for (subject, more, presses) in [("Our trip", "", 20), ("", " at noon", 8), ("", "", 2), ("Draft", "", 0)] {
                var scene = Scene([mail("", "", focus: 2, 1), mail("", "See you on Friday", focus: 2, 2), mail(subject, "", focus: 2, 1)], [said: [.do(action)]])
                scene.enter(said)
                scene.brain.presses += presses
                scene.send(.screen(mail(subject, "See you on Friday", focus: 1, 3), after: nil))
                scene.send(.screen(mail(subject, "See you on Friday" + more, focus: 2, 4), after: nil))
                scene.enter("no wait")
                #expect(scene.actions == [action] + (presses > 2 ? [] : [.key("undo")]), "\(subject)\(more), \(presses): \(scene.actions)")
            }
        }
    }

    /// Nothing was sent, printed or thrown away, so the words stay where they are. "No, don't write that" and "no, don't change it" are about what was done.
    @Test func whatWasWrittenStaysWhenTheyOnlyDontWantItSent() {
        func note(_ text: String, _ undo: String?, _ version: Int) -> Screen {
            var screen = Screen(version: version, app: "Mail", bundle: "mail", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: text).with { $0.isText = true }], focus: 1)
            (screen.text, screen.cursor, screen.undo) = (text, text.utf16.count..<text.utf16.count, undo)
            return screen
        }
        for (said, words, then, isTakenBack) in [("write see you tonight", "see you tonight", "no, don't send it", false), ("write see you tonight", "see you tonight", "no, do not send it yet", false), ("write see you tonight", "see you tonight", "no, don't print", false),
                                                 ("write see you tonight", "see you tonight", "no, keep it like that", false), ("write see you tonight", "see you tonight", "no, leave it", false), ("write please send the box", "please send the box", "no, don't send it", false),
                                                 ("write see you tonight", "see you tonight", "no, leave it, it's fine", false), ("write see you tonight", "see you tonight", "no, don't change it", false),
                                                 ("write see you tonight", "see you tonight", "no, don't write that", true), ("write see you tonight", "see you tonight", "no, don't", true), ("write see you tonight", "see you tonight", "no, undo that", true),
                                                 ("write see you tonight", "see you tonight", "no, don't send it, undo that", true), ("write see you tonight", "see you tonight", "no, leave that out", true), ("write see you tonight", "see you tonight", "no, don't leave it", true),
                                                 ("write see you tonight", "see you tonight", "no, leave it as it was", true), ("change oak to pine", "pine", "no, don't change it", true), ("change oak to pine", "pine", "no, don't replace it", true)] {
            for wait in [0.7, 4] {
                var scene = Scene([note("", nil, 1), note(words, "Undo Typing", 2), note("", nil, 3)], [said: [.do(.type(words))]])
                scene.say(said)
                scene.pause(wait)
                scene.say(then, gap: 0.3)
                scene.pause(3)
                #expect(scene.actions == [.type(words)] + (isTakenBack ? [.key("undo")] : []), "\(said), \(then), \(wait): \(scene.actions)")
            }
        }
    }

    /// What stays can still be corrected afterwards.
    @Test func whatStayedCanStillBeCorrected() {
        for wait in [0.7, 4] {
            var scene = Scene([Self.inbox], ["write see you on Friday": [.do(.type("see you on Friday"))], "write see you on Saturday": [.do(.type("see you on Saturday"))]])
            scene.say("write see you on Friday")
            scene.pause(wait)
            scene.say("no, don't send it yet", gap: 0.3)
            scene.pause()
            scene.say("make that Saturday", gap: 0.7)
            scene.pause()
            #expect(scene.actions == [.type("see you on Friday"), .key("undo"), .type("see you on Saturday")], "\(wait)")
        }
    }

    /// "7:30" isn't "7" and a "30" that comes after it, so the first one goes before the right one is written.
    @Test func halfPastSevenIsAnotherWordThanSeven() {
        for (first, then, right) in [("dinner is at 7", "no, 7:30", "dinner is at 7:30"), ("lunch is 12 dollars", "no, 12.50", "lunch is 12.50 dollars"), ("see you on Friday", "no, Saturday", "see you on Saturday")] {
            var scene = Scene([Self.inbox], ["write " + first: [.do(.type(first))], "write " + right: [.do(.type(right))]])
            scene.say("write " + first)
            scene.pause()
            scene.say(then, gap: 0.7)
            scene.pause()
            #expect(scene.actions == [.type(first), .key("undo"), .type(right)], "\(then): \(scene.actions)")
        }
    }

    @Test func oneSpokenNoTakesBackOnlyOneStep() {
        let first = Self.inbox.after { $0[7].value = "on" }, both = first.after { $0[8].value = "on" }
        let request = "enable both switches", once: [Action] = [.set(7, "on"), .set(8, "on"), .set(8, "off")]
        for (again, shift) in [("no go to the blue page", 0.3), ("no go to blue", -0.27), ("no open the green page", 0.1), ("no wait go to blue page", 0.12)] {
            var scene = Scene([Self.inbox, first, both, first, Self.inbox], [request: [.do(.set(7, "on")), .do(.set(8, "on"))]])
            scene.say(request)
            scene.pause(3)
            scene.isSlow = true
            let start = scene.clock + 1
            scene.say("no go to blue page", gap: 1)
            #expect(scene.actions == once)
            scene.isThinking = true
            scene.clock += 1
            scene.hearAgain(again, from: start, late: shift)
            scene.pause()
            scene.finishSteps()
            scene.pause()
            #expect(scene.actions == once, "\(again)")
            #expect(scene.asks.last?.canTakeBack == false)
            scene.say("no", gap: 1)
            scene.pause()
            #expect(scene.actions == once + [.set(7, "off")])
        }
        var scene = Scene([Self.inbox, first, both, first, Self.inbox], [request: [.do(.set(7, "on")), .do(.set(8, "on"))]])
        scene.say(request)
        scene.pause(3)
        scene.isSlow = true
        scene.say("no", gap: 1)
        scene.pause()
        scene.say("no", gap: 1)
        scene.pause()
        scene.finishSteps()
        #expect(scene.actions == once + [.set(7, "off")])
    }

    /// They said it too late, so it is done already. Then they want it back.
    @Test func noWaitRightAfterAStepTakesItBack() {
        let on = Self.inbox.after { $0[7].value = "on" }, answers = ["put the wireless on": [Scene.Answer.do(.set(7, "on"))]]
        for no in ["no wait", "never mind", "oh no don't"] {
            // The request may still be open, or over by now.
            for pause in [0.7, 4] {
                var scene = Scene([Self.inbox, on, Self.inbox], answers)
                scene.say("put the wireless on")
                scene.pause(pause)
                scene.say(no)
                scene.pause(0.5)  // "The other one" may still follow.
                #expect(scene.actions == [.set(7, "on")], "\(no)")
                scene.pause(0.7)
                #expect(scene.actions == [.set(7, "on"), .set(7, "off")] && scene.troubles.isEmpty, "\(no)")
                // One no takes back one step.
                scene.say(no, gap: 1)
                scene.pause()
                #expect(scene.actions.count == 2 && scene.troubles.isEmpty, "\(no)")
                scene.say("get rid of that", gap: 4)
                #expect(scene.asks.last?.before == [Earlier(said: "put the wireless on")], "\(no)")
            }
        }
        var typed = Scene([Self.inbox, on, Self.inbox], answers)
        typed.enter("put the wireless on")
        typed.enter("never mind")
        #expect(typed.actions == [.set(7, "on"), .set(7, "off")])
    }

    /// A new folder and its name are two steps to the app, and one thing to everybody else.
    @Test func whatOnlyBelongsToTheStepBeforeIsTakenBackWithIt() {
        let start = Self.inbox.after { $0.undo = nil }, name = Control(id: 70, kind: .field, name: "Name", value: "untitled folder")
        func made(_ new: Control, _ undo: String?) -> Screen { start.after { ($0.controls, $0.focus, $0.undo) = ($0.controls + [new], new.kind == .field ? new.id : nil, undo) } }
        let naming = made(name, "Undo New Folder"), named = made(Control(id: 71, kind: .row, name: "Bills"), "Undo Rename"), unnamed = made(Control(id: 71, kind: .row, name: "untitled folder"), "Undo New Folder")
        let answers = ["make a place for the bills": [Scene.Answer.do(.press(3)), .do(.set(70, "Bills"))]], both: [Action] = [.press(3), .set(70, "Bills"), .key("undo"), .key("undo")]
        for pause in [0.7, 4] {  // The request may still be open, or over by now.
            var scene = Scene([start, naming, named, unnamed, start], answers)
            scene.say("make a place for the bills")
            scene.pause(pause)
            scene.say("no wait")
            scene.pause()
            #expect(scene.actions == both && scene.troubles.isEmpty, "\(pause)")
        }
        // The app may only say after the first undo what the next one is for.
        var late = Scene([start, naming.after { $0.undo = nil }, named, unnamed, start], answers)
        for line in ["make a place for the bills", "no wait"] { late.enter(line) }
        #expect(late.actions == both && late.troubles.isEmpty)
        // One undo was enough for both. The next one would be about something older.
        for undo in [nil, "Undo Archive"] {
            var once = Scene([start, naming, named, start.after { $0.undo = undo }], answers)
            for line in ["make a place for the bills", "no wait"] { once.enter(line) }
            #expect(once.actions == Array(both.dropLast()) && once.troubles.isEmpty)
        }
    }

    /// "Hide the work calendar... no, hide the home one": the work calendar has to come back. Then it is as if they had never said it.
    @Test func whatTheyTookBackIsPutBackBeforeAnythingElse() {
        let on = Self.inbox.after { $0[7].value = "on" }, off = on.after { $0[7].value = "off" }, both = off.after { $0[8].value = "on" }
        let answers = ["put the wireless on": [Scene.Answer.do(.set(7, "on"))], "turn on the headphones": [.do(.set(8, "on"))]], all: [Action] = [.set(7, "on"), .set(7, "off"), .set(8, "on")]
        // The request may still be open, or over by now.
        for pause in [0.7, 4] {
            var scene = Scene([Self.inbox, on, off, both], answers)
            scene.say("put the wireless on")
            scene.pause(pause)
            scene.say("no turn")
            #expect(scene.actions == [.set(7, "on")] && !scene.asks.contains { $0.said == "turn" })
            // While they are still saying what they want instead, it goes back.
            scene.say("on")
            #expect(scene.actions == [.set(7, "on"), .set(7, "off")])
            scene.say("the headphones")
            #expect(scene.asks.last { $0.done.isEmpty }.map { $0.said == "turn on the headphones" && $0.before == [Earlier(said: "put the wireless on")] } == true)
            scene.pause()
            #expect(scene.actions == all && scene.troubles.isEmpty)
            // The next one only hears about what counts.
            scene.say("get rid of that", gap: 4)
            #expect(scene.asks.last?.before == [Earlier(said: "turn on the headphones", did: "set \"Bluetooth\" to \"on\"")])
        }
        // Typed, and by somebody who starts again right after they had stopped listening.
        var scene = Scene([Self.inbox, on, off, both], answers)
        scene.enter("put the wireless on")
        var second = Scene([on, off, both], answers, after: scene.brain)
        scene.enter("no, turn on the headphones")
        #expect(scene.actions == all)
        second.say("no turn on the headphones", gap: 2)
        second.pause()
        #expect(second.actions == Array(all.dropFirst()))
    }

    @Test func onlyThePartTheyCorrectIsPutBack() {
        let start = Self.inbox.after { $0[1].isChosen = true }
        let gone = Self.drafts.after { $0[2].isChosen = true; $0.controls.append(Control(id: 16, kind: .row, name: "Rent letter")) }, archived = gone.after { $0.controls.removeAll { $0.id == 15 }; $0.undo = "Undo Archive" }
        var scene = Scene([start, gone, archived, gone], ["open drafts": [.do(.press(2))], "open drafts and archive the unfinished one": [.do(.press(2)), .do(.press(15))], "open drafts and archive the rent one": [.do(.press(2)), .do(.press(16))]])
        scene.say("open drafts and")
        scene.pause(0.4)
        #expect(scene.actions == [.press(2)])
        scene.say("archive the unfinished one")
        scene.pause()
        scene.say("no the rent one", gap: 0.5)
        #expect(scene.brain.heard == "Archive the rent one")
        scene.pause()
        #expect(scene.actions == [.press(2), .press(15), .key("undo"), .press(16)])
    }

    /// When the same words are heard differently a moment later, nobody has changed their mind.
    @Test func whatIsHeardDifferentlyIsNotTakenBack() {
        let on = Self.inbox.after { $0[7].value = "on" }
        var scene = Scene([Self.inbox, on], ["flip the wireless switch": [.do(.set(7, "on"))]])
        scene.say("flip the wireless switch")
        scene.pause(0.4)
        #expect(scene.actions == [.set(7, "on")])
        scene.hearAgain("lip the wireless switch please", from: 0.1)
        scene.pause()
        #expect(scene.actions == [.set(7, "on")])
    }

    /// They changed their mind before the step, and once more after it.
    @Test func theSecondChangeOfMindCountsToo() {
        let on = Self.inbox.after { $0[7].value = "on" }, off = on.after { $0[7].value = "off" }
        var scene = Scene([Self.inbox, on, off], ["put the wireless on": [.do(.set(7, "on"))], "turn on the headphones": [.do(.set(8, "on"))]])
        scene.say("open drafts no wait put the wireless on")
        scene.pause(4)
        scene.say("no turn on the headphones")
        scene.pause()
        #expect(scene.actions == [.set(7, "on"), .set(7, "off"), .set(8, "on")])
        // One no is about one step, even when they say what they want instead.
        let two = on.after { $0[8].value = "on" }
        for (no, rest) in [("no open the kitchen one", [Action.press(5)]), ("no wait", [])] {
            scene = Scene([Self.inbox, on, two, on, off], ["put on the wireless and the headphones": [.do(.set(7, "on")), .do(.set(8, "on"))], "open the kitchen one": [.do(.press(5))]])
            scene.say("open drafts no wait put on the wireless and the headphones")
            scene.pause(4)
            scene.say(no)
            scene.pause()
            #expect(scene.actions == [.set(7, "on"), .set(8, "on"), .set(8, "off")] + rest, "\(no)")
        }
        // What they had taken back before that stays taken back, even when nobody knows what the new words are about.
        scene = Scene([Self.inbox], ["go to drafts": [.do(.press(2))], "go to drafts and": [.do(.press(2))]])
        scene.say("open the list no wait go to drafts and")
        #expect(scene.actions == [.press(2)])
        scene.say("no the kitchen one")
        #expect(scene.asks.last.map { $0.said == "go to drafts and no the kitchen one" && $0.before == [Earlier(said: "open the list")] } == true)
    }

    /// With a box in front and nothing to put back, they may mean the box.
    @Test func neverMindMayBeAboutTheBoxInFront() {
        let box = Self.inbox.after { $0.dialog = "Print"; $0.controls.append(Control(id: 60, kind: .button, name: "Cancel", part: .dialog)) }
        for (first, pause) in [("go to the bottom and", 0.1), ("go to the bottom", 4)] {  // While the request still goes on, and when it's over.
            var scene = Scene([box], ["go to the bottom": [.do(.scroll(.bottom))], "go to the bottom and": [.do(.scroll(.bottom))], "never mind": [.do(.press(60))],
                                      "go to the bottom and never mind": [.do(.scroll(.bottom)), .do(.press(60))]])
            scene.say(first)
            scene.pause(pause)
            #expect(scene.actions == [.scroll(.bottom)])
            scene.say("never mind")
            scene.pause()
            #expect(scene.actions == [.scroll(.bottom), .press(60)] && scene.troubles.isEmpty, "\(first)")
            // Something else is something else, whatever is in front.
            scene = Scene([box], ["go to the bottom": [.do(.scroll(.bottom))], "go to the bottom and": [.do(.scroll(.bottom))]])
            scene.say(first)
            scene.pause(pause)
            scene.say("no open the kitchen one")
            #expect(scene.asks.last?.said == "open the kitchen one")
            // A box that the step has opened goes away again.
            scene = Scene([Self.inbox, box, Self.inbox], ["show that in the usual way": [.do(.press(2))], "show that in the usual way and": [.do(.press(2))]])
            scene.say(first.hasSuffix("and") ? "show that in the usual way and" : "show that in the usual way")
            scene.pause(pause)
            scene.say("never mind")
            scene.pause()
            #expect(scene.actions == [.press(2), .key("escape")] && !scene.asks.contains { $0.said.hasSuffix("never mind") }, "\(first)")
        }
    }

    @Test func aNoToSomebodyElsePutsNothingBack() {
        let on = Self.inbox.after { $0[7].value = "on" }
        for said in ["no that's fine", "no I'm on the phone", "sorry open the kitchen one", "actually open the kitchen one"] {
            var scene = Scene([Self.inbox, on], ["put the wireless on": [.do(.set(7, "on"))]])
            scene.say("put the wireless on")
            scene.pause(4)
            scene.say(said)
            scene.pause()
            #expect(scene.actions == [.set(7, "on")], "\(said)")
            #expect(scene.asks.last?.said == said && scene.asks.last?.before == [Earlier(said: "put the wireless on", did: "set \"Wi-Fi\" to \"on\"")], "\(said)")
        }
    }

    /// Nobody knows how to put it back. Then the rest is done anyway, and the model hears what has been done.
    @Test func itGoesOnWhenItCannotPutItBack() {
        let gone = Self.inbox.after { $0.controls.remove(at: 4) }
        var scene = Scene([Self.inbox, gone], ["get rid of that": [.do(.press(3))], "open the one from Theo": [.do(.double(6))]])
        scene.say("get rid of that")
        scene.pause(4)
        scene.say("no open the one from Theo")
        scene.pause()
        #expect(scene.actions == [.press(3), .double(6)] && scene.troubles.isEmpty)
        #expect(scene.asks.last { $0.done.isEmpty }?.before == [Earlier(said: "get rid of that", did: "pressed \"Archive\"")])
    }

    @Test func aNoThatIsAboutSomethingElseTakesNothingBack() {
        let on = Self.inbox.after { $0[7].value = "on" }, answers = ["put the wireless on": [Scene.Answer.do(.set(7, "on"))], "get this email on its way": [.init(.press(4), 0.95)]]
        var scene = Scene([Self.inbox, on], answers)
        scene.say("put the wireless on")
        scene.pause()
        // Stopping isn't taking back.
        scene.say("stop")
        scene.pause()
        #expect(scene.actions == [.set(7, "on")])
        // By now they may be talking to somebody else. The model decides.
        scene = Scene([Self.inbox, on], answers)
        scene.say("put the wireless on")
        scene.pause(15)
        scene.say("no wait")
        scene.pause()
        #expect(scene.actions == [.set(7, "on")] && scene.asks.last?.said == "no wait")
        // This no is about the question.
        scene = Scene([Self.inbox, on], answers)
        scene.say("put the wireless on")
        scene.pause(4)
        scene.say("get this email on its way")
        scene.pause()
        for _ in 0..<2 {
            scene.say("no", gap: 1)
            scene.pause()
        }
        #expect(scene.actions == [.set(7, "on")] && !scene.questions.isEmpty)
    }

    /// A long request can take the app longer than that. What counts is when the last step was done, and not when they said it.
    @Test func aNoRightAfterALongRequestIsAboutItsLastStep() {
        var scene = Scene([Self.inbox, Self.inbox.after { $0[7].value = "on" }], ["put the wireless on": [.do(.set(7, "on"))]])
        scene.isSlow = true
        scene.say("put the wireless on")
        scene.pause(15)
        scene.brain.sinceHeard = 12
        scene.finishSteps()
        scene.brain.sinceHeard = 0
        scene.say("no wait")
        scene.pause()
        #expect(scene.actions == [.set(7, "on"), .set(7, "off")])
    }

    /// Also while nobody knows yet whether there is more to do.
    @Test func aNoRightAfterWritingTakesItBack() {
        let note = Screen(version: 1, bundle: "notes", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Note").with { $0.isText = true }], focus: 1)
        let written = note.after { ($0[1].value, $0.undo) = ("see you at nine", "Undo Typing") }
        var scene = Scene([note, written, note], ["write see you at nine": [.do(.type("see you at nine"))]])
        scene.isSlow = true
        scene.say("write see you at nine")
        scene.pause(0.7)
        scene.isThinking = true
        scene.finishSteps()
        scene.say("no wait")
        scene.pause()
        #expect(scene.actions == [.type("see you at nine"), .key("undo")] && scene.troubles.isEmpty && scene.brain.isAtRest)
    }

    @Test func itSaysWhenItCannotTakeSomethingBack() {
        var scene = Scene([Self.inbox, Self.inbox.after { $0.controls.remove(at: 4) }], ["get rid of that": [.do(.press(3))]])
        scene.say("get rid of that")
        scene.pause(0.7)
        scene.say("no wait")
        scene.pause()
        #expect(scene.actions == [.press(3)] && scene.troubles == [.cannotUndo])
    }

    @Test func whatOpenedABoxIsTakenBackByClosingIt() {
        let box = Self.inbox.after { $0.dialog = "Print"; $0.controls.append(Control(id: 60, kind: .button, name: "Cancel", part: .dialog)) }
        #expect(undo(.press(3), Self.inbox, box) == .key("escape"))
        #expect(undo(.press(3), Self.inbox, Self.inbox.after { $0.controls.append(Control(id: 60, kind: .command, name: "Copy", part: .menu)) }) == .key("escape"))
        // It is closed by now, and Escape would do something else.
        #expect(undo(.press(3), Self.inbox, box, later: Self.inbox.after { $0.version = 9 }) == nil)
        // It was open before.
        #expect(undo(.press(3), box, box.after { $0.controls.remove(at: 4) }) == nil)
    }

    @Test func nothingIsTakenBackTwice() {
        let sent = Self.inbox.after { $0.undo = "Undo Archive" }
        var scene = Scene([Self.inbox, sent, Self.inbox], ["get rid of that": [.do(.press(3))], "undo that": [.do(.takeBack)], "take it back": [.do(.takeBack)]])
        scene.enter("get rid of that")
        scene.enter("undo that")
        scene.enter("take it back")
        #expect(scene.actions == [.press(3), .key("undo")])
        #expect(scene.asks.last?.canTakeBack == false)
        scene = Scene([Self.inbox, sent, Self.inbox], ["get rid of that": [.do(.press(3))], "undo that": [.do(.takeBack)]])
        for line in ["get rid of that", "undo that", "no wait"] { scene.enter(line) }
        #expect(scene.actions == [.press(3), .key("undo")] && scene.troubles.isEmpty)
    }

    @Test func plainUndoTakesBackTheLastStepToo() {
        var scene = Scene([Self.inbox, Self.inbox.after { $0[7].value = "on" }], ["put the wireless on": [.do(.set(7, "on"))]])
        scene.enter("put the wireless on")
        scene.enter("undo")
        #expect(scene.actions == [.set(7, "on"), .set(7, "off")])
        // With nothing to take back it is the app's own Undo.
        scene = Scene([Self.inbox])
        scene.enter("undo")
        #expect(scene.actions == [.key("undo")])
    }

    // MARK: Questions

    @Test func sendingAsksFirst() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.say("get this email on its way")
        scene.pause()
        #expect(scene.actions.isEmpty)
        guard case .asking(.sure(let step, nil)) = scene.brain.phase else { Issue.record("no question"); return }
        #expect(step.control?.name == "Send")
        // That could have come from a video.
        scene.say("yes", gap: 1)
        scene.pause()
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
        scene.say("send it", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(4)] && scene.brain.isAtRest)
    }

    @Test func theReasonForACorrectionIsNotAnotherDestination() {
        let request = "send it", reply = "no, Nora, and it's in Drafts"
        var scene = Scene([Self.inbox], [request: [.do(.press(4))], request + " " + reply: [.do(.press(2))]])
        scene.enter(request)
        scene.enter(reply)
        #expect(scene.actions.isEmpty)
        #expect(scene.asks.last?.said.contains("Drafts") == false)
    }

    @Test func aPauseAfterARefusalDoesNotTurnItsExplanationIntoARequest() {
        let rest = "the first one and I keep it in Notes"
        var scene = Scene([Self.inbox], ["send it": [.do(.press(4))], rest: [.do(.open(app: "Notes"))]])
        scene.say("send it")
        scene.pause()
        #expect(scene.brain.isAsking)
        scene.say("no,", gap: 1)
        scene.pause(0.3)
        scene.say(rest)
        scene.pause()
        #expect(scene.actions.isEmpty)
    }

    @Test func theRestOfAnAnswerCanFollowAPause() {
        let request = "show the unsent ones", rest = "the one from Theo"
        var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])], request + " " + rest: [.allDone, .do(.press(3))]])
        scene.say(request)
        scene.pause()
        scene.say("the first one,")
        scene.pause(0.3)
        scene.say(rest)
        scene.pause()
        #expect(scene.actions == [.press(2)])
        #expect(!scene.asks.contains { $0.said.contains("Theo") })
    }

    @Test func aLateFinishDoesNotTakeTheNextWordWithIt() {
        var scene = Scene([Self.inbox])
        scene.isThinking = true
        scene.say("move mountains")
        scene.pause(Gate.forget)
        scene.answer()
        scene.isThinking = true
        scene.hearAgain("write a note", from: scene.clock - 0.5)
        scene.pause()
        #expect(scene.asks.last?.said == "write a note")
    }

    @Test func aNameAndACommaCanStartAnExplanation() {
        var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
        scene.say("send it")
        scene.pause()
        scene.say("no, Theo,", gap: 1)
        scene.pause(0.3)
        scene.say("it's the one I always use")
        scene.pause()
        #expect(!scene.asks.contains { $0.said.contains("always") })
    }

    @Test func aCorrectionAfterTheReasonForAChoiceIsStillHeard() {
        var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
        scene.say("send it")
        scene.pause()
        scene.say("no, Theo,", gap: 1)
        scene.pause(0.3)
        scene.say("the one from Nora")
        scene.say("no open Drafts", gap: 0.4)
        scene.pause()
        #expect(scene.actions == [.press(2)] || scene.asks.contains { $0.said.hasSuffix("open Drafts") })
    }

    @Test func aShortAnswerCanMoveAsFarAsThePause() {
        let request = "turn on the wireless and open my mail"
        var scene = Scene([Self.inbox, Self.inbox.after { $0[7].value = "on" }],
                          [request: [.do(.set(7, "on")), .init(.press(1), 0.4, or: [(.press(2), 0.35)])]])
        scene.say(request)
        scene.pause()
        #expect(scene.brain.isAsking)
        scene.say("noise", gap: 1)
        let first = scene.words.removeLast()
        scene.words.append(Word(first.text, first.start - 0.15, first.end - 0.15))
        scene.pause(0.3)
        scene.words[scene.words.count - 1] = Word("no", first.start + 0.15, first.end + 0.15)
        scene.pause()
        #expect(scene.actions == [.set(7, "on")])
    }

    @Test func losingANameDoesNotChooseTheSelectedRow() {
        var scene = Scene([Self.inbox.after { $0[5].isChosen = true }])
        scene.say("archive Theo")
        scene.hearAgain("archive", from: 0.1)
        scene.pause(Gate.doubt)
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
    }

    @Test func anEarlierStopCannotCancelANewAnswer() {
        var scene = Scene([Self.inbox], ["send it": [.do(.press(4))], "open Theo": [.do(.double(6))]])
        scene.isThinking = true
        scene.enter("send it")
        scene.send(.typed("forget it"))
        scene.answer()
        #expect(scene.brain.isAsking)
        scene.send(.entered)
        scene.isThinking = false
        scene.enter("no, open Theo")
        #expect(scene.actions == [.double(6)])
    }

    @Test func aRevisedCorrectionTakesBackOnlyOneStep() {
        let request = "scroll down and turn on the wireless"
        let on = Self.inbox.after { $0[7].value = "on" }
        var scene = Scene([Self.inbox, Self.inbox, on, Self.inbox], [request: [.do(.scroll(.down)), .do(.set(7, "on"))]])
        scene.enter(request)
        scene.isThinking = true
        scene.clock = scene.brain.now + 8
        let start = scene.clock
        scene.clock += 1.2
        scene.hearAgain("no wait, open plans", from: start)
        scene.pause(0.3)
        scene.hearAgain("nowait, open plans", from: start)
        scene.hearAgain("no wait, open plans", from: start, late: 0.1)
        scene.hearAgain("nos wait, open plans", from: start, late: 0.1)
        scene.pause()
        #expect(scene.actions == [.scroll(.down), .set(7, "on"), .set(7, "off")])
    }

    @Test func aReheardRefusalStillBelongsToTheQuestion() {
        let request = "turn on the wireless and send it"
        var scene = Scene([Self.inbox, Self.inbox.after { $0[7].value = "on" }], [request: [.do(.set(7, "on")), .do(.press(4))]])
        scene.say(request)
        scene.pause()
        #expect(scene.brain.isAsking)
        scene.say("no", gap: 1)
        scene.pause(0.3)
        let start = scene.words.last!.start
        scene.send(.heard(scene.words.dropLast() + [Word("noise", start + 0.15, start + 0.4)], at: scene.clock))
        scene.pause()
        #expect(scene.actions == [.set(7, "on")])
    }

    @Test func changingTheSpellingOfNoDoesNotUndoTheStepBeforeTheCard() {
        let request = "turn on the wireless and send it"
        var scene = Scene([Self.inbox, Self.inbox.after { $0[7].value = "on" }], [request: [.do(.set(7, "on")), .do(.press(4))]])
        scene.say(request)
        scene.pause()
        scene.isThinking = true
        scene.say("open plans", gap: 1)
        scene.pause(0.3)
        let start = scene.words.dropLast().last!.start - 0.3
        scene.hearAgain("no open plans", from: start)
        scene.pause()
        #expect(scene.actions == [.set(7, "on")])
    }

    @Test func aNoToAQuestionLeavesTheEarlierStepAlone() {
        let before = Self.inbox.after { $0[1].isChosen = true }, after = before.after { ($0[1].isChosen, $0[2].isChosen) = (false, true) }
        let request = "show the overview, then open the old plan"
        let answers = [request: [Scene.Answer.do(.press(2)), .init(.press(5), 0.4, or: [(.press(6), 0.35)])]]
        for typed in [false, true] {
            var scene = Scene([before, after, before], answers)
            scene.enter(request)
            #expect(scene.brain.isAsking && scene.actions == [.press(2)])
            scene.isThinking = true
            if typed { scene.enter("no, the new plan") } else { scene.hold("no, the new plan") }
            #expect(!scene.brain.isAsking && scene.actions == [.press(2)])
            #expect(scene.asks.last?.canTakeBack == false)
            if typed { scene.enter("no") } else { scene.say("no", gap: 1); scene.pause() }
            #expect(scene.actions == [.press(2), .press(1)])
        }

        for order in ["undo that", "go back"] {
            var scene = Scene([before, after, before], answers)
            scene.answers[order] = [.do(.takeBack)]
            scene.enter(request)
            scene.enter(order)
            #expect(scene.actions == [.press(2), order == "go back" ? .key("back") : .press(1)])
        }

        for gone in [Brain.Event.refused, .screen(after.after { $0.controls.removeAll { $0.id == 5 } }, after: nil)] {
            var scene = Scene([before, after, before], answers)
            scene.say(request)
            scene.pause()
            #expect(scene.brain.isAsking)
            scene.isThinking = true
            scene.say("no, the new plan", gap: 1)
            scene.send(gone)
            scene.pause()
            #expect(!scene.brain.isAsking && scene.actions == [.press(2)])
        }
    }

    @Test func sayingNoDropsTheQuestionAndGoesOn() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)], "open the wireless settings": [.do(.press(5))]])
        scene.say("get this email on its way")
        scene.pause()
        scene.say("no open the wireless settings", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(5)] && scene.effects.contains(.questionGone) && !scene.brain.isAsking)
        // Only a no is the end of it.
        scene.say("get this email on its way", gap: 1)
        scene.pause()
        scene.say("no", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(5)] && scene.brain.isAtRest)
    }

    /// The words of a no can hold a whole order: "don't delete Budget.pdf" must not turn into "delete Budget.pdf".
    @Test(arguments: ["don't archive the kitchen quote", "No, don't archive the kitchen quote.", "do not archive the kitchen quote", "never archive the kitchen quote", "no thanks", "not now", "don't", "no, not yet"])
    func aNoIsNeverTurnedIntoARequest(_ said: String) {
        for isTyped in [false, true] {
            var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)], "archive the kitchen quote": [.do(.press(3))], "archive the kitchen quote.": [.do(.press(3))]])
            if isTyped { scene.enter("get this email on its way") } else { scene.say("get this email on its way"); scene.pause() }
            #expect(scene.brain.isAsking)
            let asks = scene.asks.count
            if isTyped { scene.enter(said) } else { scene.say(said, gap: 1); scene.pause() }
            #expect(scene.actions.isEmpty && scene.brain.isAtRest && scene.asks.count == asks, "\(said), typed: \(isTyped)")
        }
        // What comes after it still counts.
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)], "show my drafts": [.do(.press(2))]])
        scene.enter("get this email on its way")
        scene.enter("don't send it, show my drafts")
        #expect(scene.actions == [.press(2)])
    }

    /// Whoever says no doesn't want to be asked the same thing again.
    @Test func whatTheySaidNoToIsNotOfferedAgain() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)], "save it first": [.do(.press(3)), .do(.press(4))]])
        scene.enter("get this email on its way")
        scene.enter("no save it first")
        #expect(scene.asks.last { $0.done.isEmpty }?.besides.map(\.action) == [.press(4)])
        // Something else has been done, so it can be the next step now. But not without asking.
        #expect(scene.actions == [.press(3)] && scene.brain.isAsking && !scene.ahead.contains { ask in ask.besides.contains { $0.action == .press(4) } })
        // Saying more about it is no no.
        scene = Scene([Self.inbox], ["the unsent ones": [.init(.press(2), 0.3)]])
        scene.enter("the unsent ones")
        scene.enter("from last week")
        #expect(scene.asks.last?.said == "the unsent ones from last week" && scene.asks.last?.besides == [])
        // With several to choose from, nobody knows which of them a no is about.
        scene = Scene([Self.inbox], ["open the letter": [.init(.press(5), 0.4, or: [(.press(6), 0.35)])]])
        scene.enter("open the letter")
        scene.enter("no the one about the walk")
        #expect(scene.asks.last?.besides == [])
    }

    @Test func aNoWhileItIsBusyStopsIt() {
        for stop in ["no wait", "stop", "don't"] {
            var scene = Scene([Self.inbox], ["both of them and then archive": [.do(.press(5)), .do(.press(6)), .do(.press(3))]])
            scene.say("both of them and then archive")
            scene.isSlow = true
            scene.pause(0.7)
            let done = scene.actions.count
            scene.say(stop, gap: 0.1)
            scene.pause()
            scene.finishSteps()
            scene.pause()
            #expect(done > 0 && scene.actions.count == done, "\(stop)")
        }
    }

    @Test func moreAboutTheSameThingBelongsToTheSameRequest() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)], "get this email on its way no the one from Theo": [.do(.press(6))]])
        scene.say("get this email on its way")
        scene.pause()
        scene.say("no the one from Theo", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(6)])
    }

    @Test func aQuestionGoesAwayWithItsButton() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.say("get this email on its way")
        scene.pause()
        scene.answers = [:]
        scene.send(.screen(Self.inbox.after { $0.controls.removeAll { $0.id == 4 } }, after: nil))
        #expect(scene.brain.phase == .listening && scene.effects.contains(.questionGone))
        scene.send(.chose(0))
        #expect(scene.actions.isEmpty)
    }

    @Test func aYesCountsOnlyForWhatWasSelectedThen() {
        let one = Self.inbox.after { $0[5].isChosen = true; $0.controls.append(Control(id: 30, kind: .button, name: "Delete All")) }, other = one.after { ($0[5].isChosen, $0[6].isChosen) = (false, true) }
        var scene = Scene([one], ["clear everything out": [.init(.press(30), 0.95)]])
        scene.enter("clear everything out")
        guard case .asking(.sure(let step, _)) = scene.brain.phase else { Issue.record("no question"); return }
        #expect(step.selection == [5] && step.about == ["Nora Patel, Kitchen quote"])
        scene.answers = [:]
        scene.send(.screen(other, after: nil))
        #expect(!scene.brain.isAsking)
        scene.enter("yes")
        #expect(scene.actions.isEmpty)
    }

    /// They were still typing when the question came up, so nothing of that can be meant as the answer.
    @Test(arguments: ["yes", "do it", "send it", "go ahead"])
    func whatWasTypedBeforeAQuestionIsNoAnswerToIt(_ line: String) {
        let answers = ["get this email on its way": [Scene.Answer(.press(4), 0.95)]]
        // The whole line was there already.
        var scene = Scene([Self.inbox], answers)
        scene.isThinking = true
        scene.enter("get this email on its way")
        scene.enter(line)
        scene.answer()
        #expect(scene.brain.isAsking && scene.actions.isEmpty)
        // Half of it was, and the rest comes now.
        scene = Scene([Self.inbox], answers)
        scene.isThinking = true
        scene.enter("get this email on its way")
        scene.send(.typed(String(line.prefix(2))))
        scene.answer()
        #expect(scene.brain.isAsking)
        scene.send(.typed(line))
        scene.send(.entered)
        #expect(scene.brain.isAsking && scene.actions.isEmpty)
        // Something is added in the middle or in front. It is still the same line.
        for new in ["\(line.first!), \(line.dropFirst())", "okay \(line)"] {
            scene = Scene([Self.inbox], answers)
            scene.isThinking = true
            scene.enter("get this email on its way")
            scene.send(.typed(line))
            scene.answer()
            scene.send(.typed(new))
            scene.send(.entered)
            #expect(scene.brain.isAsking && scene.actions.isEmpty, "\(new)")
        }
        // They empty the field and answer.
        scene.send(.typed(""))
        scene.enter(line)
        #expect(scene.actions == [.press(4)])
        // They were typing something else, and write the answer over it.
        scene = Scene([Self.inbox], answers)
        scene.isThinking = true
        scene.enter("get this email on its way")
        scene.send(.typed("what is new"))
        scene.answer()
        scene.enter(line)
        #expect(scene.actions == [.press(4)])
    }

    @Test func whatWasTypedBeforeAQuestionComesAfterIt() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.isThinking = true
        scene.enter("get this email on its way")
        scene.enter("go to drafts")
        scene.answer()
        #expect(scene.brain.isAsking && scene.actions.isEmpty)
        scene.enter("no")
        #expect(scene.actions == [.press(2)] && !scene.brain.isAsking)
    }

    /// Return on its own is an answer when there is only one thing to say yes to, but not when it was pressed before anybody asked.
    @Test func returnFromBeforeAQuestionIsNoAnswerEither() {
        var scene = Scene([Self.inbox], ["the unsent ones": [.init(.press(2), 0.3)]])
        scene.isThinking = true
        scene.enter("the unsent ones")
        scene.send(.entered)
        scene.answer()
        #expect(scene.brain.isAsking && scene.actions.isEmpty)
        scene.send(.entered)
        #expect(scene.actions == [.press(2)])
    }

    /// Whoever is still talking when a question comes up can't have meant it.
    @Test func aYesThatBeganBeforeTheQuestionHasToBeSaidAgain() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.say("get this email on its way")
        scene.pause(0.3)
        #expect(scene.brain.isAsking)
        scene.say("send it", gap: 0.1)
        scene.pause()
        #expect(scene.brain.isAsking && scene.actions.isEmpty)
        scene.say("send it", gap: 0.5)
        scene.pause()
        #expect(scene.actions == [.press(4)] && scene.brain.isAtRest)
    }

    /// The model took two seconds, and they began to say something else right before the question came up.
    @Test func aYesThatBeganWhileTheModelWasSlowIsNoneEither() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.isThinking = true
        scene.say("get this email on its way")
        scene.pause()
        scene.clock += 2
        scene.brain.sinceHeard = 2
        scene.answer()
        #expect(scene.brain.isAsking)
        scene.brain.sinceHeard = 0
        scene.say("send it", gap: -0.2)
        scene.pause()
        #expect(scene.actions.isEmpty)
        scene.say("send it", gap: 0.5)
        scene.pause()
        #expect(scene.actions == [.press(4)])
    }

    /// In "send it to Theo" the first two words are heard a moment before the others. The pause from before the answer says nothing about them.
    @Test func theFirstWordsOfAnAnswerAreNotAllOfIt() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.say("get this email on its way")
        scene.pause(3)
        #expect(scene.brain.isAsking)
        scene.words += [Word("send", scene.clock, scene.clock + 0.25), Word("it", scene.clock + 0.3, scene.clock + 0.5)]
        // Nothing has said yet that they are talking again. The keys can go up in the middle of it, too.
        for event in [Brain.Event.heard(scene.words, at: scene.clock + 0.6), .held(false)] { scene.send(event) }
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
        scene.send(.quiet(0.3))
        #expect(scene.actions == [.press(4)])
    }

    /// It has the verb of the question in it, but it asks for something else.
    @Test(arguments: ["send it to Maya instead", "send Maya a message", "send the other one"])
    func somethingElseWithTheSameVerbIsNoYes(_ said: String) {
        for isTyped in [false, true] {
            var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)], "get this email on its way " + said: [.do(.press(6))]])
            if isTyped { scene.enter("get this email on its way") } else { scene.say("get this email on its way"); scene.pause() }
            #expect(scene.brain.isAsking)
            if isTyped { scene.enter(said) } else { scene.say(said, gap: 1); scene.pause() }
            #expect(!scene.actions.contains(.press(4)) && scene.effects.contains(.questionGone), "\(said), typed: \(isTyped)")
        }
    }

    /// Lists use the same button again for another line when something comes or goes. A yes is about the line that the button was in.
    @Test(arguments: [false, true]) func aYesToAButtonIsOnlyAboutItsLine(isWeb: Bool) {
        func list(_ version: Int, _ files: String...) -> Screen {
            Screen(version: version, bundle: "files", windowID: 1, controls: files.enumerated().map { i, file in
                var button = Control(id: i + 1, kind: .button, name: "Erase")
                (button.near, button.isInRow, button.isWeb, button.row) = (file, !isWeb, isWeb, isWeb ? 50 + i : 0)
                button.under = version == 1 ? "This week" : ""  // They have scrolled a little, and the heading is out of sight.
                return button
            })
        }
        for (after, isGone) in [(list(2, "Trip, 4 minutes ago", "Budget"), false), (list(2, "Letter", "Trip, 3 minutes ago"), true)] {
            var scene = Scene([list(1, "Trip, 3 minutes ago", "Budget")], ["throw out the trip": [.init(.press(1), 0.95)]])
            scene.enter("throw out the trip")
            #expect(scene.brain.isAsking)
            scene.send(.screen(after, after: nil))
            #expect(scene.brain.isAsking != isGone && scene.effects.contains(.questionGone) == isGone)
            scene.enter("yes")
            #expect(scene.actions == (isGone ? [] : [.press(1)]))
        }
        // The same when they are asked which one.
        var scene = Scene([list(1, "Trip", "Budget")], ["throw one out": [.init(.press(1), 0.4, or: [(.press(2), 0.35)])]])
        scene.enter("throw one out")
        #expect(scene.brain.isAsking)
        scene.send(.screen(list(2, "Letter", "Trip"), after: nil))
        #expect(scene.effects.contains(.questionGone))
        scene.send(.chose(0))
        #expect(!scene.actions.contains(.press(1)))
    }

    /// "Return" goes to whatever has the keyboard, so a yes to it is about that field.
    @Test func aYesToReturnIsOnlyAboutThatField() {
        let form = Screen(version: 1, bundle: "chat", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Message to Nora", value: "See you"), Control(id: 2, kind: .field, name: "Message to Theo", value: "Hi")]).after { $0.focus = 1 }
        var scene = Scene([form])
        scene.enter("press return")
        guard case .asking(.sure(let step, _)) = scene.brain.phase else { Issue.record("no question"); return }
        #expect(step.focus?.name == "Message to Nora")
        scene.send(.screen(form.after { $0.focus = 2 }, after: nil))
        #expect(!scene.brain.isAsking && scene.effects.contains(.questionGone))
        scene.enter("yes")
        #expect(scene.actions.isEmpty)
    }

    @Test func returnAloneNeverConfirmsSomethingRisky() {
        var scene = Scene([Self.inbox], ["off with this one": [.do(.press(4))]])
        scene.enter("off with this one")
        #expect(scene.brain.isAsking)
        scene.send(.entered)
        #expect(scene.actions.isEmpty)
        scene.enter("yes")
        #expect(scene.actions == [.press(4)])
    }

    @Test(arguments: ["no", "no, open safari", "open safari"])
    func anyOtherAnswerMeansNo(answer: String) {
        var scene = Scene([Self.inbox], ["off with this one": [.do(.press(4))]])
        scene.enter("off with this one")
        scene.enter(answer)
        #expect(scene.actions == (answer == "no" ? [] : [.open(app: "Safari")]))
        #expect(!scene.brain.isAsking)
    }

    @Test func spokenChoicesUseTheSpellingOnTheCard() {
        let screen = Screen(version: 1, controls: [
            Control(id: 1, kind: .link, name: "Rolo Beta"), Control(id: 2, kind: .link, name: "Accounts"),
            Control(id: 3, kind: .link, name: "Rolloh")
        ])
        let ask = "show my plan", answers = [ask: [Scene.Answer(.press(1), 0.4, or: [(.press(2), 0.35)])]]
        var scene = Scene([screen], answers)
        scene.say(ask)
        scene.pause()
        #expect(scene.brain.isAsking)
        scene.say("Rolloh", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(1)])

        scene = Scene([screen], answers)
        scene.enter(ask)
        scene.hold("Rolloh")
        #expect(scene.actions == [.press(1)])

        scene = Scene([screen], answers)
        scene.enter(ask)
        scene.enter("Rolloh")
        #expect(scene.actions.isEmpty)
    }

    @Test func theExplanationIsUsedUpWithTheChoice() {
        let page = Screen(version: 1, controls: [
            Control(id: 1, kind: .button, name: "Dismiss"), Control(id: 2, kind: .button, name: "Dismiss"),
            Control(id: 3, kind: .button, name: "More")
        ])
        let detail = "the one about the yearly plan on top, yes"
        for request in ["hide the notice", "hide the notice and show more"] {
            let together = request + " " + detail, more = request.hasSuffix("more")
            let answers: [String: [Scene.Answer]] = [
                request: [.init(.press(1), 0.4, or: [(.press(2), 0.35)])] + (more ? [.do(.press(3))] : []),
                together: [.do(.press(2)), .do(.press(1))]
            ]
            for typed in [false, true] {
                var scene = Scene([page], answers)
                scene.enter(request)
                #expect(scene.brain.isAsking)
                if typed { scene.enter(detail) } else { scene.hold(detail) }
                #expect(scene.actions == (more ? [.press(2), .press(3)] : [.press(2)]))
                #expect(scene.ahead.allSatisfy { $0.said == request })
            }
            var scene = Scene([page], answers)
            scene.say(request)
            scene.pause()
            scene.say(detail, gap: 1)
            scene.send(.chose(1))
            scene.pause()
            #expect(scene.actions == (more ? [.press(2), .press(3)] : [.press(2)]))
            #expect(scene.ahead.allSatisfy { $0.said == request })
        }
    }

    @Test func aChoiceCanBeFollowedByAnotherWish() {
        let request = "show the unsent ones", next = " and then close the tab"
        let answers: [String: [Scene.Answer]] = [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])],
            request + next: [.do(.press(2)), .do(.key("close tab"))]]
        for typed in [false, true] {
            var scene = Scene([Self.inbox], answers)
            scene.enter(request)
            if typed { scene.enter("the first one," + next) } else { scene.hold("the first one," + next) }
            #expect(scene.actions == [.press(2), .key("close tab")])
            #expect(scene.ahead.first?.said == request + next)
        }
    }

    @Test func aChoiceDoesNotFinishWhatComesAfterIt() {
        let request = "show the unsent ones", next = " and then open plans"
        var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])], request + next: [.allDone, .init(.press(5), 0.2)]])
        scene.enter(request)
        scene.enter("the first one," + next)
        #expect(scene.actions == [.press(2)] && (scene.brain.isAsking || !scene.troubles.isEmpty))
    }

    @Test func twoQuestionsAboutOneStepUseBothAnswers() {
        let request = "show my plan", detail = "the one about the yearly plan on top, yes"
        let choice = Scene.Answer(.press(5), 0.4, or: [(.press(6), 0.35)])
        // Only a different choice can bring up a second card.
        let first = Scene.Answer(.press(2), 0.4, or: [(.press(6), 0.35)])
        var scene = Scene([Self.inbox], [request: [first], request + " " + detail: [choice, .do(.press(5))]])
        scene.enter(request)
        scene.hold(detail)
        #expect(scene.brain.isAsking)
        scene.hold("the second one")
        #expect(scene.actions == [.press(6)] && scene.ahead.allSatisfy { $0.said == request })
    }

    @Test func asksWhichOneWhenItIsOnlyGuessing() {
        let answers: [String: [Scene.Answer]] = ["the kitchen thing": [.init(.press(5), 0.4, or: [(.press(6), 0.3), (.press(2), 0.05)])], "the kitchen thing from Theo": [.do(.press(6))]]
        func ask() -> Scene {
            var scene = Scene([Self.inbox], answers)
            scene.say("the kitchen thing")
            scene.pause(0.3)
            #expect(scene.questions.isEmpty)
            scene.pause(0.6)
            return scene
        }
        var scene = ask()
        guard case .asking(.which(let options, nil)) = scene.brain.phase else { Issue.record("no question"); return }
        #expect(options.map(\.action) == [.press(5), .press(6)] && scene.actions.isEmpty && scene.effects.contains(.point(Self.inbox.control(5))))
        // A yes says nothing when there are two.
        scene.say("yes", gap: 0.5)
        scene.pause(0.6)
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
        scene.say("the second one", gap: 0.5)
        scene.pause(0.3)
        #expect(scene.actions == [.press(6)])

        scene = ask()
        scene.say("Nora's", gap: 0.5)
        scene.pause(0.3)
        #expect(scene.actions == [.press(5)])

        for (said, chosen) in [("no the second one", [Action.press(6)]), ("the second, no, the first", [.press(5)]), ("the second, no wait", []), ("not the second one", [])] {
            scene = ask()
            scene.say(said, gap: 0.5)
            scene.pause(0.3)
            #expect(scene.actions == chosen, "\(said)")
        }

        scene = ask()
        scene.send(.chose(1))
        #expect(scene.actions == [.press(6)] && scene.brain.isAtRest)

        // They only paused, so the rest belongs to the same request.
        scene = ask()
        scene.say("from Theo", gap: 0.3)
        scene.pause()
        #expect(scene.actions == [.press(6)] && scene.effects.contains(.questionGone))

        scene = ask()
        scene.say("no open safari", gap: 0.5)
        scene.pause()
        #expect(scene.actions == [.open(app: "Safari")])

        scene = ask()
        scene.send(.refused)
        #expect(scene.actions.isEmpty && scene.brain.isAtRest)
    }

    @Test func oneGuessIsConfirmedWithReturn() {
        var scene = Scene([Self.inbox], ["the unsent ones": [.init(.press(2), 0.3)]])
        scene.enter("the unsent ones")
        #expect(scene.actions.isEmpty)
        scene.send(.entered)
        #expect(scene.actions == [.press(2)])
        // With two there is nothing a lone Return could mean.
        scene = Scene([Self.inbox], ["the unsent ones": [.init(.press(2), 0.3, or: [(.press(1), 0.3)])]])
        scene.enter("the unsent ones")
        scene.send(.entered)
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
        scene.enter("2")
        #expect(scene.actions == [.press(1)])
    }

    @Test func whatTheyChoseMayStillNeedAWord() {
        // The model only knew about the switch that comes first. How the other one should be is a question of its own.
        var scene = Scene([Self.inbox], ["put it on": [.init(.set(7, "on"), 0.4, or: [(.press(8), 0.35)])]])
        scene.enter("put it on")
        #expect(scene.brain.isAsking)
        scene.how["Bluetooth"] = .set(8, "on")
        scene.enter("bluetooth")
        #expect(scene.asks.last { $0.done.isEmpty }?.chosen == "Bluetooth" && scene.actions == [.set(8, "on")])
        // For the first one that was clear.
        scene = Scene([Self.inbox], ["put it on": [.init(.set(7, "on"), 0.4, or: [(.press(8), 0.35)])]])
        scene.enter("put it on")
        let asks = scene.asks.count
        scene.enter("1")
        #expect(scene.actions == [.set(7, "on")] && scene.asks[asks...].allSatisfy { $0.chosen == nil })
    }

    @Test func aGuessInsteadOfWhatTheyChoseIsStillAGuess() {
        var scene = Scene([Self.inbox], ["put it on": [.init(.set(7, "on"), 0.4, or: [(.press(8), 0.35)])]])
        scene.enter("put it on")
        scene.isThinking = true
        scene.enter("bluetooth")
        #expect(scene.asks.last?.chosen == "Bluetooth")
        scene.send(.screen(Self.inbox.after { $0.controls.removeAll { $0.id == 8 } }, after: nil))
        // The model doesn't find it any more and has to choose from the rest.
        scene.send(.picked(Pick(scene.asks.last!, .press(3), sure: 0.2, name: "Archive", options: [Option("Archive", .press(3), control: Self.inbox[3], sure: 0.2)])))
        #expect(scene.actions.isEmpty)
    }

    @Test func aRiskyGuessIsOnlyAskedAboutOnce() {
        var scene = Scene([Self.inbox], ["fire it off": [.init(.press(4), 0.3)]])
        scene.say("fire it off")
        scene.pause(1.2)
        guard case .asking(.sure) = scene.brain.phase else { Issue.record("no question"); return }
        scene.say("yes", gap: 0.5)
        scene.pause()
        #expect(scene.actions.isEmpty)
        scene.say("send it", gap: 0.5)
        scene.pause()
        #expect(scene.actions == [.press(4)])
    }

    @Test func choosingOneOfSeveralIsStillNoYesToSendingIt() {
        var scene = Scene([Self.inbox], ["do something with it": [.init(.press(4), 0.3, or: [(.press(3), 0.3)])]])
        scene.enter("do something with it")
        scene.enter("send")
        guard case .asking(.sure(let step, _)) = scene.brain.phase else { Issue.record("not asked"); return }
        #expect(step.action == .press(4) && scene.actions.isEmpty)
    }

    @Test func lettingGoNeverAnswersAQuestion() {
        var scene = Scene([Self.inbox], ["send it off now": [.do(.press(4))]])
        scene.say("send it off now")
        scene.pause(0.3)
        #expect(scene.brain.isAsking)
        scene.send(.letGo)
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
        // Holding the keys again gives the answer, once they are up.
        scene.send(.held(true))
        scene.clock += 2
        scene.words = [Word("send", scene.clock, scene.clock + 0.3), Word("it", scene.clock + 0.3, scene.clock + 0.5)]
        scene.clock += 0.6
        scene.send(.heard(scene.words, at: scene.clock))
        scene.send(.quiet(1.2))
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
        scene.send(.letGo)
        #expect(scene.actions == [.press(4)])
    }

    @Test(arguments: [false, true]) func anAnswerWithTheKeysHeldAgainLosesNothing(isTyped: Bool) {
        var scene = Scene([Self.inbox, Self.drafts], ["open the unsent ones and take the one to dad": [.init(.press(2), 0.4), .do(.double(15))], "archive it": [.do(.press(3))]])
        if isTyped { scene.enter("open the unsent ones and take the one to dad") } else { scene.hold("open the unsent ones and take the one to dad") }
        #expect(scene.brain.isAsking)
        scene.hold("yes")
        #expect(scene.actions == [.press(2), .double(15)] && scene.brain.isAtRest)
        // And nothing of it gets into the next one.
        scene.hold("archive it")
        #expect(scene.actions == [.press(2), .double(15), .press(3)] && scene.asks.first { $0.said == "archive it" }?.done == [])
    }

    /// The words are often there before the keys are up, and after that no pause may come any more.
    @Test func anAnswerCountsAsSoonAsTheKeysAreUp() {
        for (up, silence) in [(Brain.Event.held(false), 1.2), (.letGo, 0)] {
            var scene = Scene([Self.inbox], ["send it off now": [.do(.press(4))]])
            scene.say("send it off now")
            scene.pause(0.3)
            scene.send(.held(true))
            scene.say("send it", gap: 2)
            scene.send(.quiet(silence))
            #expect(scene.actions.isEmpty && scene.brain.isAsking)
            scene.send(up)
            #expect(scene.actions == [.press(4)], "\(up)")
        }
    }

    /// Then the question goes away, nothing else fits, and nobody will say anything more.
    @Test func lettingGoWhileItAsksStillEndsTheRequest() {
        var scene = Scene([Self.inbox], ["the kitchen thing": [.init(.press(5), 0.4, or: [(.press(6), 0.3)])]])
        scene.send(.held(true))
        scene.say("the kitchen thing")
        for event in [Brain.Event.held(false), .quiet(1.2)] { scene.send(event) }
        #expect(scene.brain.isAsking)
        scene.send(.letGo)
        scene.answers = [:]
        scene.send(.screen(Self.inbox.after { $0.controls.removeAll { $0.kind == .row } }, after: nil))
        #expect(scene.notes == [.notUnderstood] && scene.troubles.isEmpty && scene.brain.isAtRest)
    }

    // MARK: What is in the way

    /// A sheet in front of a letter that somebody has started to write.
    static let sheet = Screen(version: 1, bundle: "mail", windowID: 1, controls: [
        Control(id: 1, kind: .field, name: "To", value: "theo@", part: .dialog), Control(id: 2, kind: .button, name: "Close", part: .dialog)]).after { $0.behind = [Control(id: 9, kind: .button, name: "Back")] }

    @Test func closingSomethingOnItsOwnIdeaAsksWhenTextWouldBeLost() {
        let goal = Option("Back", .press(9), control: Self.sheet.behind[0], sure: 0.9)
        var scene = Scene([Self.sheet], ["go back to where I was": [.init(.press(2), goal: goal)]])
        scene.enter("go back to where I was")
        guard case .asking(.sure(let step, let lost)) = scene.brain.phase else { Issue.record("no question"); return }
        #expect(step.action == .press(2) && lost?.name == "To")
        // With nothing written in it, it just goes ahead, and then does what they really wanted.
        let empty = Self.sheet.after { $0[1].value = "" }, open = Self.inbox.after { ($0.windowID, $0.controls) = (1, [Control(id: 9, kind: .button, name: "Back")]) }
        scene = Scene([empty, open], ["go back to where I was": [.init(.press(2), goal: goal), .do(.press(9))]])
        scene.enter("go back to where I was")
        #expect(scene.actions == [.press(2), .press(9)] && scene.questions.isEmpty)
        // They said it themselves, so there is nothing to ask.
        scene = Scene([Self.sheet])
        scene.enter("close")
        #expect(scene.actions == [.press(2)])
    }

    /// "Call it Trip and I'll save it myself": the model may think that closing the box is next. The words were only just written into it.
    @Test func whatItHasJustWrittenIsNotLostWithoutAsking() {
        let empty = Self.sheet.after { $0.controls.insert(Control(id: 3, kind: .field, name: "Subject", part: .dialog), at: 1) }, full = empty.after { $0[3].value = "Trip" }
        var scene = Scene([empty, full], ["put Trip on top, I'll do the rest": [.do(.set(3, "Trip")), .do(.press(2))]])
        scene.enter("put Trip on top, I'll do the rest")
        guard case .asking(.sure(let step, let lost)) = scene.brain.phase else { Issue.record("no question"); return }
        #expect(scene.actions == [.set(3, "Trip")] && step.action == .press(2) && lost?.name == "Subject")
        // What was in another field before is theirs, and closing is what they want.
        scene = Scene([empty, empty.after { $0[2].value = "on" }], ["tick that and get this out of my way": [.do(.key("tab")), .do(.press(2))]])
        scene.enter("tick that and get this out of my way")
        #expect(scene.actions == [.key("tab"), .press(2)] && scene.questions.isEmpty)
    }

    @Test func somethingGrayWithNoWayToItIsSaidRightThere() {
        let gray = Self.inbox.after { $0[3].isEnabled = false }, goal = Option("Archive", .press(3), control: gray[3], sure: 0.9)
        var scene = Scene([gray], ["get this one out of here": [.init(.askWhich, 0.9, goal: goal)]])
        scene.enter("get this one out of here")
        #expect(scene.effects.contains(.trouble(.grayedOut, at: gray[3])) && scene.actions.isEmpty)
        // Several ways to it are a question about what to do first.
        scene = Scene([gray], ["get this one out of here": [.init(.press(5), 0.4, goal: goal, or: [(.press(6), 0.35)])]])
        scene.enter("get this one out of here")
        guard case .asking(.which(let options, let what)) = scene.brain.phase else { Issue.record("no question"); return }
        #expect(options.count == 2 && what == goal)
        // A way that is only a wild guess isn't worth a question.
        scene = Scene([gray], ["get this one out of here": [.init(.press(5), 0.11, goal: goal)]])
        scene.enter("get this one out of here")
        #expect(scene.effects.contains(.trouble(.grayedOut, at: gray[3])) && scene.actions.isEmpty)
        // Nor is it worth mentioning that something is gray which they probably don't mean.
        scene = Scene([gray], ["get this one out of here": [.init(.press(5), 0.11, goal: Option("Archive", .press(3), control: gray[3], sure: 0.2))]])
        scene.enter("get this one out of here")
        #expect(scene.effects.contains(.trouble(.notFound, at: nil)) && scene.actions.isEmpty)
        // The same command when it only isn't clear what it is for. That isn't gray.
        scene = Scene([Self.inbox], ["get this one out of here": [.init(.press(5), 0.11, goal: Option("Archive", .press(3), control: Self.inbox[3], sure: 0.9))]])
        scene.enter("get this one out of here")
        #expect(scene.effects.contains(.trouble(.notFound, at: Self.inbox[3])) && scene.actions.isEmpty)
        // It is behind a box.
        var box = Screen(version: 3, bundle: "mail", windowID: 1, controls: [Control(id: 30, kind: .button, name: "Later").with { $0.part = .dialog }, Control(id: 31, kind: .button, name: "Now").with { $0.part = .dialog }])
        box.behind = Self.inbox.controls
        scene = Scene([box], ["get this one out of here": [.init(.press(30), 0.11, goal: Option("Archive", .press(3), control: Self.inbox[3], sure: 0.9))]])
        scene.enter("get this one out of here")
        #expect(scene.effects.contains(.trouble(.grayedOut, at: Self.inbox[3])))
    }

    // MARK: Where a note stands

    /// Nothing is likely enough to ask about. But something here has a word of theirs in its name, and that is where they look. A low chance alone says nothing, and
    /// neither does a word for what to do: for "archive the one from Nina" the button would archive somebody else's.
    @Test func aNoteStandsBesideWhatComesClosest() {
        let note = Self.inbox.after { $0.controls.append(Control(id: 10, kind: .field, name: "Message")); $0.focus = 10; $0.commands = [Control(id: 11, kind: .command, name: "Archive Mailbox")] }
        func place(_ said: String, _ others: [(Action, Double)], nothing: Double = 0.2, on screen: Screen) -> [Control?] {
            var scene = Scene([screen], [said: [.init(.finished, nothing, or: others)]])
            scene.enter(said)
            #expect(scene.questions.isEmpty && scene.actions.isEmpty)
            return scene.stands
        }
        #expect(place("that hike thing", [(.press(3), 0.2), (.press(6), 0.06)], on: note) == [note[6]])
        #expect(place("that thing from before", [(.press(3), 0.2), (.press(6), 0.06)], on: note) == [nil] && place("archive the one from Nina", [(.press(3), 0.2)], on: note) == [nil])
        #expect(place("that mailbox thing", [(.press(11), 0.2)], on: note) == [nil] && place("that hike thing", [(.press(6), 0.2)], on: note.after { $0[6].isSeen = false }) == [nil])
        // It is sure that this is about nothing here, so the word is chance.
        #expect(place("I'm not going on any hike with him", [(.press(6), 0.1)], nothing: 0.8, on: note) == [nil])
        // They may want to write, and then the field they are in is the place.
        #expect(place("see you at nine", [(.type(""), 0.2)], on: note) == [note[10]] && place("see you at nine", [(.type(""), 0.05)], on: note) == [nil])
    }

    /// They went on to another field while it was typing. What there is of it is in the first one, unless that is gone.
    @Test func aNoteStandsBesideWhatWasTried() {
        let form = Self.inbox.after { $0.controls = [Control(id: 1, kind: .field, name: "Name"), Control(id: 2, kind: .field, name: "City")]; $0.focus = 1 }
        for (then, place) in [(form.after { $0.focus = 2 }, form[1]), (form.after { ($0.focus, $0.controls) = (2, [form[2]]) }, nil)] {
            var scene = Scene([form], ["write Nora": [.do(.type("Nora"))]])
            (scene.isSlow, scene.outcome) = (true, .failed(.halfTyped))
            scene.enter("write Nora")
            scene.send(.screen(then, after: nil))
            scene.finishSteps()
            #expect(scene.troubles == [.halfTyped] && scene.stands == [place])
        }
    }

    /// When it doesn't know how to go on or back, that is about the last thing it has used.
    @Test func aNoteStandsWhereItGotTo() {
        let said = "archive the one from Theo and tell Nora"
        var scene = Scene([Self.inbox], [said: [.do(.press(3)), .init(.finished, 0.4, or: [(.press(5), 0.15)])]])
        scene.hasMore = [said]
        scene.enter(said)
        #expect(scene.troubles == [.cannotGoOn] && scene.stands == [Self.inbox[3]])
        scene = Scene([Self.inbox, Self.inbox.after { $0.controls.remove(at: 4) }], ["get rid of that": [.do(.press(3))]])
        scene.enter("get rid of that")
        scene.enter("no wait")
        #expect(scene.troubles == [.cannotUndo] && scene.stands == [Self.inbox[3]])
        // Too many steps are about the one that would have come next.
        scene = Scene((0..<20).map { n in Self.inbox.after { $0.version = n + 1; $0[9].value = "\(n)" } }, ["keep going": Array(repeating: .do(.press(3)), count: 20)])
        scene.enter("keep going")
        #expect(scene.troubles == [.tooManySteps] && scene.stands == [Self.inbox[3]])
    }

    /// Return is about the field it is pressed in, and a command in a menu about the rows that would be gone. The menu isn't even open.
    @Test func aQuestionStandsBesideWhatItHappensTo() {
        let mail = Self.inbox.after { screen in
            screen.controls.append(Control(id: 10, kind: .field, name: "Message", value: "See you at nine", box: Box(x: 300, y: 500, width: 200, height: 30)))
            screen.commands = [Control(id: 11, kind: .command, name: "Delete Permanently")]
            for id in [5, 6] { screen[id].isChosen = true }
            (screen[5].isSeen, screen.focus) = (false, 10)
        }
        for (action, place) in [(Action.key("return"), 10), (.press(11), 6)] {
            var scene = Scene([mail], ["do that": [.do(action)]])
            scene.enter("do that")
            #expect(scene.questions.last?.control == mail[place] && scene.effects.contains(.point(mail[place])) && scene.actions.isEmpty, "\(action)")
        }
        let goal = Option("Archive", .press(3), control: mail[3], sure: 0.9)
        #expect(Question.which([Option("All of the text", .key("select all"), sure: 0.5)], goal: goal).control == mail[3] && Question.which([Option("Notes", .open(app: "Notes"), sure: 0.5)]).control == nil)
    }

    // MARK: Things that change underneath

    @Test func answersAboutAnOldScreenAreForgotten() {
        var scene = Scene([Self.inbox], ["open the kitchen": [.do(.press(5))]])
        scene.say("open the kitchen")
        let other = Screen(version: 4, bundle: "mail", windowID: 2, controls: [Control(id: 30, kind: .button, name: "Close")])
        scene.answers = [:]
        scene.send(.screen(other, after: nil))
        scene.pause()
        #expect(scene.actions.isEmpty && scene.effects.contains(.read(other)))
    }

    /// Letters and keys go to whatever has the keyboard, so an answer about the window before must not end up in this one.
    @Test func aLateAnswerAboutTheWindowBeforeIsWorthNothing() {
        let other = Screen(version: 2, bundle: "mail", windowID: 2, controls: [Control(id: 30, kind: .field, name: "Message", value: "Hi")]).after { $0.focus = 30 }
        for action in [Action.type("hello there"), .key("select all"), .scroll(.down)] {
            var scene = Scene([Self.inbox], ["put hello there": [.do(action)]])
            scene.isThinking = true
            scene.enter("put hello there")
            let old = scene.asks.last!
            scene.send(.screen(other, after: nil))
            scene.send(.picked(Pick(old, action, sure: 0.99, name: "hello there")))
            #expect(scene.actions.isEmpty)
            scene.answer()
            #expect(scene.actions == [action])
            // The same goes for one that had come already and only waited for them to finish talking.
            scene = Scene([Self.inbox], ["put hello there": [.do(action)]])
            scene.say("put hello there")
            scene.isThinking = true
            scene.send(.screen(other, after: nil))
            scene.pause()
            #expect(scene.actions.isEmpty)
            scene.answer()
            #expect(scene.actions == [action])
        }
    }

    /// Where words go in a text comes from what they say around them, and how a new line is made there from the app.
    @Test func wordsGetTheirPlaceInAText() {
        func step(_ said: String, isText: Bool = true, isWeb: Bool = false, isShell: Bool = false, commands: [String] = ["Close"], place: Place? = nil) -> Step? {
            let field = Control(id: 1, kind: .field, name: "Body", value: "milk eggs").with { ($0.isText, $0.isWeb) = (isText, isWeb) }
            var screen = Screen(version: 1, windowID: 1, controls: [field], commands: commands.enumerated().map { Control(id: $0 + 10, kind: .command, name: $1, part: .menuBar) }, focus: 1)
            (screen.text, screen.isShell) = (isText ? "milk\neggs" : nil, isShell)
            var scene = Scene([screen], [said: [.do(.type("butter"))]])
            scene.place = place
            scene.enter(said)
            if scene.done.isEmpty { scene.send(.chose(0)) }
            return scene.done.first
        }
        #expect(step("write butter after milk", place: Place(.after("milk")))?.place == Place(.after("milk")) && step("write butter")?.place == .cursor)
        // In a field for one line there is nothing to choose from.
        #expect(step("write butter at the end", isText: false, place: Place(.end)).map { $0.place == .cursor && $0.lineKey == nil } == true)
        #expect(step("write butter")?.lineKey == "new line" && step("write butter", commands: ["Save"])?.lineKey == "return")
        #expect(step("write butter", isWeb: true).map { $0.lineKey == nil } == true)
        // Every new line would run something there, and words only go where the cursor is.
        #expect(step("add butter at the top", isShell: true, commands: ["Save"], place: Place(.start)).map { $0.place == .cursor && $0.lineKey == nil } == true)
    }

    /// The model may think of the wrong words when what they mean isn't there.
    @Test func whatNobodyNamedIsOnlyReplacedAfterAYes() {
        var screen = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: "milk eggs").with { $0.isText = true }], focus: 1)
        screen.text = "milk\neggs"
        for (said, asks) in [("change the butter to ham", true), ("change the eggs to ham", false)] {
            var scene = Scene([screen], [said: [.do(.type("ham"))]])
            scene.place = Place(.instead("eggs"))
            scene.enter(said)
            #expect(scene.actions.isEmpty == asks, "\(said)")
            guard asks else { continue }
            scene.send(.chose(0))
            #expect(scene.actions == [.type("ham")] && scene.done.first?.place == Place(.instead("eggs")))
        }
        // The same goes for a field that doesn't have the keyboard.
        screen.controls.append(Control(id: 2, kind: .field, name: "Subject", value: "Eggs"))
        (screen.focus, screen.text, screen.controls[0].value) = (2, nil, "milk\neggs")
        for (said, asks) in [("in the body change the butter to ham", true), ("in the body change the eggs to ham", false)] {
            var scene = Scene([screen], [said: [.do(.set(1, "ham"))]])
            scene.place = Place(.instead("eggs"))
            scene.enter(said)
            #expect(scene.actions.isEmpty == asks, "\(said)")
        }
    }

    /// They have said that it is about the three, before they changed their mind about the four.
    @Test func whatTheyHaveTakenBackStillSaysWhatTheyMean() {
        var screen = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: "We need three oak shelves.").with { $0.isText = true }], focus: 1)
        screen.text = "We need three oak shelves."
        for (said, asks) in [("make that four shelves instead of three, no wait, make it five", false), ("make that four shelves, no wait, make it five", true)] {
            var scene = Scene([screen], ["make it five": [.do(.type("five"))], "make that five shelves": [.do(.type("five"))]])
            scene.place = Place(.instead("three"))
            scene.enter(said)
            // With only one number in it, that is the one.
            let meant = asks ? "make that five shelves" : "make it five"
            #expect(scene.asks.last?.said == meant && scene.actions == (asks ? [] : [.type("five")]) && scene.questions.isEmpty != asks, "\(said): \(scene.actions) \(scene.questions)")
        }
    }

    /// What to write can be clear when it isn't clear where.
    @Test func itAsksWhereWordsGo() {
        var screen = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: "milk eggs").with { $0.isText = true }], focus: 1)
        screen.text = "milk\neggs"
        let said = "change it to ham", places = [(Place(.instead("eggs")), 0.35), (Place(.end, isLine: true), 0.3)].map { Option($0.0.name("\"eggs\""), .type("ham"), control: screen.controls[0], sure: $0.1, place: $0.0) }
        for (n, answer) in [(0, "instead of eggs"), (1, "at the end of the text"), (1, "at the end"), (1, "the second one"), (1, "on a new line")] {
            var scene = Scene([screen], [said: [.init(.type("ham"), 0.35)]])
            (scene.place, scene.places) = (places[0].place, places)
            scene.enter(said)
            #expect(scene.actions.isEmpty && scene.questions == [.which(places, goal: nil)])
            // They have been asked about it, so nobody asks again whether it may take the place of the eggs.
            scene.enter(answer)
            #expect(scene.actions == [.type("ham")] && scene.done.first?.place == places[n].place, "\(answer)")
        }
        // What can be said is what is on the card, also where the model called it something else.
        let below = [(Place(.after("milk"), isLine: true), "after the paragraph with \"milk\""), (Place(.end), "after \"eggs\"")].map { Option($0.1, .type("ham"), control: screen.controls[0], sure: 0.3, place: $0.0) }
        for (n, answer) in [(0, "below milk"), (1, "at the end of the text")] {
            var scene = Scene([screen], [said: [.init(.type("ham"), 0.35)]])
            (scene.place, scene.places) = (below[0].place, below)
            scene.enter(said)
            scene.enter(answer)
            #expect(scene.actions == [.type("ham")] && scene.done.first?.place == below[n].place, "\(answer)")
        }
        // The next request starts from nothing.
        var scene = Scene([screen], [said: [.init(.type("ham"), 0.35)], "change it to jam": [.do(.type("jam"))]])
        (scene.place, scene.places) = (places[0].place, places)
        scene.enter(said)
        scene.send(.chose(1))
        scene.places = []
        scene.enter("change it to jam")
        #expect(scene.actions == [.type("ham")] && scene.questions.count == 2)
    }

    /// When a sentence is about to be deleted, what belongs to it goes too.
    @Test func itKnowsWhenWhatItSelectsWillGo() {
        var screen = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: "milk eggs").with { $0.isText = true }],
                            commands: ["Delete", "Cut", "Bold"].enumerated().map { Control(id: $0 + 10, kind: .command, name: $1, part: .menuBar) }, focus: 1)
        screen.text = "milk\neggs"
        for (action, goes) in [(Action.press(10), true), (.press(11), true), (.press(12), false), (.key("delete"), true), (.key("bold"), false)] {
            var scene = Scene([screen], ["do it to the eggs": [.init(.select("eggs"), goal: Option("it", action, control: action.control.flatMap(screen.control), sure: 0.9))]])
            scene.enter("do it to the eggs")
            #expect(scene.done.first?.action == .select("eggs") && scene.done.first?.goes == goes, "\(action)")
        }
        var scene = Scene([screen], ["select the eggs": [.do(.select("eggs"))]])
        scene.enter("select the eggs")
        #expect(scene.done.first?.goes == false)
    }

    /// The first line and the last one can say the same.
    @Test func itSelectsTheLineTheyCountedTo() {
        var screen = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Body", value: "milk eggs milk").with { $0.isText = true }], focus: 1)
        screen.text = "milk\neggs\nmilk"
        for (said, near) in [("select the last line", 10), ("select the first line", 0)] {
            var scene = Scene([screen], [said: [.do(.select("milk"))]])
            scene.enter(said)
            #expect(scene.actions == [.select("milk")] && scene.done.first?.place.near == near, "\(said)")
        }
    }

    /// The window is the same, but the keyboard went to another field. What was meant for the first one must not end up there.
    @Test func whatWasMeantForOneFieldNeverGoesToAnother() {
        let form = Screen(version: 1, bundle: "chat", windowID: 1, controls: [Control(id: 1, kind: .field, name: "Message to Nora", value: ""), Control(id: 2, kind: .field, name: "Message to Theo", value: "")],
                          focus: 1), other = form.after { ($0.focus, $0.version) = (2, 1) }
        let write = ["tell her hello": [Scene.Answer(.type("hello"), 0.95)]]
        // It moved while the model was thinking.
        var scene = Scene([form], write)
        scene.isThinking = true
        scene.enter("tell her hello")
        let old = scene.asks.last!
        scene.send(.screen(other, after: nil))
        scene.send(.picked(Pick(old, .type("hello"), sure: 0.95, name: "hello")))
        #expect(scene.actions.isEmpty && scene.asks.last != old)
        scene.answer()
        #expect(scene.actions == [.type("hello")] && scene.done[0].focus?.id == 2)
        // It moved after the answer, while they were still talking.
        scene = Scene([form], write)
        scene.say("tell her hello")
        scene.isThinking = true
        scene.send(.screen(other, after: nil))
        scene.pause()
        #expect(scene.actions.isEmpty)
        scene.answer()
        #expect(scene.done.map { $0.focus?.id } == [2])
        // It never stays where it is. The question isn't put again every time, but the last answer was about the first field, and by now it is the second.
        scene = Scene([form], write)
        scene.isThinking = true
        scene.enter("tell her hello")
        for n in 1...3 { scene.send(.screen(n % 2 == 1 ? other : form, after: nil)) }
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(scene.actions.isEmpty)
        // Something that has nothing to do with the keyboard can go on.
        scene = Scene([form], ["the second one": [.do(.press(2))]])
        scene.isThinking = true
        scene.enter("the second one")
        for _ in 0..<4 { scene.send(.screen(scene.brain.screen.focus == 1 ? other : form, after: nil)) }
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(scene.actions == [.press(2)])
        // A card with "Type it here" on it was about that field too.
        scene = Scene([form], ["hello": [.init(.type("hello"), 0.3, or: [(.press(2), 0.25)])]])
        scene.enter("hello")
        #expect(scene.brain.isAsking)
        scene.isThinking = true
        scene.send(.screen(other, after: nil))
        #expect(!scene.brain.isAsking && scene.asks.last?.look != 0)
    }

    /// A chat, a download list, a page with a clock in words: something is always new.
    @Test func itStillActsOnAPageThatNeverStopsChanging() {
        func page(_ n: Int, _ name: String = "Theo Lindqvist, Saturday hike") -> Screen {
            Self.inbox.after { ($0.version, $0[6].name) = (1 + n, name); $0.controls.append(Control(id: 100 + n, kind: .row, name: "Message \(n)")) }
        }
        var scene = Scene([Self.inbox], ["the one about the walk": [.do(.press(6))]])
        scene.isThinking = true
        scene.enter("the one about the walk")
        for n in 1...6 { scene.send(.screen(page(n), after: nil)) }
        // The first two changes put the question again. After that it gets the time it needs.
        #expect(scene.asks.filter { $0.said == "the one about the walk" }.count == 3)
        scene.answer()
        #expect(scene.actions == [.press(6)])

        // What it picked is called something else by now.
        scene = Scene([Self.inbox], ["the one about the walk": [.do(.press(6))]])
        scene.isThinking = true
        scene.enter("the one about the walk")
        for n in 1...3 { scene.send(.screen(page(n, n < 3 ? "Theo Lindqvist, Saturday hike" : "Maya Okafor, Re: Budget"), after: nil)) }
        let asks = scene.asks.count
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(scene.actions.isEmpty && scene.asks.count == asks + 1)

        // Not knowing is an answer too, so it is said at some point.
        scene = Scene([Self.inbox], ["the one about the walk": [.init(.askWhich, 0.9, or: [(.press(5), 0.4), (.press(6), 0.4)])]])
        scene.isThinking = true
        scene.enter("the one about the walk")
        for n in 1...3 { scene.send(.screen(page(n), after: nil)) }
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(!scene.brain.isAsking)
        // Where else it could be is a question of its own.
        for n in 4...6 { scene.send(.screen(page(n), after: nil)) }
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(!scene.brain.isAsking && scene.asks.last!.seeks)
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(scene.brain.isAsking)
    }

    /// "All done" was about the page as it was a moment ago. What they want may have turned up since.
    @Test func anOldAllDoneIsNotTheEndOfARequest() {
        func page(_ n: Int, hasReply: Bool = false) -> Screen {
            Self.inbox.after { $0.version = 1 + n; $0.controls.append(Control(id: 100 + n, kind: .row, name: "Message \(n)")); if hasReply { $0.controls.append(Control(id: 50, kind: .button, name: "Reply")) } }
        }
        let both = "the kitchen one and then reply"
        var scene = Scene([Self.inbox], [both: [.do(.press(5))]])
        scene.isSlow = true
        scene.enter(both)
        scene.isThinking = true
        scene.finishSteps()
        for n in 1...4 { scene.send(.screen(page(n, hasReply: n == 4), after: nil)) }
        scene.send(.picked(scene.pick(for: scene.asks.last!)))
        #expect(scene.actions == [.press(5)] && !scene.brain.isAtRest)
        scene.answers[both]!.append(.do(.press(50)))
        scene.answer()
        #expect(scene.actions == [.press(5), .press(50)])

        // It keeps changing and nothing turns up. Then it is over at some point.
        scene = Scene([Self.inbox], [both: [.do(.press(5))]])
        scene.isSlow = true
        scene.enter(both)
        scene.isThinking = true
        scene.finishSteps()
        for round in 0..<2 {
            #expect(!scene.brain.isAtRest)
            for n in 1...4 { scene.send(.screen(page(round * 4 + n), after: nil)) }
            scene.send(.picked(scene.pick(for: scene.asks.last!)))
        }
        #expect(scene.actions == [.press(5)] && scene.brain.isAtRest)
    }

    /// Menus and what is out of sight take longer to read than the window.
    @Test func whatIsFoundLaterIsOnlyAskedAboutWhenItIsNeeded() {
        let more = Self.inbox.after { $0.version = 1; $0.commands = [Control(id: 20, kind: .command, name: "Mark All as Read", part: .menuBar)] }
        var scene = Scene([Self.inbox], ["the one about the walk": [.do(.press(6))]])
        scene.isThinking = true
        scene.enter("the one about the walk")
        scene.send(.screen(more, after: nil))
        scene.answer()
        #expect(scene.actions == [.press(6)] && scene.asks.filter { $0.said == "the one about the walk" && $0.done.isEmpty }.count == 1)
        // The first answer was that there is nothing like it. By now there may be.
        scene = Scene([Self.inbox], ["I have seen them all": [.do(.press(20))]])
        scene.isThinking = true
        scene.enter("I have seen them all")
        let first = scene.asks.last!
        scene.send(.screen(more, after: nil))
        scene.send(.picked(Pick(first, .finished, sure: 0.95, name: Page.nothing)))
        #expect(scene.troubles.isEmpty && scene.asks.last != first)
        scene.answer()
        #expect(scene.actions == [.press(20)])
    }

    /// Right after an app has opened, its menus and half of its window haven't been read yet. What isn't there may still turn up.
    @Test func nothingIsGivenUpWhileMoreIsToCome() {
        var early = Self.inbox
        (early.controls, early.isPartial) = ([], true)
        var whole = Self.inbox
        whole.version += 1
        let both = "open safari and archive it", open = Action.open(app: "Safari")
        var scene = Scene([Self.drafts, early, whole], [both: [.do(open)]])
        scene.enter(both)
        #expect(scene.actions == [open] && scene.troubles.isEmpty && !scene.brain.isAtRest)
        scene.answers[both] = [.do(open), .do(.press(3))]
        scene.send(.screen(whole, after: nil))
        #expect(scene.actions == [open, .press(3)] && scene.brain.isAtRest)

        // Nothing says that there is more to do, so nobody has to wait for the rest.
        scene = Scene([Self.drafts, early], ["i want to see safari": [.do(open)]])
        scene.enter("i want to see safari")
        #expect(scene.actions == [open] && scene.brain.isAtRest)

        // It never turns up. Now it can be said.
        scene = Scene([early])
        scene.enter("archive it")
        #expect(scene.troubles.isEmpty && !scene.brain.isAtRest)
        early.isPartial = false
        scene.send(.screen(early, after: nil))
        #expect(scene.troubles == [.notUnderstood] && scene.brain.isAtRest)
    }

    @Test func nobodyChoosesFromHalfOfWhatThereIs() {
        var early = Self.inbox
        early.isPartial = true
        let unsure = Scene.Answer(.press(3), 0.4, or: [(.press(4), 0.35)])
        var scene = Scene([early], ["put it away": [unsure]])
        scene.say("put it away")
        scene.pause()
        for seconds in [2.0, 4, 6] { scene.send(.quiet(seconds)) }
        #expect(scene.questions.isEmpty && scene.brain.heard == "put it away")
        scene.send(.screen(Self.inbox, after: nil))
        #expect(scene.questions.count == 1 && scene.actions.isEmpty)
        // What is sure enough doesn't have to wait.
        scene = Scene([early], ["put it away": [.do(.press(3))]])
        scene.enter("put it away")
        #expect(scene.actions == [.press(3)])
    }

    @Test func onlyTheNewestStepCanSettle() {
        var scene = Scene([Self.inbox], ["both of them": [.do(.press(5)), .do(.press(6))]])
        scene.isSettling = true
        scene.enter("both of them")
        // A step from before the last start took its time.
        scene.send(.screen(Self.inbox, after: 0))
        #expect(scene.actions == [.press(5)])
        scene.send(.screen(Self.inbox, after: 1))
        #expect(scene.actions == [.press(5), .press(6)])
    }

    /// Right after "select all", "Copy" is still gray for a moment. Going some other way because of that would be wrong.
    @Test func whatIsGrayForAMomentIsAskedAboutAgain() {
        let copy = Option("Archive", .press(3), control: Self.inbox[3], sure: 0.9)
        var scene = Scene([Self.inbox], ["both of them": [.do(.press(5)), .do(.press(3))]])
        scene.isSettling = true
        scene.enter("both of them")
        scene.isThinking = true
        scene.send(.screen(Self.inbox, after: nil))
        scene.send(.picked(Pick(scene.ahead[0], .press(1), sure: 0.9, name: "Inbox", goal: copy)))
        scene.isThinking = false
        scene.send(.screen(Self.inbox, after: 1))
        #expect(scene.actions == [.press(5), .press(3)])
    }

    @Test func aControlThatMovedOnIsChosenAgain() {
        let new = Self.inbox.after { $0.controls = [Control(id: 40, kind: .tab, name: "Inbox")] }
        var scene = Scene([Self.inbox, new])
        scene.isSlow = true
        scene.enter("inbox")
        #expect(scene.actions == [.press(1)])
        scene.outcome = .changed
        scene.finishSteps()
        #expect(scene.actions.starts(with: [.press(1), .press(40)]))
    }

    @Test func itDoesNotTryForever() {
        for (outcome, trouble) in [(Outcome.changed, Trouble.didNotWork), (.failed(.grayedOut), .grayedOut), (.failed(.covered), .covered)] {
            var scene = Scene([Self.inbox])
            scene.outcome = outcome
            scene.enter("drafts")
            #expect(scene.actions == [.press(2), .press(2), .press(2)] && scene.troubles == [trouble])
            #expect(scene.effects.last == .trouble(trouble, at: Self.inbox.control(2)) && !scene.effects.contains(.point(nil)))
        }
    }

    @Test func theSecondOneStaysTheSecondWhenTheFirstIsGone() {
        func list(_ ids: [Int], under name: String = "Mail") -> Screen { Screen(version: ids.reduce(0) { $0 * 10 + $1 }, window: name, windowID: 1, controls: ids.map { Control(id: $0, kind: .row, name: "\(name) \($0)") }) }
        // By the second step the first row is gone.
        let said = "open the first one and then the second one"
        var scene = Scene([list([1, 2, 3, 4]), list([2, 3, 4])], [said: [.do(.double(1)), .do(.double(2))]])
        scene.enter(said)
        #expect(scene.actions == [.double(1), .double(2)])
        let whole = scene.asks.first { $0.said == said }
        #expect(whole?.counted.map(\.words) == ["the first one", "the second one"] && whole?.counted.map(\.control) == [1, 2])
        #expect(scene.asks.last?.counted.map(\.control) == [nil, 2])
        // The one they had selected themselves counts as dealt with, too.
        func withButton(_ screen: Screen, on row: Int? = nil) -> Screen {
            var out = screen
            out.controls.append(Control(id: 9, kind: .button, name: "Archive"))
            for i in out.controls.indices { out.controls[i].isChosen = out.controls[i].id == row }
            return out
        }
        scene = Scene([withButton(list([1, 2, 3, 4]), on: 1), withButton(list([2, 3, 4]))], ["archive this and then open the third one": [.do(.press(9)), .do(.double(3))]])
        scene.enter("archive this and then open the third one")
        #expect(scene.actions.last == .double(3) && scene.asks.last?.counted.map(\.control) == [3])
        // Another list has its own second one. The first one is what was opened to get there.
        scene = Scene([list([1, 2, 3, 4]), list([5, 6, 7], under: "Trip")], [said: [.do(.double(1)), .do(.double(6))]])
        scene.enter(said)
        #expect(scene.asks.last?.counted.map(\.control) == [nil, 6])
        // One that only happened to be selected hasn't been dealt with.
        scene = Scene([withButton(list([1, 2, 3, 4]), on: 2), list([5, 6, 7], under: "Trip")], ["open mail 1 and then the second one": [.do(.press(1)), .do(.double(6))]])
        scene.enter("open mail 1 and then the second one")
        #expect(scene.asks.last?.counted.map(\.control) == [6] && scene.actions == [.press(1), .double(6)])
    }

    /// What they count to is the one that stands there now.
    @Test func theThirdOneIsTheThirdOneNow() {
        func list(_ names: [String]) -> Screen { Screen(version: 1, window: "Files", windowID: 1, controls: names.enumerated().map { Control(id: $0 + 1, kind: .row, name: $1, box: Box(x: 0, y: Double($0) * 20, width: 200, height: 20)) }) }
        let files = list(["Boat", "Film", "Notes", "Trip"])
        // The answer is there while they still talk. Then the list is sorted the other way round, with the same rows in it.
        let sorted = files.after { screen in for i in 0..<4 { screen.controls[i].box.y = Double(3 - i) * 20 } }
        var scene = Scene([files], ["open the third one": [.do(.double(3))]])
        scene.say("open the third one")
        scene.isThinking = true
        scene.send(.screen(sorted, after: nil))
        #expect(scene.asks.last?.counted.map(\.name) == ["Film"])
        scene.pause(0.6)
        #expect(scene.actions.isEmpty)
        // A name that counts up is no other one, so the question isn't put again and again.
        let said = "open the second one"
        scene = Scene([files], [said: [.do(.double(2))]])
        scene.isThinking = true
        scene.enter(said)
        let first = scene.asks.count
        for n in 1...10 { scene.send(.screen(files.after { $0[2].name = "Film, \(n).5 MB of 40 MB" }, after: nil)) }
        #expect(scene.asks.count - first <= Brain.mostDropped)
        scene.answer()
        #expect(scene.actions == [.double(2)])
    }

    @Test func theLastOneIsKnownOnceAllOfTheListIsThere() {
        func list(isPartial: Bool, _ count: Int) -> Screen {
            var out = Screen(version: 1, window: "Trip", windowID: 1, controls: (1...count).map { id in Control(id: id, kind: .row, name: "Day \(id)").with { $0.isSeen = id < 5 } })
            out.isPartial = isPartial
            return out
        }
        var scene = Scene([list(isPartial: true, 4)], ["open the last one": [.do(.double(4))], "open the second one": [.do(.double(2))]])
        scene.enter("open the last one")
        #expect(scene.actions.isEmpty)
        scene.send(.screen(list(isPartial: false, 4), after: nil))
        #expect(scene.actions == [.double(4)])
        scene = Scene([list(isPartial: true, 4)], ["open the second one": [.do(.double(2))]])
        scene.enter("open the second one")
        #expect(scene.actions == [.double(2)])
    }

    /// Many pages show an overview or a map first, and the results only below that.
    @Test func theFirstResultIsKnownOnceThePageIsThere() {
        func page(isPartial: Bool) -> Screen {
            let top = Control(id: 1, kind: .link, name: "Map of lighthouses", box: Box(x: 40, y: 100, width: 200, height: 20)).with { $0.isWeb = true }
            let results = (2...6).map { id in Control(id: id, kind: .link, name: "Result \(id)", box: Box(x: 40, y: 600, width: 400, height: 0)).with { ($0.isWeb, $0.list, $0.isSeen) = (true, -7, false) } }
            var out = Screen(version: 1, window: "lighthouses", windowID: 1, controls: isPartial ? [top] : [top] + results)
            out.isPartial = isPartial
            return out
        }
        var scene = Scene([page(isPartial: true)], ["open the first result": [.do(.press(1))], "open the map": [.do(.press(1))]])
        scene.enter("open the first result")
        #expect(scene.actions.isEmpty)
        scene.send(.screen(page(isPartial: false), after: nil))
        #expect(scene.actions == [.press(1)])
        // Nothing is counted here, so there is nothing to wait for.
        scene = Scene([page(isPartial: true)], ["open the map": [.do(.press(1))]])
        scene.enter("open the map")
        #expect(scene.actions == [.press(1)])
    }

    /// "Print…" opens a box with a button called "Print".
    @Test func aButtonWithTheSameNameInANewBoxIsTheNextStep() {
        func button(_ id: Int, _ name: String, in part: Part = .toolbar) -> Control { Control(id: id, kind: .button, name: name).with { $0.part = part } }
        func ask(_ before: [Control], _ after: [Control], behind: [Control] = [], id: Int = 1) -> Ask {
            var box = Screen(version: 2, bundle: "photos", windowID: id, controls: after)
            box.behind = behind
            var scene = Scene([Screen(version: 1, bundle: "photos", windowID: 1, controls: before), box], ["print it": [.do(.press(1))]])
            scene.enter("print it")
            return scene.asks.last { $0.done.count == 1 }!
        }
        let print = button(1, "Print\u{2026}"), other = button(2, "Share")
        let box = ask([print, other], [button(20, "Print", in: .dialog), button(21, "Cancel", in: .dialog)], behind: [print, other])
        // The one behind the box isn't gone, and the one in it has yet to be pressed.
        #expect(box.over.map(\.action) == [.press(1)] && box.came == [20] && box.gone.isEmpty)
        #expect(ask([print, other], [button(20, "Print"), button(21, "Cancel")], id: 2).came == [20])
        // The same button after the window was drawn anew, and the next page of a box that was open already.
        #expect(ask([print, other], [button(30, "Print\u{2026}"), other]).came.isEmpty)
        #expect(ask([button(1, "Next", in: .dialog)], [button(2, "Next", in: .dialog)]).came.isEmpty)
        #expect(ask([print, other], [print, other]).came.isEmpty)
    }

    /// Whoever still wants what is gone has got it: the folder that is open now, or "Play" when it says "Pause".
    @Test func remembersWhatIsGoneSince() {
        func ask(_ before: [Control], _ after: [Control]) -> Ask? {
            var scene = Scene([Screen(version: 1, bundle: "music", windowID: 1, controls: before), Screen(version: 2, bundle: "music", windowID: 1, controls: after)], ["get on with it": [.do(.press(1))]])
            scene.enter("get on with it")
            if scene.brain.isAsking { scene.send(.chose(0)) }
            return scene.asks.last { $0.done.count == 1 }
        }
        func row(_ id: Int, _ name: String, isChosen: Bool = false) -> Control { Control(id: id, kind: .row, name: name).with { $0.isChosen = isChosen } }
        #expect(ask([row(1, "Trip"), row(2, "Work")], [row(3, "Day 1")])?.gone == ["Trip"])
        #expect(ask([Control(id: 1, kind: .button, name: "Play")], [Control(id: 1, kind: .button, name: "Pause")])?.gone == ["Play"])
        #expect(ask([Control(id: 1, kind: .tab, name: "Songs")], [row(3, "Day 1")])?.gone == ["Songs [tab]"])
        #expect(ask([row(1, "Trip"), row(2, "Work")], [row(1, "Trip", isChosen: true), row(2, "Work")])?.gone == [])
        // The button is still there, and what it threw away isn't.
        let trash = Control(id: 1, kind: .button, name: "Move to Trash")
        #expect(ask([trash, row(2, "Budget", isChosen: true), row(3, "Plan")], [trash, row(3, "Plan")])?.gone == ["Budget"])
    }

    @Test func theWindowIsReadAgainAfterEveryStep() {
        var scene = Scene([Self.inbox, Self.drafts], ["look at my drafts": [.do(.press(2))]])
        scene.enter("look at my drafts")
        #expect(scene.effects.contains(.read(Self.drafts)) && scene.brain.screen == Self.drafts)
    }

    // MARK: Hearing

    @Test func splittingTheLastWordOfAFinishedRequestDoesNotPressItAgain() {
        var scene = Scene([Self.inbox])
        scene.say("open Drafts")
        scene.pause()
        scene.hearAgain("open Draf ts", from: 0.1)
        scene.hearAgain("my open Drafts", from: 0.1)
        scene.pause()
        #expect(scene.actions == [.press(2)])
    }

    @Test func theLastWordIsNotNewWhenItIsHeardAgainLater() {
        var scene = Scene([Self.inbox], ["type hello Nora Thursday works for me": [.do(.type("hello Nora Thursday works for me"))]])
        scene.say("type hello Nora Thursday works for me")
        scene.pause(0.6)
        #expect(scene.actions.count == 1)
        for late in [0.1, 0.2, 0.3] { scene.hearAgain("Type hello Nora. Thursday works for me.", from: 0.1, late: late) }
        scene.pause()
        #expect(scene.actions.count == 1)
    }

    /// The ears never tell anything in that order. But nothing that comes in may end the whole app.
    @Test func aHearingFromBeforeTheQuestionDoesNoHarm() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.say("get this email on its way", gap: 5)
        scene.pause()
        for event in [Brain.Event.heard([], at: 1), .chose(0)] { scene.send(event) }
        #expect(scene.actions == [.press(4)])
    }

    @Test func thinkingOutLoudDoesNothingAndIsForgotten() {
        var scene = Scene([Self.inbox], ["open the kitchen one": [.do(.press(5))]])
        scene.say("hmm let me see")
        scene.pause(4)
        #expect(scene.actions.isEmpty && scene.troubles.isEmpty)
        scene.say("open the kitchen one", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(5)] && scene.asks.last { $0.done.isEmpty }?.said == "open the kitchen one")
    }

    @Test func wordsThatOnlySoundLikeOneOnScreenAreSpelledLikeIt() {
        let calendar = Screen(version: 1, controls: [Control(id: 1, kind: .tab, name: "Week"), Control(id: 2, kind: .tab, name: "Month"), Control(id: 3, kind: .field, name: "Notes")])
        var scene = Scene([calendar], ["type I feel weak": [.do(.type("I feel weak"))]])
        scene.say("switch to weak")
        scene.pause()
        #expect(scene.actions == [.press(1)])
        scene.say("type I feel weak", gap: 0.7)
        scene.pause()
        #expect(scene.actions == [.press(1), .type("I feel weak")])
    }

    // MARK: Endings

    @Test func stopListening() {
        var scene = Scene([Self.inbox])
        scene.say("stop listening")
        scene.pause()
        #expect(scene.effects.contains(.end) && scene.actions.isEmpty)
    }

    @Test func neverMindIsForTheAppInFrontUnlessItWasBusy() {
        let box = Self.inbox.after { $0.controls = [Control(id: 60, kind: .button, name: "Cancel", part: .dialog), Control(id: 61, kind: .button, name: "Move", part: .dialog)] }
        var scene = Scene([box], ["never mind": [.do(.press(60))]])
        scene.say("never mind")
        scene.pause()
        #expect(scene.actions == [.press(60)])
        scene = Scene([Self.inbox, Self.drafts], ["look at my drafts and open all of them": [.do(.press(2)), .do(.double(15))]])
        scene.isSlow = true
        scene.say("look at my drafts and open all of them")
        scene.pause(0.3)
        scene.say("stop", gap: 0.5)
        scene.pause(0.3)
        scene.finishSteps()
        #expect(scene.actions == [.press(2)] && scene.brain.isAtRest)
    }

    // MARK: What isn't here

    /// A page of the site they wanted, and a list of what a search has found.
    static let site = Screen(version: 1, app: "Safari", bundle: "safari", window: "Fernwork", windowID: 9, controls: [Control(id: 30, kind: .link, name: "Messages"), Control(id: 31, kind: .link, name: "Theo B.")])
    static func results(_ words: String) -> Screen { site.after { ($0.window, $0.address) = (words, "https://www.example.com/search?q=" + words.split(separator: " ").joined(separator: "+") + "&hl=en") } }

    /// The same with what the search has found, one below the other.
    static func results(_ words: String, _ found: [String]) -> Screen {
        results(words).after { screen in
            screen.controls = found.enumerated().map { i, name in
                var link = Control(id: 60 + i, kind: .link, name: name, box: Box(x: 100, y: 100 + 80 * Double(i), width: 300, height: 20))
                (link.isWeb, link.list) = (true, 7)
                return link
            }
        }
    }

    /// When the browser doesn't know the site yet, it only looks for its name. What goes by that name there is still a part of the way.
    @Test func aSiteIsOnlyOpenOnceTheyAreOnIt() {
        let name = "Hacker News", web = Action.go(.web(name)), found = ["The Daily Wire", "Hacker News https://news.example.com", "The Hacker News", "Hacker News - Wikipedia"]
        // That was all they wanted, so the model isn't asked anything after the door.
        var scene = Scene([Self.inbox, Self.results(name, found), Self.site], ["open Hacker News": [.init(.finished, 0.5)]])
        scene.elsewhere = ["open Hacker News": .do(web)]
        scene.enter("open Hacker News")
        #expect(scene.actions == [web, .press(61)] && scene.brain.isAtRest && scene.troubles.isEmpty && !scene.asks.contains { !$0.done.isEmpty }, "\(scene.actions)")
        // With more to do it goes on from there, and hears of the way in one piece.
        let more = "open Hacker News and open the messages"
        scene = Scene([Self.inbox, Self.results(name, found), Self.site], [more: [.init(.finished, 0.5), .do(.press(30)), .allDone]])
        scene.elsewhere = [more: .do(web)]
        scene.enter(more)
        #expect(scene.actions == [web, .press(61), .press(30)] && scene.asks.contains { $0.done == ["opened \"Hacker News\""] } && !scene.asks.contains { $0.done.contains { $0.contains("looked up") || $0.contains("https") } }, "\(scene.asks.map(\.done))")
        // The list can take a moment to fill in.
        scene = Scene([Self.inbox], ["open Hacker News": [.init(.finished, 0.5)]])
        (scene.elsewhere, scene.isSlow) = (["open Hacker News": .do(web)], true)
        scene.enter("open Hacker News")
        #expect(scene.actions == [web])
        (scene.isThinking, scene.isSlow, scene.screens) = (true, false, [Self.inbox, Self.results(name)])
        scene.finishSteps()
        #expect(scene.actions == [web] && !scene.brain.isAtRest)
        scene.screens = [Self.site]
        scene.send(.screen(Self.results(name, found), after: nil))
        #expect(scene.actions == [web, .press(61)] && scene.brain.isAtRest)
        // The page can be there without its address for a moment, and then nobody can tell yet whether it is the site.
        let blank = Self.results(name).after { ($0.address, $0.controls) = ("", []) }
        scene = Scene([Self.inbox], [more: [.init(.finished, 0.5)]])
        (scene.elsewhere, scene.isSlow) = ([more: .do(web)], true)
        scene.enter(more)
        #expect(scene.effects.allSatisfy { if case .settle(let wait, _) = $0 { wait.forAPage && wait.atMost == 15 } else { true } })
        (scene.isThinking, scene.isSlow, scene.screens) = (true, false, [Self.inbox, blank])
        scene.finishSteps()
        scene.screens = [Self.site]
        scene.send(.screen(Self.results(name, found), after: nil))
        #expect(scene.actions == [web, .press(61)], "\(scene.actions)")
        // Nothing goes by that name, the browser knew the way, or they only want to see what there is.
        for (said, words, screen) in [("open Hacker News", name, Self.results(name, ["Wire Weekly", "Ten sites for makers", "Makers' digest"])), ("open Hacker News", name, Self.site), ("look for Hacker News", name, Self.results(name, found)), ("find my horoscope", "horoscope", Self.results("horoscope", ["Your horoscope", "Horoscope for today", "Daily horoscope"]))] {
            scene = Scene([Self.inbox, screen], [said: [.init(.finished, 0.5), .allDone]])
            scene.elsewhere = [said: .do(.go(.web(words)))]
            scene.enter(said)
            #expect(scene.actions == [.go(.web(words))], "\(said): \(scene.actions)")
        }
    }

    /// "Show me the sport news" is done on a page called "Sport - Scores, fixtures, news", whatever else sounds like it there. In a list of what was found, and with
    /// something to do or to be told, it isn't.
    @Test func thePageTheyWantedToSeeIsTheEnd() {
        let sport = Self.site.after { $0.window = "Sport - Scores, fixtures, news" }, half = sport.after { $0.isPartial = true }, list = Self.results("Fernwork")
        for (rest, screen, isDone) in [("show me the sport news", sport, true), ("show me the sport news", half, true), ("print the sport news", sport, false), ("tell me the sport news", sport, false), ("show me the sport news", Self.site, false), ("show me Fernwork", list, false)] {
            let said = "open my Fernwork and " + rest, web = Action.go(.web("Fernwork"))
            var scene = Scene(screen == list ? [Self.inbox, list] : [Self.inbox, Self.site, screen], [said: screen == list ? [.init(.finished, 0.5), .do(.press(31))] : [.init(.finished, 0.5), .do(.press(30)), .do(.press(31))]])
            (scene.elsewhere, scene.rests) = ([said: .do(web)], [said: rest])
            scene.enter(said)
            #expect(scene.actions.contains(.press(31)) == !isDone && (!isDone || scene.brain.isAtRest && scene.actions == [web, .press(30)]), "\(rest) \(screen.window): \(scene.actions)")
        }
    }

    /// The page they get to may say it already. Then nobody has to choose which link leads to it, and a way that is clear is taken first.
    @Test func whatComesUpIsReadForWhatTheyWantToKnow() {
        let rest = "tell me what Theo wants for it", said = "open my Fernwork and " + rest, web = Action.go(.web("Fernwork"))
        for (isThere, isClear) in [(true, false), (false, false), (true, true), (false, true)] {
            var scene = Scene([Self.inbox, Self.site], [said: [.atALoss, .init(.press(31), isClear ? 0.9 : 0.4), .allDone]])
            (scene.elsewhere, scene.namesNothing, scene.rests, scene.fitsHere) = ([said: .do(web)], [said], [said: rest], [said: 0.6])
            if isThere { scene.says = [rest] }
            scene.enter(said)
            #expect(scene.actions == [web] + (isClear ? [.press(31)] : []) + (isThere ? [.answer] : []) && scene.tries == (isThere ? [] : [rest]), "\(isThere) \(isClear): \(scene.actions) \(scene.tries)")
            #expect(scene.questions.count == (isThere || isClear ? 0 : 1) && scene.troubles == (isClear && !isThere ? [.notFound] : []), "\(isThere) \(isClear): \(scene.troubles)")
        }
        // When it is clear that they want an answer from here, they get to read along, and hear it when there is none.
        var scene = Scene([Self.inbox, Self.site], [said: [.atALoss, .do(.answer)]])
        (scene.elsewhere, scene.namesNothing, scene.rests, scene.fitsHere) = ([said: .do(web)], [said], [said: rest], [said: 0.6])
        scene.enter(said)
        #expect(scene.actions == [web, .answer] && scene.tries.isEmpty, "\(scene.actions) \(scene.tries)")
        // What they have been told is no question any more, whatever they have said since.
        let asked = "when does the last ferry leave", more = asked + " archive this", look = Action.go(.web(asked))
        scene = Scene([Self.inbox, Self.site], [asked: [.atALoss], more: [.atALoss, .atALoss, .init(.press(31), 0.3)]])
        (scene.elsewhere, scene.rests, scene.fitsHere, scene.isSlow) = ([asked: .do(look)], [more: more], [more: 0.6], true)
        scene.say(asked)
        scene.pause(4)
        scene.send(.acted(1, .failed(.cannotAnswer)))
        scene.send(.acted(2, .done))
        #expect(scene.actions == [look, .answer])
        scene.say("archive this")
        scene.pause(4)
        scene.send(.acted(3, .done))
        #expect(scene.actions == [look, .answer] && scene.tries == [asked] && scene.questions.count == 1, "\(scene.actions) \(scene.tries)")
    }

    /// "Find Moby Dick" asks for nothing that could be read out, so a guess that they want an answer isn't enough.
    @Test func onlyAQuestionIsEasilyAnswered() {
        for (said, sure, isAnswered) in [("find Moby Dick", 0.57, false), ("find Moby Dick", 0.7, true), ("how much is it", 0.57, true)] {
            var scene = Scene([Self.inbox], [said: [.init(.answer, sure, or: [(.press(5), 0.9 - sure)])]])
            scene.says = [said]
            scene.enter(said)
            #expect(scene.actions == (isAnswered ? [.answer] : []) && scene.questions.isEmpty == isAnswered, "\(said) \(sure): \(scene.actions)")
        }
    }

    @Test func whatIsNotHereIsLookedForElsewhere() {
        let said = "find my horoscope", web = Action.go(.web("horoscope"))
        var scene = Scene([Self.inbox, Self.results("horoscope")], [said: [.init(.finished, 0.5)]])
        scene.elsewhere = [said: .do(web)]
        scene.enter(said)
        // First what is here, then where else it could be. That was all they wanted, so nothing is asked after it.
        #expect(scene.actions == [web] && scene.asks.count { $0.seeks } == 1 && scene.asks.last?.seeks == true && scene.brain.isAtRest && scene.troubles.isEmpty)
        // With the shortcut held it is a request too.
        scene = Scene([Self.inbox, Self.results("horoscope")], [said: [.init(.finished, 0.5)]])
        scene.elsewhere = [said: .do(web)]
        scene.hold(said)
        #expect(scene.actions == [web] && scene.brain.isAtRest)
        // They say themselves that it is here, so nobody looks anywhere else.
        scene = Scene([Self.inbox, Self.results("horoscope")], [said + " in here": [.init(.finished, 0.5)]])
        scene.elsewhere = [said + " in here": .do(web)]
        scene.enter(said + " in here")
        #expect(scene.actions.isEmpty && !scene.asks.contains { $0.seeks })
        // Out loud it may be meant for somebody else in the room. Their words must not end up in a browser then.
        scene = Scene([Self.inbox, Self.results("horoscope")], [said: [.init(.finished, 0.5)]])
        scene.elsewhere = [said: .do(web)]
        scene.say(said)
        scene.pause(4)
        #expect(scene.actions.isEmpty && !scene.asks.contains { $0.seeks })
        // And when it is clear that this is nothing for a Mac, it isn't looked for either.
        scene = Scene([Self.inbox, Self.results("tea")], ["bring me some tea": [.init(.finished, 0.9)]])
        scene.elsewhere = ["bring me some tea": .do(.go(.web("tea")))]
        scene.enter("bring me some tea")
        #expect(scene.actions.isEmpty && !scene.asks.contains { $0.seeks } && scene.troubles.count == 1)
    }

    @Test func whatIsHereIsNotLookedForElsewhere() {
        var scene = Scene([Self.inbox], ["get rid of the clutter": [.do(.press(3))], "the quote": [.init(.press(5), 0.4)]])
        scene.elsewhere = ["get rid of the clutter": .do(.go(.web("clutter")))]
        scene.enter("get rid of the clutter")
        #expect(scene.actions == [.press(3)] && !scene.asks.contains { $0.seeks })
        // It isn't sure of this one, and it isn't anywhere else either. So they are asked.
        scene.enter("the quote")
        #expect(scene.actions == [.press(3)] && scene.asks.last?.seeks == true && scene.questions.count == 1)
        // Which of the things here they mean is no question about where it is.
        scene = Scene([Self.inbox], ["the quote": [.init(.press(5), 0.4)]])
        scene.fitsHere = ["the quote": 0.8]
        scene.enter("the quote")
        #expect(scene.questions.count == 1 && !scene.asks.contains { $0.seeks })
    }

    /// "Messages" is right there, but it isn't the one of Fernwork.
    @Test func aNameThatShowsNowhereIsLookedIntoFirst() {
        let said = "open my Fernwork and go to my messages", web = Action.go(.web("Fernwork"))
        var scene = Scene([Self.inbox, Self.site], [said: [.do(.press(1)), .do(.press(30))]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        #expect(scene.actions == [web, .press(30)] && scene.brain.isAtRest)
        // There it hears what has been done, and that this is another place.
        let ask = scene.asks.first { $0.done.count == 1 }
        #expect(ask?.done == ["opened \"Fernwork\""] && ask?.isElsewhere == true && ask?.seeks == false && ask?.over.map(\.action) == [web])
        // Some steps later they are still there.
        #expect(scene.asks.last?.done.count == 2 && scene.asks.last?.over.map(\.action) == [web, .press(30)])
        #expect(!scene.asks.contains { $0.isElsewhere && $0.done.isEmpty })
        // It is here after all.
        scene = Scene([Self.inbox], ["archive the one from Dale": [.do(.press(3))]])
        (scene.elsewhere, scene.namesNothing) = (["archive the one from Dale": .do(.press(3))], ["archive the one from Dale"])
        scene.enter("archive the one from Dale")
        #expect(scene.actions == [.press(3)] && scene.asks.count { $0.seeks } == 1)
    }

    /// It has got them to the site, but there is no message from Theo. If it just stopped there, it would look as if it was done.
    @Test func whatIsNotThereEitherIsSaid() {
        let said = "open my Fernwork and go to my message with Theo", web = Action.go(.web("Fernwork"))
        func scene(_ answers: [Scene.Answer]) -> Scene {
            var scene = Scene([Self.inbox, Self.site], [said: [.atALoss] + answers])
            (scene.elsewhere, scene.namesNothing, scene.rests) = ([said: .do(web)], [said], [said: "go to my message with Theo"])
            scene.enter(said)
            return scene
        }
        let nothing = scene([.init(.finished, 0.8)]), maybe = scene([.init(.finished, 0.4, or: [(.press(30), 0.35)])])
        #expect(nothing.actions == [web] && nothing.troubles == [.notFound] && nothing.brain.isAtRest)
        // It may well be behind something there.
        #expect(maybe.actions == [web] && maybe.troubles.isEmpty && maybe.questions.count == 1)
        // Without anything left, it is just done.
        var done = Scene([Self.inbox, Self.site], [said: [.atALoss, .allDone]])
        (done.elsewhere, done.namesNothing) = ([said: .do(web)], [said])
        done.enter(said)
        #expect(done.actions == [web] && done.troubles.isEmpty && done.brain.isAtRest)
    }

    /// Whoever takes "Answer from this window" wants to know what they have asked, and not what that button says.
    @Test func theAnswerThatTheyChooseIsToTheirQuestion() {
        let said = "when does it open"
        var scene = Scene([Self.inbox], [said: [.init(.answer, 0.4, or: [(.open(app: "Safari"), 0.35)])]])
        scene.enter(said)
        #expect(scene.actions.isEmpty && scene.questions.count == 1)
        scene.send(.chose(0))
        #expect(scene.actions == [.answer] && scene.done.map(\.name) == [said] && scene.brain.isAtRest)
    }

    /// It can't say what comes next, but it has found out that something does. Stopping without a word would look as if this was all.
    @Test func whatIsLeftIsNotForgotten() {
        let said = "archive the one from Theo and tell Nora"
        func scene(_ last: Scene.Answer, hasMore: Bool = true) -> Scene {
            var scene = Scene([Self.inbox], [said: [.do(.press(3)), last]])
            if hasMore { scene.hasMore = [said] }
            scene.enter(said)
            return scene
        }
        let unsure = Scene.Answer(.finished, 0.4, or: [(.press(2), 0.35)]), asked = scene(unsure)
        #expect(asked.actions == [.press(3)] && asked.questions.count == 1 && asked.troubles.isEmpty)
        // It is sure that this was all, or nobody has found anything left.
        for quiet in [scene(.init(.finished, 0.8, or: [(.press(2), 0.15)]), hasMore: false), scene(unsure, hasMore: false)] {
            #expect(quiet.actions == [.press(3)] && quiet.questions.isEmpty && quiet.troubles.isEmpty && quiet.brain.isAtRest)
        }
        // None of what comes to mind is likely enough to be worth a question, however many there are.
        for lost in [scene(.init(.finished, 0.8, or: [(.press(2), 0.15)])), scene(.init(.finished, 0.4, or: [(.press(2), 0.15)])), scene(.init(.finished, 0.3, or: [(.press(2), 0.25), (.press(1), 0.2)]))] {
            #expect(lost.actions == [.press(3)] && lost.questions.isEmpty && lost.troubles == [.cannotGoOn] && lost.brain.isAtRest)
        }
    }

    /// It hears which ways have been taken, and when a field is waiting for words.
    @Test func theQuestionSaysWhereItHasBeen() {
        let web = Action.go(.web("Fernwork")), said = "open my notes and find the one about Fernwork"
        var scene = Scene([Self.inbox, Self.inbox.after { ($0.app, $0.bundle, $0.windowID) = ("Notes", "notes", 5) }, Self.site], [said: [.do(.open(app: "Notes")), .do(web), .allDone]])
        scene.enter(said)
        #expect(scene.actions == [.open(app: "Notes"), web] && scene.asks.last?.ways == [.open(app: "Notes"), web] && scene.asks.first?.ways.isEmpty == true)
        #expect(scene.asks.first { $0.done.count == 1 }?.isElsewhere == false && scene.asks.last?.isElsewhere == true)

        let search = Self.inbox.after { ($0.controls, $0.focus) = ($0.controls + [Control(id: 60, kind: .field, name: "Search")], 60) }
        for (field, isToWrite) in [(search, true), (Self.inbox, false)] {
            var scene = Scene([Self.inbox, field, field], ["search for Oslo please": [.do(.press(3)), .do(.set(60, "Oslo")), .allDone]])
            scene.enter("search for Oslo please")
            #expect(scene.asks.first { $0.done.count == 1 }?.isToWrite == isToWrite && scene.asks.first?.isToWrite == false && !scene.asks.contains { $0.done.count == 2 && $0.isToWrite })
        }
    }

    /// While they still talk, a name may turn out to be something else. And their words don't leave the Mac in the middle of a sentence.
    @Test func itOnlyLeavesOnceTheyHaveFinished() {
        let web = Action.go(.web("Fernwork"))
        var scene = Scene([Self.inbox, Self.site], ["open my Fernwork": [.do(.press(1))], "open my Fernwork and go to my messages": [.do(.press(1)), .do(.press(30))]])
        scene.elsewhere = ["open my Fernwork": .do(web), "open my Fernwork and go to my messages": .do(web)]
        scene.namesNothing = ["open my Fernwork", "open my Fernwork and", "open my Fernwork and go to my messages"]
        scene.say("open my Fernwork and")
        #expect(scene.actions.isEmpty)
        scene.say("go to my messages")
        scene.pause(4)
        #expect(scene.actions == [web, .press(30)])
    }

    /// "Open my Fernwork" isn't done with a list of pages that have that word in them. The page itself is what they wanted.
    @Test func aListOfWhatWasFoundIsNotThePage() {
        let said = "open my Fernwork", web = Action.go(.web("Fernwork"))
        for (screen, isThere) in [(Self.site, true), (Self.results("Fernwork"), false)] {
            var scene = Scene([Self.inbox, screen, Self.site], [said: [.do(.press(1)), .do(.press(30))]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
            scene.enter(said)
            #expect(scene.actions == (isThere ? [web] : [web, .press(30)]))
            if !isThere { #expect(scene.asks.first { $0.done.count == 1 }?.done == ["looked up \"Fernwork\" on the web"]) }
        }
    }

    /// What they want is behind it, and only they know the password.
    static let gate = site.after { ($0.window, $0.controls) = ("Welcome back", [Control(id: 40, kind: .field, name: "Email"), Control(id: 41, kind: .field, name: "Password", isSecret: true), Control(id: 42, kind: .button, name: "Continue")]) }
    static func atTheGate(_ answer: Scene.Answer, _ said: String) -> Scene {
        var scene = Scene([inbox, gate, site], [said: [.atALoss, answer]])
        scene.brain.apps.append("Mail")
        (scene.elsewhere, scene.namesNothing) = ([said: .do(.go(.web("Fernwork")))], [said])
        scene.enter(said)
        return scene
    }

    @Test func itGoesOnOnceTheyHaveSignedIn() {
        let said = "open my Fernwork and go to my messages", web = Action.go(.web("Fernwork"))
        // Whatever it would press or write there, that is up to them.
        for answer in [Scene.Answer.do(.press(42)), .init(.press(42), 0.4), .atALoss, .allDone, .do(.set(40, "Fernwork"))] {
            var scene = Self.atTheGate(answer, said)
            #expect(scene.actions == [web] && scene.troubles == [.signIn] && !scene.brain.isAtRest)
            // What they write shows up in the fields meanwhile, and nobody has to hear it twice.
            for name in ["s", "sam"] { scene.send(.screen(Self.gate.after { $0.controls[0].value = name }, after: nil)) }
            #expect(scene.actions == [web] && scene.troubles == [.signIn])
            scene.answers[said] = [.atALoss, .do(.press(30))]
            scene.send(.screen(Self.site.after { ($0.window, $0.controls) = ("One moment", []) }, after: nil))
            #expect(scene.actions == [web, .press(30)] && scene.troubles == [.signIn] && scene.brain.isAtRest)
        }
    }

    /// Many sites ask who they are first, then for the password, and then for a code that they get on their phone.
    @Test func everyPageOnTheWayInIsUpToThem() {
        let said = "open my Fernwork and go to my messages", web = Action.go(.web("Fernwork"))
        func page(_ id: Int, _ title: String, _ field: String, isSecret: Bool = false) -> Screen {
            Self.site.after { ($0.window, $0.controls) = (title, [Control(id: id, kind: .field, name: field, isSecret: isSecret).with { $0.isWeb = true }, Control(id: id + 1, kind: .button, name: "Continue").with { $0.isWeb = true }]) }
        }
        let name = page(40, "Log in | Fernwork", "Email or phone"), password = page(43, "Log in | Fernwork", "Password", isSecret: true), code = page(46, "Fernwork", "Enter the 6-digit code")
        var scene = Scene([Self.inbox, name, Self.site], [said: [.atALoss, .do(.press(41))]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        for next in [password, code] { scene.send(.screen(next, after: nil)) }
        #expect(scene.actions == [web] && scene.troubles == [.signIn] && !scene.brain.isAtRest)
        scene.answers[said] = [.atALoss, .do(.press(30))]
        scene.send(.screen(Self.site, after: nil))
        #expect(scene.actions == [web, .press(30)] && scene.troubles == [.signIn] && scene.brain.isAtRest)
        // Between two of them there may be nothing for a moment, and then it says so once more.
        scene = Scene([Self.inbox, name, code], [said: [.atALoss, .do(.press(41))]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        scene.answers[said] = [.atALoss, .do(.press(47))]
        scene.send(.screen(Self.site.after { ($0.window, $0.controls) = ("One moment", []) }, after: nil))
        #expect(scene.actions == [web] && scene.troubles == [.signIn, .signIn] && !scene.brain.isAtRest, "\(scene.actions) \(scene.troubles)")
    }

    /// Our own bar has the keyboard again after every step. On a page for signing in that is easily overlooked, and then it gets the password.
    @Test func aPasswordInOurBarDoesNotGoToTheWeb() {
        let web = Action.go(.web("Fernwork")), password = "hunter2"
        for said in ["open my Fernwork", "open my Fernwork and go to my messages"] {
            var scene = Self.atTheGate(.atALoss, said)
            (scene.answers[password], scene.elsewhere[password]) = ([.atALoss], .do(.go(.web(password))))
            for line in [password, ""] { scene.enter(line) }
            #expect(scene.actions == [web] && scene.questions.count == 1, "\(scene.actions)")
        }
    }

    /// What is below the edge of a page is read a moment later, and that may be just what they want.
    @Test func nobodyChoosesFromHalfAPage() {
        let said = "tell them I am late", half = Self.site.after { $0.isPartial = true }, field = Control(id: 32, kind: .field, name: "Write a message")
        let whole = Self.site.after { $0.controls.append(field.with { $0.isSeen = false }) }
        for (next, questions, actions) in [(Scene.Answer.do(.press(32)), 0, [Action.press(32)]), (.init(.press(31), 0.4), 1, [])] {
            var scene = Scene([half, whole], [said: [.init(.press(30), 0.4)]])
            scene.isThinking = true
            scene.enter(said)
            scene.send(.screen(whole, after: nil))
            scene.answers[said] = [.init(.press(30), 0.4)]
            let asked = scene.asks.count
            scene.send(.picked(scene.pick(for: scene.asks.last!)))
            #expect(scene.questions.isEmpty && scene.asks.count == asked + 1)
            scene.answers[said] = [next]
            scene.answer()
            #expect(scene.questions.count == questions && scene.actions == actions)
        }
        // Nothing else has come, so that is all there is to choose from.
        var scene = Scene([half], [said: [.init(.press(30), 0.4)]])
        scene.enter(said)
        scene.send(.screen(Self.site, after: nil))
        #expect(scene.questions.count == 1)
    }

    /// Whoever has said all of it at once waits for the later steps without a word. That silence doesn't mean that nothing came of it.
    @Test func aLongSilenceDoesNotEndWhatIsStillUnderWay() {
        let said = "tell them I am late", half = Self.site.after { $0.isPartial = true }
        let whole = Self.site.after { $0.controls.append(Control(id: 32, kind: .field, name: "Write a message").with { $0.isSeen = false }) }
        for (next, questions, actions) in [(Scene.Answer.do(.press(32)), 0, [Action.press(32)]), (.init(.press(31), 0.4), 1, [])] {
            var scene = Scene([half, whole], [said: [.init(.press(30), 0.4)]])
            scene.isThinking = true
            scene.say(said)
            scene.pause(4)
            scene.send(.screen(whole, after: nil))
            let asked = scene.asks.count
            scene.send(.picked(scene.pick(for: scene.asks.last!)))
            #expect(scene.questions.isEmpty && !scene.brain.isAtRest && scene.asks.count == asked + 1)
            scene.answers[said] = [next]
            scene.answer()
            #expect(scene.questions.count == questions && scene.actions == actions, "\(scene.questions) \(scene.actions)")
        }
        // Somebody who is only talking gets no answer at all, and that has an end on a page that never rests, too.
        var scene = Scene([Self.site], ["the bus was late again": [.init(.finished, 0.4)]])
        scene.isThinking = true
        scene.say("the bus was late again")
        scene.pause(4)
        for i in 0..<4 where !scene.brain.isAtRest {
            scene.send(.screen(Self.site.after { ($0.version, $0.controls[0].name) = (i + 5, "Messages, \(i) new") }, after: nil))
            scene.send(.picked(scene.pick(for: scene.asks.last!)))
        }
        #expect(scene.brain.isAtRest && scene.troubles.isEmpty && scene.actions.isEmpty)
    }

    /// With the search of a page in front, the question goes in there and not through a door. They want to hear the answer all the same.
    @Test func whatAPageHasFoundAnswersTheQuestion() {
        let page = Self.site.after { $0.controls.append(Control(id: 33, kind: .field, name: "Search").with { $0.isWeb = true }) }, found = Self.results("how tall is the tower")
        var scene = Scene([page, found], ["how tall is the tower": [.do(.set(33, "how tall is the tower"))], "look up the tower": [.do(.set(33, "the tower"))]])
        scene.enter("how tall is the tower")
        #expect(scene.actions == [.set(33, "how tall is the tower"), .answer] && scene.brain.isAtRest, "\(scene.actions)")
        scene.screens = [page, found]
        scene.send(.screen(page, after: nil))
        scene.enter("look up the tower")
        #expect(scene.actions.last == .set(33, "the tower") && scene.brain.isAtRest, "\(scene.actions)")
    }

    /// A question about somebody is about the page in front. It isn't left for a link that says nothing about it, unless that is nearly certain.
    @Test func aQuestionAboutSomebodyStaysOnThePage() {
        let page = Self.site.after { $0.controls[0].leadsOn = true }
        for (said, sure, action) in [("does he need a parking spot", 0.7, Action.answer), ("does he need a parking spot", 0.9, .press(30)), ("does he read his messages", 0.7, .press(30)), ("where are the parking spots", 0.7, .press(30))] {
            var scene = Scene([page], [said: [.init(.press(30), sure)]])
            scene.enter(said)
            #expect(scene.actions.first == action, "\(said) \(sure): \(scene.actions)")
        }
    }

    /// The microphone stays on while they sign in, and most of what it hears then is meant for somebody else.
    @Test func whatTheySayWhileTheySignInPressesNothing() {
        let said = "open my Fernwork and go to my messages", more = said + " where did I put that", web = Action.go(.web("Fernwork"))
        for answer in [Scene.Answer.do(.press(42)), .do(.set(40, "words")), .atALoss] {
            var scene = Scene([Self.inbox, Self.gate, Self.site], [said: [.atALoss, .atALoss], more: [.atALoss, answer]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web), more: .do(.go(.web("that")))], [said])
            scene.say(said)
            scene.pause(4)
            scene.say("where did I put that")
            scene.pause(4)
            #expect(scene.actions == [web] && scene.troubles == [.signIn] && !scene.brain.isAtRest, "\(scene.actions)")
            // Nor does it become part of what they wanted there.
            scene.answers[said] = [.atALoss, .do(.press(30))]
            scene.send(.screen(Self.site, after: nil))
            #expect(scene.actions == [web, .press(30)] && scene.troubles == [.signIn] && scene.asks.last?.said == said, "\(scene.actions) \(scene.asks.last?.said ?? "")")
        }
    }

    /// What people say while they sign in is about just what is on that page. And while they type their password, nothing else may come to the front.
    @Test func theNamesOnAPageForSigningInPressNothingThere() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        for (talk, answer) in [("what was the password again", Action.press(41)), ("what was the password again", .set(41, "the password again")), ("we can continue after lunch", .press(42)),
                               ("did you see my horoscope", .go(.web("horoscope"))), ("did you get my notes", .open(app: "Notes"))] {
            var scene = Scene([Self.inbox, Self.gate], [said: [.atALoss, .atALoss], said + " " + talk: [.atALoss, .do(answer)]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
            scene.say(said)
            scene.pause(4)
            scene.say(talk)
            scene.pause(4)
            #expect(scene.actions == [web] && scene.troubles == [.signIn] && !scene.brain.isAtRest, "\(talk): \(scene.actions)")
        }
        // What they want there can have the same names.
        for (wish, answer) in [("check my email", Action.set(40, "my email")), ("continue my course", .press(42))] {
            let scene = Self.atTheGate(.do(answer), "open my Fernwork and " + wish)
            #expect(scene.actions == [web] && scene.troubles == [.signIn] && !scene.brain.isAtRest, "\(wish): \(scene.actions)")
        }
    }

    /// Many look for the password in another app, or for the code in their mail. Nothing is to be done there.
    @Test func itWaitsWhileTheyGetThePassword() {
        let said = "open my Fernwork and go to my messages", web = Action.go(.web("Fernwork"))
        var scene = Self.atTheGate(.atALoss, said)
        scene.answers[said] = [.atALoss, .do(.press(1))]
        for screen in [Self.inbox, Self.gate, Self.inbox, Self.gate] { scene.send(.screen(screen, after: nil)) }
        #expect(scene.actions == [web] && !scene.brain.isAtRest)
        scene.answers[said] = [.atALoss, .do(.press(30))]
        scene.send(.screen(Self.site, after: nil))
        #expect(scene.actions == [web, .press(30)] && scene.troubles == [.signIn] && scene.brain.isAtRest)
    }

    /// They were in another app when it did something there, and only then went back to the page that wants a password. It has said that it goes on once they are in.
    @Test func itGoesOnWhereverItWasBeforeTheyHadToSignIn() {
        let said = "open my Fernwork and go to my messages", web = Action.go(.web("Fernwork")), scroll = Action.scroll(.down)
        let notes = Self.inbox.after { ($0.app, $0.bundle, $0.window, $0.windowID) = ("Notes", "notes", "Letter", 5) }
        var scene = Scene([Self.inbox], [said: [.atALoss, .do(scroll), .atALoss]])
        (scene.elsewhere, scene.namesNothing, scene.isSettling) = ([said: .do(web)], [said], true)
        scene.enter(said)
        scene.send(.screen(notes, after: scene.done.last!.id))
        #expect(scene.actions == [web, scroll] && scene.troubles.isEmpty)
        scene.isThinking = true
        scene.send(.screen(notes, after: scene.done.last!.id))
        scene.send(.screen(Self.gate, after: nil))
        scene.answer()
        #expect(scene.actions == [web, scroll] && scene.troubles == [.signIn] && !scene.brain.isAtRest, "\(scene.actions) \(scene.troubles)")
        // Somewhere else there is no password to be seen either, but they aren't in yet.
        scene.answers[said] = [.atALoss, .atALoss, .do(.press(30))]
        scene.send(.screen(notes, after: nil))
        #expect(scene.actions == [web, scroll] && !scene.brain.isAtRest)
        // The page behind it may take a moment to come.
        for screen in [Self.site.after { ($0.window, $0.controls, $0.isLoading, $0.isPartial) = ("", [], true, true) }, Self.site] { scene.send(.screen(screen, after: nil)) }
        for _ in 0..<2 { scene.send(.screen(Self.site, after: scene.done.last!.id)) }
        #expect(scene.actions == [web, scroll, .press(30)] && scene.troubles == [.signIn] && scene.brain.isAtRest, "\(scene.actions) \(scene.troubles)")
    }

    /// They change their mind in front of the form, after they have talked to somebody else.
    @Test func aStopEndsTheWaitWhateverWasSaidBefore() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        for (end, isOver) in [("stop", true), ("cancel", true), ("the bus will stop here", false), ("stop by the bakery later", false)] {
            var scene = Scene([Self.inbox, Self.gate], [said: [.atALoss, .atALoss]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
            scene.say(said)
            scene.pause(4)
            scene.say("did you see that")
            scene.pause(4)
            #expect(!scene.brain.isAtRest && scene.troubles == [.signIn])
            scene.say(end)
            scene.pause(4)
            #expect(scene.brain.isAtRest == isOver && scene.actions == [web] && scene.troubles == [.signIn], "\(end): \(scene.actions)")
        }
    }

    /// The tab was open already, so the form is there before they have finished their breath. What comes then is no part of the request any more.
    @Test func aCancelRightAfterTheFormCameUpIsOneWord() {
        let said = "go to my Fernwork tab and open my messages", tab = Action.go(.window(Open(app: "Safari", title: "Fernwork")))
        var scene = Scene([Self.inbox, Self.gate], [said: [.atALoss, .atALoss]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(tab)], [said])
        scene.say(said)
        scene.pause(Gate.pause)
        #expect(scene.actions == [tab] && scene.troubles == [.signIn] && !scene.brain.isAtRest, "\(scene.actions)")
        scene.say("cancel")
        #expect(!scene.brain.isAtRest)
        scene.pause(4)
        #expect(scene.actions == [tab] && scene.brain.isAtRest, "\(scene.actions)")
    }

    /// They came from another page of the same browser, so going back looks a lot like having signed in.
    @Test func whoeverGoesBackDoesNotWantToGetInAnyMore() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages", start = Self.site.after { $0.window = "Castle | Guide" }
        for isTyped in [true, false] {
            let gate = Self.gate.after { $0.controls.append(Control(id: 90, kind: .tab, name: start.window, part: .tabs)) }
            var scene = Scene([start, gate, start], [said: [.atALoss, .atALoss]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
            if isTyped { scene.enter(said) } else { scene.say(said); scene.pause(4) }
            #expect(scene.troubles == [.signIn])
            scene.answers[said] = [.atALoss, .do(.press(30))]
            if isTyped { scene.enter("no wait") } else { scene.say("no wait"); scene.pause(4) }
            #expect(scene.actions == [web, .go(.window(Open(app: "Safari", title: "Castle | Guide")))] && scene.brain.isAtRest, "\(scene.actions)")
            // Nor is anything waited for once they are back.
            #expect(scene.effects.count { if case .settle = $0 { true } else { false } } == 2)
        }
    }

    /// The page behind it can come up in the middle of what they are saying, or half a second later. Half of a "stop that" would be left over, and it would go on.
    @Test func whatTheySayWhileThePageComesUpIsHeardInFull() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        for (first, pause, second, actions) in [("stop", 0, "that", [web]), ("please", 0, "stop", [web]), ("stop", 0.4, "", [web]), ("there we", 0, "go", [web, .press(30)]), ("there we go", 0.4, "", [web, .press(30)])] {
            var scene = Scene([Self.inbox, Self.gate, Self.site], [said: [.atALoss, .atALoss]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
            scene.say(said)
            scene.pause(4)
            scene.answers[said] = [.atALoss, .do(.press(30))]
            scene.say(first)
            if pause > 0 { scene.pause(pause) }
            scene.send(.screen(Self.site, after: nil))
            #expect(scene.actions == [web], "\(first): \(scene.actions)")
            if !second.isEmpty { scene.say(second, gap: 0) }
            scene.pause(4)
            #expect(scene.actions == actions && scene.brain.isAtRest, "\(first) \(second): \(scene.actions)")
        }
    }

    /// The ears are a moment late, so the first word can have been said before the page came up and be understood after that.
    @Test func aStopThatIsUnderstoodTooLateStillCounts() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        var scene = Scene([Self.inbox, Self.gate, Self.site], [said: [.atALoss, .atALoss]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.say(said)
        scene.pause(4)
        scene.answers[said] = [.atALoss, .do(.press(30))]
        let heard = scene.words
        scene.send(.heard(heard, at: scene.clock + 0.4))
        (scene.isSettling, scene.isThinking) = (true, true)
        scene.send(.screen(Self.site, after: nil))
        for (n, word) in ["hold", "on"].enumerated() { scene.words.append(Word(word, scene.clock + 0.3 + Double(n) * 0.2, scene.clock + 0.45 + Double(n) * 0.2)) }
        scene.send(.heard(scene.words, at: scene.clock + 0.8))
        for seconds in [0.3, 0.6] { scene.send(.quiet(seconds)) }
        scene.isThinking = false
        scene.send(.screen(Self.site, after: scene.done.last?.id))
        #expect(scene.actions == [web] && scene.brain.isAtRest, "\(scene.actions)")
    }

    /// The app has just said that it goes on once they are in. Whoever says "hold on" then is looking for the password.
    @Test func whoeverSaysHoldOnAtTheGateWantsItToWait() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        for words in ["hold on", "one second", "wait"] {
            var scene = Scene([Self.inbox, Self.gate, Self.site], [said: [.atALoss, .atALoss]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
            scene.say(said)
            scene.pause(4)
            scene.answers[said] = [.atALoss, .do(.press(30))]
            scene.say(words)
            scene.pause(4)
            #expect(!scene.brain.isAtRest && scene.actions == [web], "\(words)")
            scene.send(.screen(Self.site, after: nil))
            #expect(scene.actions == [web, .press(30)] && scene.brain.isAtRest, "\(words): \(scene.actions)")
        }
    }

    /// What they want now is about the window that is in front by then, and the model hasn't seen that one.
    @Test func whoeverWantsSomethingElseInsteadGetsItFromTheWindowThatIsThere() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        var scene = Scene([Self.inbox, Self.gate], [said: [.atALoss, .atALoss]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        #expect(!scene.brain.isAtRest)
        scene.send(.screen(Self.inbox, after: nil))
        let told = scene.effects.count
        scene.enter("open drafts")
        #expect(scene.effects[told] == .read(Self.inbox) && scene.actions.count == 2 && scene.brain.isAtRest, "\(scene.actions)")
    }

    /// They talk to somebody else, and the password may be in one of the windows that they open. The model gets to see and hear none of that.
    @Test func nobodyListensInWhileTheySignIn() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        var scene = Scene([Self.inbox, Self.gate], [said: [.atALoss, .atALoss]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.say(said)
        scene.pause(4)
        let asked = scene.asks.count, told = scene.effects.count
        scene.send(.screen(Self.inbox.after { ($0.bundle, $0.windowID, $0.window) = ("com.example.passwords", 77, "Passwords") }, after: nil))
        scene.say("it must be the one with the dog")
        scene.pause(4)
        scene.send(.screen(Self.gate, after: nil))
        #expect(scene.asks.count == asked && scene.effects.count == told && !scene.brain.isAtRest, "\(scene.effects[told...])")
    }

    /// "No, the other one" is for whoever helps them with the password. The app stays for as long as that takes.
    @Test func aNoToSomebodyElseDoesNotEndTheWait() {
        let web = Action.go(.web("Fernwork")), said = "open my Fernwork and go to my messages"
        var scene = Scene([Self.inbox, Self.gate], [said: [.atALoss, .atALoss]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.say(said)
        scene.pause(4)
        scene.say("no")
        #expect(!scene.brain.isAtRest)
        scene.say("the other one")
        #expect(!scene.brain.isAtRest && scene.actions == [web])
    }

    /// Many have their mail in the same browser. The code is in there, but nothing that they want done.
    @Test func itWaitsWhileTheyGetTheCodeInAnotherTab() {
        let said = "open my Fernwork and go to my messages", web = Action.go(.web("Fernwork"))
        func tabs(_ screen: Screen, _ front: Int) -> Screen {
            screen.after { $0.controls += [70, 71].map { id in Control(id: id, kind: .tab, name: "Tab \(id)", part: .tabs).with { $0.isChosen = id == front } } }
        }
        let mail = Self.site.after { ($0.window, $0.controls) = ("Inbox | Larkmail", [Control(id: 50, kind: .link, name: "Messages")]) }
        var scene = Scene([Self.inbox, tabs(Self.gate, 71)], [said: [.atALoss, .atALoss]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        scene.answers[said] = [.atALoss, .do(.press(50))]
        for screen in [tabs(mail, 70), tabs(Self.gate, 71)] {
            scene.screens = [screen]
            scene.send(.screen(screen, after: nil))
        }
        #expect(scene.actions == [web] && scene.troubles == [.signIn] && !scene.brain.isAtRest, "\(scene.actions)")
        (scene.screens, scene.answers[said]) = ([tabs(Self.site, 71)], [.atALoss, .do(.press(30))])
        scene.send(.screen(scene.screens[0], after: nil))
        #expect(scene.actions == [web, .press(30)] && scene.brain.isAtRest, "\(scene.actions)")
    }

    /// What the web comes back with when they have never been to that site.
    static let listed = results("Fernwork").after {
        $0.controls = [(40, "Fernwork"), (41, "Everything about it")].map { id, name in Control(id: id, kind: .link, name: name, box: Box(x: 60, y: Double(id), width: 300, height: 20)).with { ($0.isWeb, $0.list) = (true, -1) } }
    }

    /// With a slow connection a site has nothing in its window for seconds but the buttons of the browser, and one of them may sound right.
    @Test func whatTheyWantMayBeOnThePartOfAPageThatIsMissing() {
        let said = "search Fernwork for sea shanties", web = Action.go(.web("Fernwork")), find = Action.set(71, "sea shanties")
        let own = [Control(id: 70, kind: .menu, name: "Tab search"), Control(id: 73, kind: .button, name: "Back", part: .toolbar)]
        let skip = Control(id: 72, kind: .link, name: "Skip to the content").with { $0.isWeb = true }, field = Control(id: 71, kind: .field, name: "Search").with { ($0.isWeb, $0.isSearch) = (true, true) }
        let empty = Self.site.after { ($0.controls, $0.isLoading, $0.isPartial) = (own, true, true) }, half = empty.after { $0.controls += [skip] }
        let more = half.after { $0.controls += [field] }, whole = more.after { ($0.isLoading, $0.isPartial) = (false, false) }
        func arrive(at screen: Screen, _ next: Scene.Answer) -> Scene {
            var scene = Scene([Self.inbox, screen], [said: [.atALoss, next]])
            (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
            scene.enter(said)
            return scene
        }
        // However sure the model is, the browser itself is not what they came for. Nobody is asked, and nothing is called impossible either.
        for (screen, sure) in [(empty, 0.67), (empty, 0.95), (half, 0.67), (more, 0.67), (more, 0.95)] {
            var scene = arrive(at: screen, .init(.press(70), sure))
            #expect(scene.actions == [web] && scene.troubles.isEmpty && scene.questions.isEmpty && !scene.brain.isAtRest, "\(screen.controls.count) \(sure): \(scene.actions)")
            // The old answer doesn't count any more, now that there is something else.
            scene.isThinking = true
            scene.send(.screen(whole, after: nil))
            if screen != more { #expect(scene.actions == [web], "\(screen.controls.count) \(sure): \(scene.actions)") }
            scene.answers[said] = [.atALoss, .init(find, 0.7)]
            scene.answer()
            #expect(scene.actions == [web, find] && scene.brain.isAtRest, "\(screen.controls.count) \(sure): \(scene.actions)")
        }
        // What stands on the page already and is surely meant is used right away. The rest has to wait for the rest.
        #expect(arrive(at: more, .init(find, 0.9)).actions == [web, find] && arrive(at: more, .init(find, 0.7)).actions == [web])
        // So is another app.
        let both = said + " and open my notes"
        var scene = Scene([Self.inbox, empty], [both: [.atALoss, .do(.open(app: "Notes"))]])
        (scene.elsewhere, scene.namesNothing) = ([both: .do(web)], [both])
        scene.enter(both)
        #expect(scene.actions == [web, .open(app: "Notes")], "\(scene.actions)")
    }

    /// What the browser has around the page can be used all the time, by whoever asks for that.
    @Test func whatIsSurelyMeantDoesNotWaitForThePage() {
        let empty = Self.site.after { ($0.controls, $0.isLoading, $0.isPartial) = ([Control(id: 70, kind: .menu, name: "Tab search"), Control(id: 73, kind: .button, name: "Bookmark this tab", part: .toolbar)], true, true) }
        var scene = Scene([empty], ["keep this one": [.init(.press(73), 0.95)]])
        scene.enter("keep this one")
        #expect(scene.actions == [.press(73)])
        // It is only a guess, and the page may have something better. It has nothing more after all, so the same answer will do.
        scene = Scene([empty], ["keep this one": [.init(.press(73), 0.7)]])
        scene.enter("keep this one")
        #expect(scene.actions.isEmpty && scene.troubles.isEmpty && scene.questions.isEmpty && !scene.brain.isAtRest)
        var there = empty, asked = scene.asks.count
        (there.isLoading, there.isPartial) = (false, false)
        scene.send(.screen(there, after: nil))
        #expect(scene.actions == [.press(73)] && scene.asks.count { $0.done.isEmpty } == asked, "\(scene.actions) \(scene.asks.count) \(asked)")
        // The same when they say it out loud.
        scene = Scene([empty], ["keep this one": [.init(.press(73), 0.7)]])
        scene.say("keep this one")
        scene.pause()
        #expect(scene.actions.isEmpty)
        asked = scene.asks.count
        scene.send(.screen(there, after: nil))
        #expect(scene.actions == [.press(73)] && scene.asks.count { $0.done.isEmpty } == asked, "\(scene.actions) \(scene.asks.count) \(asked)")
    }

    /// A page that is still being put together can lose a click. Once more is enough, and only for a link that has led nowhere.
    @Test func aLostClickIsDoneOnceMore() {
        let page = Self.site.after { screen in for i in screen.controls.indices { (screen.controls[i].isWeb, screen.controls[i].leadsOn) = (true, true) } }, there = page.after { ($0.version, $0.window) = (2, "Messages | Fernwork") }
        let press = Action.press(30), said = "open my messages"
        for (screens, actions) in [([page, page, there], [press, press]), ([page, there], [press]), ([page, page, page], [press, press])] {
            var scene = Scene(screens, [said: [.do(press), .init(.finished, 0.95)]])
            scene.enter(said)
            #expect(scene.actions == actions && scene.brain.isAtRest, "\(scene.actions)")
        }
        // A button may have done something that nobody can see, and so may a link that a script works.
        var scene = Scene([Self.site, Self.site], [said: [.do(press), .init(.finished, 0.95)]])
        scene.enter(said)
        #expect(scene.actions == [press])
        // The first time has worked after all. The page is on its way, so it gets as much time as after any other link.
        scene = Scene([page], [said: [.do(press), .init(.finished, 0.95)]])
        scene.isSlow = true
        scene.enter(said)
        scene.send(.acted(1, .done))
        scene.isSettling = true
        scene.send(.acted(1, .changed))
        let waits = scene.effects.compactMap { if case .settle(let wait, _) = $0 { wait } else { nil } }
        #expect(scene.actions == [press, press] && waits.count == 2 && waits.first == waits.last, "\(scene.actions) \(waits)")
        scene.send(.screen(there, after: 1))
        #expect(scene.actions == [press, press] && scene.brain.isAtRest && scene.troubles.isEmpty)
    }

    /// A lone "yes" is for nobody. It doesn't stay there until something else is said.
    @Test func aWordThatAsksForNothingIsForgotten() {
        for word in ["yes", "okay", "um"] {
            var scene = Scene([Self.inbox])
            scene.say(word)
            #expect(!scene.brain.isAtRest)
            scene.pause(4)
            #expect(scene.brain.isAtRest && scene.effects.allSatisfy { if case .read = $0 { true } else { false } }, "\(word): \(scene.effects)")
        }
    }

    /// For them it was one step, so "never mind" doesn't leave them in the list.
    @Test func theWholeWayToASiteIsTakenBack() {
        let said = "open my Fernwork", web = Action.go(.web("Fernwork"))
        var scene = Scene([Self.inbox, Self.listed, Self.site], [said: [.atALoss]])
        scene.brain.apps.append("Mail")
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        scene.enter("never mind")
        #expect(scene.actions == [web, .press(40), .open(app: "Mail")], "\(scene.actions)")
    }

    @Test func goingBackFromASiteTakesTheSearchOutOfTheHistoryToo() {
        let said = "open my Fernwork", web = Action.go(.web("Fernwork"))
        var scene = Scene([Self.inbox, Self.listed, Self.site, Self.inbox], [said: [.atALoss]])
        scene.brain.apps.append("Mail")
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        scene.isThinking = true
        scene.enter("no, open my plans")
        #expect(scene.actions == [web, .press(40), .open(app: "Mail")])
        #expect(scene.asks.last?.done.isEmpty == true)
    }

    /// The list takes a moment, and they can change their mind while it is on its way.
    @Test func itOpensNoSiteAfterANoWait() {
        let said = "open my Fernwork", web = Action.go(.web("Fernwork"))
        for (end, actions) in [("no wait", [web, .open(app: "Mail")]), ("stop", [web]), ("hold on", [web])] {
            var scene = Scene([Self.inbox, Self.listed, Self.site], [said: [.atALoss]])
            scene.brain.apps.append("Mail")
            (scene.elsewhere, scene.namesNothing, scene.isSettling) = ([said: .do(web)], [said], true)
            scene.enter(said)
            scene.enter(end)
            scene.send(.screen(Self.listed, after: 1))
            #expect(scene.actions == actions, "\(end): \(scene.actions)")
        }
    }

    @Test func nobodyHasToSignIn() {
        let said = "open my Fernwork and go to my messages", web = Action.go(.web("Fernwork"))
        // They do something else instead.
        for (next, step) in [("look at my notes", Action.open(app: "Notes")), ("never mind", .open(app: "Mail"))] {
            var scene = Self.atTheGate(.atALoss, said)
            scene.answers["look at my notes"] = [.do(.open(app: "Notes"))]
            scene.enter(next)
            #expect(scene.actions == [web, step] && scene.brain.isAtRest, "\(next)")
        }
        // Being there was all they wanted, or what they want is there without it.
        var scene = Self.atTheGate(.atALoss, "open my Fernwork")
        #expect(scene.actions == [web] && scene.troubles.isEmpty && scene.brain.isAtRest)
        scene = Scene([Self.inbox, Self.gate.after { $0.controls += Self.site.controls }], [said: [.atALoss, .do(.press(30))]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        #expect(scene.actions == [web, .press(30)] && scene.troubles.isEmpty)
        // Many only ask on the next page.
        scene = Scene([Self.inbox, Self.site, Self.gate, Self.site], [said: [.atALoss, .do(.press(30)), .do(.press(42))]])
        (scene.elsewhere, scene.namesNothing) = ([said: .do(web)], [said])
        scene.enter(said)
        #expect(scene.actions == [web, .press(30)] && scene.troubles == [.signIn] && !scene.brain.isAtRest)
        // A page that they are on already is their own business.
        scene = Scene([Self.gate], ["the big one": [.do(.press(42))]])
        scene.enter("the big one")
        #expect(scene.actions == [.press(42)] && scene.troubles.isEmpty)
    }

    /// It says that it can't go online, so it has to say how this works before it does it for the first time.
    @Test func theFirstSearchOnTheWebIsAskedAbout() {
        let said = "find my horoscope", web = Action.go(.web("horoscope"))
        func start(_ door: Action, _ asks: Brain.Asking = .once) -> Scene {
            var scene = Scene([Self.inbox, Self.results("horoscope")], [said: [.init(.finished, 0.5)]])
            scene.elsewhere = [said: .do(door)]
            scene.brain.asksBeforeWeb = asks
            scene.enter(said)
            return scene
        }
        var scene = start(web)
        #expect(scene.actions.isEmpty && scene.questions.count == 1 && scene.brain.asksBeforeWeb == .once)
        scene.enter("yes")
        #expect(scene.actions == [web] && scene.brain.isAtRest && scene.brain.asksBeforeWeb == .never)
        scene = start(web)
        scene.enter("no")
        #expect(scene.actions.isEmpty && scene.brain.isAtRest && scene.brain.asksBeforeWeb == .once)
        // Whoever wants to be asked every time is asked again before the next one.
        scene = start(web, .always)
        scene.enter("yes")
        #expect(scene.actions == [web] && scene.brain.asksBeforeWeb == .always)
        // Their files are on this Mac.
        #expect(start(.go(.files("horoscope"))).actions == [.go(.files("horoscope"))])
    }

    /// "Look it up" is about something in front of them, and the model writes its name. They get to see that before it leaves the Mac.
    @Test func aNameFromTheScreenIsAskedAboutBeforeItGoesToTheWeb() {
        let said = "pick the second one and look it up", web = Action.go(.web("Theo Lindqvist"))
        var scene = Scene([Self.inbox, Self.inbox.after { $0[6].isChosen = true }, Self.results("Theo Lindqvist")], [said: [.do(.press(6)), .atALoss]])
        scene.elsewhere = [said: .do(web)]
        scene.enter(said)
        #expect(scene.actions == [.press(6)] && scene.questions.count == 1, "\(scene.actions)")
        scene.enter("yes")
        #expect(scene.actions == [.press(6), web], "\(scene.actions)")
        // The same goes for the question that the button below an answer looks up.
        scene = Scene([Self.inbox], ["how old is Theo": [.do(.answer)]])
        scene.enter("how old is Theo")
        #expect(scene.brain.isTheirs("how old is Theo") && !scene.brain.isTheirs("how old is Theo Lindqvist"))
        // What they have said themselves needs no question, in whichever form the model writes it.
        let own = "pick the second one and find pancake recipes", recipes = Action.go(.web("recipe for pancakes"))
        scene = Scene([Self.inbox, Self.inbox.after { $0[6].isChosen = true }, Self.results("recipe for pancakes")], [own: [.do(.press(6)), .atALoss]])
        scene.elsewhere = [own: .do(recipes)]
        scene.enter(own)
        #expect(scene.actions == [.press(6), recipes] && scene.questions.isEmpty, "\(scene.actions)")
    }

    @Test func aRequestAfterAnAsideCanDismissAQuestion() {
        var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
        scene.say("send it")
        scene.pause()
        scene.say("the first one, the one with the tickets", gap: 1)
        scene.pause()
        scene.say("open Drafts", gap: 1)
        scene.pause()
        #expect(scene.actions == [.press(2)])
    }

    @Test func aCommaAfterAnAgreementCanLeadIntoAnotherRequest() {
        var scene = Scene([Self.inbox], ["find my horoscope": [.init(.finished, 0.5)]])
        scene.elsewhere = ["find my horoscope": .do(.go(.web("horoscope")))]
        scene.brain.asksBeforeWeb = .once
        scene.enter("find my horoscope")
        #expect(scene.brain.isAsking)
        scene.clock = scene.brain.now
        scene.say("okay,", gap: 1)
        scene.pause(0.3)
        #expect(scene.actions.isEmpty)
        scene.say("can you open Drafts")
        scene.pause()
        #expect(scene.actions == [.press(2)])
    }

    @Test func aConversationalStartDoesNotApproveASearch() {
        var scene = Scene([Self.inbox], ["find my horoscope": [.init(.finished, 0.5)]])
        scene.elsewhere = ["find my horoscope": .do(.go(.web("horoscope")))]
        scene.brain.asksBeforeWeb = .once
        scene.enter("find my horoscope")
        #expect(scene.brain.isAsking)
        scene.enter("yeah, great, now open Drafts")
        #expect(scene.actions == [.press(2)])
    }

    /// The card says so: Say "yes" or "no".
    @Test func aYesOutLoudIsEnoughForTheWeb() {
        let web = Action.go(.web("horoscope"))
        for (reply, isYes) in [("yes", true), ("okay,", true), ("yeah please", true), ("do it", true), ("no", false), ("yes I told them that", false)] {
            var scene = Scene([Self.inbox, Self.results("horoscope")], ["find my horoscope": [.init(.finished, 0.5)]])
            scene.elsewhere = ["find my horoscope": .do(web)]
            scene.brain.asksBeforeWeb = .once
            scene.hold("find my horoscope")
            #expect(scene.actions.isEmpty && scene.questions.count == 1)
            scene.hold(reply)
            #expect(scene.actions == (isYes ? [web] : []), "\(reply)")
        }
    }

    @Test func fourWishesAfterASearchStayInOneRequest() throws {
        let web = Action.go(.web("Fernwork"))
        let three = "Open a new tab and then close the tab and then go to the first tab."
        let results = Self.results("Fernwork", ["Fernwork", "Cloudreed"])
        let site = results.after {
            $0.address = "https://fernwork.example"
            $0.controls = [Control(id: 10, kind: .tab, name: "Cliff", part: .tabs), Control(id: 11, kind: .tab, name: "Brook", part: .tabs)]
        }
        let opened = site.after { $0.controls.append(Control(id: 12, kind: .tab, name: "Blank", part: .tabs)) }
        let closed = site.after { $0.controls.reverse() }
        let actions: [Action] = [web, .press(60), .key("new tab"), .key("close tab"), .press(11)]
        for (inOneBreath, fails) in [(1, false), (3, false), (4, false), (4, true)] {
            var scene = Scene([Self.inbox])
            (scene.isThinking, scene.isSettling) = (true, true)
            let request = scene.brain.request, together = inOneBreath > 1
            let first = inOneBreath == 4 ? "Uh go to Fernwork" : "Go to Fernwork."
            scene.say(inOneBreath == 4 ? first + " and then " + three : first)
            let ask = try #require(scene.asks.last)
            #expect(ask.said == first)
            scene.send(.picked(Pick(ask, web, sure: 0.95)))
            scene.pause(Gate.pause)
            #expect(scene.actions == [web])
            #expect(Speech.plain(scene.brain.heard) == Speech.plain(first))
            scene.send(.screen(results, after: 1))
            #expect(scene.actions == [web, .press(60)])
            #expect(Speech.plain(scene.brain.heard) == Speech.plain(first))
            let marks = scene.completions
            #expect(marks == (inOneBreath == 4 ? 0 : 1))
            if inOneBreath == 3 {
                scene.say(three)
                scene.pause(Gate.pause)
            }
            for (i, pair) in [("Open a new tab.", site), ("Close the tab.", opened), ("Go to the first tab.", closed)].enumerated() {
                if !together { scene.say(pair.0) }
                scene.send(.screen(pair.1, after: nil))
                if !together { #expect(scene.brain.heard == pair.0) }
                #expect(scene.actions == Array(actions.prefix(i + 2)))
                scene.isSlow = true
                scene.send(.screen(pair.1, after: i + 2))
                if !together {
                    #expect(scene.actions == Array(actions.prefix(i + 2)))
                    scene.pause(Gate.pause)
                }
                #expect(scene.actions == Array(actions.prefix(i + 3)) && scene.brain.request == request, "\(pair.0), together \(together)")
                #expect(Speech.plain(scene.brain.heard) == Speech.plain(pair.0))
                #expect(scene.completions == marks + (together ? 0 : i))
                if fails && i == 2 { scene.outcome = .failed(.didNotWork) }
                scene.finishSteps()
                if fails && i == 2 { break }
                #expect(Speech.plain(scene.brain.heard) == Speech.plain(pair.0))
                #expect(scene.completions == marks + (together ? (i == 2 ? 1 : 0) : i + 1))
            }
            if inOneBreath == 3 {
                #expect(scene.brain.sentence == first + " " + three)
                scene.hearAgain(first + " " + three.dropLast(), from: 0.1)
                #expect(scene.brain.heard == "Go to the first tab")
            }
            if !fails { scene.send(.screen(closed, after: 5)) }
            #expect(scene.asks.allSatisfy { $0.done.isEmpty })
            #expect(scene.completions == marks + (fails ? 0 : together ? 1 : 3))
            #expect(scene.troubles == (fails ? [.didNotWork] : []))
            #expect(scene.actions == actions && scene.questions.isEmpty && scene.brain.isAtRest && scene.brain.request == request + 1)
            scene.say("Scroll down.")
            #expect(scene.brain.heard == "Scroll down." && scene.asks.last?.done == [])
        }
    }

    /// Shops and papers have a whole sentence for a title.
    @Test func aSiteCanHaveAnyTitle() {
        for (name, title) in [("Cinderbay", "Lamps, chairs and more. Free delivery. Cinderbay https://www.cinderbay.example"), ("Glass Bay", "Rooms by the sea | Book now https://glassbay.example › rooms")] {
            #expect(Page.found(name, on: Self.results(name, ["The best of " + name + " https://guides.example", title]))?.id == 61, "\(name)")
        }
    }

    @Test func aSiteHasToGoByTheNameTheyGave() {
        for (name, other) in [("Cinderbay", "Cinderbay guide"), ("Maplebeam", "Maplebeam tickets"), ("Glass Bay", "Glass Bay hotels"), ("Loomley", "New Loomley")] {
            let list = Self.results(name, [other, name + " https://site.example"])
            #expect(Page.found(name, on: list)?.id == 61, "\(name)")
            let without = Self.results(name, [other, "Something else"])
            #expect(Page.found(name, on: without) == nil, "\(other)")
        }
    }

    @Test func aSimilarSearchResultLeavesTheRestToTheModel() throws {
        let web = Action.go(.web("Fernwork"))
        var scene = Scene([Self.inbox])
        (scene.isThinking, scene.isSettling) = (true, true)
        scene.say("Go to Fernwork.")
        let ask = try #require(scene.asks.last)
        scene.send(.picked(Pick(ask, web, sure: 0.95)))
        scene.pause(Gate.pause)
        scene.send(.screen(Self.results("Fernwork", ["Fernwork | Home", "Cloudreed"]), after: 1))
        scene.say("Open a new tab.")
        scene.send(.screen(Self.site, after: 2))
        scene.pause(Gate.pause)
        #expect(scene.actions == [web, .press(60)] && scene.asks.last?.said == "Go to Fernwork. Open a new tab.")
    }

    @Test func losingTheWindowAfterReachingTheSiteStopsTheNextWish() {
        let first = "Go to Fernwork.", web = Action.go(.web("Fernwork"))
        var scene = Scene([Self.inbox, Self.site], [first: [.do(web)]])
        scene.isSlow = true
        scene.say(first)
        scene.pause(Gate.pause)
        scene.isThinking = true
        scene.say("scroll down")
        scene.finishSteps()
        scene.send(.screen(Self.inbox, after: nil))
        scene.pause(Gate.pause)
        #expect(scene.actions == [web] && !scene.brain.isAtRest)
    }

    @Test func allDoneWhileTheyStartTalkingLeavesOnlyTheNextWish() throws {
        let first = "bring up the saved letters"
        for reply in ["done", "longer", "unsure", "more left", "nothing found", "late", "changed"] {
            var scene = Scene([Self.inbox, Self.drafts], [first: [.do(.press(2))]])
            scene.isSlow = true
            scene.say(first)
            scene.pause(Gate.pause)
            scene.isThinking = true
            scene.send(.quiet(0))
            if reply == "longer" { scene.say("please") }
            scene.finishSteps()
            let ask = try #require(scene.ahead.last)
            #expect(ask.said == (reply == "longer" ? first + " please" : first))
            var pick = Pick(ask, .finished, sure: reply == "unsure" ? 0.3 : 0.95, name: reply == "nothing found" ? Page.nothing : Page.allDone)
            if reply == "more left" { pick.nothing = 0 }
            if reply == "late" { scene.say("scroll down") }
            scene.send(.picked(pick))
            #expect(!scene.brain.isAtRest && scene.actions == [.press(2)])
            if reply == "changed" { scene.hearAgain("bring up the sent letters", from: 0.1) }
            if reply != "late" { scene.say("scroll down") }
            scene.pause(Gate.pause)
            let done = reply == "done" || reply == "longer"
            #expect(scene.actions == (done ? [.press(2), .scroll(.down)] : [.press(2)]), "\(reply)")
            #expect(scene.brain.isAtRest == done, "\(reply)")
        }
    }

    @Test func allDoneCanCoverMoreThanTheAppNameButCannotSkipANamedCommand() throws {
        let window = Screen(version: 2, app: "Pineglass", bundle: "pineglass", window: "Saved Trails", windowID: 2)
        let open = Action.open(app: window.app)
        for rest in ["show my saved trails", "make a new tab"] {
            var scene = Scene([Self.inbox, window.after { $0.isLoading = rest == "make a new tab" }])
            scene.brain.apps = [window.app]
            (scene.isThinking, scene.isSlow) = (true, true)
            let said = "open pineglass and " + rest
            scene.say(said)
            scene.pause(Gate.pause)
            scene.send(.quiet(0))
            scene.finishSteps()
            let ask = try #require(scene.ahead.last)
            #expect(ask.said == said)
            if rest == "make a new tab" { scene.send(.screen(window, after: nil)) }
            scene.send(.picked(Pick(ask, .finished, sure: 0.95, name: Page.allDone)))
            #expect(scene.actions == [open] && !scene.brain.isAtRest)
            if rest == "show my saved trails" { scene.say("scroll down") }
            scene.pause(Gate.pause)
            #expect(scene.actions == [open, rest == "show my saved trails" ? .scroll(.down) : .key("new tab")] && scene.brain.isAtRest, "\(rest)")
        }
    }

    @Test func andThenCanStillBelongToTheWholeName() {
        let window = Screen(version: 2, app: "Pineglass", bundle: "pineglass", windowID: 2, controls: [
            Control(id: 10, kind: .button, name: "Save"), Control(id: 11, kind: .button, name: "Save and Then Close")])
        var scene = Scene([Self.inbox, window])
        scene.brain.apps = [window.app]
        scene.isThinking = true
        scene.say("open pineglass and click save and then close")
        scene.pause(Gate.pause)
        #expect(scene.actions == [.open(app: window.app), .press(11)] && scene.brain.isAtRest)
        for unclear in [window.after { $0[11].isEnabled = false }, window.after { $0.controls.append(Control(id: 12, like: $0[11])) }] {
            scene = Scene([Self.inbox, unclear])
            scene.brain.apps = [window.app]
            scene.isThinking = true
            scene.say("open pineglass and click save and then close")
            scene.pause(Gate.pause)
            #expect(scene.actions == [.open(app: window.app)] && !scene.brain.isAtRest)
        }
    }

    @Test func aCorrectionOrAnotherWindowStopsTheNextWish() {
        let window = Screen(version: 2, app: "Pineglass", bundle: "pineglass", windowID: 2, controls: [
            Control(id: 10, kind: .tab, name: "Cliff", part: .tabs), Control(id: 11, kind: .tab, name: "Brook", part: .tabs)])
        for more in ["go to the first tab no the second tab", "go to the second tab"] {
            var scene = Scene([Self.inbox])
            scene.brain.apps = [window.app]
            (scene.isThinking, scene.isSettling) = (true, true)
            scene.say("open pineglass and make a new tab")
            scene.pause(Gate.pause)
            scene.send(.screen(window, after: 1))
            scene.say(more)
            scene.send(.screen(window, after: 2))
            if more == "go to the second tab" { scene.send(.screen(window.after { $0.windowID = 3 }, after: nil)) }
            scene.pause(Gate.patience)
            #expect(scene.actions == [.open(app: window.app), .key("new tab")] && !scene.brain.isAtRest, "\(more)")
        }
    }

    @Test func hearingTheSameWishesAgainNeverDoesOneTwice() {
        let window = Screen(version: 2, app: "Pineglass", bundle: "pineglass", windowID: 2)
        let opened = window.after { $0.window = "Blank" }
        var scene = Scene([Self.inbox])
        scene.brain.apps = [window.app]
        (scene.isThinking, scene.isSettling) = (true, true)
        scene.say("Open Pineglass and make a new tab.")
        scene.pause(Gate.pause)
        scene.send(.screen(window, after: 1))
        scene.hearAgain("Open Pineglass, and make a new tab! Close the tab.", from: 0.1)
        scene.send(.screen(opened, after: 2))
        scene.pause(Gate.pause)
        let expected: [Action] = [.open(app: window.app), .key("new tab"), .key("close tab")]
        #expect(scene.actions == expected)
        scene.hearAgain("open pineglass and make a new tab, close the tab", from: 0.1)
        scene.send(.screen(window, after: 3))
        for heard in ["open pine glass and make a new tab close the tab", "Open Pineglass and make a new tab. Close the tab."] {
            scene.hearAgain(heard, from: 0.1)
            scene.pause(Gate.patience)
            #expect(scene.actions == expected)
        }
        scene.answer()
        #expect(scene.actions == expected && scene.brain.isAtRest)
    }

    @Test func aNameInTheNewWindowTakesOnlyTheFirstPause() {
        let window = Screen(version: 2, app: "Browser", bundle: "browser", windowID: 2, controls: [Control(id: 10, kind: .button, name: "History")],
                            commands: [Control(id: 11, kind: .command, name: "New Folder")])
        for (said, action) in [("open browser and make a new tab", Action.key("new tab")), ("Open Browser. Click History.", .press(10)),
                               ("open browser and then create a new folder", .press(11)), ("open browser, scroll down", .scroll(.down))] {
            var scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app]
            scene.isThinking = true
            scene.say(said)
            // The app can open as they speak. The command in it waits for the pause.
            #expect(scene.actions == [.open(app: window.app)])
            scene.pause(Gate.pause)
            #expect(scene.actions == [.open(app: window.app), action] && scene.done.last?.windowID == window.windowID && scene.brain.isAtRest, "\(said)")
            scene.answer()
            #expect(scene.actions.count == 2)
        }
    }

    @Test func theNextNameWaitsForTheirKeysAndTheRightWindow() {
        let window = Screen(version: 2, app: "Browser", bundle: "browser", windowID: 2)
        let said = "open browser and make a new tab", open = Action.open(app: window.app)
        for typed in [false, true] {
            var scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app]
            (scene.isThinking, scene.isSettling) = (true, true)
            if typed { scene.send(.typed(said)) } else { scene.send(.held(true)); scene.say(said) }
            scene.send(.quiet(Gate.patience))
            #expect(scene.actions.isEmpty)
            scene.send(typed ? .entered : .letGo)
            scene.send(.screen(window, after: nil))
            scene.send(.screen(window, after: 0))
            #expect(scene.actions == [open])
            scene.send(.screen(Self.inbox, after: 1))
            for early in [window.after { $0.version = 0 }, window.after { $0.isPartial = true }, window.after { $0.isLoading = true }, window.after { $0.dialog = "Save?" }] {
                scene.send(.screen(early, after: nil))
                #expect(scene.actions == [open])
            }
            scene.isSettling = false
            scene.send(.screen(window, after: nil))
            #expect(scene.actions == [open, .key("new tab")] && scene.brain.isAtRest)
        }
    }

    @Test func onlyTheWordsTheyStillMeanCountAfterOpening() {
        let window = Screen(version: 2, app: "Browser", bundle: "browser", windowID: 2)
        for later in ["", "called Trips", "and close it", "no wait"] {
            var scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app]
            (scene.isThinking, scene.isSettling) = (true, true)
            scene.say("open browser and make a new tab")
            scene.pause(Gate.pause)
            if !later.isEmpty { scene.say(later) }
            scene.isSettling = false
            scene.send(.screen(window, after: 1))
            if later.isEmpty { #expect(scene.actions == [.open(app: window.app), .key("new tab")]) }
            else {
                scene.pause(Gate.patience)
                #expect(scene.actions == [.open(app: window.app)], "\(later)")
                if later != "no wait" { #expect(scene.ahead.last?.said.hasSuffix(later) == true) }
            }
        }
    }

    @Test func moreWordsWhileOpeningGetTheirOwnPause() {
        let window = Screen(version: 2, app: "Browser", bundle: "browser", windowID: 2, controls: [
            Control(id: 10, kind: .button, name: "Next Page"), Control(id: 11, kind: .button, name: "Page")])
        for (stillOpening, more, action) in [(false, "Make a new tab.", Action.key("new tab")), (true, "Make a new tab.", .key("new tab")),
                                             (true, "New tab.", .key("new tab")), (true, "Next Page.", .press(10))] {
            var scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app]
            (scene.isThinking, scene.isSlow) = (true, stillOpening)
            scene.say("Open Browser.")
            scene.pause(Gate.pause)
            scene.say(more)
            scene.finishSteps()
            #expect(scene.actions == [.open(app: window.app)])
            scene.pause(Gate.pause)
            #expect(scene.actions == [.open(app: window.app), action] && scene.brain.isAtRest, "\(more)")
        }
    }

    @Test func theOpeningCanBeginOnAnd() {
        let window = Screen(version: 2, app: "Browser", bundle: "browser", windowID: 2)
        let first = "open browser", open = Action.open(app: window.app)
        var scene = Scene([Self.inbox, window], [first: [.do(open)]])
        scene.brain.apps = [window.app]
        scene.say(first)
        (scene.isThinking, scene.isSlow) = (true, true)
        scene.say("and")
        #expect(scene.actions == [open])
        scene.say("make a new tab")
        scene.finishSteps()
        #expect(scene.actions == [open])
        scene.pause(Gate.pause)
        #expect(scene.actions == [open, .key("new tab")] && scene.brain.isAtRest)
    }

    @Test func aDifferentDestinationOrAnotherAppNeedsAnAnswer() {
        let window = Screen(version: 2, app: "Browser", bundle: "browser", windowID: 2)
        for heard in ["open reader and make a new tab", "open browser and open reader", "open browser and go to the library and make a new tab"] {
            var scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app, "Reader"]
            (scene.isThinking, scene.isSlow) = (true, true)
            scene.say("open browser and make a new tab")
            scene.pause(Gate.pause)
            scene.hearAgain(heard, from: 0.1)
            scene.finishSteps()
            scene.pause(Gate.patience)
            #expect(scene.actions == [.open(app: window.app)] && scene.ahead.last?.said == heard && !scene.brain.isAtRest, "\(heard)")
        }
    }

    @Test func theNameAfterOpeningStillGoesThroughSafety() {
        var scene = Scene([Self.inbox, Self.drafts])
        scene.brain.apps = [Self.drafts.app]
        scene.isThinking = true
        scene.enter("open mail and click send")
        #expect(scene.actions == [.open(app: Self.drafts.app)] && scene.brain.isAsking)
        scene.send(.chose(0))
        #expect(scene.actions == [.open(app: Self.drafts.app), .press(4)] && scene.brain.isAtRest)
    }

    @Test func onlyAnAnswerToTheFirstPartLeavesTheSecondOne() {
        let first = "open the trail guide", said = first + " and click history"
        let guide = Open(app: "Reader", title: "Trail Guide"), go = Action.go(.window(guide))
        let window = Screen(version: 2, app: guide.app, window: guide.title, windowID: 2, controls: [Control(id: 10, kind: .button, name: "History")])
        for typed in [false, true] {
            var scene = Scene([Self.inbox, window], [first: [.do(go)], said: [.do(go)]])
            scene.isThinking = true
            if typed { scene.enter(said) } else { scene.say(said) }
            let ask = scene.asks.last!
            #expect(ask.said == (typed ? said : first))
            scene.send(.picked(scene.pick(for: ask)))
            #expect(scene.actions == [go])
            if typed {
                #expect(scene.ahead.last?.said == said && !scene.brain.isAtRest)
            } else {
                scene.pause(Gate.pause)
                #expect(scene.actions == [go, .press(10)] && scene.brain.isAtRest)
            }
        }
    }

    @Test func countingUsesTheWindowAtThePause() {
        let start = Screen(version: 1, controls: [Control(id: 1, kind: .tab, name: "Cove", part: .tabs), Control(id: 2, kind: .tab, name: "Bay", part: .tabs)])
        let changed = start.after { $0.controls.reverse() }
        var scene = Scene([start, changed])
        scene.isThinking = true
        scene.say("go to the first tab")
        scene.send(.screen(changed, after: nil))
        #expect(scene.actions.isEmpty)
        scene.pause(Gate.pause)
        #expect(scene.actions == [.press(2)] && scene.brain.isAtRest)

        scene = Scene([start, changed])
        (scene.isThinking, scene.isSlow) = (true, true)
        scene.say("Close the tab")
        scene.pause(Gate.pause)
        scene.say("Go to the first tab.")
        scene.finishSteps()
        #expect(scene.actions == [.key("close tab")])
        scene.pause(Gate.pause)
        #expect(scene.actions == [.key("close tab"), .press(2)] && scene.brain.isAtRest)
    }

    @Test func countsAndNamesAfterOpeningWaitForThatWindow() {
        let window = Screen(version: 2, app: "Pineglass", bundle: "pineglass", windowID: 2, controls: [
            Control(id: 10, kind: .tab, name: "Cliff", part: .tabs), Control(id: 11, kind: .tab, name: "Brook", part: .tabs)])
        let open = Action.open(app: window.app), other = Action.open(app: "Cloudreed")
        for start in ["go back to", "switch back to", "get back to", "take me back to", "return to", "take me to"] {
            var scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app]
            scene.isThinking = true
            scene.say(start + " pineglass and go to the first tab")
            scene.pause(Gate.pause)
            #expect(scene.actions == [open, .press(10)] && scene.brain.isAtRest, "\(start)")
        }
        for (rest, next) in [("open the last tab", Action.press(11)), ("switch to tab one", .press(10)), ("go back to brook", .press(11)),
                             ("switch back to cloudreed", other), ("return to cloudreed", other), ("take me to cloudreed", other),
                             ("begin us another new tab", .key("new tab"))] {
            var scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app, "Cloudreed"]
            (scene.isThinking, scene.isSettling) = (true, true)
            scene.say("open pineglass and " + rest)
            scene.pause(Gate.pause)
            scene.send(.screen(window, after: nil))
            #expect(scene.actions == [open], "\(rest)")
            scene.isSettling = false
            scene.send(.screen(window, after: 1))
            #expect(scene.actions == [open, next] && scene.brain.isAtRest, "\(rest)")

            scene = Scene([Self.inbox, window])
            scene.brain.apps = [window.app, "Cloudreed"]
            (scene.isThinking, scene.isSlow) = (true, true)
            scene.say("open pineglass")
            scene.pause(Gate.pause)
            scene.say(rest)
            scene.finishSteps()
            #expect(scene.actions == [open])
            scene.pause(Gate.pause)
            #expect(scene.actions == [open, next] && scene.brain.isAtRest, "\(rest)")
        }
    }

    @Test func countingToSendStillAsks() {
        let window = Screen(version: 1, controls: [Control(id: 1, kind: .button, name: "Save"), Control(id: 2, kind: .button, name: "Send")])
        var scene = Scene([window])
        scene.isThinking = true
        scene.send(.typed("click the second button"))
        #expect(scene.actions.isEmpty && !scene.brain.isAsking)
        scene.send(.entered)
        #expect(scene.actions.isEmpty && scene.brain.isAsking)
        scene.send(.chose(0))
        #expect(scene.actions == [.press(2)] && scene.brain.isAtRest)
    }

    @Test func gettingBackWithoutAnAppNameLeavesTheQuestionWhole() {
        let said = "get back to the previous page and click the second button"
        var scene = Scene([Self.inbox])
        scene.brain.apps = ["Pineglass"]
        scene.isThinking = true
        scene.say(said)
        scene.pause(Gate.pause)
        #expect(scene.actions.isEmpty && scene.asks.last?.said == said)
    }

    @Test func aNamedAppDoesNotWaitForTheWindowTheyAreLeaving() {
        let said = "can you go to notes and find the schedule"
        var scene = Scene([Self.inbox, Self.inbox.after { $0.windowID = 10 }])
        scene.isThinking = true
        scene.say(said)
        #expect(scene.actions == [.open(app: "Notes")])
        scene.pause()
        #expect(scene.actions == [.open(app: "Notes")])
        #expect(scene.asks.last?.said == said && scene.asks.last?.done.count == 1)
    }

    /// "Open my Fernwork and go to my messages": the first half is clear once they go on, and getting there takes time.
    @Test func itGoesAheadWhileTheyAreStillTalking() {
        let first = "open my Fernwork", said = first + " and go to my messages", web = Action.go(.web("Fernwork")), tab = Action.go(.window(Open(app: "Safari", title: "Fernwork")))
        func scene(_ door: Action, sure: Double = 0.9) -> Scene {
            var scene = Scene([Self.inbox, Self.site], [first: [.atALoss], said: [.atALoss, .do(.press(30))]])
            (scene.elsewhere, scene.namesNothing) = ([first: .init(door, sure), said: .init(door, sure)], [first, said])
            scene.say("open my Fernwork and go")
            return scene
        }
        // What is open already comes to the front right away, and the rest follows once they are through.
        var quick = scene(tab)
        #expect(quick.actions == [tab])
        quick.say("to my messages")
        quick.pause(1)
        #expect(quick.actions == [tab, .press(30)] && quick.brain.isAtRest)
        // Their words only leave the Mac when they are done talking. By then it is known where they have to go.
        var web1 = scene(web)
        #expect(web1.actions.isEmpty && web1.asks.contains { $0.seeks && $0.said == first })
        web1.say("to my messages")
        let count = web1.asks.count
        web1.pause(Gate.patience)
        #expect(web1.actions == [web, .press(30)] && !web1.asks[count...].contains { $0.done.isEmpty }, "\(web1.actions)")
        // Nobody knows where that is, so what they say next may make it clearer.
        var unsure = scene(tab, sure: 0.4)
        #expect(unsure.actions.isEmpty)
        unsure.elsewhere[said] = .do(tab)
        unsure.say("to my messages")
        unsure.pause(1)
        #expect(unsure.actions == [tab, .press(30)])
        // It is only one thing so far, or they have typed it.
        for said in ["open my Fernwork", "open my Fernwork and Larkspur"] {
            var scene = Scene([Self.inbox, Self.site], [said: [.atALoss]])
            scene.elsewhere = [said: .do(tab)]
            scene.elsewhere[first] = .do(tab)
            scene.namesNothing = [said, first]
            scene.say(said)
            #expect(scene.actions.isEmpty && !scene.asks.contains { $0.seeks }, "\(said)")
        }
        var typed = scene(tab)
        typed = Scene([Self.inbox, Self.site], typed.answers)
        (typed.elsewhere, typed.namesNothing) = ([first: .do(tab), said: .do(tab)], [first, said])
        typed.enter(said)
        #expect(typed.actions == [tab, .press(30)] && !typed.asks.contains { $0.seeks && $0.said == first })
    }

    /// Nothing is to be opened there, and only half of a question would go to the web.
    @Test func itDoesNotGoAheadForAQuestion() {
        let first = "when does the museum open", said = first + " and then go to my messages"
        var scene = Scene([Self.inbox, Self.results(first)], [first: [.atALoss], said: [.atALoss]])
        (scene.elsewhere, scene.namesNothing) = ([first: .do(.go(.web(first)))], [first, said])
        scene.say(said)
        scene.pause(1)
        #expect(scene.actions.isEmpty && !scene.asks.contains { $0.seeks && $0.said == first }, "\(scene.actions)")
    }

    @Test func itSeesTheStopBeforeItGoesAhead() {
        let first = "open my Fernwork", said = first + " and go to my messages", web = Action.go(.web("Fernwork"))
        for end in ["stop", "cancel"] {
            var scene = Scene([Self.inbox, Self.site], [first: [.atALoss], said: [.atALoss, .do(.press(30))]])
            (scene.elsewhere, scene.namesNothing) = ([first: .do(web), said: .do(web)], [first, said])
            scene.say(said + " " + end)
            scene.pause(1)
            #expect(scene.actions.isEmpty && scene.asks.last?.said == said + " " + end, "\(scene.actions)")
        }
    }

    /// The first thing is right here, so everything goes on as always.
    @Test func itDoesNotGoAheadForWhatIsHere() {
        var scene = Scene([Self.inbox], ["open the kitchen quote": [.init(.press(5), 0.5, or: [(.press(6), 0.3)])], "open the kitchen quote and archive it": [.do(.press(5)), .do(.press(3))]])
        (scene.fitsHere) = (["open the kitchen quote": 0.8, "open the kitchen quote and archive it": 0.8])
        scene.say("open the kitchen quote and archive it")
        scene.pause(1)
        #expect(scene.actions == [.press(5), .press(3)] && !scene.asks.contains { $0.seeks })
    }

    @Test func twoWaysAreEnough() {
        let said = "find the one from the lake and open the picture", door = Action.go(.files("lake"))
        var scene = Scene([Self.inbox, Self.results("lake")], [said: [.atALoss, .atALoss, .atALoss]])
        scene.elsewhere = [said: .do(door)]
        scene.enter(said)
        #expect(scene.actions == [door, door] && scene.brain.isAtRest && scene.troubles.count == 1)
    }

    @Test func goingBackNeedsATabOrAnEnabledBackButton() {
        let tab = Control(id: 1, kind: .tab, name: "New Tab", part: .tabs), back = Control(id: 2, kind: .button, name: "Back", part: .toolbar)
        let start = Screen(version: 1, app: "Browser", bundle: "web", window: tab.name, windowID: 1, controls: [tab])
        let page = start.after { ($0.window, $0.address, $0.controls) = ("Blue", "https://blue.test/", [back]) }
        let web = Action.go(.web("blue")), other = Action.go(.web("green"))
        let old = Action.go(.window(Open(app: start.app, title: tab.name)))
        let answers = ["go to blue": [Scene.Answer.do(web)], "go to green": [.do(other)]]
        for (controls, way) in [([back, tab], [old]), ([back], [.press(2)]), ([back.with { $0.isEnabled = false }], []), ([], [])] {
            let there = page.after { $0.controls = controls }
            var scene = Scene([start, there, start], answers)
            scene.enter("go to blue")
            scene.enter("no, go to green")
            #expect(scene.actions == [web] + way + [other] && scene.troubles.isEmpty, "\(scene.actions)")
            scene = Scene([start, there, start], answers)
            scene.enter("go to blue")
            scene.enter("no")
            #expect(scene.actions == [web] + way && scene.troubles == (way.isEmpty ? [.cannotUndo] : []))
        }
        var scene = Scene([start, page.after { $0.controls.append(tab) }, start], answers)
        scene.enter("go to blue")
        scene.send(.screen(page, after: nil))
        scene.enter("no")
        #expect(scene.actions == [web, .press(2)])
        let empty = page.after { $0.controls = [] }
        scene = Scene([start, empty, start], answers)
        scene.enter("go to blue")
        scene.send(.screen(page, after: nil))
        scene.enter("no")
        #expect(scene.actions == [web, .press(2)])

        scene = Scene([start, empty, start], answers)
        scene.isSlow = true
        scene.say("go to blue")
        scene.pause()
        scene.isThinking = true
        scene.finishSteps()
        scene.say("no, go to green", gap: 1)
        scene.pause()
        scene.answer()
        #expect(scene.actions == [web, other] && scene.troubles.isEmpty)

        let blue = Control(id: 3, kind: .tab, name: "Blue", part: .tabs)
        let tabs = start.after { $0[1].isChosen = true; $0.controls.append(blue) }
        let selected = page.after { $0.controls.append(blue.with { $0.isChosen = true }) }
        scene = Scene([tabs, selected], ["show the results": [.do(.press(3))]])
        scene.enter("show the results")
        scene.enter("no")
        #expect(scene.actions == [.press(3), .press(2)])

        scene = Scene([start, selected], answers)
        scene.enter("go to blue")
        let elsewhere = page.after { $0.controls.append(Control(id: 4, kind: .tab, name: "Orange", part: .tabs).with { $0.isChosen = true }) }
        scene.send(.screen(elsewhere, after: nil))
        scene.enter("no")
        #expect(scene.actions == [web] && scene.troubles == [.cannotUndo])
    }

    @Test func finishingTheFirstRequestDoesNotFinishACorrection() {
        let write = Scene.Answer(.type("sparrow"), 0.23, over: 0.4)
        var scene = Scene([Self.inbox], ["write sparrow": [write, write]])
        scene.isSettling = true
        scene.say("go back")
        scene.pause()
        scene.say("no wait, write sparrow", gap: 1)
        scene.isSettling = false
        scene.send(.screen(Self.inbox, after: 1))
        scene.pause(Gate.forget)
        #expect(scene.actions == [.key("back")] && (scene.brain.isAsking || !scene.troubles.isEmpty))
    }

    @Test func aRefusalStopsARetry() {
        let page = Screen(version: 1, controls: [Control(id: 1, kind: .link, name: "Plans").with { $0.leadsOn = true }])
        for refusal in ["no", "stop"] {
            var scene = Scene([page])
            scene.isSettling = true
            scene.enter("open plans")
            scene.enter(refusal)
            scene.send(.screen(page, after: 1))
            #expect(scene.actions == [.press(1)])
        }
    }

    @Test func anotherCorrectionReplacesTheFirstDestination() {
        var scene = Scene([Self.inbox], ["no, open Drafts": [.do(.press(2))]])
        scene.isThinking = true
        scene.say("no, open Fernwork")
        scene.pause(0.6)
        scene.say("no, open Drafts", gap: 1)
        scene.answer()
        scene.pause()
        #expect(scene.actions == [.press(2)])
    }

    @Test(arguments: ["open the Castle tab", "when does the horoscope start"])
    func aWeakGuessThatBackWasEnoughLeavesARequestUnanswered(_ next: String) {
        let both = "go back " + next
        var scene = Scene([Self.inbox], [both: [.allDone, .init(.finished, 0.21)]])
        scene.isSettling = true
        scene.say("go back")
        scene.pause()
        scene.say(next, gap: 1)
        scene.isSettling = false
        scene.send(.screen(Self.inbox, after: 1))
        scene.pause(Gate.patience)
        #expect(scene.troubles.isEmpty)
        scene.send(.quiet(Gate.doubt))
        #expect(!scene.troubles.isEmpty)
    }

    @Test func nothingFitsTheSecondRequest() {
        let both = "open Drafts and then send Nora"
        var scene = Scene([Self.inbox], [both: [.allDone, .init(.finished, 0.4)]])
        scene.isSettling = true
        scene.rests[both] = "send Nora"
        scene.say("open Drafts")
        scene.pause()
        scene.say("and then send Nora", gap: 1)
        scene.isSettling = false
        scene.send(.screen(Self.drafts, after: 1))
        scene.pause(Gate.patience)
        #expect(scene.troubles.isEmpty)
        scene.send(.quiet(Gate.doubt))
        #expect(!scene.troubles.isEmpty)
    }

    @Test func aCorrectionWhileThePageSettlesNeedsNoPunctuation() {
        let before = Self.inbox.after { $0.controls.append(Control(id: 11, kind: .link, name: "Plans")) }
        var scene = Scene([before], ["open plans": [.do(.press(11))]])
        scene.isSettling = true
        scene.say("open plans")
        scene.pause()
        scene.say("no open Drafts", gap: 1)
        scene.pause()
        scene.isSettling = false
        scene.send(.screen(Self.inbox, after: 1))
        #expect(scene.actions == [.press(11), .press(2)])
    }

    @Test func aCorrectionAfterNavigationStartsWhereTheyAre() {
        let link = Control(id: 11, kind: .link, name: "Plans")
        let before = Self.inbox.after { $0.controls.append(link) }
        let first = "show the prices and find a yearly plan"
        var scene = Scene([before, Self.inbox], [first: [.do(.press(11))], "go to green": [.do(.press(2))]])
        scene.isSlow = true
        scene.say(first)
        scene.pause()
        scene.isThinking = true
        scene.finishSteps()
        scene.say("no go to green", gap: 1)
        scene.pause()
        scene.answer()
        #expect(scene.actions == [.press(11), .press(2)] && scene.troubles.isEmpty)
    }

    @Test func aMissingWayBackIsTriedOnlyOnce() throws {
        let back = Control(id: 10, kind: .button, name: "Back", part: .toolbar)
        let before = Self.inbox.after { $0.controls += [back, Control(id: 11, kind: .link, name: "Plans")] }
        let after = before.after { $0.controls.removeLast() }
        for (first, way) in [(Action.press(11), Action.press(10)), (.type("blue"), .key("undo")), (.set(7, "on"), .set(7, "off"))] {
            let request = "please do that thing", next = "go to green"
            var scene = Scene([before, after], [request: [.do(first)], next: [.do(.press(2))]])
            scene.enter(request)
            #expect(scene.actions == [first])
            scene.isSlow = true
            scene.enter("no, " + next)
            let id = try #require(scene.waiting.last?.id)
            scene.isSlow = false
            scene.send(.acted(id, .changed))
            #expect(scene.actions == [first, way] + (first == .press(11) ? [.press(2)] : []), "\(first)")
            #expect(scene.troubles == (first == .press(11) ? [] : [.cannotUndo]))
        }
    }

    @Test func aCorrectionCannotAddToAnEditThatWouldStay() {
        let request = "put the wireless on", after = Self.inbox.after { $0[7].value = "on" }
        var scene = Scene([Self.inbox, after], [request: [.do(.set(7, "on"))], "turn on the headphones": [.do(.set(8, "on"))]])
        scene.enter(request)
        scene.send(.screen(after.after { $0.controls.removeAll { $0.id == 7 } }, after: nil))
        scene.enter("no, turn on the headphones")
        #expect(scene.actions == [.set(7, "on")] && scene.troubles == [.cannotUndo])
        scene = Scene([Self.inbox.after { $0[7].value = "" }, after], scene.answers)
        scene.enter(request)
        scene.enter("no, turn on the headphones")
        #expect(scene.actions == [.set(7, "on")] && scene.troubles == [.cannotUndo])
    }

    @Test func aFailedBackStillHearsTheEndOfTheCorrection() throws {
        let page = Screen(version: 1, controls: [Control(id: 1, kind: .link, name: "Plans"), Control(id: 2, kind: .button, name: "Back")])
        let there = page.after { $0.controls.removeFirst() }
        var scene = Scene([page, there], ["show the plans": [.do(.press(1))], "go to green": [.do(.go(.web("green")))]])
        scene.say("show the plans")
        scene.pause()
        scene.isSlow = true
        scene.say("no go to green", gap: 1)
        scene.pause()
        let id = try #require(scene.waiting.last?.id)
        scene.isSlow = false
        scene.send(.acted(id, .failed(.notFound)))
        #expect(scene.actions == [.press(1), .press(2), .go(.web("green"))] && scene.troubles.isEmpty)
    }

    @Test func goingSomewhereCanBeTakenBack() {
        let notes = Self.inbox.after { ($0.app, $0.bundle, $0.windowID) = ("Notes", "notes", 4) }, web = Action.go(.web("tide times"))
        var scene = Scene([notes, Self.results("tide times"), notes], ["tide times": [.atALoss]])
        scene.elsewhere = ["tide times": .do(web)]
        scene.enter("tide times")
        #expect(scene.actions == [web])
        // "Go back" belongs to the no. It isn't one step more.
        scene.enter("no go back")
        #expect(scene.actions == [web, .open(app: "Notes")])
        // In the browser they were in already, their page is another tab by now.
        let page = Self.site.after { $0.window = "Garden chairs" }
        let results = Self.results("tide times").after { $0.controls.append(Control(id: 90, kind: .tab, name: page.window, part: .tabs)) }
        scene = Scene([page, results, page], ["tide times": [.atALoss]])
        scene.elsewhere = ["tide times": .do(web)]
        scene.enter("tide times")
        scene.enter("no go back")
        #expect(scene.actions == [web, .go(.window(Open(app: "Safari", title: "Garden chairs")))])
    }

    // MARK: Questions about the window

    /// The window doesn't have it, so the web is asked. What has come back is a page like any other, and somewhere in it is the answer.
    @Test func whatWasLookedUpIsAnsweredFromWhatWasFound() {
        let said = "when does the last ferry to Marsh Island leave", web = Action.go(.web(said)), tides = Action.go(.window(Open(app: "Safari", title: "Ferry | Marsh Island")))
        for door in [web, .go(.web("Marsh Island")), tides] {
            var scene = Scene([Self.inbox, Self.results(said)], [said: [.init(.answer, 0.4), .do(.press(30))]])
            scene.elsewhere = [said: .do(door)]
            scene.enter(said)
            // Only when all of it was asked there. In a window that was open already it may be on another page.
            #expect(scene.actions == [door, door == web ? .answer : .press(30)] && scene.brain.isAtRest && scene.troubles.isEmpty, "\(scene.actions)")
            #expect(scene.asks.contains { $0.done.count == 1 } == (door != web) && (scene.done.last?.name == said || door != web), "\(door)")
        }
    }

    /// Nothing is to be opened there, only the word is the same.
    @Test func whenItOpensIsAQuestionToo() {
        for said in ["when does the museum open", "is the pharmacy open today"] {
            let web = Action.go(.web(said))
            var scene = Scene([Self.inbox, Self.results(said)], [said: [.init(.finished, 0.5), .do(.press(30))]])
            scene.elsewhere = [said: .do(web)]
            scene.enter(said)
            #expect(scene.actions == [web, .answer], "\(said): \(scene.actions)")
            scene = Scene([Self.inbox, Self.results(said)], [said: [.init(.finished, 0.5), .do(.press(30))]])
            scene.send(.lookUp(said))
            #expect(scene.actions == [web, .answer], "\(said): \(scene.actions)")
        }
    }

    /// Hands goes back to asking the model when another app is in front than the one a step names, and then a card would ask about what they have just pressed.
    @Test func theButtonWorksInAnyApp() {
        var scene = Scene([Self.inbox, Self.results("tide times")], [:])
        scene.send(.lookUp("tide times"))
        #expect(scene.done.first?.action == .go(.web("tide times")) && scene.done.first?.bundle == "" && scene.questions.isEmpty)
    }

    @Test func aQuestionIsAnsweredFromTheWindow() {
        var scene = Scene([Self.inbox], ["what does Nora want": [.do(.answer)], "is it late": [.init(.answer, 0.4, or: [(.press(5), 0.3)])]])
        scene.enter("what does Nora want")
        #expect(scene.actions == [.answer] && scene.brain.isAtRest && scene.troubles.isEmpty && scene.asks.count { $0.done.count == 1 } == 0)
        // Somebody who talks has to be through with it.
        scene = Scene([Self.inbox], ["what does Nora want": [.do(.answer)]])
        scene.say("what does Nora want")
        #expect(scene.actions.isEmpty)
        scene.pause(4)
        #expect(scene.actions == [.answer])
    }

    /// Nobody has to choose between a button and an answer. Reading the window changes nothing, and when it isn't in there, that is an answer as well.
    @Test func aGuessAtAQuestionIsAnAnswer() {
        for (said, first, isAnswered) in [("is it late", Scene.Answer(.answer, 0.4, or: [(.press(5), 0.3)]), true), ("is it late", .init(.press(5), 0.5, or: [(.press(3), 0.3)]), true), ("is it late", .init(.finished, 0.9), true),
                                          // Both questions can be read from this window together.
                                          ("is it late and is it far", .init(.answer, 0.4, or: [(.press(5), 0.3)]), true), ("the late one", .init(.answer, 0.4, or: [(.press(5), 0.3)]), false)] {
            var scene = Scene([Self.inbox], [said: [first]])
            scene.enter(said)
            #expect((scene.actions == [.answer]) == isAnswered && scene.tries == (isAnswered ? [said] : []), "\(said), \(first)")
        }
        // Out loud it may have been meant for somebody else. Then they only hear of it when the window says it.
        var scene = Scene([Self.inbox])
        scene.say("is it late")
        #expect(scene.tries.isEmpty)
        scene.pause(4)
        #expect(scene.actions.isEmpty && scene.tries == ["is it late"] && scene.troubles.isEmpty)
    }

    /// "What about Friday" is only an idea, unless they have just asked something. Then the window in front of them is the only one that can answer it.
    @Test func aQuestionCanGoOnFromTheOneBefore() {
        let asked = "when is she coming", more = "and what about Friday", web = Action.go(.web("Friday"))
        for isAfter in [true, false] {
            var scene = Scene([Self.inbox, Self.results("Friday")], ["archive this": [.do(.press(3))], more: [.init(.finished, 0.5)]])
            (scene.says, scene.elsewhere, scene.namesNothing) = ([asked, more], [more: .do(web)], [more])
            scene.enter(isAfter ? asked : "archive this")
            #expect(scene.brain.isAtRest)
            scene.enter(more)
            #expect(scene.actions == (isAfter ? [.answer, .answer] : [.press(3), web]), "\(scene.actions)")
            // When the window doesn't say it, that is the answer. Nobody else knows what it is about.
            guard isAfter else { continue }
            scene.says = []
            scene.enter("how about Monday")
            #expect(scene.actions == [.answer, .answer, .answer] && scene.tries == ["how about Monday"] && !scene.asks.contains { $0.seeks })
        }
    }

    /// Friday may have to be opened first. It is still about the same thing then.
    @Test func itGoesOnFromTheAnswerAfterAStepToo() {
        let more = "what about Friday", week = Self.inbox.after { $0.controls.append(Control(id: 20, kind: .tab, name: "Friday")) }
        var scene = Scene([week, week.after { $0[20].isChosen = true }], [more: [.do(.press(20)), .init(.press(5), 0.3)]])
        (scene.says, scene.elsewhere) = (["when is she coming"], [more: .do(.go(.web("Friday")))])
        scene.enter("when is she coming")
        scene.enter(more)
        #expect(scene.actions == [.answer, .press(20)] && !scene.asks.contains { $0.seeks }, "\(scene.actions)")
    }

    /// Whatever it would do about a question, the answer may be right in front of them. Only when it isn't, something is pressed or looked up for it.
    @Test func theAnswerIsLookedForHereFirst() {
        let said = "when does the last ferry leave", web = Action.go(.web(said))
        for isHere in [true, false] {
            for (first, elsewhere, then) in [(Scene.Answer(.press(5), 0.9), nil, Action.press(5)), (.init(.answer, 0.4), Scene.Answer(web, 0.9), web), (.init(.open(app: "Notes"), 0.9), nil, .open(app: "Notes"))] {
                var scene = Scene([Self.inbox, Self.results(said)], [said: [first]])
                if let elsewhere { scene.elsewhere = [said: elsewhere] }
                if isHere { scene.says = [said] }
                scene.enter(said)
                #expect(scene.actions.first == (isHere ? .answer : then) && scene.actions.count == (isHere || then != web ? 1 : 2) && scene.tries == (isHere ? [] : [said]), "\(scene.actions)")
                #expect(scene.brain.isAtRest && scene.troubles.isEmpty)
            }
        }
        // It is asked where to look only once it is clear that it isn't here.
        var scene = Scene([Self.inbox], [said: [.init(.open(app: "Notes"), 0.35, or: [(.press(5), 0.3)])]])
        scene.enter(said)
        #expect(scene.tries == [said] && scene.questions.count == 1 && scene.actions.isEmpty)
        // "Show me the drafts" is no question, and nor is this.
        scene = Scene([Self.inbox], ["do that again": [.do(.press(5))]])
        scene.enter("do that again")
        #expect(scene.tries.isEmpty && scene.actions == [.press(5)])
        // What they say meanwhile isn't lost, and the first question isn't looked for twice.
        scene = Scene([Self.inbox], [said: [.do(.press(5))], said + " in Dale": [.do(.press(6))]])
        scene.isSlow = true
        scene.say(said)
        scene.pause()
        guard case .acting(let step) = scene.brain.phase else { Issue.record("not looking"); return }
        #expect(step.isTry && scene.actions.isEmpty)
        scene.say("in Dale")
        scene.finishSteps()
        scene.pause()
        #expect(scene.tries == [said, said + " in Dale"] && scene.actions == [.press(6)], "\(scene.tries), \(scene.actions)")
    }

    @Test(arguments: [true, false]) func aStopWhileItLooksHereEndsTheQuestion(isTyped: Bool) {
        let said = "when does the last ferry leave", web = Scene.Answer.do(.go(.web(said)))
        var scene = Scene([Self.inbox, Self.results(said)], [said: [.init(.finished, 0.5)], said + " stop": [.init(.finished, 0.5)]])
        (scene.elsewhere, scene.namesNothing, scene.isSlow) = ([said: web, said + " stop": web], [said, said + " stop"], true)
        if isTyped { scene.enter(said) } else { scene.say(said); scene.pause() }
        #expect(scene.tries == [said])
        if isTyped { scene.enter("stop") } else { scene.say("stop") }
        scene.finishSteps()
        if !isTyped { scene.pause(4) }
        #expect(scene.tries == [said] && scene.actions.isEmpty && scene.troubles.isEmpty && scene.brain.isAtRest, "\(scene.actions)")
    }

    /// The model may say what else could be done while the window is still being read, or that it doesn't know.
    @Test func whatComesInWhileItLooksHereCounts() {
        let said = "when does the last ferry leave"
        func looking() -> Scene {
            var scene = Scene([Self.inbox], [said: [.do(.press(5))]])
            (scene.isSlow, scene.isThinking) = (true, true)
            scene.enter(said)
            #expect(scene.tries == [said] && scene.actions.isEmpty)
            return scene
        }
        var scene = looking()
        scene.answer()
        #expect(scene.actions.isEmpty)
        scene.finishSteps()
        #expect(scene.actions == [.press(5)] && scene.asks.count { $0.said == said && $0.done.isEmpty } == 1)

        scene = looking()
        scene.send(.unanswered(scene.asks.last!))
        #expect(scene.troubles.isEmpty)
        scene.finishSteps()
        #expect(scene.actions.isEmpty && scene.troubles == [.didNotWork])

        // Without a model there is no answer either, so nobody waits for the end of it.
        scene = looking()
        scene.send(.helpless(.noMemory))
        #expect(scene.troubles == [.noMemory] && scene.brain.isAtRest)
        scene.finishSteps()
        #expect(scene.actions.isEmpty && scene.troubles == [.noMemory])
    }

    /// The button on the card is for a question that has been dealt with, so nothing about it has to be thought through again.
    @Test func theButtonLooksUpWhatTheWindowDoesNotSay() {
        let said = "how old is the lighthouse", web = Action.go(.web(said))
        for isBusy in [false, true] {
            var scene = Scene([Self.inbox, Self.results(said)], ["archive this": [.init(.press(3), 0.35, or: [(.press(4), 0.3)])]])
            scene.brain.asksBeforeWeb = .once
            // Whatever has begun by then comes to an end.
            if isBusy { scene.enter("archive this") }
            let asked = scene.asks.count
            scene.send(.lookUp(said))
            #expect(scene.actions == [web, .answer] && scene.done.first?.isPressed == true && scene.done.last?.name == said && scene.asks.count == asked, "\(scene.actions)")
            // The press was a yes to this one only.
            #expect(scene.brain.isAtRest && scene.questions.count == (isBusy ? 1 : 0) && scene.brain.asksBeforeWeb == .once)
            // And the next one is a request like any other.
            scene.enter("archive this")
            #expect(scene.asks.last?.said == "archive this" && scene.asks.last?.before.first?.said == said)
        }
    }

    @Test func itSaysWhenItCannotHelp() {
        var scene = Scene([Self.inbox], ["turn the wireless off": [.allDone]])
        scene.enter("make me a sandwich")
        scene.enter("turn the wireless off")
        #expect(scene.troubles == [.notUnderstood, .doneAlready])
        // Out loud, that may have been meant for somebody else in the room.
        scene = Scene([Self.inbox])
        scene.say("make me a sandwich")
        scene.pause(4)
        #expect(scene.troubles.isEmpty && scene.brain.isAtRest)
    }

    @Test func allDoneDoesNotCutOffASpokenRequest() {
        let said = "turn the wireless off"
        var scene = Scene([Self.inbox], [said: [.allDone], said + " and archive this": [.do(.press(3))]])
        scene.say(said)
        scene.pause(Gate.doubt)
        #expect(scene.notes == [.doneAlready])
        #expect(scene.troubles.isEmpty && scene.questions.isEmpty && scene.brain.heard == said)
        scene.say("and archive this")
        #expect(scene.asks.last?.said == said + " and archive this")
        scene.pause()
        #expect(scene.actions == [.press(3)])
    }

    @Test func aCorrectionAfterANoteGetsAnAnswerToo() {
        var scene = Scene([Self.inbox])
        scene.say("move a mountain")
        scene.pause(Gate.doubt)
        scene.say("no go to the lake", gap: 1)
        scene.pause(Gate.forget)
        #expect(scene.notes == [.notUnderstood, .notUnderstood])
    }

    @Test func oneQuietNoteAtTheLongPauseLeavesTheSentenceOpen() {
        let said = "move a mountain"
        var scene = Scene([Self.inbox])
        scene.say(said)
        let request = scene.brain.request
        scene.send(.quiet(Gate.doubt - 0.001))
        #expect(scene.notes.isEmpty)
        scene.send(.quiet(Gate.doubt))
        #expect(scene.notes == [.notUnderstood] && scene.brain.heard == said)
        #expect(scene.troubles.isEmpty && scene.questions.isEmpty && scene.actions.isEmpty)
        scene.answer()
        scene.pause(Gate.doubt)
        #expect(scene.notes == [.notUnderstood] && scene.brain.request == request)
        scene.say("closer")
        #expect(scene.asks.last?.said == said + " closer" && scene.brain.request == request)
        scene.pause(Gate.forget)
        #expect(scene.notes == [.notUnderstood] && scene.brain.isAtRest)
        scene.say(said)
        scene.pause(Gate.doubt)
        #expect(scene.notes == [.notUnderstood, .notUnderstood])
    }

    private static let selected = Screen(version: 1, windowID: 1, controls: [
        Control(id: 1, kind: .row, name: "Draft").with { $0.isChosen = true }
    ])

    @Test func alreadySelectedDoesNotSelectInAnotherWindow() {
        let said = "select the draft"
        var scene = Scene([Self.selected], [said: [.allDone]])
        scene.say(said)
        scene.pause(Gate.doubt)
        #expect(scene.notes == [.doneAlready])
        let other = Screen(version: 2, windowID: 2, controls: [Control(id: 2, kind: .tab, name: "Draft")])
        scene.isSlow = true
        scene.send(.screen(other, after: nil))
        scene.hearAgain("Select the draft.", from: 0.1)
        scene.pause(Gate.doubt)
        #expect(scene.actions.isEmpty)
        scene.pause(Gate.forget)
        #expect(scene.brain.isAtRest)
        #expect(scene.completions == 0)
    }

    @Test func afterANoteOnlyNewWordsCanAskAnotherApp() {
        let said = "put this away"
        var scene = Scene([Self.selected])
        scene.say(said)
        scene.pause(Gate.doubt)
        #expect(scene.notes == [.notUnderstood])
        let count = scene.asks.count
        scene.answers = [said: [.do(.press(3))], said + " here": [.do(.press(3))]]
        scene.isSlow = true
        scene.send(.screen(Self.inbox.after { $0.isPartial = true }, after: nil))
        #expect(!scene.brain.isWorking)
        scene.send(.screen(Self.inbox, after: nil))
        scene.send(.screen(Self.drafts, after: nil))
        scene.pause(Gate.doubt)
        #expect(scene.asks.count == count && scene.actions.isEmpty)
        scene.say("here")
        scene.pause()
        #expect(scene.asks.last?.said == said + " here" && scene.actions == [.press(3)])
    }

    @Test func theSameWindowMayStillHaveWhatWasMissing() {
        var scene = Scene([Self.selected])
        scene.say("open the map")
        scene.pause(Gate.doubt)
        #expect(scene.notes == [.notUnderstood])
        scene.isSlow = true
        scene.send(.screen(Self.selected.after { $0.controls.append(Control(id: 2, kind: .button, name: "Map")) }, after: nil))
        #expect(scene.actions == [.press(2)])
    }

    @Test func completingAnUnchangedScreenStillExplainsTheResult() {
        var partial = Self.selected
        partial.isPartial = true
        let said = "select the draft"
        for late in [false, true] {
            var scene = Scene([partial], [said: [.allDone]])
            scene.isThinking = late
            scene.say(said)
            scene.pause(Gate.doubt)
            #expect(scene.notes.isEmpty)
            let count = scene.asks.count
            scene.send(.screen(Self.selected, after: nil))
            if late { scene.answer() }
            #expect(scene.notes == [.doneAlready] && scene.asks.count == count)
            scene.send(.quiet(Gate.forget))
            #expect(scene.brain.isAtRest && scene.troubles.isEmpty)
        }
    }

    @Test func aLateNoteIsOnlyForTheseWordsAndThisWindow() throws {
        var scene = Scene([Self.inbox])
        scene.isThinking = true
        scene.say("move a mountain")
        let first = try #require(scene.asks.last)
        scene.say("closer")
        let second = try #require(scene.asks.last)
        scene.pause(Gate.doubt)
        scene.send(.picked(Pick(first, .finished, sure: 1, name: Page.nothing)))
        #expect(scene.notes.isEmpty)
        scene.send(.screen(Self.inbox.after { $0.windowID += 1 }, after: nil))
        scene.send(.picked(Pick(second, .finished, sure: 1, name: Page.allDone)))
        #expect(scene.notes.isEmpty)
        scene.answer()
        #expect(scene.notes == [.notUnderstood] && scene.troubles.isEmpty)
    }

    @Test func noNoteForAPartialWindowAnUnfinishedSentenceOrAFinishedStep() {
        for said in ["thanks", "move the", "open my"] {
            var scene = Scene([Self.inbox])
            scene.say(said)
            scene.pause(Gate.forget)
            #expect(scene.notes.isEmpty && scene.troubles.isEmpty)
        }
        var scene = Scene([Self.inbox.after { $0.isPartial = true }])
        scene.say("move a mountain")
        scene.pause(Gate.doubt)
        #expect(scene.notes.isEmpty)
        scene.send(.screen(Self.inbox, after: nil))
        #expect(scene.notes == [.notUnderstood])
        scene = Scene([Self.inbox], ["put that away": [.do(.press(3))]])
        scene.say("put that away")
        scene.pause(Gate.forget)
        #expect(scene.actions == [.press(3)] && scene.notes.isEmpty)
        scene = Scene([Self.inbox], ["get this on its way": [.do(.press(4))]])
        scene.say("get this on its way")
        scene.pause(Gate.forget)
        #expect(scene.brain.isAsking && scene.notes.isEmpty)
    }

    @Test func aLateAnswerDoesNotKeepTheWordsPastTheUsualTime() {
        var scene = Scene([Self.inbox])
        scene.isThinking = true
        scene.say("move a mountain")
        scene.pause(Gate.forget)
        scene.answer()
        #expect(scene.notes == [.notUnderstood] && scene.brain.isAtRest)
        #expect(scene.completions == 0)
    }

    @Test func aSpokenNoteIsTheSameOnEitherSideOfLettingGo() {
        for late in [false, true] {
            var scene = Scene([Self.inbox])
            scene.isThinking = late
            scene.hold("move mountains")
            if late { scene.answer() }
            #expect(scene.notes == [.notUnderstood] && scene.troubles.isEmpty && scene.brain.isAtRest)
            #expect(scene.completions == 0)
        }
    }

    @Test func releasingTheShortcutStillOffersPlausibleChoices() {
        let screen = Screen(version: 1, windowID: 1, controls: [
            Control(id: 1, kind: .button, name: "Enlarge"),
            Control(id: 2, kind: .button, name: "Expand")
        ])
        let said = "make this bigger in here"
        let unsure = Scene.Answer(.finished, 0.48, or: [(.press(1), 0.32), (.press(2), 0.2)])
        var typed = Scene([screen], [said: [unsure]])
        typed.enter(said)
        #expect(typed.questions.count == 1)
        for late in [false, true] {
            var spoken = Scene([screen], [said: [unsure]])
            spoken.isThinking = late
            spoken.hold(said)
            if late { spoken.answer() }
            #expect(spoken.questions == typed.questions && spoken.notes.isEmpty)
        }
        var spoken = Scene([screen], [said: [unsure]])
        spoken.say(said)
        spoken.pause(Gate.patience)
        #expect(spoken.questions.isEmpty && spoken.notes.isEmpty)
        spoken.send(.quiet(Gate.doubt))
        #expect(spoken.questions == typed.questions && spoken.notes.isEmpty)
    }

    @Test func aNoteDoesNotTakeAwayTheChoicesForWhatTheySayNext() throws {
        var scene = Scene([Self.inbox])
        scene.say("put it away")
        scene.pause(Gate.doubt)
        #expect(scene.notes == [.notUnderstood])
        scene.isThinking = true
        scene.say("in here")
        let ask = try #require(scene.asks.last)
        let option = Option("Archive", .press(3), control: Self.inbox[3], sure: Gate.worthAsking)
        scene.send(.picked(Pick(ask, .finished, sure: 0.48, name: Page.nothing, options: [option])))
        scene.pause(Gate.doubt)
        #expect(scene.questions == [.which([option], goal: nil)] && scene.notes == [.notUnderstood])
    }

    @Test func aGuessTooWeakForAQuestionStillGetsOnlyANote() {
        let said = "put it away in here"
        var scene = Scene([Self.inbox], [said: [.init(.finished, 0.48, or: [(.press(3), 0.2)])]])
        scene.hold(said)
        #expect(scene.questions.isEmpty && scene.troubles.isEmpty && scene.notes == [.doneAlready])
    }

    @Test func itOnlySaysThatItCannotHelpWhenItIsSure() {
        var scene = Scene([Self.inbox], ["where did the unsent ones go": [Scene.Answer(.answer, 0.5, or: [(.open(app: "Notes"), 0.3), (.press(1), 0.02)])], "fold the laundry": [Scene.Answer(.answer, 0.4)]])
        scene.enter("where did the unsent ones go")
        guard case .which(let options, nil)? = scene.questions.last else { Issue.record("no question"); return }
        #expect(options.map(\.action) == [.answer, .open(app: "Notes")] && scene.troubles.isEmpty)
        scene.send(.chose(1))
        #expect(scene.actions == [.open(app: "Notes")])
        // Nothing else comes close, and it doesn't sound like a question either.
        scene.enter("fold the laundry")
        #expect(scene.troubles == [.notUnderstood] && scene.questions.count == 1)
    }

    @Test func itOnlyAsksWhenOneOfTheChoicesIsProbablyRight() {
        for (chances, asks) in [([0.15, 0.1], false), ([0.25, 0.2], false), ([0.32, 0.15], true)] {
            var scene = Scene([Self.inbox], ["that thing from before": [Scene.Answer(.press(2), chances[0], or: [(.press(1), chances[1])])]])
            scene.enter("that thing from before")
            #expect(scene.questions.count == (asks ? 1 : 0) && scene.troubles == (asks ? [] : [.notFound]) && scene.actions.isEmpty)
        }
    }

    // MARK: Typing

    @Test func typedWordsWaitForReturn() {
        var scene = Scene([Self.inbox, Self.drafts], ["go to the unsent ones": [.do(.press(2))]])
        for text in ["go", "go to", "go to the unsent ones"] { scene.send(.typed(text)) }
        scene.send(.quiet(3))
        #expect(scene.actions.isEmpty && scene.effects.contains(.point(Self.inbox.control(2))))
        scene.send(.entered)
        #expect(scene.actions == [.press(2)])
        scene.send(.typed(""))
        scene.send(.typed("inbox"))
        #expect(scene.actions.count == 1)
        scene.send(.entered)
        #expect(scene.actions == [.press(2), .press(1)])
    }

    @Test func aLineTypedInTheMeantimeComesNext() {
        var scene = Scene([Self.inbox], ["put wi-fi on": [.do(.set(7, "on"))], "volume to 30": [.do(.set(9, "30"))]])
        scene.isSlow = true
        scene.enter("put wi-fi on")
        #expect(scene.actions == [.set(7, "on")])
        scene.enter("volume to 30")
        scene.send(.typed("go to dra"))
        #expect(scene.actions == [.set(7, "on")])
        scene.finishSteps()
        #expect(scene.actions == [.set(7, "on"), .set(9, "30")])
        #expect(scene.completions == 0)
        // The last line has no Return yet.
        scene.send(.typed("go to drafts"))
        #expect(scene.actions.count == 2)
        scene.send(.entered)
        #expect(scene.actions.last == .press(2))
        #expect(scene.completions == 1)
    }

    @Test func aTypedStopDoesNotWaitForItsTurn() {
        for stop in ["no wait", "stop"] {
            var scene = Scene([Self.inbox], ["both of them and then archive": [.do(.press(5)), .do(.press(6)), .do(.press(3))]])
            scene.isSlow = true
            scene.enter("both of them and then archive")
            scene.enter(stop)
            scene.finishSteps()
            #expect(scene.actions == [.press(5)] && scene.brain.isAtRest, "\(stop)")
            #expect(scene.completions == 0)
            // Nothing was done yet.
            scene = Scene([Self.inbox], ["both of them and then archive": [.do(.press(5)), .do(.press(6)), .do(.press(3))]])
            scene.isThinking = true
            scene.enter("both of them and then archive")
            scene.enter(stop)
            scene.answer()
            #expect(scene.actions.isEmpty && scene.brain.isAtRest, "\(stop)")
        }
        // The mail was only selected so that it can be archived.
        let selected = Self.inbox.after { $0[5].isChosen = true }, archive = Option("Archive", .press(3), control: Self.inbox[3], sure: 0.95)
        var scene = Scene([Self.inbox, selected], ["archive the kitchen mail": [.init(.press(5), 0.95, goal: archive)]])
        scene.isSlow = true
        scene.enter("archive the kitchen mail")
        scene.enter("stop")
        scene.finishSteps()
        #expect(scene.actions == [.press(5)] && scene.brain.isAtRest)
    }

    /// Typed words have no times of their own, so an answer given with the mouse or with Return must not swallow the request it belongs to.
    @Test func aTypedRequestGoesOnAfterItsQuestion() {
        for answer in [Brain.Event.entered, .chose(0)] {
            var scene = Scene([Self.inbox, Self.drafts], ["open the unsent ones and take the one to dad": [Scene.Answer(.press(2), 0.4), .do(.double(15))]])
            scene.enter("open the unsent ones and take the one to dad")
            #expect(scene.actions.isEmpty && scene.questions.count == 1)
            scene.send(answer)
            #expect(scene.actions == [.press(2), .double(15)] && scene.brain.isAtRest, "\(answer)")
            scene.enter("inbox")
            #expect(scene.actions.last == .press(1))
        }
    }

    @Test func aLineThatAsksForNothingDoesNotHoldUpTheNext() {
        var scene = Scene([Self.inbox])
        scene.enter("okay thanks")
        #expect(scene.brain.isAtRest)
        scene.enter("drafts")
        #expect(scene.actions == [.press(2)])
    }

    /// After a "never mind" while it is busy nothing is left of the line, and the next one begins anew all the same.
    @Test func theLineAfterATypedNoKeepsItsFirstWord() {
        for no in ["never mind", "no wait"] {
            var scene = Scene([Self.inbox])
            scene.isThinking = true
            for line in ["open the kitchen mail", no, "archive the walk"] { scene.enter(line) }
            #expect(scene.asks.last?.said == "archive the walk", "\(no)")
        }
    }

    /// A question that nobody answers goes away after a while, but not from under somebody who is typing the answer.
    @Test func whoeverTypesIsAnswering() {
        var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
        scene.enter("get this email on its way")
        #expect(scene.brain.isAsking && !scene.brain.isAnswering)
        for (text, isAnswering) in [("go", true), ("", false), ("go ahead", true)] {
            scene.send(.typed(text))
            #expect(scene.brain.isAnswering == isAnswering)
        }
        scene.send(.entered)
        #expect(scene.actions == [.press(4)] && !scene.brain.isAnswering)
    }

    /// They begin to type the answer, and then hold the keys and say it instead.
    @Test func whoeverTalksHasLeftTheField() {
        for said in ["go ahead", "no"] {
            var scene = Scene([Self.inbox], ["get this email on its way": [.init(.press(4), 0.95)]])
            scene.enter("get this email on its way")
            scene.send(.typed("ye"))
            scene.send(.held(true))
            scene.send(.heard([], at: scene.brain.now + 1))
            scene.send(.held(false))
            #expect(scene.brain.isAsking && !scene.brain.isAnswering)
            scene.hold(said)
            #expect(scene.actions == (said == "no" ? [] : [.press(4)]) && scene.asks.allSatisfy { !$0.said.contains("ye") })
            #expect(scene.brain.isAtRest)
        }
    }

    // MARK: Without the model

    /// While the model is still being downloaded, what somebody says word for word is done all the same, and nobody is asked anything.
    @Test func withoutTheModelItStillDoesWhatIsSaidWordForWord() {
        let on = Self.inbox.after { $0[7].value = "on" }
        var scene = Scene([Self.inbox, on])
        scene.brain.isAlone = true
        for word in ["turn", "on", "the"] { scene.say(word) }
        #expect(scene.actions.isEmpty)
        scene.say("wi-fi")
        scene.pause()
        #expect(scene.actions == [.set(7, "on")] && scene.troubles.isEmpty && scene.brain.isAtRest)
        var typed = Scene([Self.inbox, on])
        typed.brain.isAlone = true
        typed.enter("Turn on the Wi-Fi")
        #expect(typed.actions == [.set(7, "on")] && typed.asks.isEmpty && scene.asks.isEmpty)
    }

    /// Hello, a hearing check, a question, something it could do with the model: whatever it is, they hear what to try. But not before everything has been read, or it would be wrong about the very thing they said.
    @Test func withoutTheModelTheyHearWhatToTry() {
        for said in ["hello can you hear me", "when does the kitchen quote run out", "make the wireless work", "write dinner at seven"] {
            var scene = Scene([Self.inbox])
            scene.brain.isAlone = true
            scene.say(said)
            #expect(scene.troubles.isEmpty)
            scene.pause()
            #expect(scene.actions.isEmpty && scene.troubles == [.notYet] && scene.asks.isEmpty && scene.tries.isEmpty && scene.questions.isEmpty, "\(said)")
        }
        var early = Scene([Screen(version: 1, bundle: "mail", windowID: 1).after { $0.isPartial = true }])
        early.brain.isAlone = true
        early.enter("turn on the wi-fi")
        #expect(early.actions.isEmpty && early.troubles.isEmpty)
        early.send(.screen(Self.inbox, after: nil))
        #expect(early.actions == [.set(7, "on")] && early.troubles.isEmpty)
    }

    // MARK: Passwords

    static let login = Screen(version: 1, bundle: "web", windowID: 1, controls: [
        Control(id: 1, kind: .field, name: "Email"), Control(id: 2, kind: .field, name: "Password", isSecret: true), Control(id: 3, kind: .button, name: "Log in")], focus: 2)
    static let dots = String(repeating: "\u{2022}", count: 6)

    @Test func aTypedPasswordShowsAsDots() {
        let line = "put Blue-Kite47! in the password field"
        var scene = Scene([Self.login], [line: [.do(.set(2, "Blue-Kite47!"))]])
        scene.send(.typed(line))
        #expect(scene.brain.heard == "put \(Self.dots) in the password field")
        scene.send(.entered)
        #expect(scene.actions == [.set(2, "Blue-Kite47!")] && scene.questions.isEmpty)
        // What the model is told about it holds no letter of it either.
        #expect(scene.asks.last?.done == ["wrote \"\(Self.dots)\" in \"Password\""])
    }

    @Test func aSpokenPasswordShowsAsDotsToo() {
        // It has the keyboard already, so "type" goes there.
        var scene = Scene([Self.login], ["type hunter two": [.do(.type("hunter two"))]])
        scene.say("type hunter two")
        #expect(scene.brain.heard == "type \(Self.dots)")
        scene.pause()
        #expect(scene.actions == [.type("hunter two")])
        // An email address is no secret.
        var other = Scene([Self.login], ["put nora in the email field": [.do(.set(1, "nora"))]])
        other.say("put nora in the email field")
        #expect(other.brain.heard == "put nora in the email field")
    }

    @Test func aPasswordStaysHiddenAfterItWasWritten() {
        let line = "type hunter two"
        for action in [Action.type("hunter two"), .set(2, "hunter two")] {
            var scene = Scene([Self.login, Self.inbox], [line: [.do(action)]])
            (scene.isSlow, scene.isSettling) = (true, true)
            scene.say(line)
            scene.pause()
            #expect(scene.actions == [action])
            scene.say("press enter")
            scene.isThinking = true
            scene.finishSteps()
            #expect(scene.brain.heard == "type \(Self.dots)")
            scene.send(.screen(Self.inbox, after: 1))
            #expect(scene.brain.heard == "Press enter")
            #expect(scene.brain.sentence == "type \(Self.dots) press enter")
            #expect(scene.asks.last?.said == line + " press enter")
            scene.hearAgain("type hunter two please", from: 0.1)
            #expect(scene.brain.heard == "type \(Self.dots) please")
            scene.hearAgain("type hunter two then type hunter two again", from: 0.1)
            #expect(scene.brain.heard == "Then type \(Self.dots) again")
            scene.hearAgain("now type hunter two and press enter", from: 0.1)
            #expect(scene.brain.heard == "now type \(Self.dots) and press enter")
        }
    }

    @Test func aPasswordIsHiddenWhileTheyAreStillSayingIt() {
        var scene = Scene([Self.login], ["type hunter": [.do(.type("hunter"))]])
        scene.isThinking = true
        scene.say("type hunter")
        #expect(!scene.brain.heard.contains("hunter"))
        scene.answer()
        scene.isThinking = true
        scene.say("two")
        #expect(!scene.brain.heard.contains("two"))
        scene.hearAgain("type !!!", from: 0.1)
        #expect(scene.brain.heard == Self.dots)

        var next = Scene([Self.login])
        next.isThinking = true
        next.say("press enter")
        #expect(next.brain.heard == "press enter")
    }

    @Test(arguments: [1, 2]) func aPasswordIsHiddenBeforeTheFieldIsPicked(focus: Int) {
        var scene = Scene([Self.login.after { $0.focus = focus }])
        scene.isThinking = true
        scene.send(.typed("put blue kite in the password field"))
        #expect(!scene.brain.heard.contains("blue"))
        #expect(!scene.brain.sentence.contains("kite"))
    }

    @Test(arguments: [false, true]) func movingFocusWhileTheySpeakCannotRevealAPassword(guessed: Bool) {
        let line = "type blue kite"
        var scene = Scene([Self.login], [line: [.do(.type("blue kite"))]])
        scene.isThinking = !guessed
        scene.say(line)
        #expect(!scene.brain.heard.contains("blue"))
        scene.isThinking = true
        scene.send(.screen(Self.login.after { $0.focus = 1 }, after: nil))
        #expect(!scene.brain.heard.contains("blue"))
        #expect(!scene.brain.sentence.contains("kite"))
    }

    @Test func aMissedGuessCannotRevealAPassword() {
        var scene = Scene([Self.login])
        scene.say("type hunter two")
        #expect(!scene.brain.heard.contains("hunter"))
        #expect(!scene.brain.sentence.contains("two"))
    }

    @Test func aSecondPasswordIsHiddenBeforeTheNextGuess() {
        let line = "type hunter two"
        var scene = Scene([Self.login], [line: [.do(.type("hunter two"))]])
        scene.isSlow = true
        scene.say(line)
        scene.pause()
        scene.isThinking = true
        scene.say("then type blue kite")
        scene.finishSteps()
        #expect(scene.actions == [.type("hunter two")])
        #expect(!scene.brain.heard.contains("blue"))
        #expect(!scene.brain.sentence.contains("kite"))
    }

    @Test func pickingTheFirstPasswordDoesNotRevealTheSecond() {
        let line = "type brown bear then type blue kite"
        var scene = Scene([Self.login], [line: [.do(.type("brown bear"))]])
        scene.say(line)
        #expect(!scene.brain.heard.contains("blue"))
        #expect(!scene.brain.sentence.contains("kite"))
    }

    @Test func aPasswordInTheMiddleOfOneSentenceStaysHidden() {
        let line = "type hunter two and press enter"
        var scene = Scene([Self.login, Self.inbox], [line: [.do(.type("hunter two")), .do(.key("return"))]])
        scene.isSlow = true
        scene.enter(line)
        scene.isThinking = true
        scene.finishSteps()
        #expect(scene.actions == [.type("hunter two")])
        #expect(scene.brain.heard == "type \(Self.dots) and press enter")
    }
}
