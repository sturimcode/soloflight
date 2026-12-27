import Core
import Dispatch
import Foundation
import Synchronization
import Testing
@testable import Picker

/// What the model says is told by each test. What the Picker makes of it is what these are about.
@Suite(.timeLimit(.minutes(1))) struct PickerTests {
    // MARK: windows

    func control(_ id: Int, _ kind: Control.Kind, _ name: String, _ value: String = "", _ change: (inout Control) -> Void = { _ in }) -> Control {
        var out = Control(id: id, kind: kind, name: name, value: value)
        change(&out)
        return out
    }
    func command(_ id: Int, _ menu: String, _ name: String, isGray: Bool = false) -> Control { control(id, .command, name) { ($0.under, $0.part, $0.isEnabled) = (menu, .menuBar, !isGray) } }

    /// It grays out what can't be used while nothing is selected.
    var files: Screen {
        var out = Screen(version: 1, app: "Files", bundle: "files", window: "Papers", windowID: 1, controls: [
            control(1, .button, "Back") { $0.part = .toolbar }, control(2, .row, "Trip") { $0.holds = true }, control(3, .row, "Budget.txt"), control(4, .row, "Invoice.pdf"),
        ], commands: [command(20, "File", "New Folder"), command(21, "File", "Rename", isGray: true), command(22, "File", "Archive", isGray: true), command(23, "Edit", "Copy", isGray: true)])
        out.hasFreshCommands = true
        return out
    }
    /// And this one never grays out anything.
    var mails: Screen {
        Screen(version: 1, app: "Post", bundle: "post", window: "Inbox", windowID: 2, controls: [control(1, .button, "Compose") { $0.part = .toolbar }, control(2, .row, "Lunch on Friday"), control(3, .row, "Concert tickets")],
               commands: [command(20, "Message", "Archive"), command(21, "Message", "Flag"), command(22, "Message", "Reply"), command(23, "Message", "Reply All")])
    }
    var photo: Screen {
        Screen(version: 1, app: "Photos", bundle: "photos", window: "Lake", windowID: 3, controls: [
            control(1, .button, "Zoom In") { $0.part = .toolbar }, control(2, .slider, "Brightness", "40"), control(3, .checkbox, "Grid", "off"), control(4, .button, "Share"), control(5, .tab, "Albums") { $0.isChosen = true },
        ], commands: [command(20, "View", "Zoom In"), command(21, "Image", "Rotate"), command(22, "Image", "Rotate Left"), command(23, "Image", "Crop", isGray: true), command(24, "Edit", "Undo", isGray: true), command(25, "Edit", "Select All")])
    }
    var note: Screen {
        var out = Screen(version: 1, app: "Notes", bundle: "notes", window: "Journey", windowID: 4, controls: [control(1, .field, "Note") { $0.isText = true }], commands: [
            command(20, "Format", "Bold"), command(21, "Edit > Find", "Find…"), command(22, "Edit > Find", "Find and Replace…"), command(23, "Edit > Find", "Find Next"), command(24, "Edit", "Select All"),
        ], focus: 1)
        out.text = "We fly to Oslo on Monday.\nBring a towel."
        return out
    }
    /// A box in front of a window.
    var box: Screen {
        let front = [control(5, .field, "Name", "Nora"), control(6, .button, "Save"), control(7, .button, "Cancel")].map { one in control(one.id, one.kind, one.name, one.value) { $0.part = .dialog } }
        var out = Screen(version: 1, app: "Letters", bundle: "letters", window: "Draft", windowID: 5, controls: front, dialog: "Save the letter?")
        out.behind = [control(8, .button, "Export")]
        return out
    }
    var shop: Screen {
        Screen(version: 1, app: "Shop", bundle: "shop", window: "Chairs", windowID: 6, controls: [
            control(1, .button, "Search"), control(2, .button, "Basket"), control(3, .link, "Returns") { $0.isSeen = false }, control(4, .link, "Delivery") { $0.isSeen = false },
        ])
    }
    /// The digits are 10 to 19, and the rest follows in this order.
    var calculator: Screen {
        let digits = (0...9).map { control(10 + $0, .button, String($0)) }
        let others = ["All Clear", "Percent", "Divide", "Multiply", "Subtract", "Add", "Equals", "Point"].enumerated().map { control(20 + $0.offset, .button, $0.element) }
        return Screen(version: 1, app: "Sums", bundle: "sums", window: "Sums", windowID: 7, controls: digits + others, commands: [command(40, "View", "Scientific")])
    }

    func isClose(_ a: Double?, _ b: Double) -> Bool { abs((a ?? -1) - b) < 0.005 }
    func changed(_ screen: Screen, _ change: (inout Screen) -> Void) -> Screen {
        var out = screen
        change(&out)
        return out
    }
    func choosing(_ id: Int, in screen: Screen) -> Screen { changed(screen) { new in for i in new.controls.indices where new.controls[i].kind == .row { new.controls[i].isChosen = new.controls[i].id == id } } }

    // MARK: what is added up

    /// "Archive", "Flag" and the mail itself all begin with selecting the mail.
    @Test func whatStartsWithTheSameStepIsAddedUp() async {
        let desk = Desk(["What has to be selected": ["Concert tickets": 1], "opened or played": ["something else": 1],
                         "deal with": ["Message > Archive": 0.35, "Message > Flag": 0.3, "Concert tickets": 0.2, "nothing": 0.15]])
        await desk.read(mails)
        let pick = await desk.ask("deal with the tickets")
        #expect(pick?.action == .press(3) && isClose(pick?.sure, 0.85) && pick?.goal?.name == "Message > Archive", "\(pick as Any)")
        #expect(pick?.options.first?.name == "Concert tickets" && isClose(pick?.options.first?.sure, 0.85) && desk.model.unknown.isEmpty)
    }

    /// As long as it isn't enough, the question should say what it is for.
    @Test func aQuestionNamesTheCommandAndNotOnlyTheThing() async {
        let desk = Desk(["What has to be selected": ["Concert tickets": 1], "opened or played": ["something else": 1],
                         "tickets": ["Concert tickets": 0.3, "Message > Archive": 0.2, "Message > Reply": 0.09, "Message > Reply All": 0.09, "Compose": 0.09, "just a question": 0.09, "key Return": 0.07, "key Escape": 0.07]])
        await desk.read(mails)
        let pick = await desk.ask("um the tickets")
        #expect(pick?.action == .press(3) && isClose(pick?.sure, 0.5) && pick?.goal?.name == "Message > Archive", "\(pick as Any)")
    }

    /// A new folder in there needs it open, and so does whoever wants to see it.
    @Test func itIsOpenedWhenEnoughOfThemNeedItOpen() async {
        for (command, action) in [("File > New Folder", Action.double(2)), ("File > Rename", .press(2))] {
            let desk = Desk(["Which folder": ["Trip": 1], "has to be selected": ["Trip": 1], "opened or played": ["opened or played": 1], "in trip": [command: 0.4, "Trip": 0.3, "nothing": 0.3]])
            await desk.read(files)
            let pick = await desk.ask("um in trip")
            #expect(pick?.action == action && isClose(pick?.sure, 0.7), "\(command): \(pick as Any)")
            #expect(desk.model.unknown.isEmpty)
        }
    }

    /// Whoever wants something done in a folder needs it open too.
    @Test func whatSpeaksForAFolderSpeaksForWhatHappensInThere() async {
        let desk = Desk(["Which folder": ["Trip": 1], "opened or played": ["something else": 0.7, "opened or played": 0.3], "in trip": ["Trip": 0.6, "File > New Folder": 0.3, "nothing": 0.1]])
        await desk.read(files)
        let pick = await desk.ask("um in trip")
        #expect(pick?.action == .double(2) && isClose(pick?.sure, 0.9), "\(pick as Any)")
    }

    @Test func twoWaysToTheSameAreOne() async {
        let desk = Desk(["closer": ["Zoom In": 0.3, "View > Zoom In": 0.4, "Share": 0.3]])
        await desk.read(photo)
        let pick = await desk.ask("get closer")
        #expect(pick?.action == .press(20) && isClose(pick?.sure, 0.7), "\(pick as Any)")
        // The file "Zoom In" isn't the command.
        let other = Desk(["closer": ["Zoom In": 0.3, "View > Zoom In": 0.4, "Share": 0.3], "opened or played": ["opened or played": 1], "has to be selected": ["nothing": 1]])
        await other.read(changed(photo) { $0.controls[0] = control(1, .row, "Zoom In") })
        #expect(isClose(await other.ask("get closer")?.sure, 0.4))
    }

    /// "Rotate" and "Rotate Left", and they said left. It has to be likely enough by itself.
    @Test func whatSaysMoreOfTheirWordsStandsForBoth() async {
        for (said, left, action, sure) in [("turn it to the left", 0.2, Action.press(22), 0.8), ("turn it to the left", 0.14, .press(21), 0.66), ("turn it", 0.2, .press(21), 0.6)] {
            let desk = Desk(["turn it": ["Image > Rotate": 0.8 - left, "Image > Rotate Left": left, "Share": 0.2]])
            await desk.read(photo)
            let pick = await desk.ask(said)
            #expect(pick?.action == action && isClose(pick?.sure, sure), "\(said) \(left): \(pick as Any)")
        }
    }

    /// In an empty text there is no place to ask about, but it comes with them all the same.
    @Test func aNewLineComesWithTheWords() async {
        let places: [(String?, Place?)] = [(note.text, Place(.end, isLine: true)), ("", nil)]
        for (text, place) in places {
            let desk = Desk(["Which of their words": ["milk": 1], "Where do these words go": ["on a new line at the end of the text": 1], "add milk": ["type": 0.5, "key Return": 0.3, "nothing": 0.2]])
            await desk.read(changed(note) { $0.text = text })
            let pick = await desk.ask("add milk on a new line") { $0.isTyped = true }
            #expect(pick?.action == .type("milk") && isClose(pick?.sure, 0.8) && pick?.place == place, "\(pick as Any)")
        }
    }

    // MARK: all done

    @Test func nothingLeftAndNothingAskedAreTheSame() async {
        let desk = Desk(["thanks": ["all done": 0.4, "nothing": 0.25, "Share": 0.35]])
        await desk.read(photo)
        let pick = await desk.ask("thanks for that") { $0.done = ["pressed \"Share\""] }
        #expect(pick?.action == .finished && isClose(pick?.sure, 0.65) && isClose(pick?.over, 0.65), "\(pick as Any)")
        // Before anything was done it can't be all done.
        #expect(await desk.ask("thanks for that")?.name == "Share")
    }

    /// Whoever still wants what has been done, or what isn't there any more, is all done.
    @Test func whatHasBeenDoneIsAllDone() async {
        let desk = Desk(["zoom": ["Zoom In": 0.4, "Old letter.txt": 0.2, "Share": 0.4]])
        await desk.read(photo)
        let pick = await desk.ask("zoom in") {
            $0.done = ["pressed \"Zoom In\""]
            ($0.over, $0.gone) = ([Step(id: 0, action: .press(1), control: photo.controls[0], name: "Zoom In")], ["Old letter.txt"])
        }
        #expect(pick?.action == .finished && isClose(pick?.sure, 0.6), "\(pick as Any)")
    }

    @Test func allDoneCountsForTheButtonOfABox() async {
        // The search has to go on until the button is known too, however sure the first answer is.
        for (save, action, sure) in [(0.17, Action.press(6), 0.97), (0.1, .finished, 0.8)] {
            let desk = Desk(["call it Nora": ["all done": 0.8, "Save": save, "nothing": 0.2 - save]])
            await desk.read(box)
            let pick = await desk.ask("call it Nora") { ($0.done, $0.confirm) = (["wrote \"Nora\" in \"Name\""], 6) }
            #expect(pick?.action == action && isClose(pick?.sure, sure), "\(save): \(pick as Any)")
        }
        // The model hardly thinks of it, and it only shows up on the way to another answer.
        let other = Desk(["call it Nora": ["all done": 0.8, "Save as Template": 0.17, "Save": 0.03]])
        await other.read(changed(box) { $0.controls.append(control(8, .button, "Save as Template") { $0.part = .dialog }) })
        #expect(await other.ask("call it Nora") { ($0.done, $0.confirm) = (["wrote \"Nora\" in \"Name\""], 6) }?.action == .finished)
        let desk = Desk(["call it Nora": ["all done": 0.8, "Save": 0.17, "Cancel": 0.03]])
        await desk.read(box)
        #expect(await desk.ask("call it Nora") { $0.done = ["wrote \"Nora\" in \"Name\""] }?.action == .finished)
    }

    @Test func allDoneCountsForEquals() async {
        let desk = Desk(["root": ["all done": 0.7, "Equals": 0.3]], writes: ["root": ("nothing", 0.9)])
        await desk.read(calculator)
        let pick = await desk.ask("the root of 16 plus 2") { ($0.done, $0.confirm) = (["pressed \"1\"", "pressed \"6\""], 26) }
        #expect(pick?.action == .press(26) && isClose(pick?.sure, 1), "\(pick as Any)")
    }

    // MARK: what isn't offered

    @Test func onlyWhatMakesSenseNowIsOffered() async {
        let desk = Desk(["take that": ["take back the last step": 0.7, "Share": 0.2, "Zoom In": 0.1], "the name": ["Name [field]": 0.7, "Save": 0.3], "bigger": ["Size [field]": 0.7, "View > Zoom In": 0.3], "Which of": ["none of them": 1]])
        await desk.read(photo)
        #expect(await desk.ask("take that away")?.action == .press(4))
        #expect(await desk.ask("take that away") { $0.canTakeBack = true }?.action == .takeBack)
        // They have just turned that one down.
        #expect(await desk.ask("take that away") { $0.besides = [Step(id: 1, action: .press(4), control: self.photo.controls[3], name: "Share")] }?.action == .press(1))
        // It is empty because there are several sizes, so a bit bigger is nothing to write in there.
        await desk.read(changed(photo) { $0.controls.append(control(9, .field, "Size") { $0.part = .toolbar }) })
        #expect(await desk.ask("make it bigger")?.action == .press(20))
        // This one has been filled in for them already.
        await desk.read(box)
        #expect(await desk.ask("the name")?.action == .press(5))
        #expect(await desk.ask("the name") { ($0.done, $0.filled) = (["wrote \"Nora\" in \"Name\""], [5]) }?.action == .press(6))
    }

    @Test func whatTheyChoseIsNotAskedAbout() async {
        let desk = Desk()
        await desk.read(photo)
        #expect(await desk.ask("that one") { $0.chosen = "Share" }?.action == .press(4) && desk.model.asked.isEmpty)
    }

    // MARK: what can't be used yet

    @Test func whatIsGrayNeedsSomethingElseFirst() async {
        let desk = Desk(["is gray, so it can't be used yet": ["Edit > Select All": 0.8, "Share": 0.2], "crop": ["Image > Crop": 0.9, "nothing": 0.1]])
        await desk.read(photo)
        let pick = await desk.ask("crop it")
        #expect(pick?.action == .press(25) && isClose(pick?.sure, 0.72) && pick?.goal?.name == "Image > Crop" && pick?.goal?.control?.isEnabled == false, "\(pick as Any)")
        // There is no way to it.
        let other = Desk(["is gray, so it can't be used yet": ["all done": 1], "crop": ["Image > Crop": 0.9, "nothing": 0.1]])
        await other.read(photo)
        let stuck = await other.ask("crop it")
        #expect(stuck?.action == .askWhich && isClose(stuck?.sure, 0.9) && stuck?.goal?.name == "Image > Crop", "\(stuck as Any)")
        // What can't be used either is no way.
        let gray = Desk(["is gray, so it can't be used yet": ["Stamp": 0.4, "Edit > Undo": 0.35, "Edit > Select All": 0.25], "crop": ["Image > Crop": 0.9, "nothing": 0.1]])
        await gray.read(changed(photo) { $0.controls.append(control(8, .button, "Stamp") { $0.isEnabled = false }) })
        let way = await gray.ask("crop it")
        #expect(way?.action == .press(25) && isClose(way?.sure, 0.9 * 0.25 / 0.6), "\(way as Any)")
    }

    @Test func nothingLeadsToAGrayUndo() async {
        let desk = Desk(["take": ["Edit > Undo": 0.9, "nothing": 0.1]])
        await desk.read(photo)
        let pick = await desk.ask("take that away again")
        #expect(pick?.action == .askWhich && pick?.goal?.name == "Edit > Undo" && desk.model.asked.count == 1, "\(pick as Any)")
    }

    /// The menus are only read once in a while.
    @Test func theAppIsAskedWhetherACommandCanBeUsedNow() async {
        let usable = Desk(["crop": ["Image > Crop": 0.9, "nothing": 0.1]], canUse: { $0 == 23 ? true : nil })
        await usable.read(photo)
        #expect(await usable.ask("crop it")?.action == .press(23) && usable.model.asked.count == 1)
        let gray = Desk(["is gray, so it can't be used yet": ["Edit > Select All": 1], "turn": ["Image > Rotate": 0.9, "nothing": 0.1]], canUse: { $0 == 21 ? false : nil })
        await gray.read(photo)
        let pick = await gray.ask("turn it")
        #expect(pick?.action == .press(25) && pick?.goal?.control?.isEnabled == false, "\(pick as Any)")
    }

    /// The request has just selected the budget for it. Whether it is for that isn't a question any more, and a doubt about it would count twice.
    @Test func whatACommandIsForIsOnlyAskedOnce() async {
        let desk = Desk(["What has to be selected": ["Budget.txt": 0.8, "nothing": 0.2], "file it": ["File > Archive": 0.7, "all done": 0.3]])
        await desk.read(changed(files) { ($0.controls[2].isChosen, $0.commands[2].isEnabled) = (true, true) })
        for (ready, sure) in [(nil, 0.56), (Action.press(23), 0.56), (.press(22), 0.7)] {
            let pick = await desk.ask("file it") { ($0.done, $0.ready) = (["pressed \"Budget.txt\""], ready) }
            #expect(pick?.action == .press(22) && abs((pick?.sure ?? 0) - sure) < 0.001, "\(pick as Any)")
        }
    }

    /// The Finder needs a moment after something has been selected until "Duplicate" isn't gray any more.
    @Test func rightAfterAStepGrayDoesNotMeanNo() async {
        let way: KeyValuePairs<String, KeyValuePairs<String, Double>> = ["is gray, so it can't be used yet": ["Edit > Select All": 1], "turn": ["Image > Rotate": 0.9, "nothing": 0.1]]
        for (isGrayFor, done, action) in [(3, ["pressed \"Harbor\""], Action.press(21)), (1000, ["pressed \"Harbor\""], .press(25)), (3, [], .press(25))] {
            let looks = Mutex(0)
            let desk = Desk(way, canUse: { id in id == 21 ? looks.withLock { $0 += 1; return $0 > isGrayFor } : nil })
            await desk.read(photo)
            #expect(await desk.ask("turn it") { $0.done = done }?.action == action, "\(isGrayFor) \(done)")
        }
    }

    @Test func whatIsBehindABoxNeedsTheBoxClosed() async {
        let desk = Desk(["is behind what is in front": ["Cancel": 1], "export": ["Export": 0.9, "nothing": 0.1]])
        await desk.read(box)
        let pick = await desk.ask("export it")
        #expect(pick?.action == .press(7) && isClose(pick?.sure, 0.9) && pick?.goal?.name == "Export", "\(pick as Any)")
    }

    @Test func whatIsSelectedAlreadyMayBeAll() async {
        let desk = Desk(["is selected already": ["all done": 0.8, "Share": 0.2], "albums": ["Albums [tab]": 0.9, "nothing": 0.1]])
        await desk.read(photo)
        let pick = await desk.ask("show my albums")
        #expect(pick?.action == .finished && isClose(pick?.sure, 0.72) && pick?.goal == nil, "\(pick as Any)")
    }

    /// A file that was selected all along, and they have said what else to do with it. So it isn't all done.
    @Test func aSelectedFileIsOpenedOrSomethingElseIsLeftToDo() async {
        let there = choosing(3, in: files)
        let desk = Desk(["opened or played": ["opened or played": 1], "open": ["Budget.txt": 0.9, "nothing": 0.1]])
        await desk.read(there)
        #expect(await desk.ask("open the budget")?.action == .double(3))
        let more = Desk(["opened or played": ["something else": 1], "is selected already": ["all done": 0.6, "Back": 0.4], "print": ["Budget.txt": 0.9, "nothing": 0.1]])
        await more.read(there)
        #expect(await more.ask("print the budget for Nora")?.action == .press(1))
        #expect(await more.ask("print the budget")?.action == .finished)
    }

    /// Rename is still gray although a file is selected, so it may be the other one after all. What spoke for that before still counts.
    @Test func whatIsGrayMayNeedAnotherFile() async {
        let desk = Desk(["is gray, so it can't be used yet": ["Invoice.pdf": 1], "has to be selected": ["Budget.txt": 0.6, "Invoice.pdf": 0.4], "rename": ["File > Rename": 0.9, "nothing": 0.1]])
        await desk.read(choosing(3, in: files))
        let pick = await desk.ask("rename the invoice")
        #expect(pick?.action == .press(4) && isClose(pick?.sure, 0.9) && pick?.goal?.name == "File > Rename", "\(pick as Any)")
    }

    // MARK: what a command is for

    @Test func whatACommandIsForComesFirst() async {
        let desk = Desk(["has to be selected": ["Concert tickets": 0.65, "Lunch on Friday": 0.35], "archive": ["Message > Archive": 0.9, "nothing": 0.1]])
        await desk.read(mails)
        let pick = await desk.ask("archive the tickets")
        #expect(pick?.action == .press(3) && isClose(pick?.sure, 0.585) && pick?.goal?.name == "Message > Archive" && pick?.options.map(\.name) == ["Concert tickets", "Lunch on Friday"], "\(pick as Any)")
        // It is selected by now.
        await desk.read(choosing(3, in: mails))
        #expect(await desk.ask("archive the tickets")?.action == .press(20))
        // Another one is selected, and that isn't the one.
        await desk.read(choosing(2, in: mails))
        #expect(await desk.ask("archive the tickets")?.action == .press(3))
    }

    @Test func aCommandCanBeForNothing() async {
        let desk = Desk(["has to be selected": ["nothing": 0.65, "Concert tickets": 0.35], "all": ["Message > Archive": 0.9, "nothing": 0.1]])
        await desk.read(mails)
        let pick = await desk.ask("archive them all")
        #expect(pick?.action == .press(20) && isClose(pick?.sure, 0.585) && pick?.options.map(\.name) == ["Message > Archive", "Concert tickets"], "\(pick as Any)")
    }

    /// A line and a sentence can be the same words. What is said behind their beginning makes no difference.
    @Test func oneSentenceGoesByMoreThanOneName() async {
        let desk = Desk(["has to be selected": ["the line \"We fly to Oslo on Monday.\"": 0.45, "the sentence \"We fly to Oslo on Mon\"": 0.45, "nothing": 0.1], "bold": ["Format > Bold": 1]])
        await desk.read(note)
        let pick = await desk.ask("make the first bit bold")
        #expect(pick?.action == .select("We fly to Oslo on Monday") && isClose(pick?.sure, 0.9) && pick?.goal?.name == "Format > Bold", "\(pick as Any)")

        // Nobody says the comma at the end of a line, and nobody could answer "Dear Sofia or Dear Sofia,?".
        let letter = changed(note) { $0.text = "Dear Sofia,\n\nThe lake is still. See you soon.\n\nBest wishes,\nMilo" }
        for (said, words) in [("make dear sofia bold", "Dear Sofia"), ("best wishes should be bold", "Best wishes")] {
            let desk = Desk(["has to be selected": ["the words \"\(words)\"": 0.48, "the line \"\(words),\"": 0.47, "nothing": 0.05], "bold": ["Format > Bold": 1]])
            await desk.read(letter)
            let pick = await desk.ask(said)
            #expect(pick?.action == .select(words) && isClose(pick?.sure, 0.95) && pick?.goal?.name == "Format > Bold" && desk.model.unknown.isEmpty, "\(pick as Any)")
        }
    }

    @Test func askingForWordsGoesStraightToWhichOnes() async {
        let draft = changed(note) { $0.text = "Carry a lantern.\nKeep the trail clear." }
        for request in ["Highlight the line with the lantern", "Mark the sentence about a lantern", "Could you please select the bit about the lantern?"] {
            let desk = Desk(["has to be selected": ["the sentence \"Carry a lantern.\"": 0.9, "nothing": 0.1], "lantern": ["just a question": 1]])
            await desk.read(draft)
            let pick = await desk.ask(request)
            #expect(pick?.action == .select("Carry a lantern") && pick?.goal == nil && isClose(pick?.sure, 0.9), "\(request) \(pick as Any)")
            #expect(desk.model.asked.count == 1 && desk.model.asked.first?.text.contains("has to be selected") == true)
        }
    }

    @Test func aSelectionMayBeAboutSomethingOutsideTheText() async {
        let draft = changed(note) { $0.controls.append(control(9, .tab, "Amber")) }
        for request in ["Select Amber", "Mark this with the warm color", "Highlight it in the warm color"] {
            let desk = Desk(["has to be selected": ["nothing": 1], "Amber": ["Amber [tab]": 1], "warm": ["Amber [tab]": 1]])
            await desk.read(draft)
            let pick = await desk.ask(request)
            #expect(pick?.action == .press(9), "\(request) \(pick as Any)")
            #expect(desk.model.asked.count == (request == "Select Amber" ? 1 : 2))
        }
    }

    /// To select it can be all they want, and "Select All" is only one way to say so.
    @Test func howMuchOfATextIsTheNextQuestion() async {
        let words = "the sentence \"Bring a towel.\""
        for name in ["only select some of the text", "Edit > Select All"] {
            let desk = Desk(["has to be selected": [words: 1], "towel": [name: 0.9, "nothing": 0.1]])
            await desk.read(note)
            let pick = await desk.ask("just the bit about the towel")
            #expect(pick?.action == .select("Bring a towel") && isClose(pick?.sure, 0.9) && pick?.goal == nil, "\(pick as Any)")
            await desk.read(changed(note) { $0.selected = "Bring a towel" })
            let already = await desk.ask("just the bit about the towel")
            #expect(already?.action == .finished)
        }
    }

    /// "Something else done with it" and a command that does something with it are one wish.
    @Test func whatSpeaksForAThingSpeaksForWhatIsDoneWithIt() async {
        let says: KeyValuePairs<String, KeyValuePairs<String, Double>> = ["opened or played": ["something else": 1], "has to be selected": ["Lunch on Friday": 1], "tickets": ["Concert tickets": 0.6, "Archive": 0.3, "Compose": 0.1]]
        let button = control(9, .button, "Archive") { ($0.isInRow, $0.box) = (true, Box(x: 90, y: 20, width: 9, height: 9)) }
        let desk = Desk(says)
        await desk.read(changed(mails) { new in
            for i in 1...2 { new.controls[i].box = Box(x: 0, y: Double(i) * 10, width: 100, height: 10) }
            new.controls[2].box.height = 20
            new.controls.append(button)
        })
        let pick = await desk.ask("the tickets are done")
        #expect(pick?.action == .press(9) && isClose(pick?.sure, 0.9), "\(pick as Any)")
        // There are two things to do with it.
        let two = Desk(["opened or played": ["something else": 1], "tickets": ["Concert tickets": 0.6, "Archive": 0.24, "Flag": 0.16]])
        await two.read(changed(mails) { new in
            new.controls[2].box = Box(x: 0, y: 20, width: 100, height: 20)
            new.controls += [button, control(8, .button, "Flag") { ($0.isInRow, $0.box) = (true, button.box) }]
            new.commands = []
        })
        #expect(isClose(await two.ask("the tickets are done")?.sure, 0.6 * 0.6 + 0.24))
        // A button that is about another mail isn't.
        let other = Desk(says)
        await other.read(changed(mails) { new in
            for i in 1...2 { new.controls[i].box = Box(x: 0, y: Double(i) * 10, width: 100, height: 10) }
            new.controls.append(button)
            new.controls[1].box = Box(x: 0, y: 15, width: 100, height: 20)
        })
        #expect(await other.ask("the tickets are done")?.action == .press(3))
    }

    /// Hardly anybody says more than the beginning of a long name. Another one may begin like that and go on.
    @Test func aThingGoesByItsBeginning() async {
        let desk = Desk(["opened or played": ["opened or played": 1], "boats": ["Boats, Nora, Wednesday": 0.7, "Boats for rent, Theo": 0.3]])
        await desk.read(changed(mails) { ($0.controls[1].name, $0.controls[2].name) = ("Boats, Nora, Tuesday", "Boats for rent, Theo") })
        let pick = await desk.ask("the boats")
        #expect(pick?.action == .double(2) && isClose(pick?.sure, 0.7), "\(pick as Any)")
    }

    // MARK: where a command happens

    /// It can be used while nothing is selected, so it works in the folder that is open.
    @Test func aCommandThatNeedsNothingHappensInAFolder() async {
        let desk = Desk(["Which folder is that for? Right now Papers is open.": ["Trip": 0.9, "Papers": 0.1], "folder": ["File > New Folder": 0.9, "nothing": 0.1]])
        await desk.read(files)
        let pick = await desk.ask("a new folder in trip")
        #expect(pick?.action == .double(2) && isClose(pick?.sure, 0.81) && pick?.goal?.name == "File > New Folder", "\(pick as Any)")
        #expect(desk.log.compactMap(\.command) == ["File > New Folder"])
        // They haven't named one, so there is nothing to ask.
        let count = desk.model.asked.count
        #expect(await desk.ask("a new folder")?.action == .press(20) && desk.model.asked.count == count + 1)
        #expect(desk.model.unknown.isEmpty)
    }

    /// Lists beside one that is open, or chats.
    func lists(_ names: [String], open: Int, _ others: [Control], commands: [Control] = [], focus: Int? = nil) -> Screen {
        let rows = names.enumerated().map { i, name in control(i + 1, .row, name) { ($0.part, $0.isChosen) = (.sidebar, i == open) } }
        return Screen(version: 1, app: "Lists", bundle: "lists", window: names[open], windowID: 8, controls: rows + others, commands: commands, focus: focus)
    }

    /// What is put on a list goes on the one that is open. When they have named another one, that one comes first.
    @Test func whatHappensInAListNeedsThatList() async {
        let errands = lists(["Errands", "Groceries", "House"], open: 0, [control(9, .button, "New Reminder") { $0.part = .toolbar }])
        let desk = Desk(["Which one is that for? Right now Errands is open.": ["Groceries": 0.9, "Errands": 0.1], "groceries": ["New Reminder": 0.9, "nothing": 0.1], "soap": ["New Reminder": 0.9, "nothing": 0.1]])
        await desk.read(errands)
        let pick = await desk.ask("put dish soap on the groceries")
        #expect(pick?.action == .press(2) && isClose(pick?.sure, 0.81) && pick?.goal?.name == "New Reminder" && pick?.options.map(\.action) == [.press(2)], "\(pick as Any)")
        // They haven't named one, so there is nothing to ask.
        let count = desk.model.asked.count
        #expect(await desk.ask("put dish soap on it")?.action == .press(9) && !desk.model.asked[count...].contains { $0.text.contains("Which one") })

        // The word was meant in another way, so it stays where it is, only less sure.
        let stays = Desk(["Which one is that for?": ["Errands": 0.8, "House": 0.2], "house": ["New Reminder": 1]])
        await stays.read(errands)
        let here = await stays.ask("remind me to clean the house")
        #expect(here?.action == .press(9) && isClose(here?.sure, 0.8), "\(here as Any)")
        #expect(desk.model.unknown.isEmpty && stays.model.unknown.isEmpty)
    }

    /// "Photos" is a favorite at the side and also a folder right here, and "Red" is a color. What a command is for comes before where that is.
    @Test func whatACommandIsForComesBeforeWhere() async {
        let side = ["Photos", "Red", "Desktop"].enumerated().map { i, name in control(i + 1, .row, name) { $0.part = .sidebar } }
        let trip = Screen(version: 1, app: "Finder", bundle: "finder", window: "Trip", windowID: 8, controls: side + [control(11, .row, "Photos, Folder"), control(12, .row, "Tickets.pdf")],
                          commands: [command(20, "File", "Compress"), command(21, "File", "Tags…"), command(22, "File", "New Folder")])
        let thing = "What has to be selected for that?", place = "Which one is that for? Right now Trip is open."
        let desk = Desk([place: ["Photos": 0.8, "Trip": 0.2], thing + " Right now it is nothing.": ["Photos, Folder": 0.9, "nothing": 0.1], "photos": ["File > Compress": 0.9, "nothing": 0.1]])
        await desk.read(trip)
        let zip = await desk.ask("zip the photos")
        #expect(zip?.action == .press(11) && isClose(zip?.sure, 0.81) && !desk.model.asked.contains { $0.text.contains("Which one is that for?") }, "\(zip as Any)")

        // It isn't for anything in here, so now it matters where. How sure that is counts as well.
        let new = Desk([place: ["Photos": 0.8, "Trip": 0.2], thing: ["nothing": 0.9, "Tickets.pdf": 0.1], "photos": ["File > New Folder": 1]])
        await new.read(trip)
        let folder = await new.ask("a new folder in the photos")
        #expect(folder?.action == .press(1) && isClose(folder?.sure, 0.72) && folder?.goal?.action == .press(22) && isClose(folder?.goal?.sure, 0.9), "\(folder as Any)")

        // And when it is for the open one, that share counts too.
        let here = Desk([place: ["Photos": 0.2, "Trip": 0.8], thing: ["nothing": 0.9, "Tickets.pdf": 0.1], "photos": ["File > New Folder": 1]])
        await here.read(trip)
        let stays = await here.ask("a new folder for the photos")
        #expect(stays?.action == .press(22) && isClose(stays?.sure, 0.72), "\(stays as Any)")
        #expect(desk.model.unknown.isEmpty && new.model.unknown.isEmpty && here.model.unknown.isEmpty, "\(desk.model.unknown) \(new.model.unknown) \(here.model.unknown)")
    }

    /// A message goes to the one whose chat is open. What is in the message says nothing about that.
    @Test func whatIsWrittenInAChatNeedsThatChat() async {
        let chats = lists(["Theo B.", "Olu A.", "June"], open: 0, [control(9, .field, "Message")], focus: 9)
        let desk = Desk(["Which one is that for? Right now Theo B. is open.": ["Olu A.": 0.9, "Theo B.": 0.1], "olu": ["Message [field]": 0.9, "nothing": 0.1], "june": ["Message [field]": 1]], writes: ["tell olu": ("The file came through", 1)])
        await desk.read(chats)
        let pick = await desk.ask("tell olu the file came through")
        #expect(pick?.action == .press(2) && isClose(pick?.sure, 0.81), "\(pick as Any)")
        #expect(desk.model.unknown.isEmpty, "\(desk.model.unknown)")
    }

    /// Nobody writes "if she can bring the salad" to the one who is meant by that.
    @Test func aMessageSaysYouToWhoeverGetsIt() async {
        let chat = changed(photo) { ($0.app, $0.window) = ("Messages", "June"); $0.controls = [control(9, .field, "Message"), control(10, .field, "Search") { $0.isSearch = true }] }
        let said = "ask her if she can bring the salad", words = "Which of their words go there?"
        let desk = Desk(["salad": ["Message [field]": 1], "look": ["Search [field]": 1], "Friday": ["Message [field]": 1], words: ["see you on Friday": 1]], writes: ["salad": ("Can you bring the salad?", 0.9), "Friday": ("I'll see you on Friday", 0.9)])
        await desk.read(chat)
        #expect(await desk.ask(said)?.action == .set(9, "Can you bring the salad?") && !desk.model.asked.contains { $0.text.contains(words) })
        // What they dictate stays as it is.
        #expect(await desk.ask("write see you on Friday")?.action == .set(9, "see you on Friday") && desk.model.unknown.isEmpty, "\(desk.model.unknown)")

        // It may only turn around what they have said. Otherwise it is their own words after all.
        for new in ["Can you bring the salad on Sunday?", "Ask her if she can bring the salad", ""] {
            let other = Desk(["salad": ["Message [field]": 1], words: ["if she can bring the salad": 1]], writes: ["salad": (new, 0.9)])
            await other.read(chat)
            #expect(await other.ask(said)?.action == .set(9, "if she can bring the salad") && other.model.unknown.isEmpty, "\(new): \(other.model.unknown)")
        }
        // And nothing is looked up in other words.
        let search = Desk(["salad": ["Search [field]": 1], words: ["salad": 1]])
        await search.read(chat)
        #expect(await search.ask("ask it for a salad")?.action == .set(10, "salad") && search.model.unknown.isEmpty, "\(search.model.unknown)")
    }

    /// She has been asked for the salad already. What they want now is in the request that the model has put in full, and not in the words of both.
    @Test func whatLeansOnTheLastMessageIsANewOne() async {
        let chat = changed(photo) { ($0.app, $0.window) = ("Messages", "June"); $0.controls = [control(9, .field, "Message")] }
        let desk = Desk(["bread": ["Message [field]": 1]], writes: ["Say what they want now": ("ask June if she can bring the bread", 1), "salad": ("Can you bring the salad?", 1), "bread": ("Can you bring the bread?", 1)])
        await desk.read(chat)
        let pick = await desk.ask("and the bread") { $0.leansOn = Earlier(said: "ask June if she can bring the salad", did: "wrote \"Can you bring the salad?\" in \"Message\", pressed \"Send\"") }
        #expect(pick?.action == .set(9, "Can you bring the bread?") && desk.model.unknown.isEmpty, "\(pick as Any) \(desk.model.asked)")

        // And when they go on with something else, nobody is told the same once more, least of all on a list.
        let list = Desk(["Which of their words go there?": ["milk": 1], "milk": ["New item [field]": 1]], writes: ["Say what they want now": ("add milk to the list", 1), "late": ("I'm late", 1)])
        await list.read(changed(photo) { ($0.app, $0.window) = ("Lists", "Groceries"); $0.controls = [control(9, .field, "New item")] })
        let item = await list.ask("and add milk to the list") { $0.leansOn = Earlier(said: "tell June I'm late", did: "wrote \"I'm late\" in \"Message\", pressed \"Send\"") }
        #expect(item?.action == .set(9, "milk") && list.model.unknown.isEmpty, "\(item as Any) \(list.model.unknown)")
    }

    /// "At the end" says where it goes. Whoever writes the message for them takes that for a part of it.
    @Test func whereTheWordsGoIsNoPartOfThem() async {
        let letter = changed(note) { $0.controls[0].value = "Dear Sam, I would love to come."; ($0.text, $0.cursor) = ("Dear Sam, I would love to come.", 31..<31) }
        let words = "Which of their words go there?", place = "Where do these words go?"
        let desk = Desk([words: ["I'll bring dessert": 0.8, "I'll bring dessert at the end": 0.1], place: ["at the end of the text": 0.9], "dessert": ["type": 1], "dog": ["type": 1]],
                        writes: ["dessert": ("I'll bring dessert at the end", 0.9), "dog": ("You can bring the dog", 0.9)])
        await desk.read(letter)
        let pick = await desk.ask("add that I'll bring dessert at the end")
        #expect(pick?.action == .type("I'll bring dessert") && pick?.place == Place(.end), "\(pick as Any)")
        // What they said in other words is what goes in, wherever that is.
        let turned = await desk.ask("tell him he can bring the dog")
        #expect(turned?.action == .type("You can bring the dog") && desk.model.unknown.isEmpty, "\(turned as Any) \(desk.model.unknown)")
    }

    /// They have gone on talking after the first half was written. That stands there already.
    @Test func theSecondHalfOfAMessageGoesBehindTheFirst() async {
        let chat = changed(photo) { ($0.app, $0.window, $0.focus, $0.text, $0.cursor) = ("Messages", "June", 9, "I'm late", 8..<8); $0.controls = [control(9, .field, "Message", "I'm late") { $0.isText = true }] }
        let desk = Desk(["Left:": [" nothing": 0.02], "Where do these words go?": ["at the cursor": 1], "cake": ["Message [field]": 1, "type": 0]],
                        writes: ["Left:": (" tell June I'm bringing cake", 1), "I'm late and I'm bringing cake": ("I'm late and I'm bringing cake", 1)])
        await desk.read(chat)
        let pick = await desk.ask("tell June I'm late and I'm bringing cake") { ($0.done, $0.wrote) = (["wrote \"I'm late\" in \"Message\""], ["I'm late"]) }
        let words: String? = switch pick?.action { case .type(let words), .set(_, let words): words; default: nil }
        #expect(words == "and I'm bringing cake" && desk.model.unknown.isEmpty, "\(pick as Any) \(desk.model.unknown)")

        // What was sent to June is gone from there, so Theo gets all of his.
        let sent = Desk(["cake": ["Message [field]": 1]], writes: ["cake": ("I'm late and I'm bringing cake", 1)])
        await sent.read(changed(chat) { ($0.window, $0.text, $0.cursor) = ("Theo", "", 0..<0); $0.controls[0].value = "" })
        let next = await sent.ask("tell Theo I'm late and I'm bringing cake") { ($0.done, $0.wrote) = (["wrote \"I'm late\" in \"Message\"", "pressed \"Send\""], ["I'm late"]) }
        let whole: String? = switch next?.action { case .type(let words), .set(_, let words): words; default: nil }
        #expect(whole == "I'm late and I'm bringing cake", "\(next as Any) \(sent.model.unknown)")
    }

    /// Somebody who types writes the way they want to have it.
    @Test func typedWordsStayAsTheyAre() async {
        let chat = changed(photo) { ($0.app, $0.window) = ("Messages", "June"); $0.controls = [control(9, .field, "Message")] }
        for new in ["See you 5 ish", "See you @ 5-ish"] {
            let desk = Desk(["Which of their words go there?": ["see you @ 5-ish": 1], "see you": ["Message [field]": 1]], writes: ["see you": (new, 1)])
            await desk.read(chat)
            #expect(await desk.ask("write see you @ 5-ish") { $0.isTyped = true }?.action == .set(9, "see you @ 5-ish") && desk.model.unknown.isEmpty, "\(new) \(desk.model.unknown)")
        }
    }

    /// The model tells what is left in its own words, and it may leave some out. The message is made of what they really said.
    @Test func aMessageBehindADoorIsWholeToo() async {
        let chat = changed(photo) { ($0.app, $0.window) = ("Safari", "Theo | Fernwork"); $0.controls = [control(9, .field, "Message")] }
        let said = "open my Fernwork and tell Theo that Wednesday at three works for me"
        let desk = Desk(["Left:": [" nothing": 0.02], "write to Theo": ["Message [field]": 1]], writes: ["Left:": (" write to Theo that Wednesday works", 1), said: ("Wednesday at three works for me", 1)])
        await desk.read(chat)
        let pick = await desk.ask(said) { ($0.done, $0.ways) = (["opened \"Fernwork\""], [.go(.window(Open(app: "Safari", title: "Fernwork")))]) }
        #expect(pick?.action == .set(9, "Wednesday at three works for me") && desk.model.unknown.isEmpty, "\(pick as Any) \(desk.model.unknown)")
    }

    /// What stands in the toolbar shows it too. The model knows these with the kind of thing they are.
    @Test func whatStandsInTheToolbarCanNeedNothingToo() async {
        for (kind, name) in [(Control.Kind.menu, "Group [pop-up]"), (.checkbox, "Group [switch]"), (.button, "Group")] {
            let desk = Desk(["group": [name: 1], "On or off": ["on": 1]])
            await desk.read(changed(files) { $0.controls.append(control(9, kind, "Group") { $0.part = .toolbar }) })
            #expect(await desk.ask("group them")?.action.control == 9 && desk.model.unknown.isEmpty, "\(name): \(desk.model.asked)")
        }
    }

    /// What the menus say is only worth something when they are as new as the window, nothing is selected, and Copy agrees.
    @Test func itOnlyLearnsWhatNeedsNothingFromTheRightMoments() async {
        for (name, screen) in [("old menus", changed(files) { $0.hasFreshCommands = false }), ("a selection", choosing(3, in: files)), ("Copy can be used", changed(files) { $0.commands[3].isEnabled = true })] {
            let desk = Desk(["Which folder": ["Trip": 1], "has to be selected": ["Papers": 1, "Budget.txt": 0], "folder": ["File > New Folder": 1]])
            await desk.read(screen)
            await desk.ask("a new folder in trip")
            #expect(desk.model.asked.last?.text.hasPrefix("What has to be selected") ?? false, "\(name): \(desk.model.asked)")
        }
    }

    @Test func whatNeedsNothingIsKnownForOneAppAndTheLastTimeCounts() async {
        let desk = Desk(["Which folder": ["Trip": 1], "has to be selected": ["Papers": 1], "folder": ["File > New Folder": 1]])
        await desk.read(files)
        // Another app with the same names. Its menus say nothing about this yet.
        await desk.read(changed(files) { ($0.app, $0.bundle, $0.windowID, $0.hasFreshCommands) = ("Drawers", "drawers", 9, false) })
        await desk.ask("a new folder in trip")
        #expect(desk.log.compactMap(\.command).isEmpty)
        await desk.read(files)
        await desk.ask("a new folder in trip")
        #expect(desk.log.compactMap(\.command) == ["File > New Folder"])
        // By now it can't be used without a selection any more.
        await desk.read(changed(files) { $0.commands[0].isEnabled = false })
        await desk.read(changed(files) { $0.hasFreshCommands = false })
        await desk.ask("a new folder in trip")
        #expect(desk.log.compactMap(\.command) == ["File > New Folder"])
    }

    /// The app hasn't shown yet what the command needs. The model says nothing, and they have named a folder.
    @Test func withoutKnowingTheModelSaysWhetherItNeedsNothing() async {
        let desk = Desk(["Which folder": ["Trip": 0.9, "Papers": 0.1], "has to be selected": ["nothing": 0.9, "Trip": 0.1], "folder": ["File > New Folder": 1]])
        await desk.read(changed(files) { $0.hasFreshCommands = false })
        let pick = await desk.ask("a new folder in trip")
        #expect(pick?.action == .double(2) && isClose(pick?.sure, 0.81), "\(pick as Any)")
    }

    /// But here it has shown that. The folder they name is what the command is for, so it must not be opened.
    @Test func whatNeedsASelectionDoesNotHappenInAFolder() async {
        let says: KeyValuePairs<String, KeyValuePairs<String, Double>> = ["Which folder": ["Trip": 1], "has to be selected": ["nothing": 0.6, "Trip": 0.4], "is gray, so": ["Trip": 1], "rename": ["File > Rename": 1]]
        let desk = Desk(says)
        await desk.read(files)
        #expect(await desk.ask("rename trip")?.action == .press(2))
        // Now something else is selected, so it can be used, but before that it was gray.
        await desk.read(changed(choosing(3, in: files)) { for i in $0.commands.indices { $0.commands[i].isEnabled = true } })
        let pick = await desk.ask("rename trip")
        #expect(pick?.action == .press(21) && !desk.model.asked.contains { $0.text.contains("Which folder") }, "\(pick as Any)")
    }

    // MARK: what is out of sight

    /// The window and the question are there at once, so nothing has been read ahead.
    @Test func whatIsOutOfSightIsOnlyReadWithoutAGoodAnswer() async {
        let says: KeyValuePairs<String, KeyValuePairs<String, Double>> = ["Further away ... send it back": ["Returns": 0.9, "Basket": 0.1], "send it back": ["Basket": 0.45, "Search": 0.4, "nothing": 0.15], "basket": ["Basket": 0.6, "Search": 0.4]]
        let desk = Desk(says)
        #expect(await desk.ask("send it back", on: shop)?.action == .press(3))
        #expect(desk.model.asked.map(\.on) == [Picker.Part.now.rawValue, Picker.Part.nowFurther.rawValue])
        let sure = Desk(says)
        #expect(await sure.ask("my basket", on: shop)?.action == .press(2))
        #expect(sure.model.asked.map(\.on) == [Picker.Part.now.rawValue])
        // Once it has been read, it counts from the start.
        await sure.ask("send it back")
        #expect(sure.model.asked.map(\.on) == [Picker.Part.now.rawValue, Picker.Part.nowFurther.rawValue])
    }

    /// It is known by then that what can be seen gives no good answer.
    @Test func nobodyIsAskedAboutTheVisiblePartTwice() async {
        let desk = Desk(["Further away ... send it back": ["Returns": 1], "send it back": ["Basket": 0.45, "Search": 0.4, "nothing": 0.15]])
        let later = changed(shop) { $0.controls.append(control(5, .link, "Careers") { $0.isSeen = false }) }
        desk.model.meanwhile = { [model = desk.model, picker = desk.picker] text in
            guard text.contains("Further away") else { return }
            model.meanwhile = nil
            picker.read(later)
            picker.ask(Ask(request: 9, said: "send it back", look: 1))
        }
        #expect(await desk.ask("send it back", on: shop) { $0.request = 9 }?.ask.look == 1)
        #expect(desk.model.asked.map(\.on) == [Picker.Part.now.rawValue, Picker.Part.nowFurther.rawValue])
    }

    /// While a page is loading, the same question comes again and again. What the first window gave no good answer to says nothing about the next one, so what
    /// can be seen there comes first again. That goes for a question that was stopped as well.
    @Test func whatGaveNoGoodAnswerIsOnlyKnownForThatWindow() async {
        let later = changed(shop) { ($0.windowID, $0.controls) = (9, [control(6, .button, "Basket"), control(7, .button, "Table"), control(8, .link, "Imprint") { $0.isSeen = false }]) }
        for (count, on) in [(1, [Picker.Part.now, .now]), (2, [.now, .nowFurther, .now])] {
            let desk = Desk(["Table ... basket": ["Basket": 1], "basket": ["Basket": 0.45, "Search": 0.4, "nothing": 0.15]])
            var left = count
            desk.model.meanwhile = { [picker = desk.picker] text in
                guard text.contains("They say") else { return }
                left -= 1
                guard left == 0 else { return }
                picker.read(later)
                picker.ask(Ask(request: 9, said: "my basket", look: 1))
            }
            #expect(await desk.ask("my basket", on: shop) { $0.request = 9 }?.action == .press(6))
            #expect(desk.model.asked.map(\.on) == on.map(\.rawValue), "\(desk.model.asked)")
        }
    }

    /// "Go back to the letter" on a long page: reading the rest of that page would only take time, because nothing on it is called that, and a window is.
    @Test func whatIsInAnotherWindowIsNotReadForFirst() async {
        let letter = Open(app: "TextEdit", title: "Letter to Theo.rtf"), (now, further, aside) = (Picker.Part.now.rawValue, Picker.Part.nowFurther.rawValue, Pretend.aside)
        func asked(_ said: String, _ place: String, _ open: [Open], seeks: Bool) async -> (pick: Pick?, on: [Int]) {
            let desk = Desk(["is a": ["person": 1], "Best thing here ... \(said)": [place: 1], "Further away ... \(said)": ["Returns": 1], said: ["Basket": 0.4, "Search": 0.35, "nothing": 0.25]], open: open)
            let pick = await desk.ask(said, on: shop) { $0.seeks = seeks }
            return (pick, desk.model.asked.map(\.on).reduce(into: []) { if $0.last != $1 { $0.append($1) } })
        }
        // Only one is called that, so there is nothing to ask the model.
        let only = await asked("go back to the letter", "here", [letter, Open(app: "Safari", title: "Tides")], seeks: false)
        #expect(only.pick?.action == .go(.window(letter)) && only.pick?.sure == 1 && only.on.isEmpty, "\(only)")
        let ledger = Open(app: "Brambleleaf", title: "Freight ledger")
        for words in ["hop to the freight ledger", "bring the freight ledger back up", "pull the freight ledger forward"] {
            let exact = await asked(words, "here", [ledger], seeks: false)
            #expect(exact.pick?.action == .go(.window(ledger)) && exact.on.isEmpty)
        }
        let similar = await asked("jump to ledges", "here", [ledger], seeks: false)
        #expect(!similar.on.isEmpty)
        let letters = [letter, Open(app: "TextEdit", title: "Letter to Dale.rtf")]
        for (said, open) in [("go back to the letter", letters), ("open my Larkspur", [])] {
            let first = await asked(said, "here", open, seeks: false), here = await asked(said, "here", open, seeks: true)
            #expect(first.pick?.namesNothingHere == true && first.on == [now], "\(said): \(first.on)")
            // It is here after all, so then the rest counts as well.
            #expect(here.pick?.action == .press(3) && here.on == [now, aside, further], "\(said): \(here.on)")
        }
        let there = await asked("go back to the letter", "window: Letter to Theo.rtf", letters, seeks: true), other = await asked("send it back", "here", [letter], seeks: false)
        #expect(there.pick?.action == .go(.window(letter)) && there.on == [now, aside], "\(there.on)")
        #expect(other.pick?.action == .press(3) && other.on == [now, further], "\(other.on)")
    }

    /// What a command is for can be out of sight too.
    @Test func whatItIsForMayBeOutOfSight() async {
        let far = changed(mails) { $0.controls.append(control(4, .row, "Boat rental") { $0.isSeen = false }) }
        let desk = Desk(["Further away ... has to be selected": ["Boat rental": 1], "has to be selected": ["the one about the boat": 0.8, "Lunch on Friday": 0.2], "boat": ["Message > Archive": 0.9, "nothing": 0.1]])
        let pick = await desk.ask("archive the one about the boat", on: far)
        #expect(pick?.action == .press(4) && isClose(pick?.sure, 0.9), "\(pick as Any)")
        #expect(desk.model.asked.map(\.on) == [Picker.Part.now.rawValue, Picker.Part.now.rawValue, Picker.Part.nowFurther.rawValue])
    }

    // MARK: long menus

    /// Hundreds of arrows don't fit, so the model only knows what their menu is called.
    var big: Screen { changed(photo) { new in new.commands += (1...500).map { command(100 + $0, "Insert > Arrows", "Arrow with number \($0)") } + [command(601, "Insert", "Line")] } }

    @Test func aLongMenuIsShownOnceTheModelReachesForIt() async {
        let desk = Desk(["Insert > Arrows: Arrow with number 1 ": ["nothing": 1], "Arrow with number 12 | ... an arrow": ["Insert > Arrows > Arrow with number 12": 0.9, "nothing": 0.1], "an arrow": ["Insert > Arrows > Arrow with number 7": 0.6, "Share": 0.4]])
        await desk.read(big)
        let pick = await desk.ask("an arrow")
        #expect(pick?.action == .press(112) && isClose(pick?.sure, 0.9), "\(pick as Any)")
        #expect(desk.model.asked.count == 2)
    }

    @Test func aLongMenuWithTheirWordsIsShownWhenNothingFits() async {
        let desk = Desk(["Arrow with number 12 | ... twelfth arrow": ["Insert > Arrows > Arrow with number 12": 1], "twelfth arrow": ["Share": 0.4, "Zoom In": 0.4, "nothing": 0.2], "share": ["Share": 1]])
        await desk.read(big)
        #expect(await desk.ask("the twelfth arrow")?.action == .press(112))
        // It is sure, so nobody has to read them.
        let count = desk.model.asked.count
        #expect(await desk.ask("share the arrow")?.action == .press(4) && desk.model.asked.count == count + 1)
    }

    // MARK: menus and their names

    /// "Edit > Find" is no command, but the "Find…" in there is what they mean. Some models go on the way the menus are written down.
    @Test func theNameOfAMenuStandsForWhatIsCalledLikeIt() async {
        for (answer, other, sure) in [("Edit > Find", "Find Next", 0.74), ("Edit > Find: Find…", "Find…", 0.8)] {
            let desk = Desk(["look": [answer: 0.74, "Edit > Find > " + other: 0.06, "nothing": 0.2]])
            await desk.read(changed(note) { ($0.focus, $0.text) = (nil, nil) })
            let pick = await desk.ask("look for it")
            #expect(pick?.action == .press(21) && isClose(pick?.sure, sure), "\(answer): \(pick as Any)")
        }
    }

    // MARK: how much of it

    @Test func onOrOffAndHowFarAreSharesOfTheAnswer() async {
        let desk = Desk(["It is off now. On or off?": ["on": 0.9, "off": 0.1], "It is at 40 now": ["50": 0.4, "60": 0.35, "30": 0.25], "grid": ["Grid [switch]": 0.8, "Share": 0.2], "brighter": ["Brightness [slider]": 0.8, "Share": 0.2]])
        await desk.read(photo)
        let grid = await desk.ask("show me the grid")
        #expect(grid?.action == .set(3, "on") && isClose(grid?.sure, 0.72), "\(grid as Any)")
        // Both 50 and 60 are brighter, and that is all they have said.
        let slider = await desk.ask("make it a bit brighter")
        #expect(slider?.action == .set(2, "50") && isClose(slider?.sure, 0.6), "\(slider as Any)")
    }

    /// Which of their words go somewhere counts as soon as it is more than a guess.
    @Test func theLikeliestWordsAreEnough() async {
        for (share, sure) in [(0.45, 1.0), (0.35, 0.35)] {
            let desk = Desk(["Which of their words": ["milk and eggs": share, "eggs": 0.7 - share, "milk": 0.3], "write": ["type": 1]])
            await desk.read(changed(note) { $0.text = nil })
            let pick = await desk.ask("write milk and eggs") { $0.isTyped = true }
            #expect(isClose(pick?.sure, share < 0.4 ? 0.35 : sure), "\(share): \(pick as Any)")
        }
    }

    /// The second best often is the same without the first word. To read a whole letter once more for that takes a second.
    @Test func theLikeliestWordsAreOnlyReadOnce() async {
        let words = "we need milk and eggs and a loaf of bread for the weekend at the lake"
        let desk = Desk(["Which of their words": [words: 0.5, "that " + words: 0.4, "bread": 0.1], "write": ["type": 1]])
        await desk.read(changed(note) { $0.text = nil })
        #expect(await desk.ask("write that " + words) { $0.isTyped = true }?.action == .type(words))
        #expect(desk.model.read[7] == desk.model.tokens("type").count + desk.model.tokens(words).count)
    }

    @Test func aFieldTheyFillInThemselvesOnlyGetsTheKeyboard() async {
        let desk = Desk(["Which of their words": ["none of them": 1], "name": ["Name [field]": 0.9, "nothing": 0.1]])
        await desk.read(box)
        #expect(await desk.ask("let me change the name")?.action == .press(5))
        await desk.read(changed(box) { $0.focus = 5 })
        #expect(await desk.ask("let me change the name")?.action == .finished)
    }

    /// A dictation has thousands of runs, all made of the same few words. They come out as the model would write them, with a sign within a word too.
    @Test func eachWordIsOnlyTakenApartOnce() async {
        let words = "5\"x7\" print", rest = (1...60).map { "number \($0)" }.joined(separator: " ")
        let desk = Desk(["Which of their words": [words: 1], "write": ["type": 1]])
        await desk.read(changed(note) { $0.text = nil })
        let before = desk.model.letters
        #expect(await desk.ask("write \(words) \(rest)") { $0.isTyped = true }?.action == .type(words))
        #expect(desk.model.letters - before < 20_000)
        #expect(Page.runs(of: " Say\t\"hi,  Nora!\" ") == ["Say \"hi, Nora", "Say \"hi", "Say", "hi, Nora", "hi", "Nora"])
    }

    @Test func whatHasBeenLookedUpIsNotLookedUpAgain() async {
        let desk = Desk(["Which of their words": ["boats": 1], "look up": ["Search [field]": 1]])
        await desk.read(changed(shop) { $0.controls[0] = control(1, .field, "Search", "boats") })
        #expect(await desk.ask("look up boats") { $0.isTyped = true }?.action == .set(1, "boats"))
        #expect(await desk.ask("look up boats") { ($0.isTyped, $0.done) = (true, ["wrote \"boats\" in \"Search\""]) }?.action == .finished)
        // They can also be from an earlier search, and then they have to go in again.
        #expect(await desk.ask("look up boats") { ($0.isTyped, $0.done) = (true, ["pressed \"Search\""]) }?.action == .set(1, "boats"))
    }

    /// "On a line of its own at the very top, write the plan for Sunday." Once it is there, the model isn't sure whether something is left to do.
    @Test func nobodyWantsTheSameWordsTwice() async {
        let desk = Desk(["Which of their words": ["the plan for Sunday": 1], "at the top, write": ["type": 0.8, "all done": 0.2], "Where do these words go?": ["at the start": 1]])
        await desk.read(note)
        func ask(_ said: String, _ wrote: [String]) async -> Action? { await desk.ask(said) { ($0.isTyped, $0.done, $0.wrote) = (true, wrote.map { "wrote \"\($0)\"" }, wrote) }?.action }
        #expect(await ask("at the top, write the plan for Sunday", ["The plan for Sunday"]) == .finished)
        #expect(await ask("at the top, write the plan for Sunday", ["the plan"]) == .type("the plan for Sunday"))
        #expect(await ask("at the top, write the plan for Sunday, and the plan for Sunday once more at the end", ["the plan for Sunday"]) == .type("the plan for Sunday"))
    }

    /// It said 800 inches once, and Preview thought that was too much.
    @Test func whatANumberIsMeasuredInComesFirst() async {
        let desk = Desk(["Which of their words": ["800": 1], "pixels wide": ["Width: [field]": 0.9, "Save": 0.1]])
        func size(_ unit: String) -> Screen {
            changed(box) { $0.controls += [control(9, .field, "Width:", "22.22") { $0.part = .dialog }, control(10, .menu, "inches", unit) { $0.part = .dialog }] }
        }
        await desk.read(size("inches"))
        let first = await desk.ask("make it 800 pixels wide")
        #expect(first?.action == .set(10, "pixels") && isClose(first?.sure, 0.9) && first?.goal?.action == .set(9, "800") && first?.name == "inches", "\(first as Any)")
        #expect(await desk.ask("make it 800 wide")?.action == nil || desk.model.unknown.isEmpty == false)
        await desk.read(size("pixels"))
        #expect(await desk.ask("make it 800 pixels wide")?.action == .set(9, "800"))
    }

    /// Without another word around them they go where the cursor is.
    @Test func whereToWriteIsOnlyAskedWhenTheySaySo() async {
        let said = "milk and eggs exclamation mark", desk = Desk(["Which of their words": [said: 1], "milk": ["type": 1]])
        await desk.read(note)
        let pick = await desk.ask(said)
        #expect(pick?.action == .type("milk and eggs!") && pick?.place == nil && desk.model.asked.count == 2, "\(pick as Any)")
        // What was typed stays as it is, and a name in a list is written like in any other field, so that Return follows.
        await desk.read(changed(files) { ($0.controls, $0.focus) = ($0.controls + [control(9, .field, "Name") { $0.isInPlace = true }], 9) })
        #expect(await desk.ask(said) { $0.isTyped = true }?.action == .set(9, said))
    }

    /// What to write is clear and where isn't, so that is what the question is about. Two names for the same place count together.
    @Test func anUnclearPlaceBecomesTheQuestion() async {
        let desk = Desk(["Which of their words": ["a coat": 1], "Where do these words go": ["after \"towel\"": 0.35, "after \"a towel\"": 0.25, "at the start of the text": 0.4], "a coat": ["type": 0.9, "nothing": 0.1]])
        await desk.read(note)
        let sure = await desk.ask("put a coat behind towel") { $0.isTyped = true }
        #expect(isClose(sure?.sure, 0.9) && sure?.place?.spot == .after("towel"), "\(sure as Any)")
        let other = Desk(["Which of their words": ["a coat": 1], "Where do these words go": ["after \"towel\"": 0.35, "after \"Oslo\"": 0.35, "at the start of the text": 0.3], "a coat": ["type": 0.9, "nothing": 0.1]])
        await other.read(note)
        let pick = await other.ask("put a coat there too") { $0.isTyped = true }
        let options = pick?.options.filter { $0.sure > 0.01 } ?? []
        #expect(isClose(pick?.sure, 0.315) && options.map(\.name) == ["after \"Oslo\"", "after \"towel\"", "at the start of the text"] && options.allSatisfy { $0.action == .type("a coat") && $0.place != nil }, "\(pick as Any)")
    }

    @Test func whenItCouldBeSeveralThingsTheRealOnesAreOffered() async {
        let desk = Desk(["that one": ["ask which one": 0.6, "Zoom In": 0.2, "Share": 0.15, "nothing": 0.05]])
        await desk.read(photo)
        let pick = await desk.ask("that one")
        #expect(pick?.action == .askWhich && isClose(pick?.sure, 0.6) && pick?.options.map(\.name) == ["Zoom In", "Share"] && isClose(pick?.options.first?.sure, 0.571), "\(pick as Any)")
    }

    // MARK: sums

    @Test func aWholeSumIsEnteredAtOnce() async {
        let sum = [20, 16, 14, 23, 11, 18, 21, 26]
        let desk = Desk(["64": ["6": 0.5, "1": 0.3, "nothing": 0.2], "wide": ["View > Scientific": 0.7, "6": 0.3], "bright": ["View > Scientific": 0.85, "6": 0.15]],
                        writes: ["64": ("64*18%=", 0.9), "wide": ("64*18%=", 0.9), "bright": ("64*18%=", 0.9)])
        await desk.read(calculator)
        let pick = await desk.ask("what is 18 percent of 64")
        #expect(pick?.action == .keys(sum) && pick?.name == "64 × 18% =" && isClose(pick?.sure, 1), "\(pick as Any)")
        // Something else is likely too, but that it can be written as a sum speaks for wanting one.
        #expect(isClose(await desk.ask("wide")?.sure, 0.3 * 15 / (0.3 * 15 + 0.7)))
        #expect(await desk.ask("bright")?.action == .press(40))
        #expect(desk.model.unknown.isEmpty)
    }

    /// Whatever it wrote, it would be the other wish.
    @Test func nobodyIsAskedForASumThatCannotWin() async {
        for (chance, count) in [(0.95, 1), (0.75, 2)] {
            let desk = Desk(["scientific": ["View > Scientific": chance, "5": 1 - chance]], writes: ["scientific": ("nothing", 0.9)])
            await desk.read(calculator)
            #expect(await desk.ask("the scientific one")?.action == .press(40) && desk.model.asked.count == count, "\(chance)")
        }
    }

    @Test func aSumItIsNotSureOfIsAskedAbout() async {
        for (chance, action, sure) in [(0.2, Action.keys([15, 25, 14, 26]), 0.5), (0.05, .press(15), 0.5)] {
            let desk = Desk(["5": ["5": 0.8, "4": 0.2]], writes: ["5": ("5+4=", chance)])
            await desk.read(changed(calculator) { $0.controls.removeAll { $0.name == "All Clear" } })
            let pick = await desk.ask("5 with 4")
            #expect(pick?.action == action && isClose(pick?.sure, sure), "\(chance): \(pick as Any)")
        }
    }

    /// "Sorry, it was 13 gallons." The old sum has to go for that, but it is gone as soon as the new one is in.
    @Test func whatMakesRoomForASumIsOverWithIt() async {
        for (said, action) in [("sorry, it was 13", Action.finished), ("312 by 13, then clear that", .press(20))] {
            let desk = Desk(["13": ["All Clear": 0.5, "all done": 0.2, "View > Scientific": 0.1]], writes: ["13": ("312/13=", 0.9)])
            await desk.read(calculator)
            let pick = await desk.ask(said) { $0.done = ["pressed \"312 \u{F7} 13 =\""] }
            #expect(pick?.action == action, "\(said): \(pick as Any)")
        }
    }

    /// These keys alone can't work out a root, so one after the other is all there is.
    @Test func inTheMiddleOfSomethingKeysGoOneByOne() async {
        let desk = Desk(["root": ["5": 0.9, "nothing": 0.1]], writes: ["root": ("nothing", 0.9)])
        await desk.read(calculator)
        #expect(isClose(await desk.ask("the root of 25")?.sure, 0.5))
        let pick = await desk.ask("the root of 25") { $0.done = ["pressed \"2\""] }
        #expect(pick?.action == .press(15) && isClose(pick?.sure, 0.9), "\(pick as Any)")
    }

    @Test func whatIsNoSumGoesTheUsualWay() async {
        for text in ["nothing", "5"] {
            let desk = Desk(["scientific": ["View > Scientific": 0.7, "5": 0.3]], writes: ["scientific": (text, 0.3)])
            await desk.read(calculator)
            let pick = await desk.ask("the scientific one")
            #expect(pick?.action == .press(40) && isClose(pick?.sure, 0.7), "\(text): \(pick as Any)")
        }
    }

    /// "Minus 20" goes on from a sum. The number in a request about a picture says nothing about the next sum.
    @Test func onlyASumIsToldBeforeTheNextOne() async {
        for (said, did, isTold) in [("7 times 8", "pressed \"7 × 8 =\"", true), ("make it 800 pixels wide", "set \"Adjust Size\" to \"on\", wrote \"800\" in \"Width:\"", false)] {
            let desk = Desk(["12": ["1": 0.4, "all done": 0.3]], writes: ["12": ("12+30=", 0.9)])
            await desk.read(calculator)
            #expect(await desk.ask("12 plus 30") { $0.before = [Earlier(said: said, did: did)] }?.name == "12 + 30 =")
            #expect(desk.model.basis.contains("Before this they said \"\(said)\"") == isTold, "\(said)")
        }
    }

    @Test func onlyWhatIsLeftOfASumIsEntered() async {
        let desk = Desk(["double": ["2": 0.6, "all done": 0.4], "64": ["6": 0.5, "all done": 0.4, "View > Scientific": 0.1]], writes: ["double": ("64*18%=*2=", 0.9), "64": ("64*18%=", 0.9)])
        await desk.read(calculator)
        let done = await desk.ask("18 percent of 64") { $0.done = ["pressed \"64 × 18% =\""] }
        #expect(done?.action == .finished && isClose(done?.sure, 0.9) && isClose(done?.over, 0.9), "\(done as Any)")
        let more = await desk.ask("18 percent of 64 and then double it") { $0.done = ["pressed \"64 × 18% =\""] }
        #expect(more?.action == .keys([23, 12, 26]) && more?.name == "× 2 =", "\(more as Any)")
    }

    /// Nothing left to do and nothing asked for are the same here too, whichever the model thinks of first.
    @Test func aSumThatIsEnteredIsAllDone() async {
        let desk = Desk(["64": ["nothing": 0.5, "all done": 0.2, "6": 0.2, "View > Scientific": 0.1]], writes: ["64": ("64*18%=", 0.9)])
        await desk.read(calculator)
        let pick = await desk.ask("18 percent of 64") { $0.done = ["pressed \"64 × 18% =\""] }
        #expect(pick?.action == .finished && isClose(pick?.sure, 0.9) && isClose(pick?.over, 0.9), "\(pick as Any)")
    }

    /// How sums are written is read once and ahead of time, and the same words are only asked about once.
    @Test func howSumsAreWrittenIsReadAheadOfTime() async {
        let desk = Desk(["5": ["5": 1], "7": ["7": 1]], writes: ["5": ("5+4=", 0.9), "7": ("7+4=", 0.9)])
        await desk.read(calculator)
        let copy = 9, all = desk.model.tokens(Lesson.sums).count
        #expect(desk.model.read[copy] == all)
        await desk.ask("5 and 4")
        await desk.ask("7 and 4")
        await desk.ask("7 and 4") { $0.look = 1 }
        #expect(desk.model.read[copy] == all && desk.model.asked.map(\.on) == [Picker.Part.now.rawValue, copy, Picker.Part.now.rawValue, copy])
        // In another app nobody asks for one.
        await desk.read(photo)
        desk.model.says = ["5": ["Share": 1]]
        await desk.ask("share 5 of them")
        #expect(desk.model.asked.last?.on == Picker.Part.now.rawValue && desk.model.unknown.isEmpty)
    }

    private var large: Screen {
        var screen = photo
        screen.controls.append(control(6, .tab, "Highlights"))
        screen.controls += (100...220).map { control($0, .link, "More pictures from day \($0)") }
        screen.commands += (400...480).map { command($0, "Tools", "Filter number \($0)") }
        return screen
    }

    /// Even the first window can arrive after the first question. The other apps can answer in the meantime.
    @Test func theFirstQuestionStartsLookingOnce() async {
        let count = Mutex(0)
        let desk = Desk(others: {
            count.withLock { $0 += 1 }
            return [Open(app: "Files", title: "Trail Guide")]
        })
        desk.picker.ask(Ask(request: 1, said: "open"))
        await desk.finish()
        let until = ContinuousClock.now + .seconds(8)
        while count.withLock({ $0 }) == 0, .now < until { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(count.withLock { $0 } == 1)
        await desk.read(photo)
        let answer = await desk.ask(Ask(request: 1, said: "open the trail guide"))
        #expect(answer?.action == .go(.window(Open(app: "Files", title: "Trail Guide"))))
        #expect(count.withLock { $0 } == 1)
    }

    /// They moved the guide to another app while typing the rest of its name.
    @Test(arguments: [true, false]) func onlyTypingTakesAnotherLookAtOldWindows(typed: Bool) async throws {
        let old = Open(app: "A", title: "Trail Guide"), new = Open(app: "B", title: "Trail Guide")
        let open = Mutex(old)
        let desk = Desk(others: { [open.withLock(\.self)] })
        await desk.read(photo)
        let first = await desk.ask(Ask(request: 1, said: "open the trail", isTyped: typed))
        #expect(first?.action == .go(.window(old)))
        open.withLock { $0 = new }
        try await Task.sleep(for: .seconds(2))
        let next = await desk.ask(Ask(request: 1, said: "open the trail guide", isTyped: typed))
        #expect(next?.action == .go(.window(typed ? new : old)))
    }

    /// The model sees only the beginning of a long title. The window to go to has the whole name.
    @Test func aNewListCanChangeTheWindowEvenWhenTheQuestionIsTheSame() async throws {
        let title = "Tide times " + String(repeating: "a", count: 68)
        let old = Open(app: "A", title: title + " 1"), new = Open(app: "A", title: title + " 2")
        let open = Mutex(old)
        let desk = Desk(["Best thing here ... tide": ["window: \(title)…": 1], "tide": ["nothing": 1]], others: { [open.withLock(\.self)] })
        await desk.read(photo)
        var ask = Ask(request: 1, said: "back to the tide times", isTyped: true)
        ask.seeks = true
        #expect(await desk.ask(ask)?.action == .go(.window(old)))
        open.withLock { $0 = new }
        try await Task.sleep(for: .seconds(2))
        ask.look += 1
        #expect(await desk.ask(ask)?.action == .go(.window(new)))
    }

    @Test func aNewRequestUsesTheFullTitleFromItsOwnList() async {
        let title = "Tide times " + String(repeating: "a", count: 68)
        let old = Open(app: "A", title: title + " 1"), new = Open(app: "A", title: title + " 2")
        let open = Mutex(old)
        let desk = Desk(["Best thing here ... tide": ["window: \(title)…": 1], "tide": ["nothing": 1]], others: { [open.withLock(\.self)] })
        await desk.read(photo)
        #expect(await desk.ask("back to the tide times") { $0.seeks = true }?.action == .go(.window(old)))
        open.withLock { $0 = new }
        #expect(await desk.ask("back to the tide times") { $0.seeks = true }?.action == .go(.window(new)))
    }

    @Test func droppingTheListForgetsWhereTheWindowWas() async {
        let old = Open(app: "A", title: "Trail Guide"), new = Open(app: "B", title: "Trail Guide")
        let open = Mutex(old)
        let desk = Desk(others: { [open.withLock(\.self)] })
        await desk.read(photo)
        let ask = Ask(request: 1, said: "open the trail guide")
        #expect(await desk.ask(ask)?.action == .go(.window(old)))
        desk.picker.drop()
        open.withLock { $0 = new }
        await desk.read(photo)
        #expect(await desk.ask(ask)?.action == .go(.window(new)))
    }

    @Test func thePickerSaysWhatItIsAboutToReadAndHowMuchIsLeft() async throws {
        let desk = Desk()
        await desk.read(large)
        let loaded = try #require(desk.log.firstIndex { if case .progress(.load(0.5)) = $0 { true } else { false } })
        let lesson = try #require(desk.log.firstIndex { if case .progress(.reading(.instructions, _, _, _)) = $0 { true } else { false } })
        #expect(loaded < lesson)
        _ = await desk.reply(to: "when does it leave", from: [String(repeating: "the last boat leaves at six ", count: 100)])
        let page = try #require(desk.log.firstIndex { if case .progress(.reading(.answer, _, _, _)) = $0 { true } else { false } })
        if case .progress(.reading(.extra, let after, _, _)) = desk.log[page - 1],
           case .progress(.reading(.answer, let count, _, _)) = desk.log[page] {
            #expect(after == count)
        }
        let apps = desk.log.compactMap { news -> Int? in
            if case .progress(.reading(.apps, let left, _, _)) = news { left } else { nil }
        }.first
        for part in [Picker.Reading.instructions, .apps, .window(large.app), .answer] {
            let bites = desk.log.compactMap { news -> (left: Int, read: Int)? in
                guard case .progress(.reading(part, let left, let count, _)) = news else { return nil }
                return (left, count)
            }
            let first = try #require(bites.first)
            #expect(first.left > 0 && first.read == 0)
            // The list of apps follows the instructions without a pause, so its time is in there from the start.
            #expect(bites.last?.left == (part == .instructions ? apps : 0))
            #expect(bites.allSatisfy { $0.read <= 160 && $0.left >= 0 })
            if part == .answer || part == .instructions {
                #expect(bites.count > 2)
                for (a, b) in zip(bites, bites.dropFirst()) { #expect(a.left - b.left == b.read) }
            }
        }
    }

    @Test func aSlowAppDoesNotHoldUpTheReading() async throws {
        let began = DispatchSemaphore(value: 0), read = Mutex(false)
        let desk = Desk(others: {
            let both = began.wait(timeout: .now() + .seconds(2)) == .success
            read.withLock { $0 = both }
            return [Open(app: "Files", title: "Trail Guide")]
        })
        desk.model.meanwhile = { _ in began.signal() }
        let pick = await desk.ask("open the trail guide", on: large)
        #expect(read.withLock(\.self) && pick?.action == .go(.window(Open(app: "Files", title: "Trail Guide"))))
        let beganLooking = try #require(desk.log.firstIndex { if case .progress(.windows(true)) = $0 { true } else { false } })
        let finished = try #require(desk.log.firstIndex { if case .spent(.windows, _) = $0 { true } else { false } })
        #expect(beganLooking < finished)
        #expect(desk.log.contains { if case .progress(.windows(false)) = $0 { true } else { false } })
    }

    @Test func aNewLocalRequestDoesNotWaitForTheOldWindowSearch() async {
        let release = DispatchSemaphore(value: 0)
        let desk = Desk(["share it": ["Share": 1]], others: {
            _ = release.wait(timeout: .now() + .seconds(5))
            return []
        })
        await desk.read(photo)
        desk.picker.ask(Ask(request: 1, said: "open the trail guide", isTyped: true))
        await desk.waitForWindows()
        let answer = await desk.ask(Ask(request: 1, said: "share it", isTyped: true))
        release.signal()
        #expect(answer?.action == .press(4))
        #expect(!desk.log.contains { if case .spent(.windows, _) = $0 { true } else { false } })
    }

    @Test func anAnswerAboutThisPageDoesNotWaitForTheOtherWindows() async {
        let release = DispatchSemaphore(value: 0)
        let desk = Desk(["when does it close": [Reply.missing: 0.01]], writes: ["when does it close": ("At six.", 1)], others: {
            _ = release.wait(timeout: .now() + .seconds(5))
            return []
        })
        await desk.read(photo)
        desk.picker.ask(Ask(request: 1, said: "open the trail guide", isTyped: true))
        await desk.waitForWindows()
        let answer = await desk.reply(to: "when does it close", from: ["Friday 9 to 6"], isGuess: true)
        release.signal()
        #expect(answer.text == "At six.")
        #expect(!desk.log.contains { if case .spent(.windows, _) = $0 { true } else { false } })
    }

    @Test func theWindowSearchContinuesWhenThePageHasNoAnswer() async {
        let release = DispatchSemaphore(value: 0), guide = Open(app: "A", title: "Trail Guide")
        let desk = Desk(["when does it close": [Reply.missing: 1]], others: {
            _ = release.wait(timeout: .now() + .seconds(5))
            return [guide]
        })
        await desk.read(photo)
        desk.picker.ask(Ask(request: 1, said: "open the trail guide"))
        await desk.waitForWindows()
        let text = await desk.picker.reply(to: "when does it close", from: "Guide", ["Directions"], on: "Friday", isGuess: true) { _ in }
        release.signal()
        #expect(text == Reply.missing)
        #expect(await desk.finish().compactMap(\.pick).map(\.action) == [.go(.window(guide))])
    }

    @Test func aPartialListOnlyMattersWhenSomethingIsMissingFromIt() async {
        let guide = Open(app: "A", title: "Trail Guide"), looks = Mutex(0)
        let desk = Desk(["map": ["nothing": 1], "grid": ["nothing": 1]], others: {
            looks.withLock { $0 += 1 }
            return [guide]
        }, isPartial: true)
        await desk.read(photo)
        #expect(await desk.ask(Ask(request: 1, said: "open the trail guide"))?.action == .go(.window(guide)))
        #expect(await desk.ask(Ask(request: 1, said: "grid"))?.name == Page.nothing)
        #expect(looks.withLock(\.self) == 1)
        for look in 1...2 {
            #expect(await desk.ask(Ask(request: 1, said: "open the trail map", look: look))?.name == Page.nothing)
        }
        #expect(looks.withLock(\.self) == 2)
        #expect(await desk.ask(Ask(request: 2, said: "open the trail map"))?.name == Page.nothing)
        #expect(looks.withLock(\.self) == 4)
        #expect(desk.log.compactMap(\.reason).isEmpty)
    }

    @Test(arguments: [false, true]) func anotherPartialListCanHaveTheWindow(seeks: Bool) async {
        let drafts = Open(app: "A", title: "Drafts"), looks = Mutex(0)
        let desk = Desk(["Also open: ... drafts": ["window: Drafts": 1], "drafts": ["nothing": 1]], others: {
            looks.withLock { $0 += 1; return $0 == 1 ? [] : [drafts] }
        }, isPartial: true)
        await desk.read(photo)
        var ask = Ask(request: 1, said: seeks ? "find my drafts" : "open my drafts", isTyped: !seeks)
        ask.seeks = seeks
        #expect(await desk.ask(ask)?.action == .go(.window(drafts)))
        #expect(looks.withLock(\.self) == 2)
        #expect(desk.log.compactMap(\.pick).map(\.ask) == [ask] && desk.log.compactMap(\.reason).isEmpty)
    }

    @Test func aCompleteListIsEnoughEvenForAMiss() async {
        let looks = Mutex(0)
        let desk = Desk(["drafts": ["nothing": 1]], others: {
            looks.withLock { $0 += 1 }
            return []
        })
        await desk.read(photo)
        #expect(await desk.ask("open my drafts")?.name == Page.nothing)
        #expect(looks.withLock(\.self) == 1)
    }

    @Test func anUnrelatedAppCannotChangeAnAnswerAboutThisWindow() async {
        let desk = Desk(["mountain": ["nothing": 1]], isPartial: true)
        await desk.read(photo)
        let answer = await desk.ask("move a mountain in this window")
        #expect(answer?.name == Page.nothing)
        #expect(!desk.log.contains { if case .progress(.windows(true)) = $0 { true } else { false } })
    }

    @Test func aMissingAppDoesNotTurnAnOrdinaryMissIntoAFailure() async {
        let desk = Desk(["mountain": ["nothing": 1]], isPartial: true)
        await desk.read(photo)
        #expect(await desk.ask("move a mountain")?.name == Page.nothing)
    }

    @Test func aLateListGetsOneMoreLook() async {
        let last = DispatchSemaphore(value: 0), looks = Mutex(0), guide = Open(app: "A", title: "Trail Guide")
        let desk = Desk(["trail guide": ["nothing": 1]], others: {
            if looks.withLock({ $0 += 1; return $0 }) == 1 {
                _ = last.wait(timeout: .now() + .seconds(5))
                return []
            }
            return [guide]
        })
        await desk.read(photo)
        let pick = await desk.ask("open the trail guide")
        last.signal()
        #expect(pick?.action == .go(.window(guide)) && desk.log.compactMap(\.reason).isEmpty)
        #expect(looks.withLock(\.self) == 2)
    }

    @Test(arguments: [false, true]) func newWordsGetTheirOwnLookWhileTheSecondListIsLate(typed: Bool) async {
        let waiting = Mutex<Picker?>(nil), release = DispatchSemaphore(value: 0), looks = Mutex(0)
        let next = Ask(request: 1, said: "open the trail map", isTyped: typed), map = Open(app: "A", title: "Trail Map")
        let desk = Desk(["trail": ["nothing": 1]], others: {
            switch looks.withLock({ $0 += 1; return $0 }) {
            case 1: return []
            case 2:
                waiting.withLock { $0?.ask(next); $0 = nil }
                _ = release.wait(timeout: .now() + .seconds(5))
                return [Open(app: "B", title: "Trail Guide")]
            default: return [map]
            }
        }, isPartial: true)
        await desk.read(photo)
        waiting.withLock { $0 = desk.picker }
        let pick = await desk.ask(Ask(request: 1, said: "open the trail guide", isTyped: typed))
        release.signal()
        #expect(pick?.action == .go(.window(map)) && looks.withLock(\.self) == 3)
        #expect(desk.log.compactMap(\.pick).map(\.ask) == [next] && desk.log.compactMap(\.reason).isEmpty)
        #expect(desk.log.count { if case .spent(.windows, _) = $0 { true } else { false } } == 2)
    }

    @Test func stoppingDuringTheSecondLookGivesNoAnswer() async {
        let waiting = Mutex<Picker?>(nil), release = DispatchSemaphore(value: 0), looks = Mutex(0)
        let desk = Desk(["trail": ["nothing": 1]], others: {
            if looks.withLock({ $0 += 1; return $0 }) == 2 {
                waiting.withLock { $0?.drop(); $0 = nil }
                _ = release.wait(timeout: .now() + .seconds(5))
            }
            return []
        }, isPartial: true)
        await desk.read(photo)
        waiting.withLock { $0 = desk.picker }
        let pick = await desk.ask("open the trail guide")
        release.signal()
        #expect(looks.withLock(\.self) == 2 && pick == nil && desk.log.compactMap(\.reason).isEmpty)
        #expect(desk.log.count { if case .spent(.windows, _) = $0 { true } else { false } } == 1)
    }

    @Test func stoppingDoesNotWaitForAnotherAppToComeBack() async {
        let waiting = Mutex<Picker?>(nil), stop = DispatchSemaphore(value: 0), timedOut = Mutex(false)
        let desk = Desk(others: {
            waiting.withLock { $0?.drop(); $0 = nil }
            if stop.wait(timeout: .now() + .seconds(2)) == .timedOut { timedOut.withLock { $0 = true } }
            return []
        })
        waiting.withLock { $0 = desk.picker }
        #expect(await desk.ask("open the trail guide", on: large) == nil)
        stop.signal()
        #expect(waiting.withLock { $0 == nil } && !timedOut.withLock(\.self))
        #expect(desk.log.compactMap(\.reason).isEmpty)
    }

    @Test func aSecondColdVisitHasToReadTheWindowAgain() async {
        let desk = Desk(["highlights": ["Highlights [tab]": 1]])
        await desk.read(large)
        await desk.picker.forgetWindows()
        await desk.read(large)
        let pick = await desk.ask("bring up the highlights")
        #expect(pick?.action == .press(6) && desk.model.loads == 1)
        #expect(desk.log.compactMap(\.part).filter { $0 == .window }.count == 2)
    }

    @Test func preparationIncludesTheCurrentList() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let apps = Mutex(["Maps"]), desk = Desk(saved: folder, installed: { apps.withLock(\.self) })
        desk.picker.use(true)
        await desk.read(photo)
        #expect(desk.picker.isPrepared)
        apps.withLock { $0.append("Calendar") }
        #expect(!desk.picker.isPrepared)
        let read = desk.model.read[0]
        desk.picker.use(false)
        await desk.picker.rest()
        #expect(desk.model.read[0] == read + desk.model.tokens("Apps on this Mac: Maps, Calendar\n\n").count)
        #expect(desk.picker.isPrepared)
        apps.withLock { $0.removeAll() }
        #expect(!desk.picker.isPrepared)
    }

    @Test func anIdleStartSavesTheListAndLetsGo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(apps: ["Maps"], saved: folder)
        desk.picker.prepare()
        await desk.waitForRest()
        #expect(desk.picker.isPrepared && desk.model.loads == 1)
        let read = desk.model.read[0]
        desk.picker.prepare()
        await desk.picker.rest()
        #expect(desk.model.loads == 1)
        desk.picker.use(true)
        await desk.read(photo)
        #expect(desk.model.read[0] == read && desk.model.loads == 2)
    }

    @Test func aFullDiskDoesNotMakeEveryPauseCostAnotherStart() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let apps = Mutex(["Maps"])
        let desk = Desk(saved: folder, installed: { apps.withLock(\.self) })
        desk.model.disk = .full
        for list in [["Maps"], ["Maps"], ["Mail"], ["Maps"], ["Mail"]] {
            apps.withLock { $0 = list }
            desk.picker.prepare()
            await desk.picker.rest()
            #expect(!desk.picker.isPrepared)
        }
        #expect(desk.model.loads == 2)
        // A real request still needs the list even if it couldn't be saved.
        await desk.read(photo)
        #expect(desk.model.loads == 3)
    }

    @Test func aFullDiskDoesNotBringTheModelBackWhenMemoryIsTight() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(saved: folder)
        desk.model.disk = .full
        desk.picker.use(true)
        await desk.read(photo)
        #expect(desk.model.loads == 1 && !desk.picker.isPrepared)
        desk.picker.memoryIsTight(true)
        desk.picker.drop()
        desk.picker.use(false)
        await desk.picker.rest()
        #expect(desk.model.loads == 1)
        desk.picker.memoryIsTight(false)
        desk.picker.prepare()
        await desk.picker.rest()
        #expect(desk.model.loads == 2)
    }

    @Test func aListAlreadyInMemoryNeedsNoPreparation() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(apps: ["Maps"], saved: folder)
        desk.model.disk = .full
        desk.picker.use(true)
        await desk.read(photo)
        let read = desk.model.read[0]
        desk.picker.use(false)
        await desk.picker.forgetWindows()
        #expect(!desk.picker.isPrepared && desk.model.loads == 1 && desk.model.read[0] == read)
        desk.picker.use(true)
        await desk.read(photo)
        #expect(desk.model.loads == 1)
    }

    @Test func aNewListKeepsTheModelWarmForTheNextSession() async {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let apps = Mutex(["Maps"])
        let desk = Desk(saved: folder, installed: { apps.withLock(\.self) })
        desk.picker.use(true)
        await desk.read(photo)
        apps.withLock { $0.append("Mail") }
        desk.picker.use(false)
        await desk.picker.forgetWindows()
        #expect(desk.picker.isPrepared)
        let loads = desk.model.loads
        desk.picker.use(true)
        await desk.read(photo)
        #expect(desk.model.loads == loads)
    }

    @Test func aSessionTakesOverPreparation() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(["share": ["Share": 1]], apps: ["Maps"], saved: folder)
        desk.model.once = { [picker = desk.picker, photo] in
            picker.use(true)
            picker.wake()
            picker.read(photo)
            picker.ask(Ask(request: 1, said: "share it"))
        }
        desk.picker.prepare()
        let news = await desk.finish()
        #expect(news.compactMap(\.pick).map(\.action) == [.press(4)])
        #expect(!news.compactMap(\.state).contains(.resting) && desk.model.loads == 1)
        #expect(desk.picker.isPrepared)
        await desk.picker.rest()
    }

    @Test func onlyTheInstructionsAndTheInstalledListComeBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let apps = Mutex(["Maps"]), desk = Desk(["share": ["Share": 1]], saved: folder, installed: { apps.withLock(\.self) })
        func lists() throws -> [URL] { try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("apps-") } }
        await desk.read(photo)
        let old = try #require(try lists().first)
        let first = desk.model.read[0], lesson = desk.model.tokens(Lesson.text, marks: true)
        await desk.picker.rest()
        try Data([1]).write(to: folder.appending(path: "apps-older.state"))
        try Data([1]).write(to: old.appendingPathExtension("new"))
        desk.picker.wake()
        await desk.finish()
        #expect(try lists() == [old])
        #expect(desk.model.read[0] == first && desk.model.loads == 2)
        await desk.read(photo)
        apps.withLock { $0.append("Calendar") }
        desk.picker.wake()
        await desk.finish()
        let list = desk.model.tokens("Apps on this Mac: Maps, Calendar\n\n")
        #expect(desk.model.read[0] == first + list.count)
        let new = try #require(try lists().first)
        #expect(try lists() == [new] && new != old)
        #expect(try Data(contentsOf: new) == (lesson + list).withUnsafeBytes { Data($0) })
        #expect(await desk.ask("share it")?.action == .press(4))
    }

    @Test func aFullDiskCostsOnlyAnotherReadingOfTheList() async throws {
        for disk in [Pretend.Disk.full, .short, .cutOff] {
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let apps = Mutex(["Maps"]), desk = Desk(["share": ["Share": 1]], saved: folder, installed: { apps.withLock(\.self) })
            await desk.read(photo)
            desk.model.disk = disk
            apps.withLock { $0.append("Calendar") }
            desk.picker.wake()
            await desk.finish()
            #expect(await desk.ask("share it")?.action == .press(4))
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(files.contains { $0.hasPrefix("lesson-") } && !files.contains { $0.hasPrefix("apps-") || $0.hasSuffix(".new") })
            let read = desk.model.read[0]
            await desk.picker.rest()
            desk.model.disk = .ready
            await desk.read(photo)
            #expect(desk.model.read[0] == read + desk.model.tokens("Apps on this Mac: Maps, Calendar\n\n").count)
            #expect(await desk.ask("share it")?.action == .press(4))
        }
    }

    @Test func theHourStartsAgainAfterEachUse() async throws {
        let desk = Desk(["share": ["Share": 1]])
        await desk.read(photo)
        // The first use gave it an hour. The next gives it a short time instead, starting only once the session ends.
        desk.picker.use(true)
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.loads == 1)
        desk.picker.keepsFor = .milliseconds(200)
        let ended = ContinuousClock.now
        desk.picker.use(false)
        await desk.waitForRest()
        #expect(ContinuousClock.now - ended >= .milliseconds(150))
        desk.picker.use(true)
        #expect(await desk.ask("share it", on: photo)?.action == .press(4) && desk.model.loads == 2)
        try await Task.sleep(for: .milliseconds(350))
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.loads == 2)
        desk.picker.use(false)
        await desk.waitForRest()
    }

    @Test func memoryPressureWaitsForTheEndOfTheSession() async {
        let desk = Desk(["share": ["Share": 1]])
        desk.picker.use(true)
        await desk.read(photo)
        desk.picker.memoryIsTight(true)
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.loads == 1)
        desk.picker.use(false)
        await desk.waitForRest()
        desk.picker.use(true)
        #expect(await desk.ask("share it", on: photo)?.action == .press(4) && desk.model.loads == 2)
        desk.picker.memoryIsTight(false)
        desk.picker.use(false)
        desk.picker.memoryIsTight(true)
        await desk.waitForRest()
        desk.picker.memoryIsTight(false)
        desk.picker.use(true)
        #expect(await desk.ask("share it", on: photo)?.action == .press(4) && desk.model.loads == 3)
    }

    /// What they type right away can arrive before the first window of the new session.
    @Test func aNewSessionDoesNotAskAboutThePreviousWindow() async {
        let desk = Desk(["share": ["Share": 1]])
        desk.picker.use(true)
        await desk.read(photo)
        desk.picker.drop()
        desk.picker.use(false)
        desk.picker.use(true)
        desk.picker.wake()
        await desk.finish()
        #expect(await desk.ask("share it") == nil)
        desk.picker.read(photo)
        let news = await desk.finish()
        #expect(news.compactMap(\.pick).map(\.action) == [.press(4)] && desk.model.loads == 1)
    }

    @Test func aSessionCanEndWhileTheModelLoads() async {
        let desk = Desk(["share": ["Share": 1]])
        desk.picker.keepsFor = .milliseconds(200)
        for tight in [false, true] {
            desk.picker.use(true)
            desk.model.once = { [picker = desk.picker, photo] in
                picker.read(photo)
                picker.ask(Ask(request: 1, said: "share it"))
                picker.memoryIsTight(tight)
                picker.drop()
                picker.use(false)
            }
            desk.picker.wake()
            let news = await desk.finish()
            #expect(news.compactMap(\.part) == [.lesson] && news.compactMap(\.pick).isEmpty)
            await desk.waitForRest()
        }
        desk.picker.use(true)
        #expect(await desk.ask("share it", on: photo)?.action == .press(4) && desk.model.loads == 3)
    }

    @Test func stoppingDuringLoadingReturnsAnUnansweredQuestion() async {
        let desk = Desk(writes: ["when does it close": ("At six.", 1)])
        desk.picker.use(true)
        desk.model.once = { [picker = desk.picker] in
            picker.memoryIsTight(true)
            picker.drop()
            picker.use(false)
        }
        let (text, pieces) = await desk.reply(to: "when does it close", from: ["Friday 9 to 6"])
        #expect(text == nil && pieces.isEmpty)
        await desk.waitForRest()
        desk.picker.use(true)
        #expect(await desk.reply(to: "when does it close", from: ["Friday 9 to 6"]).text == "At six." && desk.model.loads == 2)
    }

    @Test func aNewRequestCanArriveBeforeTheLastLoadReturns() async {
        for fails in [false, true] {
            let desk = Desk(["share": ["Share": 1]])
            desk.picker.use(true)
            desk.model.once = { [picker = desk.picker, model = desk.model, shop, photo] in
                picker.read(shop)
                picker.ask(Ask(request: 1, said: "buy"))
                picker.memoryIsTight(true)
                picker.drop()
                picker.use(false)
                picker.use(true)
                picker.wake()
                picker.read(photo)
                picker.ask(Ask(request: 2, said: "share it"))
                if fails { model.pretendBroken() }
            }
            desk.picker.wake()
            let news = await desk.finish()
            #expect(news.compactMap(\.pick).map(\.action) == [.press(4)] && desk.model.loads == (fails ? 2 : 1))
            desk.picker.use(false)
            await desk.waitForRest()
        }
    }

    @Test func stoppingInterruptsAWindowThatIsStillBeingRead() async {
        let desk = Desk(["share": ["Share": 1]])
        desk.model.meanwhile = { [picker = desk.picker] _ in picker.drop() }
        #expect(await desk.ask("share it", on: photo) == nil)
        #expect(desk.model.asked.isEmpty && desk.log.compactMap(\.reason).isEmpty)
        desk.model.meanwhile = nil
        #expect(await desk.ask("share it")?.action == .press(4))
    }

    /// When the first window arrives, there is no reason to finish reading about later steps first.
    @Test func aWindowComesBeforeTheRestOfTheLesson() async {
        let desk = Desk(), left = Pretend.count - 1
        var began = 0, stopped = 0
        desk.model.meanwhile = { [model = desk.model, picker = desk.picker, photo] text in
            if began == 0, model.read[left] > 0 {
                began = model.read[left]
                picker.read(photo)
            }
            if text.contains("Window \"Lake\"") { stopped = model.read[left] }
        }
        desk.picker.wake()
        await desk.finish()
        #expect(began > 0 && stopped == began && desk.model.read[left] > stopped)
    }

    /// What any request may need is read as soon as the model is there, before there is a window. Nobody waits for it later.
    @Test func itGetsReadyBeforeAnybodyAsks() async {
        let desk = Desk(["share": ["Share": 1]])
        desk.picker.wake()
        await desk.finish()
        let left = Pretend.count - 1, ready = desk.model.read
        #expect(desk.model.loads == 1 && ready[left] == desk.model.tokens(Lesson.rest).count && ready[Pretend.aside] == desk.model.tokens(Aside.lesson, marks: true).count)
        await desk.read(photo)
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.read[left] == ready[left] && desk.model.read[Pretend.aside] == ready[Pretend.aside] && desk.model.loads == 1)
    }

    /// They have said which app it is for, so the model has nothing to add. When something here goes by that name, it has.
    @Test func theAppTheySayItIsForComesFirst() async {
        let desk = Desk(["calendar": ["Share": 1]], apps: ["Calendar", "Dictionary"])
        await desk.read(photo)
        let pick = await desk.ask("add the ferry to my calendar and share it")
        #expect(pick?.action == .open(app: "Calendar") && pick?.sure == 1 && desk.model.asked.isEmpty && desk.model.unknown.isEmpty, "\(pick as Any)")
        await desk.read(changed(photo) { $0.controls.append(control(9, .button, "Add to Calendar")) })
        #expect(await desk.ask("add the ferry to my calendar and share it")?.action == .press(4))
    }

    /// They begin to talk while it still reads that. So it goes on from there later.
    @Test func howSumsAreWrittenIsNeverReadTwice() async {
        let desk = Desk(["5": ["5": 1]], writes: ["5": ("5+4=", 0.9)])
        var bites = 0
        desk.model.meanwhile = { [picker = desk.picker] text in
            guard Lesson.sums.contains(text) else { return }
            bites += 1
            if bites == 2 { picker.ask(Ask(request: 9, said: "5 and 4")) }
        }
        await desk.read(calculator)
        #expect(desk.log.compactMap(\.pick).last?.action == .keys([20, 15, 25, 14, 26]) && desk.model.read[9] == desk.model.tokens(Lesson.sums).count)
    }

    // MARK: words that lean on the request before

    let archived = Earlier(said: "archive the one about lunch", did: "pressed \"Message > Archive\"")

    @Test func wordsThatLeanOnTheLastRequestAreSaidInFull() async {
        let desk = Desk(["archive the tickets": ["Message > Archive": 1], "has to be selected": ["Concert tickets": 1]], writes: ["and the tickets": ("archive the tickets", 0.9)])
        await desk.read(mails)
        let pick = await desk.ask("and the tickets") { ($0.before, $0.leansOn) = ([self.archived], self.archived) }
        #expect(pick?.action == .press(3) && pick?.inFull == "archive the tickets" && pick?.ask.said == "and the tickets" && pick?.ask.leansOn == archived, "\(pick as Any)")
        // It says everything now, so the request before isn't mentioned again. And it is only written once.
        #expect(!desk.model.basis.contains("Before this they said"))
        await desk.ask("and the tickets") { ($0.before, $0.leansOn, $0.look) = ([self.archived], self.archived, 1) }
        #expect(desk.model.asked.filter { $0.text.contains("in full") }.count == 1)
    }

    /// The same words, or more than there was room for, are no help.
    @Test func whatSaysNothingNewIsNotUsed() async {
        for text in ["And the tickets!", String(repeating: "and the tickets ", count: 20)] {
            let desk = Desk(["They say: \"and the tickets\"": ["Concert tickets": 1], "opened or played": ["opened or played": 1]], writes: ["and the tickets": (text, 0.9)])
            await desk.read(mails)
            let pick = await desk.ask("and the tickets") { ($0.before, $0.leansOn) = ([self.archived], self.archived) }
            #expect(pick?.action == .double(3) && pick?.inFull == nil, "\(pick as Any)")
            #expect(desk.model.basis.contains("Before this they said"))
        }
    }

    /// The model may put it in other words, but only theirs are written somewhere.
    @Test func onlyTheirOwnWordsAreWritten() async {
        let earlier = Earlier(said: "write that we need milk", did: "wrote \"we need milk\"")
        let desk = Desk(["Which of their words": ["we also need eggs": 0.5, "need eggs": 0.3, "eggs": 0.2], "also need eggs": ["type": 1]], writes: ["and eggs": ("write that we also need eggs", 0.9)])
        await desk.read(changed(note) { $0.text = nil })
        #expect(await desk.ask("and eggs") { ($0.before, $0.leansOn, $0.isTyped) = ([earlier], earlier, true) }?.action == .type("need eggs"))
    }

    // MARK: what nobody needs

    /// The app finds the words by itself. So "Find…" and the box that replaces them speak for writing.
    @Test func commandsThatOnlyPrepareSpeakForWriting() async {
        let says: KeyValuePairs<String, KeyValuePairs<String, Double>> = ["Which of their words": ["Bergen": 1], "Where do these words go": ["instead of \"Oslo\"": 1], "Oslo": ["Edit > Find > Find…": 0.4, "Edit > Find > Find and Replace…": 0.25, "type": 0.2, "Format > Bold": 0.15]]
        let desk = Desk(says)
        await desk.read(note)
        let pick = await desk.ask("change Oslo to Bergen")
        #expect(pick?.action == .type("Bergen") && isClose(pick?.sure, 0.85) && pick?.place?.spot == .instead("Oslo"), "\(pick as Any)")
        #expect(desk.model.unknown.isEmpty)
        // It is there twice, and the box can replace both at once.
        let twice = Desk(says)
        await twice.read(changed(note) { $0.text = "Oslo in May. We fly to Oslo on Monday." })
        #expect(isClose(await twice.ask("change Oslo to Bergen")?.sure, 0.6))
        // As long as it isn't clear what to write, looking for it is as good as anything.
        let unclear = Desk(["Which of their words": ["Bergen": 0.35, "to Bergen": 0.35, "change Oslo to Bergen": 0.3], "Where do these": ["instead of \"Oslo\"": 1], "has to be selected": ["nothing": 1], "Oslo": ["Edit > Find > Find…": 0.6, "type": 0.4]])
        await unclear.read(note)
        #expect(await unclear.ask("change Oslo to Bergen")?.action == .press(21))
    }

    /// Whoever only wants something found isn't asked what to write.
    @Test func lookingForSomethingIsNoWriting() async {
        let desk = Desk(["has to be selected": ["nothing": 1], "find": ["Edit > Find > Find…": 0.96, "type": 0.04]])
        await desk.read(note)
        #expect(await desk.ask("find Oslo")?.action == .press(21) && !desk.model.asked.contains { $0.text.contains("Which of their words") })
    }

    // MARK: asked only once

    @Test func theSameTextIsNotAskedTwice() async {
        let desk = Desk(["has to be selected": ["Concert tickets": 1], "archive": ["Message > Archive": 0.9, "nothing": 0.1]])
        await desk.read(mails)
        await desk.ask("archive the tickets")
        let count = desk.model.asked.count, read = desk.model.read
        await desk.read(changed(mails) { $0.version = 2 })
        let again = await desk.ask("archive the tickets") { $0.look = 1 }
        #expect(again?.action == .press(3) && again?.ask.look == 1 && desk.model.asked.count == count && desk.model.read == read)
        // Something is different, so it is asked again.
        await desk.read(choosing(2, in: mails))
        await desk.ask("archive the tickets") { $0.look = 2 }
        #expect(desk.model.asked.count == count * 2)
    }

    /// Nearly every question that follows begins with all of the one before, so only the rest of it has to be read.
    @Test func aQuestionGoesOnFromTheOneBefore() async {
        let desk = Desk(["has to be selected": ["Concert tickets": 1], "archive": ["Message > Archive": 1], "delete": ["Message > Archive": 1]])
        await desk.read(mails)
        for said in ["archive the tickets", "delete the tickets"] {
            let before = desk.model.read[6], count = desk.model.asked.count
            #expect(await desk.ask(said)?.action == .press(3))
            let all = "\nThey say" + desk.model.basis.components(separatedBy: "\nThey say").last!
            #expect(desk.model.asked.count == count + 2 && desk.model.read[6] - before == desk.model.tokens(all, marks: true).count)
        }
        #expect(desk.model.isEmpty(6) && desk.model.isEmpty(7))
    }

    /// People say more and more, and mostly it is still about the same thing. So that is what it tries first.
    @Test func theLastAnswerIsTheFirstGuess() async {
        let desk = Desk(["has to be selected": ["nothing": 1], "flag": ["Message > Flag": 1]])
        await desk.read(mails)
        await desk.ask("flag") { $0.request = 9 }
        let first = desk.model.read[7]
        await desk.ask("flag it") { $0.request = 9 }
        #expect(desk.model.read[7] - first < first)
    }

    // MARK: newer words

    /// By the time the first question would be answered, they have said more.
    @Test func onlyTheNewestQuestionIsAnswered() async {
        let desk = Desk(["share": ["Share": 1]])
        await desk.read(photo)
        desk.model.once = { [picker = desk.picker] in picker.ask(Ask(request: 9, said: "share it with Theo")) }
        await desk.ask(Ask(request: 9, said: "share it"))
        #expect(desk.log.compactMap(\.pick).map(\.ask.said) == ["share it with Theo"] && desk.log.compactMap(\.reason).isEmpty)
    }

    /// The window is looked at again while the model is still thinking. If the text is the same, its answer is good for the new question too.
    @Test func anAnswerIsKeptWhenANewLookReadsTheSame() async {
        for (name, screen, count) in [("the same", changed(photo) { $0.version = 2 }, 1), ("another one", changed(photo) { $0.controls[1].value = "80" }, 2)] {
            let desk = Desk(["share": ["Share": 0.6, "Zoom In": 0.4]])
            await desk.read(photo)
            var guesses: [Int] = []
            desk.model.meanwhile = { [model = desk.model] text in if text.contains("They say") { guesses.append(model.read[7]) } }
            desk.model.once = { [picker = desk.picker] in
                picker.read(screen)
                picker.ask(Ask(request: 9, said: "share it", look: 1))
            }
            let pick = await desk.ask(Ask(request: 9, said: "share it"))
            #expect(pick?.ask.look == 1 && desk.model.asked.count == count, "\(name): \(desk.model.asked)")
            // Nobody waits for the first one any more, so it wasn't thought through.
            #expect(guesses.allSatisfy { $0 == 0 }, "\(name)")
        }
    }

    // MARK: when something goes wrong

    @Test func aBreakdownIsSurvivedOnce() async {
        let desk = Desk(["share": ["Share": 1]])
        await desk.read(photo)
        desk.model.once = { [model = desk.model] in model.pretendBroken() }
        let lesson = desk.model.read[0]
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.renewals == 1 && desk.model.loads == 1 && desk.model.read[0] == lesson * 2)
        // It breaks down every time, so there is no answer, and the next question gets one.
        desk.model.meanwhile = { [model = desk.model] text in if text.contains("share it now") { model.pretendBroken() } }
        #expect(await desk.ask("share it now") == nil && desk.log.compactMap(\.reason).count == 1 && desk.model.renewals == 3)
        desk.model.meanwhile = nil
        #expect(await desk.ask("share it please")?.action == .press(4))
    }

    /// Only the window has to be read again then.
    @Test func runningOutOfRoomIsSurvivedToo() async {
        let desk = Desk(["share": ["Share": 1]])
        await desk.read(photo)
        let read = desk.model.read
        desk.model.isFull = true
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.renewals == 0 && desk.model.read[0] == read[0] && desk.model.read[2] == read[2] * 2)
    }

    @Test func aBreakdownWhileReadingAheadIsSurvived() async {
        let desk = Desk(["share": ["Share": 1]])
        desk.model.meanwhile = { [model = desk.model] text in
            guard text.contains("Window \"") else { return }
            model.meanwhile = nil
            model.pretendBroken()
        }
        await desk.read(photo)
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.renewals == 1)
    }

    /// Without room for it the model goes, and the next question tries again. Nothing has changed in the window, so nobody sends that again.
    @Test func theNextQuestionTriesAgain() async {
        let desk = Desk(["share": ["Share": 1]])
        await desk.read(photo)
        desk.model.cannotRenew = true
        desk.model.once = { [model = desk.model] in model.pretendBroken() }
        await desk.ask("share it")
        #expect(desk.log.compactMap(\.state).last == .failed(.noMemory))
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.loads == 2)
    }

    /// Loading takes a second and a lot of memory. A window that changes is no reason to try that again.
    @Test func onlyAQuestionTriesAgain() async {
        let desk = Desk(["share": ["Share": 1]])
        desk.model.isGone = true
        await desk.read(shop)
        #expect(desk.log.compactMap(\.state).last == .failed(.noModel))
        desk.picker.read(mails)
        desk.picker.read(photo)
        await desk.ask("share it")
        desk.model.isGone = false
        #expect(await desk.ask("share it")?.action == .press(4) && desk.model.tries == 3)
    }

    // MARK: what is read

    @Test func theMenusOfTheLastAppsAreKept() async {
        let desk = Desk(["share": ["Share": 1]])
        func menus() -> Int { desk.log.compactMap(\.part).count { $0 == .menus } }
        let more = (1...3).map { n in changed(photo) { ($0.app, $0.bundle) = ("App \(n)", "app\(n)") } }
        for screen in [photo, mails, photo, mails, note, more[0], more[1], photo] { await desk.read(screen) }
        #expect(menus() == 5)
        // How sums are written needs a place too. So those that were needed last are still there, and the others aren't.
        await desk.read(more[2])
        await desk.read(calculator)
        await desk.read(photo)
        #expect(menus() == 7)
        await desk.read(mails)
        #expect(menus() == 8)
        // After a breakdown there is nothing left of any of them.
        await desk.read(photo)
        desk.model.once = { [model = desk.model] in model.pretendBroken() }
        await desk.ask("share it")
        await desk.read(mails)
        #expect(menus() == 10)
    }

    // MARK: somewhere else

    private let site = Action.go(.web("Fernwork"))

    /// Nothing here has to do with it, so it asks where else that could be. Whichever of their words go to the web, it is the web.
    @Test func whatIsNotHereMayBeSomewhereElse() async {
        let desk = Desk(["Best thing here ... horoscope": ["web: horoscope": 0.5, "web: my horoscope": 0.3, "files: horoscope": 0.1, "here": 0.1], "horoscope": ["nothing": 0.6, "Share": 0.4]], apps: ["Safari"])
        await desk.read(photo)
        let first = await desk.ask("find my horoscope")
        #expect(first?.action == .finished && first?.namesNothingHere == false && isClose(first?.fitsHere, 0.4))
        let pick = await desk.ask("find my horoscope") { $0.seeks = true }
        #expect(pick?.action == .go(.web("horoscope")) && isClose(pick?.sure, 0.8) && pick?.ask.seeks == true, "\(pick as Any)")
        #expect(desk.model.basis.contains("In front: Photos, \"Lake\"\nBest thing here: Share (button)\nNowhere here: horoscope\nThey say: \"find my horoscope\""), "\(desk.model.basis)")
        // Another look at the same window is no reason to ask the same thing again.
        let count = desk.model.asked.count
        #expect(await desk.ask("find my horoscope") { ($0.seeks, $0.look) = (true, 1) }?.action == pick?.action && desk.model.asked.count == count && desk.model.unknown.isEmpty)
    }

    @Test func whatIsHereAfterAllStaysHere() async {
        let desk = Desk(["Best thing here ... archive": ["here": 0.7, "web: Oslo": 0.3], "archive": ["Message > Archive": 0.5, "Compose": 0.3, "nothing": 0.2], "has to be selected": ["nothing": 1]])
        await desk.read(mails)
        let pick = await desk.ask("archive the one from Oslo") { $0.seeks = true }
        #expect(pick?.action == .press(20) && isClose(pick?.sure, 0.5) && pick?.ask.seeks == true && pick?.namesNothingHere == true, "\(pick as Any)")
    }

    /// When it could be both, they are asked with both.
    @Test func whatCouldBeHereOrThereIsAsked() async {
        let desk = Desk(["Best thing here ... sketch": ["here": 0.4, "files: sketch": 0.4, "answer": 0.2], "drawing": ["Share": 0.9, "nothing": 0.1], "sketch": ["Share": 0.7, "nothing": 0.3]])
        await desk.read(photo)
        let pick = await desk.ask("the sketch") { $0.seeks = true }
        #expect(pick?.options.map(\.action) == [.go(.files("sketch")), .press(4), .answer] && isClose(pick?.sure, 0.4), "\(pick as Any)")
        // Unless it knows what to do here.
        #expect(await desk.ask("the sketch, a drawing") { $0.seeks = true }?.action == .press(4))
    }

    /// It is told what plain code can see, and an app is never what fits best here.
    @Test func itHearsWhatIsOpenAndWhatNoAppIsCalled() async {
        let tabs = [Open(app: "Safari", title: "Tide times"), Open(app: "Safari", title: "Garden chairs")]
        let desk = Desk(["Best thing here ... tide": ["window: Tide times": 0.9, "here": 0.1], "Best thing here ... Fernwork": ["web: Fernwork": 0.9, "open: Safari": 0.1], "Fernwork is a": ["site": 1], "tide": ["nothing": 1],
                         "Fernwork": ["open Safari": 0.8, "Share": 0.2]],
                        apps: ["Safari", "Notes"], open: tabs)
        await desk.read(photo)
        #expect(await desk.ask("back to the tide times") { $0.seeks = true }?.action == .go(.window(tabs[0])))
        #expect(desk.model.basis.contains("Also open: Safari, \"Tide times\"\nThey") && !desk.model.basis.contains("chairs"))
        #expect(await desk.ask("open my Fernwork") { $0.seeks = true }?.action == .go(.web("Fernwork")))
        #expect(desk.model.basis.contains("Best thing here: nothing\nNowhere here: Fernwork\nNo app is called Fernwork\nThey"), "\(desk.model.basis)")
    }

    /// Nobody opens an app by a name that no app has, however much the rest sounds like one. A person's name is something else.
    @Test func whatNoAppIsCalledIsNotInAnApp() async {
        let said = "open my Fernwork letter from Dale", places: KeyValuePairs = ["open: Messages": 0.7, "files: Fernwork": 0.2, "web: Fernwork": 0.1]
        let says: KeyValuePairs = ["Best thing here ... Fernwork": places, "Fernwork is a": ["file": 0.6, "site": 0.1, "person": 0.3], "Fernwork": ["nothing": 1]]
        let desk = Desk(says, apps: ["Messages"]), other = Desk(says, apps: ["Messages"], files: [])
        await desk.read(photo)
        let pick = await desk.ask(said) { $0.seeks = true }
        #expect(pick?.options.map(\.action) == [.go(.files("Fernwork")), .go(.web("Fernwork"))] && isClose(pick?.sure, 0.2 / 0.3), "\(pick as Any)")
        // No file of theirs is called that either.
        await other.read(photo)
        #expect(await other.ask(said) { $0.seeks = true }?.sure == 1 && other.log.compactMap(\.pick).last?.action == .go(.web("Fernwork")))

        let chat = Desk(["Best thing here ... Nora": ["open: Messages": 0.7, "web: Nora": 0.3], "Nora is a": ["person": 0.9, "site": 0.1], "Nora": ["nothing": 1]], apps: ["Messages"], files: [])
        await chat.read(photo)
        #expect(await chat.ask("open the Nora chat") { $0.seeks = true }?.action == .open(app: "Messages"))
    }

    /// Whoever talks to somebody in the room is left alone, but only when that is likelier than anything else.
    @Test func whatIsForNobodyHereIsLeftAlone() async {
        let desk = Desk(["Best thing here ... tea": ["nothing": 0.8, "open: Notes": 0.2], "Best thing here ... picture": ["nothing": 0.3, "here": 0.4, "files: picture": 0.3], "tea": ["Share": 0.4, "nothing": 0.6], "picture": ["Share": 1]], apps: ["Notes"])
        await desk.read(photo)
        let tea = await desk.ask("bring me a cup of tea") { $0.seeks = true }
        #expect(tea?.action == .finished && tea?.name == Page.nothing && isClose(tea?.sure, 0.8))
        #expect(await desk.ask("the picture") { $0.seeks = true }?.action == .press(4))
    }

    @Test func anExactAppIsKnownBeforeAskingTheModel() async {
        for words in ["pull Brambleleaf up", "jump over to Brambleleaf", "head back to Brambleleaf"] {
            let desk = Desk(apps: ["Brambleleaf"])
            await desk.read(photo)
            let pick = await desk.ask(words)
            #expect(pick?.action == .open(app: "Brambleleaf") && desk.model.asked.isEmpty)
        }
    }

    /// People say the beginning of a name and leave out the rest. The model knows which app they mean, and nobody goes looking for a site with that name.
    @Test func theBeginningOfAnAppIsEnough() async {
        for said in ["open bramble", "Open Bramble.", "open the bramble app"] {
            let desk = Desk(["is a": ["site": 1], "ramble": ["open Brambleleaf": 0.6, "nothing": 0.4]], apps: ["Brambleleaf", "Notes"], files: [], madeUp: ["bramble", "Bramble"])
            await desk.read(photo)
            let pick = await desk.ask(said)
            #expect(pick?.action == .open(app: "Brambleleaf") && pick?.namesNothingHere == false && pick?.mayBeElsewhere(on: photo, isMeant: true) == false, "\(said): \(pick as Any)")
        }
    }

    /// What they want opened by a name is a site when nothing here, no app and no file is called that. The model only has to say that it isn't somebody's name.
    @Test func whatIsOpenedByItsNameIsASite() async {
        let says: KeyValuePairs<String, KeyValuePairs<String, Double>> = ["Fernwork is a": ["file": 0.7, "site": 0.2, "person": 0.1], "amazon is a": ["site": 0.9, "place": 0.1], "budget is a": ["file": 0.8, "site": 0.2],
                                                                         "Nora is a": ["person": 1], "Best thing here ... They say": ["nothing": 1], "They say": ["Share": 0.3, "nothing": 0.7]]
        func ask(_ said: String, open: [Open] = [], files: [String] = []) async -> (pick: Pick?, asked: Bool) {
            let desk = Desk(says, apps: ["Safari", "Messages"], open: open, files: files, madeUp: ["Fernwork", "Nora"])
            await desk.read(photo)
            let pick = await desk.ask(said) { $0.seeks = true }
            return (pick, desk.model.asked.contains { $0.on == Pretend.aside && !$0.text.contains(" is a") })
        }
        // It is no word, and no file has that name either.
        let site = await ask("open my Fernwork and go to the message from Dale")
        #expect(site.pick?.action == .go(.web("Fernwork")) && site.pick?.name == "web: Fernwork" && isClose(site.pick?.sure, 1) && !site.asked, "\(site)")
        // An ordinary word is only the name of a site when the model knows it as one.
        let amazon = await ask("open amazon and look for a lamp"), budget = await ask("open my budget")
        #expect(amazon.pick?.action == .go(.web("amazon")) && isClose(amazon.pick?.sure, 0.9) && !amazon.asked && budget.asked && budget.pick?.action == .finished)
        // With a file of that name, or a person, the second question decides. A site that everybody knows is one also when some file has its name in it.
        let file = await ask("open my Fernwork", files: ["Fernwork"]), nora = await ask("open Nora"), order = await ask("open amazon", files: ["amazon"]), called = await ask("open amazon", files: ["amazon order"])
        #expect(file.asked && nora.asked && file.pick?.action == .finished && order.asked && called.pick?.action == .go(.web("amazon")))
        // It may be open already.
        let tab = Open(app: "Safari", title: "Messages | Fernwork")
        #expect(await ask("open my Fernwork", open: [tab, Open(app: "Safari", title: "Tides")]).pick?.action == .go(.window(tab)))
    }

    /// What it found has a word of the name in it, and that name is another one. "News" itself would be right for "open News".
    @Test func anotherNameWithTheSameWordIsNotIt() async {
        let page = changed(photo) { $0.controls += [control(30, .link, "Weekly News"), control(31, .link, "Hacker spaces")] }
        for (sure, isElsewhere) in [(0.5, true), (0.95, false)] {
            let desk = Desk(["Hacker News is a": ["site": 1], "Hacker News": ["Weekly News": sure, "nothing": 1 - sure]], files: [])
            await desk.read(page)
            let first = await desk.ask("open Hacker News"), second = await desk.ask("open Hacker News") { $0.seeks = true }
            #expect(first?.namesNothingHere == isElsewhere && (!isElsewhere || second?.action == .go(.web("Hacker News"))), "\(sure) \(second as Any)")
        }
    }

    /// "Open my packing list" next to a folder called "House": what they want opened shows nowhere, and it isn't sure of what it has found. So it looks among their files.
    @Test func whatTheyWantOpenedMayBeAFileOfTheirs() async {
        for (files, house, isAsked) in [(["packing list"], 0.5, true), ([], 0.5, false), (["packing list"], 0.9, true)] {
            let desk = Desk(["is a": ["file": 1], "Best thing here ... packing list": ["files: packing list": 1], "packing list": ["Share": house, "Image > Rotate": 0.95 - house]], files: files)
            await desk.read(photo)
            let first = await desk.ask("open my packing list"), second = await desk.ask("open my packing list") { $0.seeks = true }
            #expect(first?.namesNothingHere == (house < 0.55) && desk.model.asked.contains { $0.on == Pretend.aside && !$0.text.contains(" is a") } == isAsked)
            #expect(second?.action == (files.isEmpty ? .press(4) : .go(.files("packing list"))), "\(second as Any)")
        }
    }

    /// In front of a calendar "book the squash court" sounds like a new event, but they have said where they want it done.
    @Test func aSiteTheyWantItDoneOnIsWhereItIsDone() async {
        // Nobody has heard of it, and it isn't somebody, a place or a day either.
        let site: KeyValuePairs = ["site": 1.0], nothing: KeyValuePairs = ["site": 0.4, "place": 0.3, "day": 0.3], place: KeyValuePairs = ["site": 0.4, "place": 0.6]
        for (said, kinds, isThere) in [("get the squash court on Fernwork", site, true), ("get the squash court on Fernwork", nothing, true), ("get the squash court on Fernwork", place, false), ("get the squash court from Fernwork", site, false)] {
            let desk = Desk(["is a": kinds, "Best thing here ... squash": ["here": 0.9, "web: Fernwork": 0.1], "squash": ["Share": 0.9, "nothing": 0.1]], files: [], madeUp: ["Fernwork"])
            await desk.read(photo)
            #expect(await desk.ask(said) { $0.seeks = true }?.action == (isThere ? .go(.web("Fernwork")) : .press(4)), "\(said) \(kinds)")
        }
    }

    /// In words that they dictate, a site is only what they write about. Next to them, or in a search, it still says where to go.
    @Test func aSiteInWhatTheyDictateIsText() async {
        let place = "Where do these words go?", texts = [("say we found the oak on Fernwork", "we found the oak on Fernwork", false), ("write on Fernwork that we found the oak", "we found the oak", true)]
        for (said, words, isElsewhere) in texts {
            let desk = Desk([place: ["at the end": 1], "Which of their words": [words: 1], said: ["type": 1]], madeUp: ["Fernwork"])
            await desk.read(changed(note) { $0.text = nil })
            let pick = await desk.ask(said) { $0.isTyped = true }
            #expect(pick?.action == .type(words) && pick?.namesNothingHere == isElsewhere, "\(said) \(pick as Any)")
        }
        let search = Desk(["Which of their words": ["Fernwork for oak": 1], "search": ["Search [field]": 1]], madeUp: ["Fernwork"])
        await search.read(changed(shop) { $0.controls[0] = control(1, .field, "Search") })
        let pick = await search.ask("search Fernwork for oak") { $0.isTyped = true }
        #expect(pick?.action == .set(1, "Fernwork for oak") && pick?.namesNothingHere == true, "\(pick as Any)")
    }

    /// What is left of a request, in the model's words, can leave out which one it was. Theirs still say it.
    @Test func whichOfTwoWithTheSameName() async {
        let desk = Desk(["lock": ["Lock this card (Debit card)": 0.6, "Lock this card (Credit card)": 0.3, "nothing": 0.1]])
        await desk.read(changed(photo) { screen in
            screen.controls = [(1, "Debit card"), (2, "Credit card")].map { id, near in control(id, .button, "Lock this card") { $0.near = near } }
        })
        #expect(await desk.ask("lock the card") { $0.own = "I left my credit card in the taxi, lock it" }?.action == .press(2))
        #expect(await desk.ask("lock the card")?.action == .press(1))
    }

    /// A page that is open and has the name is proof enough that it is a site, unless somebody is called that.
    @Test func whatIsOpenByThatNameIsWhereItIsDone() async {
        let page = Open(app: "Safari", title: "Fernwork - Courts")
        for (kinds, isThere) in [(["place": 0.4, "site": 0.3, "app": 0.3] as KeyValuePairs, true), (["person": 0.9, "site": 0.1], false)] {
            let desk = Desk(["is a": kinds, "Best thing here ... squash": ["here": 0.6, "window: Fernwork - Courts": 0.3, "web: Fernwork": 0.1], "squash": ["Share": 0.9, "nothing": 0.1]], open: [page], files: [], madeUp: ["Fernwork"])
            await desk.read(photo)
            #expect(await desk.ask("get the squash court on Fernwork") { $0.seeks = true }?.action == (isThere ? .go(.window(page)) : .press(4)))
        }
    }

    /// All of what they ask about shows here, so where it is needn't be asked. As long as it isn't sure that they want to know something, that is one of the choices.
    @Test func whatTheyAskAboutIsHere() async {
        let desk = Desk(["what is the brightness": ["just a question": 0.6, "Share": 0.4], "what is a lighthouse": ["just a question": 0.6, "Share": 0.4], "share the brightness": ["just a question": 0.4, "Share": 0.3, "Zoom In": 0.3],
                         "why is the brightness": ["just a question": 0.4, "Share": 0.3, "Zoom In": 0.3]])
        await desk.read(photo)
        for (said, isAboutThis) in [("what is the brightness", true), ("what is a lighthouse", false)] {
            let pick = await desk.ask(said)
            #expect(pick?.action == .answer && pick?.isAboutThis == isAboutThis && pick?.mayBeElsewhere(on: photo, isMeant: true) == !isAboutThis, "\(pick as Any)")
        }
        #expect(await desk.ask("why is the brightness like that")?.options.map(\.action) == [.answer, .press(4), .press(1)])
        #expect(await desk.ask("share the brightness")?.options.map(\.action) == [.press(4), .press(1)])
    }

    /// "Household budget" next to a note called "Budget review": a file of theirs goes by the very words, so it isn't the note.
    @Test func aFileThatIsCalledLikeThatIsTold() async {
        let desk = Desk(["Also a file: Kitchen budget 2027.xlsx ... kitchen budget": ["files: kitchen budget": 1], "Best thing here ... kitchen budget": ["here": 1], "kitchen budget": ["Share": 0.7, "nothing": 0.3], "share": ["Share": 0.7, "nothing": 0.3]],
                        files: ["Kitchen budget 2027.xlsx", "Share prices.zip"])
        await desk.read(photo)
        let pick = await desk.ask("where's the kitchen budget"), found = await desk.ask("where's the kitchen budget") { $0.seeks = true }
        #expect(pick?.action == .press(4) && pick?.namesNothingHere == true && found?.action == .go(.files("kitchen budget")), "\(found as Any)")
        // One word alone fits something of theirs too often, and what is called like that here is meant.
        #expect(await desk.ask("share")?.namesNothingHere == false)
        // Nothing of theirs is called that, or nobody knows.
        for files in [["Kitchen.jpg", "Budget.xlsx"], nil] {
            let desk = Desk(["kitchen budget": ["Share": 0.7, "nothing": 0.3]], files: files)
            await desk.read(photo)
            #expect(await desk.ask("where's the kitchen budget")?.namesNothingHere == false)
        }
        // It is quite sure of what it has found.
        let sure = Desk(["kitchen budget": ["Share": 0.95, "nothing": 0.05]], files: ["Kitchen budget 2027.xlsx"])
        await sure.read(photo)
        #expect(await sure.ask("where's the kitchen budget")?.namesNothingHere == false)
    }

    /// The same way once more would lead to the same place.
    @Test func aWayThatLedNowhereIsNotTakenAgain() async {
        let desk = Desk(["Best thing here ... horoscope": ["files: horoscope": 0.8, "web: horoscope": 0.15, "here": 0.05], "horoscope": ["nothing": 1]], writes: ["Left": (" find the horoscope", 1)])
        await desk.read(photo)
        let pick = await desk.ask("find my horoscope") { ($0.seeks, $0.ways, $0.done) = (true, [.go(.files("horoscope"))], ["looked for \"horoscope\" in the Finder"]) }
        #expect(pick?.action == .go(.web("horoscope")) && isClose(pick?.sure, 0.75), "\(pick as Any)")
    }

    /// The chat is on that page or nowhere, however much it sounds like one of their apps. Only what they call by its name is somewhere else again.
    @Test func whoeverHasGotThereOnlyLeavesForAName() async {
        let desk = Desk(["Best thing here ... They say": ["open: Messages": 1], "Quillmark is a": ["site": 1], "Fernwork is a": ["site": 1], "They say": ["nothing": 1]],
                        writes: ["Theo\"\nDone": (" open the chat with Theo", 1), "Quillmark\"\nDone": (" open Quillmark", 1), "again\"\nDone": (" open Fernwork", 1)],
                        apps: ["Messages"], files: [], madeUp: ["Fernwork", "Quillmark", "Theo"])
        await desk.read(photo)
        func ask(_ said: String) async -> Pick? { await desk.ask(said) { [site] in ($0.seeks, $0.ways, $0.done) = (true, [site], ["opened \"Fernwork\""]) } }
        let chat = await ask("open Fernwork and the chat with Theo")
        #expect(chat?.action == .finished && chat?.name == Page.nothing && chat?.rest == "open the chat with Theo" && !desk.model.asked.contains { $0.on == Pretend.aside }, "\(chat as Any)")
        #expect(await ask("open Fernwork and then Quillmark")?.action == .go(.web("Quillmark")))
        // Being there already, it doesn't go there again.
        #expect(await ask("open Fernwork again")?.action == .finished)
    }

    /// "Open my Fernwork" would only lead astray once it is open. What counts there is what is still to be done.
    @Test func afterADoorOnlyTheRestCounts() async {
        let said = "open my Fernwork and share the picture"
        let desk = Desk(["share the picture": ["Share": 0.9, "nothing": 0.1]], writes: ["Left": (" share the picture", 1)])
        await desk.read(photo)
        let pick = await desk.ask(said) { [site] in ($0.ways, $0.done) = ([site], ["opened \"Fernwork\""]) }
        #expect(pick?.action == .press(4) && isClose(pick?.sure, 0.9) && pick?.ask.said == said && pick?.rest == "share the picture", "\(pick as Any)")
        // The words count as theirs, and it is only asked once what is left.
        let count = desk.model.asked.count { $0.text.contains("Left") }
        await desk.ask(said) { [site] in ($0.ways, $0.done, $0.look) = ([site], ["opened \"Fernwork\""], 1) }
        #expect(desk.model.asked.count { $0.text.contains("Left") } == count && count == 1)
    }

    /// Once nothing of it is left, their words still sound like one more step: "Fernwork". That counts no more, unless something waits to be filled in.
    @Test func afterADoorNothingLeftIsTheEnd() async {
        let desk = Desk(["Left:": [" nothing": 0.8], "share the picture": ["Share": 0.9, "nothing": 0.1]])
        await desk.read(photo)
        func ask(_ change: @escaping (inout Ask) -> Void = { _ in }) async -> Pick? {
            await desk.ask("open my Fernwork and share the picture") { [site] in ($0.ways, $0.done) = ([site], ["opened \"Fernwork\"", "pressed \"Share\""]); change(&$0) }
        }
        let pick = await ask(), field = await ask { $0.isToWrite = true }, box = await ask { $0.confirm = 4 }
        #expect(pick?.action == .finished && pick?.name == Page.allDone && isClose(pick?.sure, 0.8) && pick?.rest == nil, "\(pick as Any)")
        #expect(field?.action == .press(4) && box?.action == .press(4))
    }

    /// "Go back to my letter": the letter is open in another window, and all this one has for it is a way back.
    @Test func whatIsOpenElsewhereIsLookedInto() async {
        let letter = Open(app: "TextEdit", title: "Letter to Theo.rtf"), other = Open(app: "TextEdit", title: "Letter to Dale.rtf")
        for (open, isElsewhere) in [([letter, other], true), ([], false)] {
            let desk = Desk(["go back": ["Zoom In": 0.9, "nothing": 0.1], "zoom in": ["Zoom In": 0.9, "nothing": 0.1]], open: open)
            await desk.read(photo)
            let pick = await desk.ask("go back to the letter"), zoom = await desk.ask("zoom in")
            // Even when no title matches, the app itself may be what they mean.
            #expect(pick?.action == .press(1) && pick?.namesNothingHere == isElsewhere && pick?.mayBeElsewhere(on: photo, isMeant: true) == true && zoom?.namesNothingHere == false, "\(open)")
        }
    }

    /// They looked for their horoscope, and one of the links on the page sounds more like it than the first result does. But they said the first one.
    @Test func whatTheyCountToIsNoOtherEntry() async {
        func link(_ id: Int, _ name: String) -> Control { control(id, .link, name) { ($0.isWeb, $0.list, $0.box) = (true, -7, Box(x: 0, y: Double(id) * 90, width: 300, height: 20)) } }
        let results = Screen(version: 1, app: "Safari", bundle: "safari", window: "Results", windowID: 9, controls: [link(1, "Chart Calculator"), link(2, "Astro Today"), control(3, .button, "Share")])
        for (said, chance) in [("open the first result", 0.8), ("open the first one from Astro", 0.3), ("open the one after the first one", 0.3), ("open the first one and the second one", 0.3)] {
            let desk = Desk([said: ["Astro Today": 0.5, "Chart Calculator": 0.3, "Share": 0.2]])
            await desk.read(results)
            let pick = await desk.ask(said) { $0.counted = Page.counted(in: said, on: results) }, first = pick?.options.first { (one: Option) in one.action == .press(1) }
            #expect(isClose(first?.sure, chance), "\(said): \(pick as Any)")
        }
        // The model is so sure of the wrong one that it never got to the right one.
        for (said, action) in [("open the first result", Action.press(1)), ("open the first result from Astro", .press(2))] {
            let desk = Desk([said: ["Astro Today": 1]])
            await desk.read(results)
            let pick = await desk.ask(said) { $0.counted = Page.counted(in: said, on: results) }
            #expect(pick?.action == action && isClose(pick?.sure, 1), "\(said): \(pick as Any)")
        }
    }

    /// A letter that says it hasn't got it in the name of a button. What it says only counts for a question, because "lighthouse" in a letter opens nothing.
    @Test func whatTheTextSaysIsHere() async {
        let text = WindowText(title: "Lake", lines: [.init("Notes on the shot", isHeading: true), .init("The lighthouse on the left was painted in May.")])
        func asked(_ said: String, _ text: WindowText?) async -> String? {
            let desk = Desk([said: ["just a question": 0.5, "Share": 0.4], "Best thing": ["answer": 0.8, "web: lighthouse": 0.2]], text: text)
            await desk.read(photo)
            await desk.ask(said) { $0.seeks = true }
            return desk.model.asked.last?.on == Pretend.aside ? desk.model.basis : nil
        }
        let question = await asked("when was the lighthouse painted", text), without = await asked("when was the lighthouse painted", nil), wish = await asked("open the lighthouse painting", text)
        #expect(question?.contains("It says: \"Notes on the shot: The lighthouse on the left was painted in May.\"") == true && question?.contains("Nowhere here") == false, "\(question ?? "")")
        #expect(without?.contains("It says") == false && without?.contains("Nowhere here: lighthouse, painted") == true && wish?.contains("It says") == false && wish?.contains("Nowhere here: lighthouse") == true, "\(wish ?? "")")
    }

    /// Words in the bar at the top of a browser go to the web, and there they would take the place of the page that is open. When they name the bar themselves, that is where
    /// the words go.
    @Test func theBarOfABrowserIsTheWeb() async {
        let page = Screen(version: 1, app: "Safari", bundle: "safari", window: "Puffin", windowID: 9, controls: [
            control(1, .field, "Address and search bar") { $0.part = .toolbar }, control(2, .field, "Search") { $0.isWeb = true }, control(3, .link, "Birds") { $0.isWeb = true },
        ])
        let desk = Desk(["go to the BBC": ["Address and search bar [field]": 0.7, "nothing": 0.3], "in the address bar": ["Address and search bar [field]": 0.9, "nothing": 0.1], "look for": ["Search [field]": 0.9, "nothing": 0.1],
                         "Which of their words go there?": ["BBC": 1]])
        await desk.read(page)
        let web = await desk.ask("go to the BBC and show me the sport news"), bar = await desk.ask("put BBC in the address bar"), here = await desk.ask("look for BBC on this page")
        #expect(web?.action == .go(.web("BBC")) && isClose(web?.sure, 0.7) && web?.name == "web: BBC" && web?.options.first?.action == .go(.web("BBC")), "\(web as Any)")
        #expect(bar?.action == .set(1, "BBC") && here?.action == .set(2, "BBC"), "\(bar as Any), \(here as Any)")
        // Once they are on the site they wanted, the bar would only take them away from it.
        let there = Desk(["Left:": [" nothing": 0.02], "look up puffins": ["Address and search bar [field]": 0.6, "Search [field]": 0.3, "nothing": 0.1], "Which of their words go there?": ["puffins": 1]], writes: ["Left:": (" look up puffins", 1)])
        await there.read(page)
        let pick = await there.ask("open Fernwork and look up puffins") { ($0.request, $0.ways, $0.done) = (1, [.go(.web("Fernwork"))], ["opened \"Fernwork\""]) }
        #expect(pick?.action == .set(2, "puffins") && isClose(pick?.sure, 0.75), "\(pick as Any)")
    }

    /// The start page of a site hardly ever has it already, but something there leads to it.
    @Test func whatIsNotOnThePageMayBeBehindALink() async {
        func link(_ id: Int, _ kind: Control.Kind, _ name: String) -> Control { control(id, kind, name) { $0.isWeb = true } }
        let start = Screen(version: 1, app: "Safari", bundle: "safari", window: "Fernwork", windowID: 9, controls: [
            link(1, .link, "Messages"), link(2, .link, "Your orders"), link(3, .button, "Search"), link(4, .field, "Name"), control(5, .button, "Reload"),
        ])
        let said = "open my Fernwork and star the chat with Theo"
        func desk(_ chance: Double) -> Desk {
            Desk(["Left:": [" nothing": 0.02], "star the chat": ["nothing": 0.7, "Your orders": 0.1], "That isn't on this page.": ["Messages": chance, "nothing": 1 - chance]], writes: ["Left:": (" star the chat with Theo", 1)])
        }
        func ask(_ desk: Desk, after steps: Int = 1, _ screen: Screen) async -> Pick? {
            await desk.read(screen)
            return await desk.ask(said) { [site] in ($0.request, $0.ways, $0.done) = (1, [site], ["opened \"Fernwork\""] + (1..<steps).map { "pressed \"Page \($0)\"" }) }
        }
        let there = desk(0.8), pick = await ask(there, start)
        #expect(pick?.action == .press(1) && isClose(pick?.sure, 0.8) && pick?.rest == "star the chat with Theo" && pick?.ask.said == said, "\(pick as Any)")
        // Only what can lead somewhere is offered, and not the search, which the usual question knows as well.
        #expect(desk(1).model.unknown.isEmpty && there.model.unknown.isEmpty)
        // Nothing leads to it.
        #expect(await ask(desk(0.1), start)?.action == .finished)
        // In an app nothing is a way to another page.
        #expect(await ask(desk(0.8), changed(start) { screen in screen.controls = screen.controls.map { one in control(one.id, one.kind, one.name) } })?.action == .finished)
        // It isn't sure what to use here. When the way there is the same thing, that is it. Another one settles nothing.
        for (way, sure) in [("Messages", 0.9), ("Your orders", 0.5)] {
            let desk = Desk(["Left:": [" nothing": 0.02], "star the chat": ["Messages": 0.5, "Your orders": 0.3, "Search": 0.2], "That isn't on this page.": [way: 0.9, "nothing": 0.1]], writes: ["Left:": (" star the chat with Theo", 1)])
            let pick = await ask(desk, start)
            #expect(pick?.action == .press(1) && pick.map { abs($0.sure - sure) < 0.1 } == true, "\(way): \(pick as Any)")
        }
        // Neither question is sure, but both like the same link best. When the other one is just as likely there, it is still a guess.
        for (other, sure) in [(0.02, 0.68), (0.18, 0.41)] {
            let desk = Desk(["Left:": [" nothing": 0.02], "tell Theo": ["nothing": 0.5, "Reload": 0.3 - other, "Messages": 0.2, "Your orders": other], "That isn't on this page.": ["Messages": 0.4, "Your orders": 0.3, "nothing": 0.3]], writes: ["Left:": (" tell Theo I'm late", 1)])
            await desk.read(start)
            let pick = await desk.ask("open my Fernwork and tell Theo I'm late") { [site] in ($0.request, $0.ways, $0.done) = (1, [site], ["opened \"Fernwork\""]) }
            #expect(pick?.action == .press(1) && pick.map { abs($0.sure - sure) < 0.06 } == true, "\(other): \(pick as Any)")
        }
        // Alone, this question would have gone to the orders. The usual one never thought of them.
        let both = Desk(["Left:": [" nothing": 0.02], "tell Theo": ["nothing": 0.5, "Reload": 0.28, "Messages": 0.2, "Your orders": 0.02], "That isn't on this page.": ["Your orders": 0.5, "Messages": 0.3, "nothing": 0.2]], writes: ["Left:": (" tell Theo I'm late", 1)])
        await both.read(start)
        let chosen = await both.ask("open my Fernwork and tell Theo I'm late") { [site] in ($0.request, $0.ways, $0.done) = (1, [site], ["opened \"Fernwork\""]) }
        #expect(chosen?.action == .press(1) && isClose(chosen?.sure, 0.69), "\(chosen as Any)")
        // "Tell Theo I'm late" on a page with nothing to write in: whatever it says instead, there is a way, unless they want to know something.
        // Nor does anybody write to Theo in Mail who has just asked for Fernwork.
        for (left, usual, action) in [("tell Theo I'm late", "just a question", Action.press(1)), ("tell Theo I'm late", "ask which one", .press(1)), ("tell Theo I'm late", "open Mail", .press(1)), ("open Mail for Theo", "open Mail", .open(app: "Mail")),
                                      ("what does Theo want", "just a question", .answer)] {
            let desk = Desk(["Left:": [" nothing": 0.02], left: [usual: 0.4, "Your orders": 0.2, "Reload": 0.2, "Search": 0.2], "That isn't on this page.": ["Messages": 0.8, "nothing": 0.2]], writes: ["Left:": (" " + left, 1)], apps: ["Mail"])
            await desk.read(start)
            let pick = await desk.ask("open my Fernwork and \(left)") { [site] in ($0.request, $0.ways, $0.done) = (1, [site], ["opened \"Fernwork\""]) }
            #expect(pick?.action == action, "\(left), \(usual): \(pick as Any)")
        }
        // Something is left for sure, so "all done" is no answer, and neither is the link that only leads back here.
        let home = changed(start) { $0.controls.insert(link(6, .link, "Fernwork"), at: 0) }
        for (nothing, action) in [(0.02, Action.press(1)), (0.3, .finished)] {
            let desk = Desk(["Left:": [" nothing": nothing], "star the chat": ["Fernwork": 0.35, "all done": 0.25, "Messages": 0.4], "That isn't on this page.": ["Fernwork": 1]], writes: ["Left:": (" star the chat with Theo", 1)])
            await desk.read(home)
            let pick = await desk.ask(said) { [site] in ($0.request, $0.ways, $0.done, $0.over) = (1, [site], ["opened \"Fernwork\""], [Step(id: 1, action: site, name: "web: Fernwork")]) }
            #expect(pick?.action == action && (action == .finished || isClose(pick?.sure, 1)), "\(nothing): \(pick as Any)")
        }
        // Whoever hasn't found it after two pages is only wandering around.
        #expect(await ask(there, after: 2, start)?.action == .press(1))
        #expect(await ask(there, after: 3, start)?.action == .finished)
    }

    // MARK: what is left

    @Test func whileTheWindowSettlesOnlyTheChanceIsNeeded() async {
        let desk = Desk(["Left:": [" nothing": 0.04], "reveal": ["Share": 1]])
        await desk.read(ledger)
        var ask = Ask(request: 1, said: "reveal the photo and send it along", done: ["pressed \"Preview\""])
        desk.picker.prepareRest(ask)
        let early = await desk.finish()
        #expect(early.compactMap(\.pick).isEmpty)
        #expect(desk.model.asked.count == 1 && desk.model.asked.first?.text.hasSuffix("Left:") == true)
        #expect(desk.model.unknown.isEmpty)
        await desk.read(photo)
        let pick = await desk.ask(ask)
        #expect(pick?.action == .press(4) && pick?.nothing == 0.04)
        #expect(desk.model.asked.map { $0.text.hasSuffix("Left:") } == [true, false])
        ask.said += " to the archive"
        await desk.ask(ask)
        #expect(desk.model.asked.count { $0.text.hasSuffix("Left:") } == 2)
    }

    @Test func aLikelyControlDoesNotProveThereIsMoreToDo() async {
        for words in ["The canvas is tiny, enlarge it", "Enlarge the canvas. That looks better.", "Enlarge the canvas and leave it there", "Enlarge the canvas"] {
            for nothing in [0.3, 0.499, 0.5, 0.65] {
                let desk = Desk(["Left:": [" nothing": nothing], "canvas": ["Share": 1]])
                await desk.read(photo)
                let pick = await desk.ask(words) { $0.done = ["pressed \"Zoom In\""] }
                #expect(pick?.action == (nothing >= 0.5 ? .finished : .press(4)) && pick?.isMoreLeft == false, "\(words), \(nothing)")
                #expect(desk.model.asked.first?.text.hasSuffix("Left:") == true)
                #expect(desk.model.unknown.isEmpty)
            }
        }
    }

    @Test func theRemainderOnlyNeedsWordsWhenTheNextStepNeedsThem() async {
        let words = "lighten the image, then share it"
        for (chance, nothing, writes) in [(0.95, 0.01, false), (0.4, 0.05, false), (0.4, 0.049, true)] {
            let desk = Desk(["Left:": [" nothing": nothing], "lighten": ["Zoom In": chance, "Share": 0.3, "Image > Rotate": 0.3], "send a copy": ["Share": 1]],
                            writes: ["Left:": (" send a copy", 1)])
            await desk.read(photo)
            let pick = await desk.ask(words) { $0.done = ["set \"Brightness\" to \"60\""] }
            let left = desk.log.compactMap { if case .left(let text, _) = $0 { text } else { nil as String? } }
            #expect(left == (writes ? ["send a copy"] : []))
            #expect(pick?.action == (writes ? .press(4) : .press(1)))
        }
    }

    @Test func aSwitchCanOnlyBeChangedAgainForTheWordsLeft() async {
        let words = "hide the grid, then restore it"
        for (left, expected) in [("restore it", Action.set(3, "on")), ("", .finished), ("share it", .press(4))] {
            let desk = Desk(["Left:": [" nothing": 0.01], "hide the grid": ["Grid [switch]": 1], "It is off now. On or off?": ["on": 1],
                             "restore it": ["Grid [switch]": 1], "share it": ["Share": 1]], writes: ["Left:": (" " + left, 1)])
            await desk.read(photo)
            let old = Step(id: 1, action: .set(3, "off"), control: photo.control(3), name: "Grid [switch]")
            let pick = await desk.ask(words) { ($0.done, $0.over) = ([Lesson.did(old)], [old]) }
            #expect(pick?.action == expected, "\(left), \(String(describing: pick?.action))")
            #expect(pick?.rest == (left.isEmpty ? nil : left))
        }
    }

    private var ledger: Screen {
        let links = (2...60).map { control($0, .link, "Entry number \($0)") }
        return Screen(version: 2, app: "Inkloom", window: "Ledger", windowID: 2, controls: [control(1, .button, "Details")] + links)
    }

    @Test func whenToAskWhatIsLeft() {
        var ask = Ask(request: 1, said: "go to the ledger")
        #expect(!Picker.shouldAsk(ask, keypad: nil))
        ask.done = ["pressed \"Ledger\""]
        #expect(Picker.shouldAsk(ask, keypad: nil))
        #expect(!Picker.shouldAsk(ask, keypad: Keypad(calculator)))
        #expect(Picker.shouldAsk(ask, keypad: Keypad(box)))
        ask.said += " and show details"
        #expect(Picker.shouldAsk(ask, keypad: nil))
        ask.chosen = "Details"
        #expect(!Picker.shouldAsk(ask, keypad: nil))
        (ask.chosen, ask.confirm) = (nil, 1)
        #expect(!Picker.shouldAsk(ask, keypad: nil))
        (ask.confirm, ask.isToWrite) = (nil, true)
        #expect(!Picker.shouldAsk(ask, keypad: nil))
    }

    @Test func nowCanStartTheNextRequest() {
        for (words, expected) in [("go to the ledger now open details", true), ("go to the ledger now", false), ("go to the ledger, please", false)] {
            #expect(Speech.couldHoldMore(words) == expected, "\(words)")
        }
    }

    @Test func aClearEndComesBeforeTheNewPage() async throws {
        let desk = Desk(["Left:": [" nothing": 0.85], "ledger": ["Details": 1]])
        let pick = await desk.ask("go to the ledger", on: ledger) { $0.done = ["pressed \"Ledger\""] }
        #expect(pick?.action == .finished && pick?.name == Page.allDone && pick?.sure == 0.85 && pick?.finishedEarly == true)
        #expect(desk.model.asked.count == 1 && desk.model.asked.first?.text.hasSuffix("Left:") == true)
        let end = try #require(desk.log.firstIndex { $0.pick != nil })
        #expect(desk.log[end...].compactMap(\.part).starts(with: [.menus, .window]))
        // A second measurement of the same words has to pay for its own answer.
        await desk.picker.forgetWindows()
        await desk.read(ledger)
        let again = await desk.ask("go to the ledger") { $0.done = ["pressed \"Ledger\""] }
        #expect(again?.action == .finished && again?.finishedEarly == true)
        #expect(desk.model.asked.count { $0.text.hasSuffix("Left:") } == 2)
    }

    @Test func aLessCertainEndStillNeedsThePage() async throws {
        let desk = Desk(["Left:": [" nothing": 0.299], "ledger": ["Details": 1]])
        let pick = await desk.ask("go to the ledger", on: ledger) { $0.done = ["pressed \"Ledger\""] }
        #expect(pick?.action == .press(1) && pick?.finishedEarly == false)
        #expect(desk.model.asked.map { $0.text.hasSuffix("Left:") } == [true, false])
        let ask = try #require(pick?.ask)
        let again = await desk.ask(ask)
        #expect(again == pick && desk.model.asked.count == 2)
    }

    @Test func theWordsLeftAfterAStepAreOnlyAskedForOnce() async {
        let desk = Desk(["Left:": [" nothing": 0.02], "the ledger": ["all done": 1], "show details": ["Details": 1]], writes: ["Left:": (" show details", 1)])
        let pick = await desk.ask("show details in the ledger", on: ledger) { $0.done = ["pressed \"Ledger\""] }
        #expect(pick?.action == .press(1) && pick?.rest == "show details")
        #expect(desk.model.asked.map { $0.text.hasSuffix("Left:") } == [true, false, true, false])
    }

    @Test func evenTwoWishesCanBeFinishedBeforeReadingThePage() async {
        let desk = Desk(["Left:": [" nothing": 1], "ledger": ["Details": 1]])
        let pick = await desk.ask("go to the ledger and show details", on: ledger) { $0.done = ["pressed \"Ledger\""] }
        #expect(pick?.action == .finished && desk.model.asked.count == 1)

        let unsure = Desk(["Left:": [" nothing": 1], "ledger": ["Details": 0.51, "nothing": 0.49]])
        let end = await unsure.ask("go to the ledger and show details", on: ledger) { $0.done = ["pressed \"Ledger\""] }
        #expect(end?.action == .finished && end?.finishedEarly == true)
        #expect(unsure.model.asked.map { $0.text.hasSuffix("Left:") } == [true])
    }

    @Test func aWindowThatIsNearlyReadCanStillBeSkipped() async throws {
        let desk = Desk(["Left:": [" nothing": 1], "ledger": ["Details": 1]])
        let page = Page(ledger, apps: [])
        let tokens = desk.model.tokens(page.visible).count
        #expect(tokens >= 250 && tokens - 160 < 250)
        desk.model.meanwhile = { [picker = desk.picker, model = desk.model] text in
            guard text.contains("Window \"Ledger\"") else { return }
            model.meanwhile = nil
            picker.ask(Ask(request: 1, said: "go to the ledger", done: ["pressed \"Ledger\""]))
        }
        await desk.read(ledger)
        let pick = try #require(desk.log.compactMap(\.pick).last)
        #expect(pick.finishedEarly && pick.action == .finished && pick.options.isEmpty)
        #expect(desk.model.asked.map { $0.text.hasSuffix("Left:") } == [true])
    }

    @Test func theMenusAloneCanBeWorthSkipping() async {
        var screen = ledger
        screen.controls = [screen.controls[0]]
        screen.commands = (10...100).map { command($0, "View", "Outline \($0)") }
        let desk = Desk(["Left:": [" nothing": 1], "ledger": ["Details": 1]])
        let pick = await desk.ask("go to the ledger", on: screen) { $0.done = ["pressed \"Ledger\""] }
        #expect(pick?.finishedEarly == true && desk.model.asked.count == 1)
    }

    @Test func aNewerRequestCanInterruptTheEnd() async {
        let desk = Desk(["Left:": [" nothing": 1], "details": ["Details": 1]])
        desk.model.meanwhile = { [picker = desk.picker, model = desk.model] text in
            guard text.hasSuffix("Left:") else { return }
            model.meanwhile = nil
            picker.ask(Ask(request: 2, said: "show details"))
        }
        await desk.ask("go to the ledger", on: ledger) { $0.done = ["pressed \"Ledger\""] }
        #expect(desk.log.compactMap(\.pick).map(\.action) == [.press(1)])
    }

    /// "File this away and then open the letter from the school": after the first step it often isn't sure whether that was all, or which of the two comes next.
    @Test func whatIsLeftSettlesWhatComesNext() async {
        let said = "zoom in a bit and share the picture", left = "share the picture"
        func ask(_ usual: KeyValuePairs<String, Double>, nothing: Double, _ rest: KeyValuePairs<String, Double> = ["Share": 0.9, "nothing": 0.1], _ change: @escaping (inout Ask) -> Void = { _ in }) async -> (pick: Pick?, asked: Bool) {
            let desk = Desk(["Left:": [" nothing": nothing], "zoom in a bit": usual, "share the picture": rest], writes: ["Left:": (" share the picture", 1)])
            await desk.read(photo)
            let pick = await desk.ask(said) { $0.done = ["pressed \"Zoom In\""]; change(&$0) }
            return (pick, desk.model.asked.contains { $0.text.contains("Left:") })
        }
        // It thinks that this was all, or it can't tell.
        let unsure: KeyValuePairs = ["Zoom In": 0.4, "Image > Rotate": 0.36]
        for usual in [["all done": 0.9, "Zoom In": 0.1], unsure] {
            let (pick, _) = await ask(usual, nothing: 0.02)
            #expect(pick?.action == .press(4) && pick?.rest == left && pick?.ask.said == said, "\(pick as Any)")
        }
        // When nothing is left, nobody has to be asked which one they mean.
        let over = await ask(unsure, nothing: 0.8)
        #expect(over.pick?.action == .finished && over.pick?.name == Page.allDone && isClose(over.pick?.sure, 0.8))
        // It is asked even when the usual question is sure. It is skipped before the first step, or when a field or a box is waiting for them.
        let sure = await ask(["Zoom In": 0.9, "nothing": 0.1], nothing: 0), first = await ask(unsure, nothing: 0) { $0.done = [] }
        let field = await ask(unsure, nothing: 0) { $0.isToWrite = true }, box = await ask(unsure, nothing: 0) { $0.confirm = 4 }
        #expect(sure.asked && !first.asked && !field.asked && !box.asked && field.pick?.action == .press(1))
        // And when it can't tell what is left, or not what to do with it, everything stays as it was.
        let half = await ask(unsure, nothing: 0.5), lost = await ask(unsure, nothing: 0, ["Share": 0.4, "Image > Rotate": 0.4])
        #expect(half.asked && half.pick?.action == .finished && lost.asked && lost.pick?.action == .press(1) && lost.pick?.rest == nil)
        // Between "some of it is left" and "nothing is" it is only guessing, so it doesn't claim that there is more to do.
        let some = await ask(unsure, nothing: 0.2), none = await ask(unsure, nothing: 0.6)
        #expect(some.pick?.isMoreLeft == false && none.pick?.isMoreLeft == false && none.pick?.action == .finished)
    }

    /// "Go to the ledger and get me the rent for March": from the words and the step it can't tell whether that was all. What the ledger shows can.
    @Test func whatTheyNamedAndNoStepHasUsedIsStillLeft() async {
        var screen = ledger
        screen.controls += [control(88, .button, "March, rent and power, 12 entries"), control(89, .button, "Ledger")]
        func ask(_ usual: KeyValuePairs<String, Double>, nothing: Double) async -> Pick? {
            let desk = Desk(["Left:": [" nothing": nothing], "rent": usual])
            return await desk.ask("go to the ledger and get me the rent for March", on: screen) { $0.done = ["pressed \"Ledger\""] }
        }
        for nothing in [0.1, 0.35, 0.45] {
            // Sure or not, it is there by a name of theirs.
            for sure in [0.46, 0.9] {
                let found = await ask(["March, rent and power, 12 entries": sure, "nothing": 1 - sure], nothing: nothing)
                #expect(found?.isMoreLeft == true && found?.options.first?.action == .press(88), "\(nothing) \(sure) \(found as Any)")
            }
            // The step has used the one, and nobody has asked for the other.
            for name in ["Ledger", "Details"] {
                let other = await ask([name: 0.9, "nothing": 0.1], nothing: nothing)
                #expect(other?.action != .finished && other?.isMoreLeft == false, "\(nothing) \(name)")
            }
        }
        // When it is likelier than not that nothing is left, the window isn't asked at all.
        let over = await ask(["March, rent and power, 12 entries": 0.9], nothing: 0.6)
        #expect(over?.finishedEarly == true && over?.action == .finished)
    }

    /// "Zoom in and find my horoscope": what is left isn't here, so it has to be looked for. After "press Send" there is nothing to look for.
    @Test func whatIsLeftMayBeSomewhereElse() async {
        for (left, isGone) in [("find my horoscope", true), ("open my Fernwork", true), ("press Send", false)] {
            let desk = Desk(["Left:": [" nothing": 0.02], "zoom in": ["all done": 1], left: ["nothing": 1], "Best thing here ... \(left)": ["web: horoscope": 1]], writes: ["Left:": (" \(left)", 1)], madeUp: ["Fernwork"])
            await desk.read(photo)
            let pick = await desk.ask("zoom in and do the other thing") { $0.done = ["pressed \"Zoom In\""] }
            #expect(pick?.action == .finished && pick?.namesNothingHere == isGone && pick?.rest == (isGone ? left : nil) && pick?.name == (isGone ? Page.nothing : Page.allDone), "\(left)")
            #expect(pick?.mayBeElsewhere(on: photo, isMeant: false) == isGone)
        }
    }

    /// "Look up the ferry times and open my packing list": a file they have can be found from anywhere, and nothing else is tried.
    @Test func fromTheWebItOnlyGoesOnToTheirFiles() async {
        for files in [["packing list"], []] {
            let desk = Desk(["Left:": [" nothing": 0.02], "is a": ["file": 1], "Best thing here ... packing list": ["files: packing list": 0.8, "here": 0.2], "packing list": ["nothing": 1]], writes: ["Left:": (" open my packing list", 1)], files: files)
            await desk.read(photo)
            let pick = await desk.ask("look up the ferry times and open my packing list") { ($0.seeks, $0.ways, $0.done) = (true, [.go(.web("ferry times"))], ["looked up \"ferry times\" on the web"]) }
            #expect(pick?.action == (files.isEmpty ? .finished : .go(.files("packing list"))), "\(pick as Any)")
        }
    }

    /// It is a surprise that hardly ever happens, but the second lesson isn't lost for good then.
    @Test func whereThatIsWorksAfterABreakdownToo() async {
        let desk = Desk(["Best thing here ... horoscope": ["web: horoscope": 1], "horoscope": ["nothing": 1]])
        await desk.read(photo)
        desk.model.meanwhile = { [model = desk.model] text in if text.contains("Best thing here: nothing\nNowhere here: horoscope") { model.meanwhile = nil; model.pretendBroken() } }
        #expect(await desk.ask("find my horoscope") { $0.seeks = true }?.action == .go(.web("horoscope")) && desk.model.renewals == 1)
    }

    // MARK: questions about a window

    @Test func aQuestionIsAnsweredFromWhatTheWindowSays() async {
        let desk = Desk(writes: ["when does it close": ("At six on Fridays.", 1)])
        await desk.read(photo)
        let (text, pieces) = await desk.reply(to: "when does it close", from: ["Harbor Guide", "", "Friday 9 to 6"])
        #expect(text == "At six on Fridays." && pieces.first == "At" && pieces.last == text && pieces.count > 4)
        #expect(desk.model.basis.hasSuffix("Window: Harbor Guide\n\n> Harbor Guide\n>\n> Friday 9 to 6\n\nToday is Friday, March 5, 2027.\nThey say: \"when does it close\"" + Lesson.answers), "\(desk.model.basis)")
        // The usual questions go on as before, and the second answer needs no lesson.
        #expect(await desk.ask("share it") == nil || desk.model.unknown == ["They say: \"share it\""])
        let read = desk.model.read
        #expect(await desk.reply(to: "when does it close", from: ["Friday 9 to 6"]).text == "At six on Fridays." && desk.model.read[8...10].elementsEqual(read[8...10]))
    }

    /// Whoever closes the card or asks for something else doesn't have to wait for the end.
    @Test func anAnswerNobodyWantsAnyMoreStops() async {
        let desk = Desk(["share": ["Share": 1]], writes: ["when does it close": ("At six on Fridays.", 1)])
        await desk.read(photo)
        let (text, pieces) = await desk.reply(to: "when does it close", from: ["Friday 9 to 6"]) { [picker = desk.picker] in if $0 == "At six" { picker.drop() } }
        #expect(text == nil && pieces == ["At", "At six"])
        // Something newer goes first.
        let other = await desk.reply(to: "when does it close", from: ["Friday 9 to 6"]) { [picker = desk.picker] piece in
            if piece == "At" { picker.ask(Ask(request: 9, said: "share it")) }
        }
        #expect(other.text == nil && desk.log.compactMap(\.pick).last?.action == .press(4))
    }

    /// When nobody knows whether the window says it, half an answer is worse than none. Whoever wants to hear what it says gets what there is.
    @Test func aGuessIsOnlyWorthItWhenItIsSure() async {
        for (chance, isGuess, expected) in [(0.05, true, "At six on Fridays."), (0.2, true, nil), (0.2, false, "At six on Fridays."), (0.7, true, Reply.missing), (0.7, false, Reply.missing)] as [(Double, Bool, String?)] {
            let desk = Desk(["when does it close": [Reply.missing: chance]], writes: ["when does it close": ("At six on Fridays.", 1)])
            await desk.read(photo)
            let (text, pieces) = await desk.reply(to: "when does it close", from: ["Friday 9 to 6"], isGuess: isGuess)
            #expect(text == expected && pieces.last == (expected == Reply.missing ? nil : expected), "\(chance), \(isGuess)")
            // Once it is likelier that the answer is there, it must not say all the same that it isn't.
            #expect(desk.model.unwanted == (pieces.isEmpty ? "" : "It doesn't say"), "\(chance), \(isGuess)")
        }
    }

    /// Somebody waits for what the window says, so that goes before what else could be done about it. When the answer is in there, nobody needs the rest.
    @Test func whatTheWindowSaysGoesFirst() async {
        // Also when it is in the middle of finding out what else could be done.
        for (answer, chance, isThere, isBusy) in [("At six on Fridays.", 0.01, true, false), ("18:00", 0.01, true, false), ("", 0.9, false, false), ("18:00", 0.01, true, true), ("", 0.9, false, true)] {
            let desk = Desk(["when does it close": [Reply.missing: chance], "share": ["Share": 1]], writes: ["when does it close": (answer, 1)])
            let gate = DispatchSemaphore(value: 0), (news, tell) = AsyncStream<Void>.makeStream(), picker = desk.picker
            if isBusy {
                desk.model.meanwhile = { [model = desk.model] text in
                    guard text.contains("share it") else { return }
                    model.meanwhile = nil
                    tell.yield()
                    gate.wait()
                }
            }
            desk.model.once = {
                picker.ask(Ask(request: 1, said: "share it"))
                if !isBusy {
                    tell.yield()
                    gate.wait()
                }
            }
            picker.read(photo)
            for await _ in news { break }
            // Of two at once the older one is given up. So once one of them has come back, both have been there.
            let text = await withTaskGroup(of: String?.self) { group in
                for _ in 0..<2 { group.addTask { await picker.reply(to: "when does it close", from: "Harbor Guide", ["Friday 9 to 6"], on: "Friday, March 5, 2027", isGuess: true) { _ in } } }
                _ = await group.next()
                gate.signal()
                return await group.next() ?? nil
            }
            let log = await desk.finish()
            #expect(text == (isThere ? answer : Reply.missing) && log.compactMap(\.pick).map(\.action) == (isThere ? [] : [.press(4)]), "\(answer), \(isBusy)")
            #expect(log.firstIndex { if case .told = $0 { true } else { false } } ?? log.endIndex < log.firstIndex { $0.pick != nil } ?? log.endIndex)
        }
    }

    /// All of a long page takes seconds to read, and what the page doesn't answer is mostly somewhere else.
    @Test(arguments: [("how tall is the tower", false), ("show the tower", true)])
    func aQuestionDoesNotWaitForAllOfThePage(_ said: String, _ waits: Bool) async {
        let desk = Desk([said: ["Basket": 0.4, "Search": 0.35, "nothing": 0.25]], text: WindowText(title: "Chairs", lines: [.init("Free delivery from fifty dollars")]))
        #expect(await desk.ask(said, on: shop) != nil && desk.model.basis.contains("Returns") == waits)
    }

    /// What is going on is the same in both, but it was read on top of another window.
    @Test func aNewWindowIsReadBeforeAnythingIsAskedAboutIt() async {
        let desk = Desk(["share": ["Share": 0.6, "Basket": 0.4]])
        await desk.read(photo)
        await desk.ask("share it")
        await desk.read(changed(photo) { ($0.window, $0.windowID, $0.controls) = ("Chairs", 9, shop.controls.filter(\.isSeen)) })
        #expect(await desk.ask("share it")?.action == .press(2) && desk.model.basis.contains("Basket") && !desk.model.basis.contains("Brightness"))
    }

    /// All of that stands in front of what was done, and there is only so much room.
    @Test func whatWasDoneIsReadHoweverMuchIsDifferent() async {
        let big = changed(shop) { $0.controls = (1...200).map { control($0, .link, "A chair made of wood with number \($0)") } }
        let desk = Desk(["next": ["A chair made of wood with number 60": 1]])
        await desk.read(big)
        await desk.read(changed(big) { new in for i in 0..<45 { new.controls[i].name = "A table made of glass with number \(i)" } })
        await desk.ask("the next, and the next") { $0.done = ["pressed \"Next\""] }
        #expect(desk.model.basis.contains("Different now: A chair made of wood with number 1 is called") && desk.model.basis.contains("\nDone so far: pressed \"Next\"\nThey say"))
    }

    @Test func aSmallChangeIsOnlyMentioned() async {
        let desk = Desk(["share": ["Share": 1]])
        await desk.read(photo)
        await desk.ask("share it")
        let read = desk.model.read
        await desk.read(changed(photo) { $0.controls[1].value = "80" })
        await desk.ask("share it") { $0.look = 1 }
        #expect(desk.model.read[1] == read[1] && desk.model.read[2] == read[2] && desk.model.basis.contains("Different now: Brightness [slider] = 80"))
    }

    // MARK: its libraries

    /// They would also load what these settings name, and any program can open the app with them.
    @Test func nothingElseComesInWithItsLibraries() {
        let other = "/usr/lib/libexslt.dylib"  // Nothing here uses it.
        #expect(dlopen(other, RTLD_NOLOAD) == nil)
        for name in ["GGML_BACKEND_PATH", "OMP_TOOL_LIBRARIES"] { setenv(name, other, 1) }
        Model.loadBackends(from: "/nowhere")
        // OpenMP only looks at its own when it is used for the first time, and not at all when it is told so.
        #expect(dlopen(other, RTLD_NOLOAD) == nil && getenv("OMP_TOOL").map { String(cString: $0) } == "disabled")
        unsetenv("OMP_TOOL_LIBRARIES")
    }
}
