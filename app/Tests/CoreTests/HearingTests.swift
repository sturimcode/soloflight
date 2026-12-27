import Testing
@testable import Core

struct HearingTests {
    private let screen = BrainTests.inbox
    private let choice = Scene.Answer(.press(1), 0.41, or: [(.press(2), 0.35)])

    @Test func decliningEveryOptionEndsTheRequest() {
        let request = "show the oldest batch"
        for reply in ["neither of these please", "oh, none of them", "nope, something else", "not those two"] {
            for offer in [choice, .do(.press(4))] {
                for typed in [false, true] {
                    var scene = Scene([screen], [request: [offer]])
                    if typed { scene.enter(request) } else { scene.say(request); scene.pause() }
                    let count = scene.asks.count
                    if typed { scene.enter(reply) } else { scene.say(reply, gap: 1); scene.pause(Gate.doubt) }
                    #expect(scene.asks.count == count && scene.questions.count == 1 && scene.brain.isAtRest && scene.actions.isEmpty && scene.troubles.isEmpty, "\(reply) \(offer.action) \(typed)")
                }
            }
        }
    }

    @Test func aRequestCanFollowARefusal() {
        for reply in ["nope, neither, scroll up", "none of these, scroll up", "not those, scroll up"] {
            var scene = Scene([screen], ["show the oldest batch": [choice]])
            scene.enter("show the oldest batch")
            scene.enter(reply)
            #expect(scene.actions == [.scroll(.up)], "\(reply)")
        }
    }

    @Test func aNewWishAfterNeitherCanStillPointAtSomething() {
        let next = "open the striped one"
        var scene = Scene([screen], ["show the oldest batch": [choice], next: [.do(.press(3))]])
        scene.enter("show the oldest batch")
        scene.enter("no, neither of those, " + next)
        #expect(scene.actions == [.press(3)])
    }

    @Test func anotherGuessCannotRepeatTheCard() {
        let request = "show the oldest batch"
        let again = Scene.Answer(.press(1), 0.44, or: [(.press(2), 0.32)])
        for reply in ["the pale set", "last winter's", "a different batch"] {
            var scene = Scene([screen], [request: [choice], request + " " + reply: [again]])
            scene.enter(request)
            scene.enter(reply)
            #expect(scene.questions.count == 1 && scene.actions.isEmpty && scene.brain.isAtRest, "\(reply)")
            #expect(scene.troubles == [.notUnderstood])
            scene.enter(request)
            #expect(scene.brain.isAsking)
        }
    }

    @Test func aSecondChangeOfDestinationDoesNotCountTheFirstTrip() {
        let link = Control(id: 11, kind: .link, name: "Plans")
        let before = screen.after { $0.controls.append(link) }
        let first = "show the plans and find the prices"
        for next in ["open the green sheet", "open the blue sheet", "open Drafts"] {
            var scene = Scene([before], [first: [.do(.press(11))], next: [.do(.press(2))]])
            scene.isSettling = true
            scene.say("show the costs, no " + first)
            scene.pause()
            #expect(scene.actions == [.press(11)])
            scene.say("no wait, " + next, gap: 1)
            scene.pause()
            scene.isSettling = false
            scene.send(.screen(screen, after: 1))
            #expect(scene.actions == [.press(11), .press(2)], "\(next)")
        }
    }

    @Test func oneActionHasOneChanceAcrossBothLists() {
        let window = Open(app: "Brambleleaf", title: "Seed log")
        for place in [Aside.Place.app("Brambleleaf"), .door(.window(window)), .door(.files("seed log"))] {
            let action = place.way(from: screen)!
            let option = Option("Seed log", action, sure: 0.5)
            let here = Pick(Ask(request: 1, said: "show the seed log"), action, sure: 0.5, options: [option])
            let pick = Aside.choose(among: [(.here, "here", 0.46), (place, "the log", 0.43)], instead: here, on: screen)
            #expect(pick.options.map(\.action) == [action])
            #expect(pick.action == action && abs(pick.sure - 0.66) < 0.0001)
            let also = Aside.choose(among: [(.here, "here", 0.6), (place, "the log", 0.33)], instead: here, on: screen)
            #expect(also.action == action && abs(also.sure - 0.63) < 0.0001)
            let single = Pick(here.ask, action, sure: 0.5, name: option.name)
            let same = Aside.choose(among: [(.here, "here", 0.46), (place, "the log", 0.43)], instead: single, on: screen)
            #expect(same.action == action && abs(same.sure - 0.66) < 0.0001)
        }
    }

