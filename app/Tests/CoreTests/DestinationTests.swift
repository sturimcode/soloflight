import Testing
@testable import Core

@Suite struct DestinationTests {
    private let first = Screen(version: 1, bundle: "first", windowID: 1, controls: [Control(id: 1, kind: .button, name: "Show")])
    private let next = Screen(version: 2, bundle: "next", windowID: 2, controls: [Control(id: 2, kind: .button, name: "Show")])
    private let words = [Word("Open", 0.1, 0.3), Word("the", 0.3, 0.5), Word("atlas", 0.5, 0.8)]

    private func waiting(_ action: Action, sure: Double = 0.91) throws -> Brain {
        var brain = Brain()
        _ = brain.handle(.screen(first, after: nil))
        let effects = brain.handle(.heard(words, at: 1))
        let ask = try #require(effects.compactMap { if case .ask(let ask) = $0 { ask } else { nil } }.first)
        _ = brain.handle(.picked(Pick(ask, action, sure: sure, name: "atlas")))
        return brain
    }

    @Test func anotherWindowDoesNotChangeWhereTheyWantToGo() throws {
        for action in [Action.open(app: "Atlas"), .go(.web("atlas")), .go(.window(Open(app: "Books", title: "Atlas")))] {
            var brain = try waiting(action)
            #expect(brain.handle(.screen(next, after: nil)).isEmpty)
            #expect(brain.screen.windowID == 2)
            #expect(brain.handle(.heard(words, at: 2)).isEmpty)
            let effects = brain.handle(.quiet(1.2))
            #expect(effects.contains { if case .perform(let step) = $0 { step.action == action && step.windowID == 2 } else { false } })
        }
    }

    @Test func theSameWindowCanFinishLoadingBeforeThePause() {
        var partial = first
        partial.isPartial = true
        let said = "open the trail guide", elsewhere = Action.go(.window(Open(app: "Books", title: "Trail Guide")))
        var scene = Scene([partial], [said: [.do(elsewhere)]])
        scene.say(said)
        #expect(scene.brain.likely == elsewhere && scene.actions.isEmpty)
        let complete = partial.after {
            $0.isPartial = false
            $0.controls = [Control(id: 3, kind: .button, name: "Trail Guide")]
        }
        #expect(Names.instant(said, on: complete) == .press(3))
        scene.isSlow = true
        scene.send(.screen(complete, after: nil))
        scene.pause(Gate.doubt)
        #expect(scene.actions == [.press(3)])
    }

    /// It can take the model until after the pause to see what has turned up here.
    @Test func itWaitsForAnotherLookBeforeGoingElsewhere() {
        let said = "open the trail guide", elsewhere = Action.go(.window(Open(app: "Books", title: "Trail Guide")))
        var scene = Scene([first], [said: [.do(elsewhere)]])
        scene.say(said)
        scene.isSlow = true
        scene.isThinking = true
        scene.send(.screen(first.after { $0.controls.append(Control(id: 3, kind: .button, name: "Hiking routes")) }, after: nil))
        scene.pause(Gate.doubt)
        #expect(scene.actions.isEmpty)
        scene.answers[said] = [.do(.press(3))]
        scene.answer()
        #expect(scene.actions == [.press(3)])
    }

    /// The menus are read a little later. Until the first answer comes, nobody knows whether they matter.
    @Test func aWayHereInTheMenusComesBeforeAWindowElsewhere() throws {
        let said = "open the trail guide"
        var scene = Scene([first])
        scene.isThinking = true
        scene.isSlow = true
        scene.say(said)
        scene.pause(Gate.doubt)
        let ask = try #require(scene.asks.last)
        var more = first
        more.commands = [Control(id: 3, kind: .command, name: "Hiking routes", part: .menuBar)]
        scene.send(.screen(more, after: nil))
        #expect(scene.asks.last == ask)
        scene.send(.picked(Pick(ask, .go(.window(Open(app: "Books", title: "Trail Guide"))), sure: 0.91)))
        #expect(scene.actions.isEmpty && scene.asks.last != ask)
        scene.answers[said] = [.do(.press(3))]
        scene.answer()
        #expect(scene.actions == [.press(3)])
    }

