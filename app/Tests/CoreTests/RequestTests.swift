import Testing
@testable import Core

@Suite struct RequestTests {
    private static let inbox = BrainTests.inbox

    @Test func aNamedDestinationGetsALookBeforeAnyLocalGuess() {
        let here = Screen(version: 1, app: "Parcel", windowID: 1, controls: [
            Control(id: 1, kind: .button, name: "Back"), Control(id: 2, kind: .tab, name: "Parcel log"),
            Control(id: 3, kind: .field, name: "Cargo code")
        ])
        let there = Screen(version: 2, app: "Hold", window: "Packing", windowID: 2)
        let step = Action.go(.window(Open(app: there.app, title: there.window)))
        let guesses: [(String, Action, Double)] = [
            ("Back to the cargo log", .press(1), 0.96),
            ("Could you bring the cargo log back", .press(2), 0.45),
            ("Return to the cargo log please", .set(3, "cargo"), 0.95),
            ("Where's my cargo log?", .answer, 0.9),
            ("Can I have my cargo log back?", .finished, 0.97)
        ]
        for (request, action, sure) in guesses {
            var scene = Scene([here, there], [request: [.init(action, sure, or: [(.press(1), 0.03)])]])
            scene.fitsHere[request] = 0.98
            scene.elsewhere[request] = .do(step)
            scene.says.insert(request)
            scene.say(request)
            scene.pause(Gate.forget)
            #expect(scene.actions == [step] && !scene.brain.isAsking, "\(request) \(scene.actions)")
        }
    }