    @Test func twoPlacesForTheSameTextAreDifferentChoices() {
        let action = Action.type("Fern")
        let places = [Option("top", action, sure: 0.45, place: Place(.start)), Option("bottom", action, sure: 0.4, place: Place(.end))]
        let here = Pick(Ask(request: 1, said: "add Fern"), action, sure: 0.45, options: places)
        let pick = Aside.choose(among: [(.here, "here", 0.5), (.app("Brambleleaf"), "elsewhere", 0.38)], instead: here, on: screen)
        #expect(pick.options.compactMap(\.place) == [Place(.start), Place(.end)])
    }

    @Test func anIntroductionOrASecondQuestionBelongsToTheReading() {
        for said in ["Under the totals. Which fee is waived?", "It weighs 1,200 grams, how heavy is the box?", "Three rows down. Is that final?", "Who approved the estimate, and what was the cap?"] {
            var scene = Scene([screen], [said: [.do(.press(1))]])
            scene.says = [said]
            scene.enter(said)
            #expect(scene.actions == [.answer] && scene.done.first?.name == said && scene.done.first?.isTry == true && scene.brain.isAtRest, "\(said)")
        }
        for said in ["open the ledger and tell me the balance", "print the estimate. Who approved it?", "who approved the estimate and then copy it", "There are two batches. Can you select the older one?"] {
            var scene = Scene([screen])
            scene.says = [said]
            scene.enter(said)
            #expect(scene.done.first?.isTry != true, "\(said)")
        }
    }

    @Test func aPoliteRequestAfterAnIntroductionStillAsksForAnAction() {
        for words in ["That meter is stuck. Can you refresh the graph?", "By the clock, could you silence the chime?", "Can we loop the clip, then fade it out?",
                      "When I plug it in, it starts playing", "Where I wrote bronze, I meant copper"] {
            #expect(!Speech.onlyAsks(words), "\(words)")
        }
    }

    @Test func theLastClauseCanAskWithoutAQuestionMark() {
        for words in ["One column over, and how long was the wait", "On row nine. Which badge won", "It sold by noon, and what share was that"] {
            #expect(Speech.onlyAsks(words), "\(words)")
        }
    }

    @Test func anOrderBehindAQuestionIsStillAnOrder() {
        for words in ["Is the total right? Run the numbers again.", "What did I miss? Let me see those too.", "Did it save? Try that once more", "Which one is newer. Compare the two drafts."] {
            #expect(!Speech.onlyAsks(words), "\(words)")
        }
        for words in ["How late is the bakery open? It should be on their page.", "Which train is next? Platform nine?", "What is 3.5 times 4? I need it for the frame", "Who painted this? Because it looks familiar",
                      "When does it leave? In the morning, I think.", "How much is 3.5 times 4", "Is it in stock? Tuesday."] {
            #expect(Speech.onlyAsks(words), "\(words)")
        }
    }

    @Test func askingToSeeSomethingInAnotherAppStillTakesThemThere() {
        for words in ["Just a second. Could I see the dates in Brambleleaf?", "That worked. May I see the list in Brambleleaf?",
                      "We're done here, can I get the hours in Brambleleaf?"] {
            #expect(!Speech.onlyAsks(words), "\(words)")
        }
        #expect(Speech.onlyAsks("Just above that, can I afford the upgrade?"))
    }

