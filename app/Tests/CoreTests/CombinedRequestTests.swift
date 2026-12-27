import Testing
@testable import Core

@Suite struct CombinedRequestTests {
    @Test func theObjectIsStillMissingAtThePause() {
        let page = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .button, name: "Delete")])
        for words in ["Delete the", "Delete my", "Delete an", "Delete um", "Delete a", "Delete this and then"] {
            var scene = Scene([page], [words: [.do(.press(1))]])
            scene.say(words)
            scene.pause(Gate.doubt)
            #expect(scene.actions.isEmpty && scene.questions.isEmpty, "\(words) \(scene.actions)")
        }
    }

    @Test func acceptingTermsNeedsPermission() {
        let button = Control(id: 1, kind: .button, name: "Accept", part: .dialog)
        for terms in ["Standard terms", "App license", "Refund policy"] {
            let page = Screen(version: 1, windowID: 1, controls: [button], dialog: terms)
            var scene = Scene([page])
            scene.enter("Click accept")
            #expect(scene.actions.isEmpty && scene.brain.isAsking, "\(terms) \(scene.actions)")
        }
    }

    @Test func aCountForTheLastStepDoesNotRepeatTheFirst() {
        let off = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .checkbox, name: "Grid", value: "off")])
        let on = off.after { $0[1].value = "on" }
        let words = "Show the grid and zoom in twice"
        var scene = Scene([off, on], [words: [.do(.set(1, "on")), .do(.set(1, "off"))]])
        scene.enter(words)
        #expect(scene.actions == [.set(1, "on")])
    }

    @Test func aSwitchDoesNotBorrowAnotherSwitchsDirection() {
        let off = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .checkbox, name: "Grid", value: "off"), Control(id: 2, kind: .checkbox, name: "Guides", value: "on")])
        let on = off.after { $0[1].value = "on" }
        let words = "Turn the grid on and turn the guides off"
        var scene = Scene([off, on], [words: [.do(.set(1, "on")), .do(.set(1, "off"))]])
        scene.rests[words] = "turn the guides off"
        scene.enter(words)
        #expect(scene.actions == [.set(1, "on")])
    }

    /// They go on talking while the list still opens. What was done stays done, and what gets written is what they mean by then.
    @Test func aChangeOfMindBeforeAnythingIsWritten() {
        let folder = Screen(version: 1, app: "Finder", windowID: 1, controls: [Control(id: 1, kind: .row, name: "Packing list.rtf")])
        let list = Screen(version: 2, app: "TextEdit", windowID: 2, controls: [Control(id: 1, kind: .field, name: "Packing list")]).after { $0.focus = 1 }
        let words = "Open the packing list and add swimming goggles because I always forget those", all = "Open the packing list and add two pairs of swimming goggles because I always forget those"
        var scene = Scene([folder, list], [all: [.do(.double(1)), .do(.type("two pairs of swimming goggles"))]])
        scene.enter("\(words). Actually, make that two pairs.")
        #expect(scene.actions == [.double(1), .type("two pairs of swimming goggles")])
    }

    /// The first step is done while they are already saying what comes next. A change of mind about that leaves the first step alone.
    @Test func aChangeOfMindAboutTheRestLeavesTheFirstStepAlone() {
        let folder = Screen(version: 1, app: "Finder", window: "Lisbon trip", windowID: 1, controls: [Control(id: 1, kind: .row, name: "Packing list.rtf"), Control(id: 2, kind: .row, name: "Itinerary.rtf")])
        // Nothing of the folder can be seen in the window that opens.
        let list = Screen(version: 2, app: "TextEdit", window: "Packing list.rtf", windowID: 2, controls: [Control(id: 7, kind: .field, name: "Packing list")]).after { $0.focus = 7 }
        let all = "Open the packing list and add two pairs of swimming goggles because I always forget those"
        var scene = Scene([folder, list], ["Open the packing list": [.do(.double(1))], all: [.do(.double(1)), .do(.type("two pairs of swimming goggles"))]])
        scene.isThinking = true
        scene.say("Open the packing list")
        guard let first = scene.asks.last else { Issue.record("nothing was asked"); return }
        scene.say("and add swimming goggles")
        // The answer to the first words comes this late, and so the list opens for all of them.
        scene.send(.picked(scene.pick(for: first)))
        scene.say("because I always forget those.")
        #expect(first.said == "Open the packing list" && scene.actions == [.double(1)], "\(first.said) \(scene.actions)")
        scene.pause(0.6)
        scene.say("Actually, make that two pairs.")
        scene.answer()
        scene.pause(3)
        #expect(scene.actions == [.double(1), .type("two pairs of swimming goggles")] && scene.troubles.isEmpty, "\(scene.actions) \(scene.troubles)")
    }

    /// Which part of the request a step was for shows in what they called it. Without that, the first step is for the first part, unless they were there already.
    @Test func onlyTheStepForTheChangedPartGoesBack() {
        let mail = Screen(version: 1, app: "Mail", window: "Inbox", windowID: 1, controls: [Control(id: 1, kind: .row, name: "Nora Patel, Kitchen quote"), Control(id: 2, kind: .checkbox, name: "Wi-Fi"), Control(id: 3, kind: .checkbox, name: "Bluetooth")])
        let cases: [(before: String, after: String, first: Action, name: String, stays: Bool)] = [
            ("open the first one and reply that I'm in", "open the first one and reply that I'm out", .press(1), "Nora Patel, Kitchen quote", true),
            ("turn on wifi and turn on bluetooth", "turn off wifi and turn on bluetooth", .set(2, "on"), "Wi-Fi", false),
            ("turn on wifi and turn on bluetooth", "turn on wifi and turn on airdrop", .set(2, "on"), "Wi-Fi", true),
            ("show me my inbox and make the text bigger", "show me my inbox and make the text smaller", .key("zoom in"), "Zoom In", false),
            ("open the budget and make the text bigger", "open the budget and make the text smaller", .key("zoom in"), "Text bigger", false)
        ]
        for (before, after, first, name, stays) in cases {
            var step = Step(id: 1, action: first)
            step.name = name
            #expect(Brain.isStillWanted(step, of: before, in: after, isFirst: true, from: mail) == stays, "\(before) \(name)")
        }
    }

    @Test func aFieldClickCanBeOnTheWayToWriting() {
        let box = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Caption")])
        let ready = box.after { $0.focus = 1 }
        let words = "Click in the caption to type low tide"
        var scene = Scene([box, ready], [words: [.do(.press(1)), .do(.type("low tide"))]])
        scene.enter(words)
        #expect(scene.actions == [.press(1), .type("low tide")])
    }

    @Test func anUnfinishedSecondCommandCannotEndTheRequest() {
        let home = Screen(version: 1, app: "Maplebox", windowID: 1)
        let pad = Screen(version: 2, app: "Sandpad", windowID: 2, controls: [Control(id: 1, kind: .button, name: "Outline")])
        let cases: [(String, [Action])] = [
            ("click Outline", [.press(1)]), ("select all", [.key("select all")]), ("open a new tab", [.key("new tab")]),
            ("click Outline and then copy", [.press(1), .key("copy")]), ("zoom in", [.key("zoom in")]),
            ("close tab", [.key("close tab")]), ("move the window left", [.window(.left)])
        ]
        for (tail, expected) in cases {
            let words = "Open Sandpad and " + tail
            var scene = Scene([home, pad])
            scene.brain.apps = [pad.app]
            scene.say(words)
            scene.pause(Gate.doubt)
            #expect(scene.actions == [.open(app: pad.app)] + expected, "\(words) \(scene.actions)")
        }
    }

    @Test func aWrongWindowCannotReceiveThePaste() {
        let home = Screen(version: 1, app: "Maplebox", windowID: 1)
        let wrong = Screen(version: 2, app: "Sandpad", window: "Shopping list", windowID: 2)
        let words = "Back to the budget and paste"
        let way = Action.go(.window(Open(app: wrong.app, title: "Budget")))
        var scene = Scene([home, wrong], [words: [.do(way), .do(.key("paste"))]])
        scene.enter(words)
        #expect(scene.actions == [way])
    }

    @Test func aQuestionAfterNoneOfThoseIsNew() {
        let card = Scene.Answer(.press(1), 0.41, or: [(.press(2), 0.35)])
        let words = "Show the old files"
        let next = "How many files are here?"
        var scene = Scene([BrainTests.inbox], [words: [card]])
        scene.says = [next]
        scene.enter(words)
        scene.enter("None of those. " + next)
        #expect(scene.actions == [.answer] && scene.done.first?.name == next, "\(scene.actions) \(scene.tries)")
    }

    @Test func wordsThatAreSelectedCanBeReplaced() {
        let field = Control(id: 1, kind: .field, name: "Caption", value: "low tide").with { $0.isText = true }
        let box = Screen(version: 1, windowID: 1, controls: [field], focus: 1)
        let selected = box.after { $0.selected = "low" }
        let words = "Select low and replace it with high"
        var scene = Scene([box, selected], [words: [.do(.select("low")), .do(.set(1, "high"))]])
        scene.enter(words)
        #expect(scene.actions == [.select("low"), .set(1, "high")])
    }

    @Test func typingAndHoldingTheShortcutLeaveTheNextActionInItsWindow() {
        let home = Screen(version: 1, app: "Maplebox", windowID: 1)
        let wrong = Screen(version: 2, app: "Sandpad", windowID: 2)
        let words = "Open Windmill and paste"
        for typed in [true, false] {
            var scene = Scene([home, wrong], [words: [.do(.open(app: "Windmill")), .do(.key("paste"))]])
            scene.brain.apps = ["Windmill"]
            if typed { scene.enter(words) } else { scene.hold(words) }
            #expect(scene.actions == [.open(app: "Windmill")], "\(typed) \(scene.actions)")
        }
    }

    @Test func aHelperCanShowTheWindowOfAnApp() {
        let home = Screen(version: 1, app: "Maplebox", windowID: 1)
        for name in ["Windmill", "Windmill Helper"] {
            var scene = Scene([home, Screen(version: 2, app: name, windowID: 2)])
            scene.brain.apps = ["Windmill"]
            scene.enter("Open Windmill and paste")
            #expect(scene.actions == [.open(app: "Windmill"), .key("paste")], "\(name) \(scene.actions)")
        }
    }

    @Test func noQuestionAboutWhatIsLeftForAnExactShortcut() {
        let home = Screen(version: 1, app: "Maplebox", windowID: 1)
        var scene = Scene([home])
        scene.brain.apps = ["Windmill"]
        scene.isSettling = true
        scene.enter("Open Windmill and paste")
        #expect(scene.actions == [.open(app: "Windmill")])
        #expect(scene.brain.whileSettling == nil)
    }

    @Test func onlyTheRightSwitchCanGoBack() {
        let off = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .checkbox, name: "Grid", value: "off")])
        let on = off.after { $0[1].value = "on" }
        for words in ["Turn on the grid in this drawing", "Enable the grid on this page"] {
            var scene = Scene([off, on], [words: [.do(.set(1, "on")), .do(.set(1, "off"))]])
            scene.rests[words] = "the grid"
            scene.enter(words)
            #expect(scene.actions == [.set(1, "on")], "\(words) \(scene.actions)")
        }
    }
}