    @Test func aDirectionWithoutADestinationStaysHere() {
        let here = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .button, name: "Previous")])
        for request in ["back up one screen", "go back to the third slide", "send this parcel back", "put the cover back", "please go back now"] {
            let pick = Pick(Ask(request: 1, said: request), .press(1), sure: 0.9, name: "Previous")
            #expect(!pick.mayBeElsewhere(on: here, isMeant: false), "\(request)")
        }
    }

    @Test func justGivingABoxTheKeyboardLeavesItReadyForTheNextRequest() {
        let box = Screen(version: 1, windowID: 1, controls: [Control(id: 1, kind: .field, name: "Length")])
        let ready = box.after { $0.focus = 1 }
        let request = "Put the cursor into the length box"
        var scene = Scene([box, ready], [request: [.do(.press(1)), .do(.set(1, "length"))], "forty": [.do(.set(1, "40"))]])
        scene.say(request)
        scene.pause()
        #expect(scene.actions == [.press(1)] && scene.brain.isAtRest)
        scene.say("forty")
        scene.pause()
        #expect(scene.actions == [.press(1), .set(1, "40")])
    }

    @Test func theSameWordsCannotChangeTheirOwnResult() {
        let cases: [(String, Control.Kind, Action, Action)] = [
            ("It is chilly, enable the heater", .checkbox, .set(1, "on"), .set(1, "off")),
            ("hide the ruler please", .checkbox, .press(1), .set(1, "on")),
            ("Leave that at half strength", .slider, .set(1, "50"), .set(1, "40")),
            ("Use the narrow layout", .menu, .set(1, "narrow"), .set(1, "wide")),
            ("I prefer the plain style", .option, .press(1), .press(1)),
            ("Bring up the weekly view", .tab, .press(1), .press(1)),
            ("Choose the newest recording", .row, .press(1), .press(1)),
            ("Label this batch silver", .field, .set(1, "silver"), .type("silver")),
            ("Highlight the final phrase", .field, .select("late autumn"), .select("autumn"))
        ]
        for (words, kind, step, next) in cases {
            let before = Screen(version: 1, windowID: 4, controls: [Control(id: 1, kind: kind, name: "Setting")], focus: kind == .field ? 1 : nil)
            let after = before.after { ($0[1].value, $0[1].isChosen) = ("silver", true) }
            var scene = Scene([before, after], [words: [.do(step), .do(next)]])
            scene.enter(words)
            #expect(scene.actions == [step] && scene.questions.isEmpty && scene.brain.isAtRest, "\(words), \(scene.actions)")
        }
    }

    @Test func aCardNeedsAnOutstandingWishAndNewOptions() {
        let screen = Screen(version: 1, windowID: 4, controls: [Control(id: 1, kind: .checkbox, name: "Outline"), Control(id: 2, kind: .button, name: "Browse")])
        let after = screen.after { $0[1].value = "on" }
        for words in ["Make the edges stand out", "More contrast, please", "This is too faint. Outline it."] {
            for nothing in [0.049, 0.05, 0.27, 0.3] {
                for action in [Action.askWhich, .press(2), .finished] {
                    let next = Scene.Answer(action, 0.42, or: [(.set(1, "off"), 0.38), (.press(2), 0.35)], over: nothing)
                    var scene = Scene([screen, after], [words: [.do(.set(1, "on")), next]])
                    if nothing < 0.05 { scene.hasMore.insert(words) }
                    scene.enter(words)
                    #expect(scene.questions.count == (nothing < 0.05 ? 1 : 0), "\(words), \(action), \(nothing)")
                    if case .which(let options, _) = scene.questions.first {
                        #expect(options.allSatisfy { $0.action == .press(2) })
                    }
                }
            }
        }
    }

    @Test func aKnownRemainderNeedsAnAnswerAfterGettingThere() {
        let other = Screen(version: 2, app: "Kiln", bundle: "kiln", window: "Glazes", windowID: 7, controls: [Control(id: 7, kind: .checkbox, name: "Opaque")])
        let way = Action.go(.window(Open(app: other.app, title: other.window)))
        for words in ["Switch to the pottery page, make the glaze opaque", "In the glazing chart tick opaque", "Open the other window and turn transparency off"] {
            var scene = Scene([Self.inbox, other], [words: [.do(way), .do(.set(7, "on"))]])
            scene.rests[words] = "tick opaque"
            scene.enter(words)
            #expect(scene.actions == [way, .set(7, "on")], "\(words), \(scene.actions)")
            var lost = Scene([Self.inbox, other], [words: [.do(way), .allDone]])
            lost.hasMore.insert(words)
            lost.enter(words)
            #expect(lost.actions == [way] && lost.completions == 0 && !lost.troubles.isEmpty, "\(words), \(lost.actions)")
        }
    }

    @Test func aGuessAfterChangingWindowsDoesNotJustifyACard() {
        let page = Screen(version: 2, app: "Loom", bundle: "loom", window: "Blanket", windowID: 7, controls: [Control(id: 7, kind: .button, name: "Print")])
        let way = Action.go(.window(Open(app: page.app, title: page.window)))
        for words in ["Show that weaving chart", "Find the pattern for the blanket", "Bring my last design to the front"] {
            var scene = Scene([Self.inbox, page], [words: [.do(way), .init(.finished, 0.45, or: [(.press(7), 0.45)], over: 0.2)]])
            scene.rests[words] = "use the design"
            scene.enter(words)
            #expect(scene.questions.isEmpty && scene.troubles.isEmpty && scene.brain.isAtRest, "\(words)")
        }
    }

    @Test func anUndoNeedsWordsOfItsOwn() {
        let off = Screen(version: 1, windowID: 4, controls: [Control(id: 1, kind: .checkbox, name: "Hints", value: "off")])
        let on = off.after { $0[1].value = "on" }
        for words in ["Enable the little popups", "It is confusing, show me hints", "Let me see the hints again"] {
            var scene = Scene([off, on, off], [words: [.do(.set(1, "on")), .do(.takeBack)]])
            scene.enter(words)
            #expect(scene.actions == [.set(1, "on")] && scene.brain.isAtRest, "\(words), \(scene.actions)")
            #expect(scene.ahead.last?.canTakeBack != true)
        }
    }

    @Test func aSizeIsNotARepeatCount() {
        let panel = Screen(version: 1, windowID: 4, controls: [Control(id: 1, kind: .slider, name: "Width", value: "10")])
        let wide = panel.after { $0[1].value = "20" }
        for words in ["I want twice as much space", "Stretch it to twice its width", "Make this two times as wide"] {
            var scene = Scene([panel, wide], [words: [.do(.set(1, "20")), .do(.set(1, "20"))]])
            scene.enter(words)
            #expect(scene.actions == [.set(1, "20")], "\(words), \(scene.actions)")
        }
    }

    @Test func aCountKeepsTheSwitchAvailableUntilTheLastPress() {
        let off = Screen(version: 1, windowID: 4, controls: [Control(id: 1, kind: .checkbox, name: "Glow", value: "off")])
        let on = off.after { $0[1].value = "on" }
        for words in ["Toggle the glow twice", "Flip the glow switch two times", "Press the glow switch 2 times"] {
            var scene = Scene([off, on, off], [words: [.do(.set(1, "on")), .do(.set(1, "off")), .do(.set(1, "on"))]])
            scene.enter(words)
            #expect(scene.actions == [.set(1, "on"), .set(1, "off")], "\(words)")
            #expect(scene.ahead.last?.over.isEmpty == true)
            #expect(scene.asks.last?.over.isEmpty == false)
        }
    }

    @Test func aSecondLineNeedsItsOwnWords() {
        let before = Screen(version: 1, windowID: 4, controls: [Control(id: 1, kind: .field, name: "Summary").with { $0.isText = true }], focus: 1)
        let after = before.after { $0.text = "Low tide" }
        for (words, rest) in [("Start with Low tide", ""), ("Put Low tide there, then add a date", "add a date"), ("Write Low tide followed by Friday", "write Friday")] {
            var scene = Scene([before, after], [words: [.do(.type("Low tide")), .do(.type("Friday"))]])
            if !rest.isEmpty { scene.rests[words] = rest }
            scene.enter(words)
            #expect(scene.actions == (rest.isEmpty ? [.type("Low tide")] : [.type("Low tide"), .type("Friday")]), "\(words), \(scene.actions)")
        }
    }

    @Test func anExplicitRepeatHasAnEndEvenWithoutAVisibleChange() {
        let panel = Screen(version: 1, windowID: 3, controls: [Control(id: 1, kind: .button, name: "Advance")])
        for (words, count) in [("Skip ahead twice", 2), ("Advance three times", 3), ("Press that 4 times", 4)] {
            var scene = Scene([panel], [words: Array(repeating: .do(.press(1)), count: 6)])
            scene.enter(words)
            #expect(scene.actions.count == count && scene.brain.isAtRest, "\(words), \(scene.actions)")
        }
    }

    /// Asked what is left, the model often names the step it has just taken. That is no reason to turn a switch back.
    @Test func aSwitchOnlyGoesBackWhenTheySaidSo() {
        let panel = Screen(version: 1, windowID: 3, controls: [Control(id: 1, kind: .checkbox, name: "Grid", value: "off")]), on = panel.after { $0[1].value = "on" }
        func actions(_ words: String, _ rest: String) -> [Action] {
            var scene = Scene([panel, on, panel], [words: [.do(.set(1, "on")), .do(.set(1, "off"))]])
            scene.rests[words] = rest
            scene.enter(words)
            return scene.actions
        }
        for (words, rest) in [("Give me the grid, these lines are crooked", "give me the grid"), ("In the drawing I've got open, show the grid", "show the grid"),
                              ("I'd like squares behind it", "set \"Grid\" to \"on\""), ("Actually, squares would help me, please", "squares would help me")] {
            #expect(actions(words, rest) == [.set(1, "on")], "\(words), \(rest)")
        }
        for (words, rest) in [("Turn the grid on and off again", "turn it off again"), ("Show the grid, then hide it", "hide it")] {
            #expect(actions(words, rest) == [.set(1, "on"), .set(1, "off")], "\(words), \(rest)")
        }
    }

    @Test func theSameRemainderOnlyPaysForOneReturn() {
        let panel = Screen(version: 1, windowID: 3, controls: [Control(id: 1, kind: .checkbox, name: "Echo", value: "off")])
        let on = panel.after { $0[1].value = "on" }
        for (words, rest) in [("Enable echo, then disable it", "disable it"), ("Start the echo and switch it back", "switch it back"), ("Toggle echo twice", "toggle it once")] {
            var scene = Scene([panel, on, panel, on], [words: [.do(.set(1, "on")), .do(.set(1, "off")), .do(.set(1, "on"))]])
            scene.rests[words] = rest
            scene.enter(words)
            #expect(scene.actions == [.set(1, "on"), .set(1, "off")], "\(words), \(scene.actions)")
        }
    }

    @Test func anUnlikelySecondWishDoesNotEarnAConfirmation() {
        let panel = Screen(version: 1, windowID: 4, controls: [Control(id: 1, kind: .button, name: "Browse"), Control(id: 2, kind: .button, name: "Delete permanently")])
        for nothing in [0.049, 0.05, 0.29, 0.3] {
            let words = "Show the old recordings, please"
            var scene = Scene([panel], [words: [.do(.press(1)), .init(.press(2), 0.98, over: nothing)]])
            scene.enter(words)
            #expect(scene.actions == [.press(1)] && scene.questions.count == (nothing < 0.05 ? 1 : 0), "\(nothing)")
        }
    }

    @Test func aPauseDoesNotTurnAGuessIntoARefusal() {
        for first in ["the little flag", "over by the lake", "bring me", "open the second", "It looks dusty. What about blue"] {
            for answer in [Scene.Answer(.press(2), 0.12), .init(.answer, 0.1), .atALoss, .allDone] {
                let whole = first + " please show the spare copy"
                var scene = Scene([Self.inbox], [first: [answer], whole: [.do(.press(2))]])
                scene.say(first)
                scene.pause(1.5)
                #expect(scene.troubles.isEmpty && scene.notes.isEmpty && scene.questions.isEmpty, "\(first) \(answer.action)")
                scene.say("please show the spare copy")
                scene.pause(Gate.doubt)
                #expect(scene.actions == [.press(2)], "\(first) \(scene.asks.last?.said ?? "")")

                var ends = Scene([Self.inbox], [first: [answer]])
                ends.say(first)
                ends.pause(Gate.forget)
                #expect(ends.notes.count + ends.troubles.count == 1 && ends.brain.isAtRest, "\(first) \(answer.action)")
            }
        }
    }

    @Test func aMissingChoiceNeedsMoreSilenceThanARealOne() {
        for words in ["show the other map", "turn the radio off", "find my receipt"] {
            for sure in [0.15, 0.4, 0.9] {
                var scene = Scene([Self.inbox], [words: [.init(.press(2), sure)]])
                scene.say(words)
                scene.pause(Gate.pause)
                #expect(scene.actions.count == (sure == 0.9 ? 1 : 0))
                scene.send(.quiet(Gate.patience))
                #expect(scene.questions.count == (sure == 0.4 ? 1 : 0) && scene.troubles.isEmpty)
                scene.send(.quiet(Gate.doubt))
                #expect(scene.troubles == (sure == 0.15 ? [.notFound] : []), "\(words) \(sure)")
            }
        }
    }

    @Test func anIntroductionDoesNotMakeAPoliteOrderAQuestion() {
        let intro = "goodness it's dim"
        for order in ["could you please brighten the panel?", "can you open the older map?", "would you hide the legend?"] {
            var scene = Scene([Self.inbox], [intro: [.atALoss], order: [.do(.press(2))], intro + " " + order: [.do(.press(2))]])
            scene.say(intro)
            scene.pause(0.7)
            scene.say(order)
            scene.pause(Gate.pause)
            #expect(scene.actions == [.press(2)] && scene.tries.isEmpty, "\(order)")
        }
    }

    @Test func aSmallLastWordCanEndASentence() {
        for words in ["keep it as it is", "bring back the one we started with", "switch to shelf A", "show the list I went to", "who was that sent by"] {
            for chance in [Gate.surely - 0.01, Gate.surely] {
                var scene = Scene([Self.inbox], [words: [.init(.press(2), chance)]])
                scene.say(words)
                scene.pause(Gate.patience)
                #expect(scene.actions.isEmpty && scene.tries.isEmpty && scene.questions.isEmpty)
                scene.send(.quiet(Gate.doubt))
                #expect(scene.actions == (chance == Gate.surely ? [.press(2)] : []), "\(words) \(chance)")
                if chance == Gate.surely { #expect(scene.brain.isAtRest, "\(words)") }
                scene.send(.quiet(Gate.forget))
                #expect(scene.questions.isEmpty && scene.troubles.isEmpty && scene.notes.isEmpty && scene.brain.isAtRest)
            }
        }
    }

    @Test func anotherRequestCanRepeatAnInvisibleStep() {
        for next in ["once more please", "same again", "another one", "and again", "one more", "again", "nudge it up", "repeat that", "one more time"] {
            let start = "nudge it up", both = start + " " + next, step = Action.key("up")
            var scene = Scene([Self.inbox], [start: [.do(step)], both: [.allDone, .do(step), .do(step)]])
            scene.isSettling = true
            scene.say(start)
            scene.pause(Gate.pause)
            scene.say(next, gap: 0.12)
            scene.isSettling = false
            scene.send(.screen(Self.inbox, after: 1))
            scene.pause(Gate.doubt)
            #expect(scene.ahead.last?.over.isEmpty == true, "\(next)")
            #expect(scene.actions == [step, step] && scene.brain.isAtRest, "\(next) \(scene.actions)")
        }
    }

    @Test func anUnrelatedRequestDoesNotInviteTheSameStepAgain() {
        let start = "nudge it up", step = Action.key("up")
        for next in ["open the harbour", "play a different album", "show more maps", "find another route"] {
            let both = start + " " + next
            var scene = Scene([Self.inbox], [start: [.do(step)], both: [.allDone, .do(step)]])
            scene.isSettling = true
            scene.say(start)
            scene.pause(Gate.pause)
            scene.say(next, gap: 0.12)
            scene.isSettling = false
            scene.send(.screen(Self.inbox, after: 1))
            scene.pause(Gate.forget)
            #expect(scene.actions == [step] && scene.troubles == [.cannotGoOn], "\(next) \(scene.actions)")
        }
    }

    @Test func anExplanationAfterAnAnswerNeedsEvidence() {
        for (tail, request) in [("and the red tag too", true), ("also the smaller pile", true), ("the bottom stack as well", true), ("and two more", true),
                                ("and the one with dots too", true), ("the one from yesterday as well", true),
                                ("instead use the green tab", true), ("inside keep the old title", true), ("and its cover too", true), ("its labels as well", true),
                                ("and it's old", false), ("that was the wrong one", false), ("because it was a test", false), ("it is already late", false)] {
            for answer in ["do it", "do it,"] {
                var scene = Scene([Self.inbox], ["send it": [.do(.press(4))], tail: [.do(.press(2))]])
                scene.say("send it")
                scene.pause()
                scene.say(answer, gap: 1)
                scene.pause(Gate.pause)
                scene.say(tail, gap: 0.05)
                scene.pause(Gate.forget)
                #expect(scene.actions == (request ? [.press(4), .press(2)] : [.press(4)]), "\(answer) \(tail) \(scene.actions)")
                #expect(scene.troubles.isEmpty && scene.notes.isEmpty, "\(tail)")
            }
        }
    }

    @Test func theRestOfAChoiceCanAskForMoreInOneBreath() {
        for next in ["and the amber label too", "also the narrow one", "and the high shelf as well"] {
            let request = "show the old files", both = request + " " + next
            var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])], both: [.allDone, .do(.press(3))]])
            scene.say(request)
            scene.pause()
            scene.say("the first one, " + next, gap: 1)
            scene.pause(Gate.forget)
            #expect(scene.actions == [.press(2), .press(3)], "\(next) \(scene.actions) \(scene.asks.last?.said ?? "")")
        }
    }

    @Test func anOrderCanBeginWithTheSameWordAsThePreviousOneEnded() {
        let first = Word("go", 0, 0.25), next = Word("go", 0.3, 0.55)
        let taken = Hearing.count(of: [first], in: [first, next], before: next)
        #expect(taken == 1)
    }

    @Test func changingTheDestinationStopsARetry() {
        let page = Screen(version: 1, controls: [Control(id: 1, kind: .link, name: "Plans").with { $0.leadsOn = true }])
        var scene = Scene([page])
        scene.isSettling = true
        scene.say("open plans")
        scene.pause()
        scene.say("no open Drafts")
        scene.send(.screen(page, after: 1))
        #expect(scene.actions == [.press(1)])
    }

    @Test func aPoliteRequestAfterACardGetsToTheModel() {
        let next = "could you please email Tovi"
        var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
        scene.say("send it")
        scene.pause()
        scene.say(next, gap: 1)
        scene.pause(Gate.doubt)
        #expect(scene.asks.contains { $0.said == next })
        #expect(scene.actions.isEmpty)
    }

    @Test func aNewlyHeardRefusalBeforeTheSameVerbStillCounts() {
        let joint = Word("then", 0, 0.25), verb = Word("send", 0.45, 0.7)
        let revision = [joint, Word("don't", 0.26, 0.44), verb]
        let taken = Hearing.count(of: [joint], in: revision, before: verb)
        #expect(taken == 1)
    }

    @Test func aStepCanStartDuringTheNextSentence() {
        let first = "bring up my letters", next = "could you please open the horoscope file"
        var scene = Scene([Self.inbox], [first: [.do(.press(2))], first + " " + next: [.allDone, .init(.finished, 0.72)]])
        scene.isThinking = true
        scene.isSettling = true
        scene.say(first)
        scene.pause(Gate.doubt)
        scene.answer()
        scene.words.append(Word("could", scene.clock - 0.4, scene.clock - 0.15))
        scene.say("you please open the horoscope file")
        scene.isSettling = false
        scene.send(.screen(Self.inbox, after: 1))
        scene.pause(Gate.doubt)
        #expect(scene.troubles == [.cannotGoOn])
    }

    @Test func anUncertainEndCannotSettleAnotherSentence() {
        for next in ["and the full itinerary", "could you please open the horoscope file", "make another copy", "and something in blue", "where to now", "make another copy please"] {
            for sure in [0.72, Gate.surely] {
                let both = "go back " + next
                var scene = Scene([Self.inbox], [both: [.allDone, .init(.finished, sure)]])
                scene.isSettling = true
                scene.say("go back")
                scene.pause(Gate.pause)
                if next.hasSuffix("please") {
                    scene.say("make another copy", gap: 0.15)
                    scene.say("please", gap: 0.8)
                } else { scene.say(next, gap: 0.15) }
                scene.isSettling = false
                scene.send(.screen(Self.inbox, after: 1))
                scene.pause(Gate.doubt)
                #expect(scene.troubles.isEmpty == (sure >= Gate.surely), "\(next), \(sure)")
            }
        }
    }

    @Test func finishingAPhraseDoesNotNeedAnAnswer() {
        for (start, end) in [("open the drafts", "folder"), ("archive this", "please"), ("go to Larkfield", "now")] {
            let both = start + " " + end
            var scene = Scene([Self.inbox], [start: [.do(.press(2))], both: [.allDone, .init(.finished, 0.21)]])
            scene.isSettling = true
            scene.say(start)
            scene.pause(Gate.doubt)
            if end == "folder" { scene.hearAgain(both, from: 0.1) }
            else { scene.say(end) }
            scene.isSettling = false
            scene.send(.screen(Self.inbox, after: 1))
            scene.pause(Gate.doubt)
            #expect(scene.actions.count == 1 && scene.troubles.isEmpty && scene.brain.isAtRest, "\(both) \(scene.actions) \(scene.troubles)")
        }
    }

    /// People stop to think in the middle of a sentence, and a step can already be done by then. In stored windows the real model was often only half sure
    /// that all was done after words like these, and it was nearly always right.
    @Test func theEndOfAPhraseCanComeLate() {
        for end in ["folder", "in this window", "the top one", "a little", "so I can read it", "real quick", "for me", "over there", "on the left", "with the blue cover"] {
            for (gap, sure) in [(0.35, 0.3), (0.5, 0.6), (0.9, 0.8)] {
                let both = "go back " + end
                var scene = Scene([Self.inbox], [both: [.allDone, .init(.finished, sure)]])
                scene.isSettling = true
                scene.say("go back")
                scene.pause(Gate.pause)
                scene.say(end, gap: gap - Gate.pause)
                scene.isSettling = false
                scene.send(.screen(Self.inbox, after: 1))
                scene.pause(Gate.doubt)
                #expect(scene.actions.count == 1 && scene.troubles.isEmpty && scene.questions.isEmpty, "\(end) \(gap) \(scene.actions) \(scene.troubles)")
            }
        }
    }

    @Test func whatBeginsAnewAndWhatOnlyEndsAPhrase() {
        for text in ["scroll down", "now close this window", "and how long does it take", "take me back", "press Share", "open Blender", "no wait, tu rn on the wi-fi", "and the inbox",
                     "could you please open the horoscope file", "in this window and then open the inbox", "how about the blue one", "okay, what does it cost"] {
            #expect(Speech.beginsAnew(text), "\(text)")
        }
        for text in ["folder", "for me", "in this window", "real quick", "so I can read it", "over there", "the top one", "a little", "please", "right now", "okay, thanks", "with the blue cover"] {
            #expect(!Speech.beginsAnew(text), "\(text)")
        }
    }

    @Test func aRevisedJoinLeavesTheWholeOrder() {
        for revision in ["and send Tovi", "and the n send Tovi"] {
            var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
            scene.say("send it")
            scene.pause()
            let start = scene.clock + 1
            scene.say("and then send Tovi", gap: 1)
            scene.pause(Gate.pause)
            scene.hearAgain(revision, from: start, late: revision == "and send Tovi" ? 0.12 : -0.12)
            #expect(scene.asks.last?.said == "send Tovi", "\(revision) \(scene.asks.map(\.said))")
        }
    }

    @Test func afterANoTheDescriptionNamesADifferentChoice() {
        for other in ["the one from last week", "the one with drawings", "the one I saved"] {
            var scene = Scene([Self.inbox], ["send it": [.do(.press(4))], other: [.do(.press(2))]])
            scene.say("send it")
            scene.pause()
            scene.say("no,", gap: 1)
            scene.pause(Gate.pause)
            scene.say(other)
            scene.pause(Gate.forget)
            #expect(scene.actions == [.press(2)], "\(other) \(scene.asks.last?.said ?? "")")
        }
    }

    @Test func theCommaCanMoveWhileTheyExplainARefusal() {
        let reason = "the second one, and it's on Tidebook"
        var scene = Scene([Self.inbox], ["send it": [.do(.press(4))], reason: [.do(.go(.web("Tidebook")))]])
        scene.say("send it")
        scene.pause()
        scene.say("no,er", gap: 1)
        scene.pause(Gate.pause)
        scene.say(reason)
        scene.pause(Gate.doubt)
        #expect(!scene.asks.contains { $0.said.contains("Tidebook") })
        #expect(scene.actions.isEmpty)
    }

    @Test func aMissingNameStaysMissingAcrossHearings() {
        let selected = Self.inbox.after { $0[5].isChosen = true }
        for hearing in [["archive", "Archive."], ["archive please"], ["archive", "archive please"], ["archive", "archive it"], ["", "archive"], ["archive", "", "archive"]] {
            var scene = Scene([selected], ["archive it": [.do(.press(3))]])
            scene.say("archive Tovi")
            for text in hearing { scene.hearAgain(text, from: 0.1) }
            scene.pause(Gate.doubt)
            #expect(scene.actions.isEmpty && scene.brain.isAsking, "\(hearing)")
        }
    }

    @Test func aRestoredObjectIsEnoughToProceed() {
        let selected = Self.inbox.after { ($0[5].isChosen, $0[5].name) = (true, "Tovi") }
        var scene = Scene([selected], ["archive Tovi": [.do(.press(3))]])
        scene.say("archive Tovi")
        scene.hearAgain("archive", from: 0.1)
        scene.hearAgain("archive Tovi", from: 0.1)
        scene.pause(Gate.doubt)
        #expect(scene.actions == [.press(3)])
    }

    @Test func aGreetingIsNotPermissionToSearch() {
        for reply in ["okay, archive it", "okay, archive", "okay archive", "okay, go back", "yeah, open that one", "okay, can you open Drafts", "okay can you open Drafts"] {
            var scene = Scene([Self.inbox], ["find my horoscope": [.init(.finished, 0.5)]])
            scene.elsewhere = ["find my horoscope": .do(.go(.web("horoscope")))]
            scene.brain.asksBeforeWeb = .once
            scene.enter("find my horoscope")
            #expect(scene.brain.isAsking)
            scene.enter(reply)
            #expect(!scene.actions.contains(.go(.web("horoscope"))), "\(reply)")
        }
    }

    @Test func aShortNewOrderCanReplaceTheQuestion() {
        for reply in ["archive", "no, archive", "no archive", "please archive", "can you archive", "no please archive", "okay, archive",
                      "no, open Drafts", "no, please open Drafts", "no please open Drafts", "no, scroll down"] {
            for typed in [false, true] {
                var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
                if typed { scene.enter("send it") } else {
                    scene.say("send it")
                    scene.pause()
                }
                #expect(scene.brain.isAsking)
                if typed { scene.enter(reply) } else {
                    scene.say(reply, gap: 1)
                    scene.pause(Gate.doubt)
                }
                let expected: Action = reply.contains("archive") ? .press(3) : reply.contains("Drafts") ? .press(2) : .scroll(.down)
                #expect(scene.actions == [expected], "\(reply), typed \(typed)")
            }
        }
    }

    @Test func whatFollowsAChoiceCanBeAReason() {
        let request = "show the unsent ones"
        for rest in ["like last time", "because I always open Drafts", "the one I use to open Drafts", "because I open it and archive it",
                     "because I open it and then archive it", "and it's the one I usually open", "the one I always use", "where I keep my letters",
                     "where I read them and then archive them", "that's the one I use", "and Istore them there", "the one the with stars", "it'sthe one by the pier"] {
            for split in [false, true] {
                var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])]])
                scene.say(request)
                scene.pause()
                scene.say("the first one,")
                if split { scene.pause(0.3) }
                scene.say(rest)
                scene.pause(Gate.doubt)
                #expect(scene.actions == [.press(2)], "\(rest) split \(split)")
                #expect(!scene.asks.contains { $0.done.count == 1 && $0.said != request }, "\(rest) split \(split) \(scene.ahead.map(\.said))")
                #expect(!scene.asks.contains { $0.done.isEmpty && $0.said == rest }, "\(rest) split \(split)")
            }
        }
    }

    @Test func anOrderAfterAPauseNeedsAnAnswer() {
        for next in ["archive", "Drafts", "open the purple box", "when will it arrive", "please show plans", "and please open plans", "show the next one", "could you copy it"] {
            let both = "go back " + next
            var scene = Scene([Self.inbox], [both: [.allDone, .init(.finished, 0.21)]])
            scene.isSettling = true
            scene.say("go back")
            scene.pause(0.3)
            scene.say(next, gap: 0.15)
            scene.isSettling = false
            scene.send(.screen(Self.inbox, after: 1))
            scene.pause(Gate.doubt)
            #expect(!scene.troubles.isEmpty || scene.actions.count == 2, "\(next) \(scene.ahead.map(\.said))")
        }
    }

    @Test func anAgreementCannotChangeWhoGetsTheMessage() {
        for reply in ["yes, send the other one", "okay, send it to Tovi instead", "yes, send it", "yes send it", "send it, no wait", "okay, did you send it"] {
            var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
            scene.enter("send it")
            #expect(scene.brain.isAsking)
            scene.enter(reply)
            let agrees = reply == "yes, send it" || reply == "yes send it"
            #expect(scene.actions == (agrees ? [.press(4)] : []), "\(reply)")
        }
    }

    @Test func aClearConfirmationCanHaveAFollowUp() {
        let request = "send it", next = " and then copy"
        var scene = Scene([Self.inbox], [request: [.do(.press(4))], request + next: [.allDone, .do(.key("copy"))]])
        scene.enter(request)
        scene.enter("send it," + next)
        #expect(scene.actions == [.press(4), .key("copy")])
    }

    @Test func losingJustTheMannersDoesNotNeedACard() {
        let selected = Self.inbox.after { $0[5].isChosen = true }
        for first in ["archive please", "archive this", "archive it", "archive uh", "archive thanks"] {
            var scene = Scene([selected])
            scene.say(first)
            scene.hearAgain("archive", from: 0.1)
            scene.pause(Gate.doubt)
            #expect(scene.actions == [.press(3)], "\(first)")
        }
    }

    @Test func aNameCanBeLostBetweenOtherWords() {
        let selected = Self.inbox.after { $0[5].isChosen = true }
        for first in ["archive Tovi please", "archive Tovi now", "archive Tovi", "archive all"] {
            var scene = Scene([selected])
            scene.say(first)
            scene.hearAgain("archive please", from: 0.1)
            scene.pause(Gate.doubt)
            #expect(scene.actions.isEmpty && scene.brain.isAsking, "\(first)")
        }
    }

    @Test func namingAChoiceBeforeAReasonDoesNotAskAgain() {
        let request = "show the unsent ones"
        for answer in ["the first one, because I use it every day", "the second one, it's where I keep my mail", "the second one, the one with the letters", "the first one because I know it"] {
            var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])]])
            scene.say(request)
            scene.pause()
            scene.say(answer, gap: 1)
            scene.pause(Gate.doubt)
            let expected: Action = answer.hasPrefix("the first") ? .press(2) : .press(1)
            #expect(scene.actions == [expected], "\(answer) \(scene.asks.last?.said ?? "")")
        }
    }

    @Test func aReusedRowIsNotTheOneOnTheCard() {
        let list = Self.inbox.after { $0[5].isChosen = true }
        var scene = Scene([list])
        scene.say("archive Tovi")
        scene.hearAgain("archive", from: 0.1)
        scene.pause(Gate.doubt)
        #expect(scene.brain.isAsking)
        scene.send(.screen(list.after { $0[5].name = "Kelo, Lunch" }, after: nil))
        scene.send(.chose(0))
        #expect(scene.actions.isEmpty && !scene.brain.isAsking)
    }

    @Test func theSameFieldCanHaveANewRecipient() {
        let field = Control(id: 1, kind: .field, name: "Message to Tovi")
        let form = Screen(version: 1, bundle: "chat", windowID: 1, controls: [field]).after { $0.focus = 1 }
        for change in [0, 1] {
            var scene = Scene([form])
            scene.enter("press return")
            #expect(scene.brain.isAsking)
            let next = form.after {
                if change == 0 { $0[1].name = "Message to Kelo" }
                if change == 1 { $0.focus = nil }
            }
            scene.send(.screen(next, after: nil))
            scene.send(.chose(0))
            #expect(scene.actions.isEmpty && !scene.brain.isAsking, "\(change)")
        }
    }

    @Test func aNewPageCanReuseTheSendButton() {
        let page = Self.inbox.after { $0.address = "https://follo.example/chat/tovi" }
        var scene = Scene([page], ["send it": [.do(.press(4))]])
        scene.enter("send it")
        #expect(scene.brain.isAsking)
        scene.send(.screen(page.after { $0.address = "https://follo.example/chat/kelo" }, after: nil))
        scene.send(.chose(0))
        #expect(scene.actions.isEmpty)
    }

    @Test func thePauseCanArriveWithoutAnotherHearing() {
        var scene = Scene([Self.inbox])
        let first = Word("archive", 0.1, 0.4)
        scene.send(.heard([first], at: 0.52))
        scene.send(.quiet(Gate.pause))
        #expect(scene.actions == [.press(3)])
        scene.send(.heard([first, Word("archive", 0.46, 0.68)], at: 0.84))
        scene.send(.quiet(Gate.doubt))
        #expect(scene.actions == [.press(3)])
    }

    @Test func aNewShortWordAfterThePauseCounts() {
        var scene = Scene([Self.inbox])
        let first = Word("archive", 0.1, 0.4)
        scene.send(.heard([first], at: 0.52))
        scene.send(.quiet(Gate.pause))
        scene.send(.heard([first, Word("copy", 0.71, 0.84)], at: 1.1))
        scene.send(.quiet(Gate.doubt))
        #expect(scene.actions == [.press(3), .key("copy")])
    }

    @Test func theReasonForAChoiceNeedsNoComma() {
        let request = "show the unsent ones", reason = "because I always archive these"
        var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])], reason: [.do(.press(3))]])
        scene.say(request)
        scene.pause()
        scene.say("the first one", gap: 1)
        scene.pause(Gate.pause)
        scene.say(reason)
        scene.pause(Gate.doubt)
        #expect(scene.actions == [.press(2)])
    }

    @Test func theCommandAfterTheReasonStillCounts() {
        let request = "show the unsent ones", next = " and then copy"
        var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])],
            request + next: [.allDone, .do(.key("copy"))]])
        scene.enter(request)
        scene.enter("the first one, because I open it and archive it," + next)
        #expect(scene.actions == [.press(2), .key("copy")])
    }

    @Test func decliningAnActionByNameDoesNotRepeatIt() {
        for reply in ["no, send", "no send", "no, don't send", "don't send", "no, never send"] {
            var scene = Scene([Self.inbox], ["send it": [.do(.press(4))]])
            scene.enter("send it")
            scene.enter(reply)
            #expect(scene.questions.count == 1 && scene.actions.isEmpty, "\(reply)")
        }
    }

    @Test func theListCanStayBesideWhatWasOpened() {
        let page = Self.inbox.after {
            $0.window = "Kelo"
            $0.controls.append(Control(id: 10, kind: .button, name: "Back"))
            $0.undo = "Undo Typing"
        }
        var scene = Scene([Self.inbox, page], ["read the note": [.do(.double(5))]])
        scene.enter("read the note")
        scene.enter("no wait")
        #expect(scene.actions == [.double(5), .press(10)])
    }

    @Test func theWordsAfterAChoiceCanBeAnotherRequest() {
        let request = "show the unsent ones"
        for next in ["and then go to Larkfield", "can you copy it", "and could you please copy it", "what does it cost"] {
            let both = request + " " + next
            var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])],
                both: [.allDone, .init(.finished, 0.18)]])
            scene.enter(request)
            scene.enter("the first one, " + next)
            #expect(scene.actions.first == .press(2) && scene.ahead.contains { $0.said == both }, "\(next) \(scene.ahead.map(\.said))")
        }
    }

    @Test func aMaybeDoesNotChoose() {
        let request = "show the unsent ones"
        for answer in ["the first, or the second", "the first one, maybe the second", "the first one, wait", "the first one, no",
                       "the first one, the one called Inbox", "the first one, and then no wait"] {
            var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])]])
            scene.enter(request)
            scene.enter(answer)
            #expect(scene.actions.isEmpty, "\(answer)")
        }
    }

    @Test func typingDoesNotFollowTheFieldToANewChat() {
        let field = Control(id: 1, kind: .field, name: "Message to Tovi")
        let form = Screen(version: 1, bundle: "chat", windowID: 1, controls: [field], focus: 1)
        var scene = Scene([form], ["write hello": [.do(.type("hello"))]])
        scene.say("write hello")
        scene.isThinking = true
        scene.send(.screen(form.after { $0[1].name = "Message to Kelo" }, after: nil))
        scene.pause(Gate.patience)
        #expect(scene.actions.isEmpty)
    }

    @Test func aJoinedVerbAfterTheChoiceIsStillHeard() {
        let request = "show the unsent ones"
        var scene = Scene([Self.inbox], [request: [.init(.press(2), 0.4, or: [(.press(1), 0.35)])]])
        scene.say(request)
        scene.pause()
        scene.say("the first one, and then goto Larkfield", gap: 1)
        scene.pause(Gate.pause)
        #expect(scene.asks.contains { $0.said.contains("Larkfield") })
    }
}