    @Test func aSumStillGoesStraightToTheCalculator() {
        let names = (0...9).map(String.init) + ["+", "-", "*", "/", "="]
        let buttons = names.enumerated().map { Control(id: $0 + 1, kind: .button, name: $1) }
        let calculator = Screen(version: 1, controls: buttons)
        for (words, keys) in [("It costs 42 per bag, how much for five?", [5, 3, 13, 6, 15]),
                              ("Three lots of seven. What's the total?", [4, 13, 8, 15]),
                              ("It's 8 for two, what about four?", [9, 14, 3, 13, 5, 15])] {
            let sum = Action.keys(keys)
            var scene = Scene([calculator], [words: [.do(sum)]])
            scene.enter(words)
            #expect(scene.tries.isEmpty && scene.actions == [sum], "\(words)")
        }
    }

    @Test func aStatementOrADictatedQuestionNeedsNoAnswer() {
        for words in ["We're on the third row, not the fifth", "We’re almost done. Keep this copy.",
                      "In small type, What changed? With a question mark.", "In large type, Who won? In quotes."] {
            #expect(!Speech.onlyAsks(words), "\(words)")
        }
    }

    @Test func spokenMarksBesideTheSelectedWordsBelongToThem() {
        for (said, picked, written) in [("write any spare lids, question mark.", "any spare lids", "any spare lids?"),
                                        ("put Fresh paint exclamation point in the heading", "Fresh paint", "Fresh paint!"),
                                        ("type open quote small hours close quote", "small hours", "\"small hours\""),
                                        ("make the title low tide in quotes", "low tide", "\"low tide\"")] {
            let ask = Ask(request: 1, said: said)
            for field in [nil, Control(id: 1, kind: .field, name: "Heading")] {
                #expect(Written.text(picked, into: field, for: ask) == written)
            }
            var typed = ask
            typed.isTyped = true
            #expect(Written.text(picked, into: nil, for: typed) == picked)
        }
    }

    @Test func onlySpokenMarksAreAdded() {
        let field = Control(id: 1, kind: .field, name: "Heading")
        for (words, end, result) in [("closing soon", "full stop", "closing soon."), ("lucky break", "period", "lucky break."), ("sizes", "colon", "sizes:"),
                                     ("old stock", "comma", "old stock,"), ("new stock", "semicolon", "new stock;"), ("still here?", "question mark", "still here?"),
                                     ("dusk", "period close quote", "dusk.\""), ("the trial", "period", "the trial"), ("right now", "then add a comma", "right now")] {
            let ask = Ask(request: 1, said: "write \(words) \(end)")
            #expect(Written.text(words, into: field, for: ask) == result)
        }
    }

    @Test func anObjectWithAnAppsNicknameDoesNotSendThemThere() {
        let window = Screen(version: 2, app: "Brambleleaf", windowID: 2)
        let apps = [screen.app, Aside.settings]
        for words in ["put in my email, the one from work", "paste the postcode I copied from the email", "import the colors from my preferences"] {
            #expect(Names.host(in: words, apps: apps, on: window) == nil)
        }
        #expect(Names.instant("open my email", on: window, apps: apps) == .open(app: screen.app))
        #expect(Names.host(in: "look in my " + screen.app, apps: apps, on: window) == screen.app)
    }

    @Test func aGoToButtonNamesTheDestination() {
        let button = Control(id: 4, kind: .button, name: "Go to Footnotes")
        let window = Screen(version: 2, controls: [button])
        for words in ["take me to the footnotes", "return to footnotes", "jump over to footnotes", "back to footnotes"] {
            #expect(Names.instant(words, on: window) == .press(4))
        }
    }

    @Test func aDestinationIsNotTheMenuCommandThatSharesWithIt() {
        let apps = ["Brambleleaf", "Threadfolio", "Larkbox"]
        for (app, said) in zip(apps, ["pull Brambleleaf up", "switch back to Threadfolio", "bring Larkbox forward"]) {
            let share = Control(id: 11, kind: .command, name: app).with { $0.under = "File > Share" }
            let window = Screen(version: 1, commands: [share])
            #expect(Names.instant(said, on: window, apps: apps) == .open(app: app))
            #expect(Names.instant("press " + app, on: window, apps: apps) == .press(11))
        }
    }