    @Test func theSameWordsHeardBetterStillGoToTheSamePlace() throws {
        let action = Action.go(.web("atlas"))
        var brain = try waiting(action)
        let other = next.after { $0.controls.append(Control(id: 3, kind: .button, name: "Atlas")) }
        #expect(brain.handle(.screen(next, after: nil)).isEmpty)
        #expect(brain.handle(.screen(other, after: nil)).isEmpty)
        #expect(brain.handle(.heard(words.dropLast() + [Word("Atlas.", 0.5, 0.8)], at: 2)).isEmpty)
        let effects = brain.handle(.quiet(Gate.doubt))
        #expect(effects.contains { if case .perform(let step) = $0 { step.action == action } else { false } })
    }

    @Test func backInTheFirstWindowWhatIsThereComesFirst() throws {
        var brain = try waiting(.go(.web("atlas")))
        _ = brain.handle(.screen(next, after: nil))
        let back = first.after { $0.controls.append(Control(id: 3, kind: .button, name: "Atlas")) }
        _ = brain.handle(.screen(back, after: nil))
        let effects = brain.handle(.quiet(Gate.doubt))
        #expect(effects.contains { if case .perform(let step) = $0 { step.action == .press(3) } else { false } })
    }

    @Test func droppingAnOldRequestDoesNotChangeTheDestination() {
        let said = "open the atlas", action = Action.go(.web("atlas"))
        var scene = Scene([first], [said: [.do(action)]])
        scene.say("scroll down")
        scene.pause()
        scene.say(said)
        scene.isSlow = true
        scene.send(.screen(next.after { $0.controls.append(Control(id: 3, kind: .button, name: "Atlas")) }, after: nil))
        scene.hearAgain(said, from: scene.clock - 0.9)
        scene.pause(Gate.doubt)
        #expect(scene.actions == [.scroll(.down), action])
    }

    /// When the last word comes and goes, the model can get the same question twice.
    @Test func aLateAnswerAboutTheOldWindowDoesNotReplaceTheDestination() throws {
        let said = "open the atlas", action = Action.go(.web("atlas"))
        var scene = Scene([first])
        scene.isThinking = true
        scene.isSlow = true
        scene.say(said)
        let ask = try #require(scene.asks.last)
        scene.say("please")
        scene.hearAgain(said, from: 0.1)
        #expect(scene.asks.count { $0 == ask } == 2)
        scene.send(.picked(Pick(ask, action, sure: 0.91)))
        scene.send(.screen(next, after: nil))
        scene.send(.picked(Pick(ask, .scroll(.down), sure: 0.91)))
        scene.pause(Gate.doubt)
        #expect(scene.actions == [action])
    }

    @Test func aDifferentRequestNeedsTheNewWindow() throws {
        var brain = try waiting(.go(.web("atlas")))
        _ = brain.handle(.screen(next, after: nil))
        let effects = brain.handle(.heard(words + [Word("index", 1.4, 1.6)], at: 1.8))
        #expect(effects.first == .read(next))
        #expect(effects.contains { if case .ask(let ask) = $0 { ask.said.hasSuffix("index") } else { false } })
        #expect(brain.handle(.quiet(1.2)).isEmpty)
    }

    @Test func aGuessAndAButtonBothNeedAnotherLook() throws {
        for action in [Action.press(1), .go(.web("atlas"))] {
            var brain = try waiting(action, sure: action == .press(1) ? 0.9 : 0.4)
            let effects = brain.handle(.screen(next, after: nil))
            #expect(effects.first == .read(next))
            #expect(effects.contains { if case .ask = $0 { true } else { false } })
            #expect(brain.handle(.quiet(1.2)).isEmpty)
        }
    }

    @Test func aRequestToStopStillComesFirst() throws {
        var brain = Brain()
        _ = brain.handle(.screen(first, after: nil))
        let effects = brain.handle(.heard([Word("stop", 0, 0.2), Word("listening", 0.2, 0.5)], at: 0.6))
        let ask = try #require(effects.compactMap { if case .ask(let ask) = $0 { ask } else { nil } }.first)
        _ = brain.handle(.picked(Pick(ask, .go(.web("listening")), sure: 0.92)))
        _ = brain.handle(.screen(next, after: nil))
        #expect(brain.handle(.quiet(1.2)) == [.end])
    }

    @Test func aDestinationStillNeedsPermission() throws {
        var brain = try waiting(.go(.web("atlas")))
        brain.asksBeforeWeb = .always
        _ = brain.handle(.screen(next, after: nil))
        _ = brain.handle(.quiet(1.2))
        #expect(brain.isAsking)
    }
}
