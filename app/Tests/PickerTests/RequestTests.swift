import Core
import Testing
@testable import Picker

extension PickerTests {
    @Test func aFieldClickCanIncludeWordsToWrite() async {
        let screen = Screen(version: 1, controls: [control(1, .field, "Caption")])
        let desk = Desk(["Which of their words": ["low tide": 1], "caption": ["Caption [field]": 1]])
        await desk.read(screen)
        let pick = await desk.ask("Click in the caption to type low tide")
        #expect(pick?.action == .set(1, "low tide"), "\(pick?.action as Any)")
    }

    @Test func aNumberedRowDoesNotSelectTheSameLineOfTheDraft() async {
        let screen = changed(note) {
            $0.controls += [control(6, .row, "Short"), control(7, .row, "Medium"), control(8, .row, "Tall")]
        }
        let desk = Desk(["has to be selected": ["the sentence \"Bring a towel.\"": 1], "opened or played": ["something else": 1], "third": ["Tall": 1]])
        await desk.read(screen)
        let pick = await desk.ask("Please select the third row") { $0.counted = Page.counted(in: $0.said, on: screen) }
        #expect(pick?.action == .press(8), "\(pick?.action as Any) \(pick?.ask.counted as Any)")
    }

    @Test func aClickInTheToolbarIsNotAnEditToTheDocument() async {
        let draft = changed(note) { $0.controls.append(control(7, .field, "Spacing") { $0.part = .toolbar }) }
        let desk = Desk(["has to be selected": ["the sentence \"Bring a towel.\"": 1], "spacing": ["Spacing [field]": 1]])
        await desk.read(draft)
        let pick = await desk.ask("Click inside the spacing box")
        #expect(pick?.action == .press(7), "\(pick?.action as Any)")
    }

    @Test func aClosedWindowNeverComesBackAsAChoice() async {
        let desk = Desk(["Best thing here ... workshop": ["here": 1], "workshop": ["Back": 1]], open: [Open(app: "Sheets", title: "Ledger")])
        await desk.read(Screen(version: 1, app: "Marsh", window: "Pier 7", windowID: 8))
        await desk.read(files)
        let pick = await desk.ask("Return to the workshop plan") { $0.seeks = true }
        #expect(pick?.action == .press(1))
        #expect(!desk.model.asked.contains { $0.text.contains("Pier 7") })
    }

    @Test func aSimilarButtonDoesNotHideAWindowOfTheSameApp() async {
        let old = Open(app: "Press", title: "Inventory")
        let screen = Screen(version: 1, app: "Press", window: "Morning", controls: [control(1, .button, "Inventory totals")])
        for request in ["Back to inventory", "Please bring inventory back", "Return to my inventory", "Can I have the inventory back?", "Where is my inventory?"] {
            let desk = Desk(["inventory": ["Inventory totals": 1]], open: [old])
            await desk.read(screen)
            let pick = await desk.ask(request)
            #expect(pick?.action == .go(.window(old)), "\(request) \(pick?.action as Any)")
        }
    }

    @Test func theExactLocalNameStillComesFirst() async {
        let open = Open(app: "Press", title: "Inventory")
        for kind in [Control.Kind.button, .tab] {
            let screen = Screen(version: 1, app: "List", window: "Stores", controls: [control(1, kind, "Inventory"), control(2, .button, "Back")])
            let desk = Desk(["inventory": ["Back": 1]], open: [open])
            await desk.read(screen)
            let pick = await desk.ask("Bring the inventory back")
            #expect(pick?.action == .press(1) && pick?.mayBeElsewhere(on: screen, isMeant: false) == false)
        }
    }

    @Test func theLastWindowCanBeDescribedWithoutItsTitle() async {
        let last = Open(app: "Marsh", title: "Pier 7")
        let open = (1...4).map { Open(app: "Sheets", title: "Ledger \($0)") } + [last]
        let desk = Desk(["Also open: Marsh ... workshop": ["window: Pier 7": 1], "workshop": ["Back": 1]], open: open)
        await desk.read(Screen(version: 1, app: last.app, window: last.title, windowID: 8))
        await desk.read(files)
        let ask = Ask(request: 1, said: "Back to the workshop plan")
        let first = await desk.ask(ask)
        #expect(first?.mayBeElsewhere(on: files, isMeant: false) == true)
        var seek = ask
        seek.seeks = true
        let pick = await desk.ask(seek)
        #expect(pick?.action == .go(.window(last)), "\(pick?.action as Any)")
    }