    @Test func anExactAppDoesNotWaitForThePickerAfterThePause() {
        let target = "Brambleleaf"
        let there = Screen(version: 2, app: target, windowID: 2)
        for words in ["pull Brambleleaf up", "jump over to Brambleleaf", "head back to Brambleleaf"] {
            var scene = Scene([screen, there])
            scene.brain.apps = [target]
            scene.isThinking = true
            scene.clock = 3
            scene.hearAgain(words, from: 1)
            #expect(scene.actions.isEmpty)
            scene.pause()
            #expect(scene.actions == [.open(app: target)])
        }
    }

    @Test func aReplacementDestinationOpensOnlyOnce() {
        let target = "Brambleleaf"
        let there = Screen(version: 2, app: target, windowID: 2)
        for before in ["clear the old list", "archive that draft", "show the red folder"] {
            let whole = before + " no open " + target
            var scene = Scene([screen, there], [whole: [.do(.open(app: target))]])
            scene.brain.apps = [target]
            scene.isThinking = true
            scene.say(before)
            scene.say("no open " + target, gap: 1)
            scene.pause()
            scene.answer()
            #expect(scene.actions == [.open(app: target)], "\(before)")
        }
    }

    @Test func politenessDoesNotHideTheEndOfTheDestination() {
        for words in ["pull Brambleleaf forward please", "bring Brambleleaf up now", "bring Brambleleaf back up, thanks"] {
            #expect(Speech.wantsOpen(words) && Clues.isPlace("Brambleleaf", in: words))
        }
    }

    @Test func anExactDestinationHasTheSameMeaningEverywhere() {
        let target = "Brambleleaf"
        let there = Screen(version: 2, app: target, windowID: 2)
        for first in ["hop back over to Brambleleaf", "pull Brambleleaf forward", "bring me back to Brambleleaf", "head to Brambleleaf"] {
            #expect(Speech.wantsOpen(first) && Clues.isPlace(target, in: first), "\(first)")
            #expect(Names.instant(first, on: screen, apps: [target]) == .open(app: target), "\(first)")
            let clues = Clues(first, among: Clues.Words(screen, apps: []), apps: [])
            #expect(clues.site == target && clues.things == [target], "\(first)")
            var scene = Scene([screen, there])
            scene.brain.apps = [target]
            scene.isThinking = true
            scene.say(first + " and paste it")
            #expect(scene.actions == [.open(app: target)], "\(first)")
            scene.pause(Gate.pause)
            #expect(scene.actions == [.open(app: target), .key("paste")], "\(first)")
            // When both parts arrive together there is no earlier, unfinished phrase to think about.
            var together = Scene([screen, there])
            together.brain.apps = [target]
            together.clock = 4
            together.hearAgain(first + " and paste it", from: 1)
            #expect(together.actions == [.open(app: target)] && together.asks.allSatisfy { !$0.done.isEmpty })
        }
        for phrase in ["bring Brambleleaf back up", "go back over to Brambleleaf", "pull up Brambleleaf", "back to Brambleleaf",
                       "jump to Brambleleaf", "visit Brambleleaf", "get to Brambleleaf", "pull Brambleleaf to the front"] {
            let tab = Control(id: 11, kind: .tab, name: target, part: .tabs)
            #expect(Names.instant(phrase, on: Screen(version: 1, controls: [tab])) == .press(11), "\(phrase)")
            #expect(Names.instant(phrase, on: Screen(version: 1, controls: [tab, Control(id: 12, like: tab)]), apps: [target]) == nil)
        }
        for phrase in ["bring up a memory", "pull the handle up", "jump to a decision", "take the ferry to Brambleleaf", "move back to Brambleleaf"] {
            #expect(Names.instant(phrase, on: screen, apps: [target]) == nil)
        }
    }
}