    @Test func aNewSearchIsNoWayBackToSomethingOpen() async {
        let screen = Screen(version: 1, app: "Sail", window: "Charts", controls: [control(1, .tab, "Glider - Encyclopedia"), control(2, .tab, "Mail")])
        let desk = Desk(["Best thing here ... glider": ["web: glider article": 0.6, "here": 0.25], "glider": ["Glider - Encyclopedia [tab]": 0.7]], files: [])
        await desk.read(screen)
        for request in ["Take me back to the glider article", "Back to the glider article"] {
            let pick = await desk.ask(request) { $0.seeks = true }
            #expect(pick?.action == .press(1) && pick?.options.contains { $0.action.leaves } == false, "\(request) \(pick?.action as Any)")
        }
        // Nothing says that they have been there.
        let pick = await desk.ask("Look up a glider article") { $0.seeks = true }
        #expect(pick?.action.leaves == true || pick?.options.contains { $0.action.leaves } == true, "\(pick?.action as Any)")
    }

    @Test func aGoodGuessHereCannotSkipTheQuestionAboutOtherApps() async {
        let screen = Screen(version: 1, app: "Sail", window: "Charts", controls: [control(1, .button, "Harbor map")])
        let desk = Desk(["Best thing here ... harbor": ["open: Pier": 1], "harbor": ["Harbor map": 1]], apps: ["Pier"], files: [])
        await desk.read(screen)
        let pick = await desk.ask("Bring my harbor schedule back") { $0.seeks = true }
        #expect(pick?.action == .open(app: "Pier"), "\(pick?.action as Any)")
    }

    @Test func puttingTheCursorInABoxWritesNoneOfItsDescription() async {
        let screen = Screen(version: 1, controls: [control(1, .field, "Weight"), control(2, .field, "Width")], focus: 2)
        for request in ["Click in the weight box", "Place the cursor in the weight field", "Could you focus the weight box?", "The weight box, put the caret in there"] {
            let desk = Desk(["Which of their words": ["weight": 1], "weight": ["Weight [field]": 0.8, "Width [field]": 0.2]])
            await desk.read(screen)
            let pick = await desk.ask(request)
            #expect(pick?.action == .press(1) && isClose(pick?.sure, 0.8), "\(request) \(pick?.action as Any)")
            #expect(!desk.model.asked.contains { $0.text.contains("Which of their words") })
            await desk.read(changed(screen) { $0.focus = 1 })
            let there = await desk.ask(request)
            #expect(there?.action == .finished && there?.name == Page.allDone)
        }
    }

    @Test func certaintyAboutWritingNothingIsNotCertaintyAboutTheBox() async {
        let screen = Screen(version: 1, controls: [control(1, .field, "Weight"), control(2, .field, "Width")])
        let desk = Desk(["Which of their words": ["none of them": 1], "measurements": ["Weight [field]": 0.4, "Width [field]": 0.35, "nothing": 0.25]])
        await desk.read(screen)
        let pick = await desk.ask("let me check the measurements")
        #expect(pick?.action == .press(1) && pick?.isCertain(on: screen) == false)
    }

    @Test func theCursorCanBeOneOfTheWordsToWrite() async {
        let screen = Screen(version: 1, controls: [control(1, .field, "Caption")])
        let desk = Desk(["Which of their words": ["put the cursor in a circle": 1], "caption": ["Caption [field]": 1]])
        await desk.read(screen)
        let pick = await desk.ask("in the caption write put the cursor in a circle")
        #expect(pick?.action == .set(1, "put the cursor in a circle"), "\(pick?.action as Any)")
    }

    @Test func choosingAFieldAndGivingItsValueIsStillOneStep() async {
        let screen = Screen(version: 1, controls: [control(1, .field, "Caption")])
        for request in ["Click in the caption and type calm seas", "Focus the caption, then write calm seas", "Place the cursor in the caption and enter calm seas"] {
            let desk = Desk(["Which of their words": ["calm seas": 1], "caption": ["Caption [field]": 1]])
            await desk.read(screen)
            let pick = await desk.ask(request)
            #expect(pick?.action == .set(1, "calm seas"), "\(request) \(pick?.action as Any)")
        }
    }
}
