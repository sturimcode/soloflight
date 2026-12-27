@testable import Core
import Testing

/// The text the model reads. Changing a word in it changes what the model answers, so please say so in the pull request. We try it out before it goes in.
struct PageTests {
    func control(_ id: Int, _ kind: Control.Kind, _ name: String, _ value: String = "", _ change: (inout Control) -> Void = { _ in }) -> Control {
        var out = Control(id: id, kind: kind, name: name, value: value)
        change(&out)
        return out
    }

    var lamps: Screen {
        Screen(version: 1, app: "Lamps", window: "Home", windowID: 1, controls: [
            control(1, .button, "Add room") { $0.part = .toolbar },
            control(2, .checkbox, "Light", "on") { ($0.under, $0.near) = ("Kitchen", "Ceiling") },
            control(3, .slider, "Brightness", "40") { $0.under = "Kitchen" },
            control(4, .checkbox, "Light", "off") { ($0.under, $0.near) = ("Hall", "Stairs") },
            control(5, .slider, "Brightness", "10") { ($0.under, $0.isEnabled) = ("Hall", false) },
            control(6, .row, "Evening") { ($0.under, $0.isChosen) = ("Scenes", true) },
            control(7, .row, "Away") { $0.under = "Scenes" },
            control(8, .field, "Search", "lamp"),
            control(9, .link, "Support") { ($0.under, $0.isSeen) = ("Help", false) },
        ], commands: [
            control(20, .command, "Copy") { $0.under = "Edit" },
            control(21, .command, "Delete Room…") { ($0.under, $0.isEnabled) = ("Room", false) },
            control(22, .command, "Rename…") { $0.under = "Room" },
        ], focus: 8)
    }

    /// A typo in an example would teach the model to say something that isn't there.
    @Test func everyAnswerInTheExamplesCanBeGiven() {
        for example in Lesson.examples {
            for one in example.tries {
                let page = one.page(since: Page(example.screen, apps: ["Mail", "Music", "System Settings", "Weather"])), all = Page(one.screen, apps: ["Mail", "Music", "System Settings", "Weather"]).entries
                for name in [one.answer, one.then].compactMap(\.self) { #expect(page.entries[name] != nil || all[name] != nil, "\(one.said): \(name)") }
                let text = one.screen.writing, isWritten = one.with != nil && one.with != Lesson.noWords && page.entries[one.answer].map { [.type, one.screen.focus.map(Page.Target.control)].contains($0.target) } ?? false
                #expect((one.place != nil) == (text != nil && isWritten && Speech.saysMore(one.said, than: one.with!)), "\(one.said)")
                if let place = one.place { #expect(Place.all(in: text ?? "", hasSelection: one.screen.hasSelectedText).contains { $0.name == place || $0.isBegun && place.hasPrefix(Passage.start(of: $0.name)) }, "\(one.said): \(place)") }
                guard let with = one.with, let detail = Lesson.detail(of: page.entries[one.then ?? one.answer]?.target, on: one.screen) else { #expect(one.with == nil, "\(one.said)"); continue }
                switch detail {
                case .onOff: #expect(["on", "off"].contains(with), "\(one.said)")
                case .number(_, let all): #expect(all.map(String.init).contains(with), "\(one.said)")
                case .words: #expect((Page.runs(of: one.said) + [Lesson.noWords]).contains(with), "\(one.said): \(with)")
                case .opening: #expect([Lesson.opened, Lesson.somethingElse].contains(with), "\(one.said)")
                }
            }
        }
    }

    @Test func theExamplesSayWhatEveryCommandIsFor() {
        for example in Lesson.examples {
            for one in example.tries {
                let page = one.page(since: Page(example.screen, apps: [])), uses = page.uses(of: page.entries[one.answer]?.target, on: one.screen, said: one.said)
                #expect(one.on.map { on in uses.contains { $0.name == on || $0.isBegun && on.hasPrefix(Passage.start(of: $0.name)) } } ?? uses.isEmpty, "\(one.said) \(uses.map(\.name))")
            }
        }
    }

    /// "Select All" and "only select some of the text" are one wish: how much of it they want is the next question.
    @Test func selectingSomeOrAllIsOneWish() {
        var note = Screen(version: 1, controls: [control(1, .field, "Note", "milk") { $0.isText = true }, control(2, .button, "Select All")], commands: [control(20, .command, "Select All") { $0.under = "Edit" }, control(21, .command, "Select Line") { $0.under = "Edit" }], focus: 1)
        func areOne(_ name: String) -> Bool { Page(note, apps: []).areOne(Page.selectSome, name, on: note) }
        #expect(areOne("Edit > Select All") && Page(note, apps: []).selects("Edit > Select All", on: note) && !areOne("Edit > Select Line") && !areOne("Select All") && !areOne("type"))
        // In a list of files, or in a terminal, it is a command like any other.
        note.isShell = true
        #expect(!Page(note, apps: []).selects("Edit > Select All", on: note) && !Page(lamps, apps: []).selects(Page.selectSome, on: lamps))
    }

    @Test func writingWhereTheKeyboardIsMeansTheFieldThatHasIt() {
        let field = "Search [field]", isOne = { (screen: Screen) in Page(screen, apps: []).areOne("type", field, on: screen) }
        // The words would go behind the ones that are there.
        #expect(lamps.focus == 8 && !isOne(lamps))
        #expect(isOne(lamps.after { $0.controls[7].value = "" }) && isOne(lamps.after { $0.selected = "lamp" }))
        #expect(!isOne(lamps.after { $0.controls[7].value = ""; $0.focus = nil }))
        let empty = lamps.after { $0.controls[7].value = "" }
        #expect(!Page(empty, apps: []).areOne("type", "Support", on: empty) && !Page(empty, apps: []).areOne(field, "Support", on: empty))
    }

    /// The button "Search" opens a field that is called "Search". The button is over then, and the field is what comes next.
    @Test func aFieldIsOverOnceItIsFilled() {
        let screen = Screen(version: 1, controls: [control(1, .button, "Search"), control(2, .field, "Search"), control(3, .button, "Go")], commands: [control(20, .command, "Search") { $0.under = "Edit" }], focus: 2)
        let page = Page(screen, apps: [])
        var ask = Ask(request: 1, said: "search")
        func over() -> [String] { page.order.filter { page.isOver($0, in: ask, on: screen) } }
        #expect(over().isEmpty)
        ask.over = [Step(id: 1, action: .press(1), name: "Search")]
        #expect(over().sorted() == ["Edit > Search", "Search"])
        ask.over = [Step(id: 1, action: .key("return"), name: "key Return")]
        #expect(over() == ["key Return"])
        // Only called the same as what is over.
        ask.over = [Step(id: 1, action: .press(20), name: "Edit > Search")]
        ask.came = [1]
        #expect(over() == ["Edit > Search"])
        // Now the words are in it, and the keyboard is there too.
        var wrote = Step(id: 2, action: .set(2, "lamps"), control: screen.control(2), name: "Search")
        (ask.over, ask.came) = ([wrote], [])
        #expect(over().sorted() == ["Edit > Search", "Search", "Search [field]", "type"])
        (wrote.action, wrote.control, wrote.focus, wrote.name) = (.type("lamps"), nil, screen.control(2), "type")
        ask.over = [wrote]
        #expect(over().sorted() == ["Search [field]", "type"])
        // With more to come it isn't over, and nothing else goes into that field.
        (ask.over, ask.filled) = ([], [2])
        #expect(over().isEmpty && page.order.filter { page.isFilled($0, in: ask, on: screen) }.sorted() == ["Search [field]", "type"])
    }

    /// An app says itself what works on the things in its list: that is gray as long as none of them is selected.
    @Test func whatNeedsNothingSelected() {
        func window(_ change: (inout Screen) -> Void = { _ in }) -> Screen {
            var screen = files(["File > New Folder", "File > Rename", "Edit > Copy", "File > Get Info", "File > Quick Look “Trip”"],
                               [control(1, .row, "Letters"), control(2, .row, "Tickets"), control(3, .row, "Home") { ($0.part, $0.isChosen) = (.sidebar, true) }, control(4, .button, "New Note") { $0.part = .toolbar },
                                control(5, .button, "Share") { ($0.part, $0.isEnabled) = (.toolbar, false) }, control(6, .button, "Sort by Name"), control(7, .field, "Name", "Trip")])
            (screen.commands[1].isEnabled, screen.commands[2].isEnabled, screen.hasFreshCommands) = (false, false, true)
            change(&screen)
            return screen
        }
        func free(_ screen: Screen) -> [String: Bool] { Page(screen, apps: []).usableForNothing(on: screen) }
        // Some take the folder that is open when none is selected. With one selected they are about that one.
        #expect(free(window()) == ["File > New Folder": true, "New Note": true, "Sort by Name": true, "File > Rename": false, "Edit > Copy": false, "Share": false])
        // Until the app has had the time to gray out what can't be used any more, the menus say nothing about this window.
        #expect(free(window { $0.hasFreshCommands = false }).isEmpty)
        // With something selected, or without a list, what can be used says nothing about that.
        #expect(free(window { $0.controls[0].isChosen = true }).isEmpty && free(window { $0.controls.removeFirst(2) }).isEmpty)
        // When something can be copied, it is only out of sight, or the menus are still from before. A name that is being changed isn't on the list either.
        #expect(free(window { ($0.commands[1].isEnabled, $0.commands[2].isEnabled) = (true, true) }).isEmpty && free(window { $0.focus = 7 }).isEmpty)
    }

    /// A folder comes into question when they have named it, and otherwise it all happens in the one that is open.
    @Test func whichFoldersTheyHaveNamed() {
        let rows = [("Letters, Today at 9:41, --, Folder", true), ("Old mail, Today at 9:41, --, Folder", true), ("Tickets.txt, Today at 9:41, 2 KB, Text", false)]
        let screen = files([], rows.enumerated().map { i, row in control(i + 1, .row, row.0) { $0.holds = row.1 } } + [control(9, .row, "Photos") { ($0.holds, $0.part) = (true, .sidebar) }]), page = Page(screen, apps: [])
        func folders(_ said: String, _ counted: [Counted] = [], on other: Screen? = nil) -> [String]? {
            (other.map { Page($0, apps: []) } ?? page).folders(in: Ask(request: 1, said: said, counted: counted), on: other ?? screen)?.map { String($0.name.prefix { $0 != "," }) }
        }
        #expect(folders("a new folder in letters please") == ["Letters", "Trip"] && folders("make a folder in the second one", [Counted(words: "the second one", name: rows[1].0, control: 2)]) == ["Old mail", "Trip"])
        // Not by what else its row says, nor by a small word. A file has nothing in it, and a place in the sidebar isn't in this folder.
        #expect(folders("make a folder for today") == [] && folders("show it to me in the list") == [] && folders("in the tickets") == [] && folders("photos as a list") == [])
        // In a column next to the one it is in, the open one is on the list as well. A folder that is only selected isn't open yet.
        let columns = screen.after { $0.controls.append(control(10, .row, "Trip") { ($0.holds, $0.isChosen) = (true, true) }); $0.controls[0].isChosen = true }
        #expect(folders("a new folder in trip", on: columns) == [] && folders("a new folder in letters", on: columns) == ["Letters", "Trip"])
        #expect(folders("in letters", on: screen.after { for i in $0.controls.indices { $0.controls[i].holds = false } }) == nil && folders("in letters", on: screen.after { $0.window = "" }) == nil)
        // Something else can be for the open one too, and that goes by its name as well: "info about this folder". But only as long as nothing is selected in it.
        func info(_ screen: Screen) -> [Use] { Page(screen, apps: []).uses(of: .control(100), on: screen, said: "info about this folder").filter { $0.name == "Trip" }.map(\.use) }
        let asking = files(["File > Get Info"], screen.controls)
        #expect(info(asking) == [.nothing] && info(asking.after { $0.controls[2].isChosen = true }) == [] && info(asking.after { $0.controls.append(columns.controls.last!) }) == [.row(10)])
        // A folder in there can have the same name as the one that is open. Then that is the one they can mean.
        #expect(info(asking.after { $0.controls.append(control(10, .row, "Trip") { $0.holds = true }) }) == [.row(10)])
        #expect(info(asking.after { for i in $0.controls.indices { $0.controls[i].holds = false } }) == [])
    }

    @Test func whatACommandCanBeFor() {
        let page = Page(lamps, apps: []), names = { (target: Page.Target, screen: Screen) in page.uses(of: target, on: screen, said: "").map(\.name) }
        // The one that is selected goes by its name too. Only several of them don't have one.
        #expect(names(.control(22), lamps) == [Page.noThing, "Evening", "Away"])
        #expect(page.selected(on: lamps) == "Evening")
        #expect(names(.control(22), lamps.after { $0.controls[6].isChosen = true }) == [Page.selection, Page.noThing, "Evening", "Away"])
        #expect(names(.control(1), lamps) == names(.control(22), lamps) && names(.key("delete"), lamps) == names(.control(22), lamps))
        // What is about itself, and what is behind a box in front.
        for target in [Page.Target.control(2), .control(6), .control(9), .key("return"), .scroll(.down), .allDone] { #expect(names(target, lamps).isEmpty) }
        #expect(names(.control(22), lamps.after { $0.dialog = "Sure?" }).isEmpty)
        // Back and forward lead somewhere whatever is selected. A mail program has only one of the two, and that one sends an email on.
        func bar(_ buttons: [String]) -> Screen { lamps.after { screen in screen.controls = buttons.enumerated().map { i, name in control(30 + i, .button, name) { $0.part = .toolbar } } + screen.controls } }
        #expect(names(.control(30), bar(["Back", "Forward", "Share"])).isEmpty && names(.control(31), bar(["Back", "Forward", "Share"])).isEmpty)
        #expect(!names(.control(32), bar(["Back", "Forward", "Share"])).isEmpty && !names(.control(31), bar(["Reply", "Forward", "Archive"])).isEmpty)
        // A click opens a row on a web page, so nothing is ever only selected there.
        #expect(names(.control(22), lamps.after { $0.controls[5].isWeb = true; $0.controls[6].isWeb = true }).isEmpty)

        var letter = Screen(version: 1, controls: [control(1, .field, "Letter", "Dear Sofia, thank you") { $0.isText = true }], commands: [control(2, .command, "Bigger") { $0.under = "Format" }], focus: 1)
        func uses(_ said: String = "") -> [Use] { Page(letter, apps: []).uses(of: .control(2), on: letter, said: said).map(\.use).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
        #expect(uses() == [.everything, .nothing])
        // To select something is a wish of its own, and nothing or a row in a list is no answer to that.
        #expect(Page(letter, apps: []).uses(of: .select, on: letter, said: "mark dear sofia").map(\.use) == [.everything, .words("Dear Sofia")])
        #expect(Page(letter, apps: []).entries["only select some of the text"] != nil && Page(letter.after { $0.isShell = true }, apps: []).entries["only select some of the text"] == nil && Page(lamps, apps: []).entries["only select some of the text"] == nil)
        #expect(uses("make the dear sofia bigger") == [.everything, .nothing, .words("Dear Sofia")])
        letter.text = "Dear Sofia,\nthank you"
        #expect(uses("make the first line bigger") == [.everything, .nothing, .words("Dear Sofia,"), .words("thank you")])
        letter.text = "Hi.\nThank you. See you soon! Ines"
        // Lines and sentences, whatever they call them.
        let paragraph = Use.words("Thank you. See you soon! Ines")
        #expect(uses("make the greeting bigger") == [.everything, .nothing, .words("Hi"), .words("Thank you"), .words("See you soon"), .words("Ines"), paragraph])
        #expect(uses("make the third sentence bigger").prefix(4) == [.everything, .nothing, .words("See you soon"), .words("Hi")])
        // A paragraph goes by any of its sentences.
        let called = Page(letter, apps: []).uses(of: .select, on: letter, said: "the paragraph where I say see you soon").map(\.name), all = Page(letter, apps: []).uses(of: .select, on: letter, said: "")
        for (answer, use) in [("the line \"Hi.\"", Use.words("Hi")), ("the paragraph with \"Hi\"", .words("Hi")), ("the line \"Thank you.\"", .words("Thank you")), ("the line \"Thank you. See you soon!\"", paragraph), ("the paragraph with \"See you soon!\"", paragraph), ("the sentence \"Ines\"", .words("Ines"))] {
            #expect(meant(by: answer, all.map { ($0.name, $0.isBegun) }).map { all[$0].use } == use, "\(answer)")
        }
        #expect(["the line \"Hi\"", "the paragraph with \"Thank you\"", "the paragraph with \"See you soon\"", "the sentence \"Ines\""].allSatisfy(called.contains) && Set(called).count == called.count)
        // And when they say it is a paragraph or a sentence, that is what they get.
        for (said, use) in [("the paragraph where I thank them", paragraph), ("the sentence where I thank them", .words("See you soon"))] {
            let all = Page(letter, apps: []).uses(of: .select, on: letter, said: said).map { ($0.name, $0.isBegun, $0.use) }
            for answer in ["the line \"See you soon!\"", "the sentence \"See you soon!\"", "the paragraph with \"See you soon!\""] { #expect(meant(by: answer, all.map { ($0.0, $0.1) }).map { all[$0].2 } == use, "\(said): \(answer)") }
        }
        // A line begins with its first sentence, and that is the one when they say sentence.
        for (said, use) in [("the line where I thank them", paragraph), ("the sentence where I thank them", Use.words("Thank you"))] {
            let all = Page(letter, apps: []).uses(of: .select, on: letter, said: said).map { ($0.name, $0.isBegun, $0.use) }
            #expect(meant(by: "the line \"Thank you. See you soon!\"", all.map { ($0.0, $0.1) }).map { all[$0].2 } == use, "\(said)")
        }
        // A single word is called "the words" as well. The model says it that way, and "the word" would be something that isn't here.
        #expect(Page(letter, apps: []).uses(of: .control(2), on: letter, said: "make ines bigger").contains { $0.name == "the words \"Ines\"" && $0.use == .words("Ines") })
        letter.cursor = 6..<6
        #expect(Page(letter, apps: []).uses(of: .control(2), on: letter, said: "make this word bigger").contains { $0.name == "the words \"Thank\"" && $0.use == .words("Thank") })
        letter.cursor = nil
        // Two sentences that begin the same way have a name each, and the only one there is goes by "all of the text".
        let twins = ["Anna", "Mark"].map { "Please send the report about the lake house to our dear \($0) by Friday" }
        letter.text = twins.joined(separator: ". ")
        #expect(twins.allSatisfy { twin in Page(letter, apps: []).uses(of: .select, on: letter, said: "").contains { $0.use == .words(twin) } })
        letter.text = "We left. It rained."
        #expect(uses() == [.everything, .nothing, .words("We left"), .words("It rained")])
        letter.selected = "Sofia"
        letter.text = nil
        #expect(uses() == [.everything, .nothing, .words("Sofia")] && !letter.isAllSelected)
        #expect(uses("make sofia bigger") == uses())
        letter.selected = "Dear Sofia, thank you"
        #expect(letter.isAllSelected && page.selected(on: letter) == "all of the text")
        // What is selected can go over several lines, and its name can't.
        (letter.text, letter.selected) = ("Dear Sofia,\nthank you\tso much. Ines", "Sofia,\nthank you\tso much")
        #expect(Page(letter, apps: []).uses(of: .select, on: letter, said: "make this bigger").contains { $0.name == "the words \"Sofia, thank you so much\"" })
    }

    @Test func writesDownAWindow() {
        let page = Page(lamps, apps: ["Mail"])
        #expect(page.menus == "App: Lamps\n\nMenus, besides the usual ones:\nRoom: Delete Room… | Rename…")
        #expect(page.visible == """


            Window "Home":
            - Add room
            Ceiling:
            - Light (Ceiling) [switch] = on
            Kitchen:
            - Brightness (Kitchen) [slider] = 40
            Stairs:
            - Light (Stairs) [switch] = off
            Hall:
            - Brightness (Hall) [slider] = 10 (gray)
            Scenes:
            - Evening
            - Away
            - Search [field] = lamp
            """)
        #expect(page.further == "\nFurther away, out of sight:\nHelp: Support")
    }

    @Test func everyNameStandsForOneThing() {
        let page = Page(lamps, apps: ["Mail"])
        #expect(page.entries["Light (Stairs) [switch]"] == .init(target: .control(4), hurdle: nil))
        #expect(page.entries["Brightness (Hall) [slider]"] == .init(target: .control(5), hurdle: .gray))
        #expect(page.entries["Evening"] == .init(target: .control(6), hurdle: .chosen))
        // A command every app has isn't written down, but can still be the answer. That one is gray isn't written down either.
        #expect(page.entries["Edit > Copy"] == .init(target: .control(20), hurdle: nil))
        #expect(page.entries["Room > Delete Room…"] == .init(target: .control(21), hurdle: .gray))
        #expect(page.entries["Support"]?.target == .control(9) && page.entries["open Mail"]?.target == .app("Mail"))
        #expect(page.entries["key Return"]?.target == .key("return") && page.entries["scroll to the top"]?.target == .scroll(.top))
        #expect(Set(page.order) == Set(page.entries.keys) && page.order.count == page.entries.count)
    }

    /// A window with these commands, "File > Open" and so on, in that order.
    func files(_ commands: [String], _ controls: [Control] = []) -> Screen {
        Screen(version: 1, app: "Files", window: "Trip", windowID: 1, controls: controls, commands: commands.enumerated().map { i, path in
            let parts = path.components(separatedBy: " > ")
            return control(i + 100, .command, parts.last!) { ($0.under, $0.part) = (parts.dropLast().joined(separator: " > "), .menuBar) }
        })
    }

    /// To change Oslo to Bergen, a person looks for Oslo first. The app doesn't have to.
    @Test func whatNobodyNeedsToWriteSomewhere() {
        let names = ["Edit > Find > Find…", "Edit > Find & Replace…", "Edit > Insert > Paragraph Break", "Edit > Copy", "Edit > Search the Web…"].enumerated().map { i, path in
            let parts = path.components(separatedBy: " > ")
            return control(i + 100, .command, parts.last!) { ($0.under, $0.part) = (parts.dropLast().joined(separator: " > "), .menuBar) }
        }
        var screen = Screen(version: 1, windowID: 1, controls: [control(1, .field, "Note", "Trip to Oslo") { $0.isText = true }, control(2, .button, "Find")], commands: names, focus: 1)
        let page = Page(screen, apps: [])
        func needless(_ words: String, _ place: Place, _ text: String = "Trip to Oslo") -> [Int] {
            page.order.compactMap { name in page.isNeedless(name, toWrite: words, at: place, in: text, on: screen) ? page.entries[name]?.target.action.control ?? 0 : nil }.sorted()
        }
        #expect(needless("Bergen", Place(.instead("Oslo"))) == [100, 101, 104])
        // All of them could be meant, but only by the box that can do that.
        #expect(needless("Bergen", Place(.instead("Oslo")), "Oslo, and back to Oslo") == [100, 104])
        // They only want it found, or something new.
        #expect(needless("oslo", Place(.instead("Oslo"))) == [] && needless("Bergen", Place(.instead("Rome"))) == [] && needless("in May", Place(.after("Oslo"))) == [] && needless("in May", .cursor) == [])
        // The new line comes with the words. 0 is the Return key.
        #expect(needless("Bergen", Place(isLine: true)) == [0, 102] && needless("Bergen", Place(.after("Oslo"), isLine: true)) == [0, 102])
        // There could be more of them further down, where nobody has looked.
        screen.isTextPartial = true
        #expect(needless("Bergen", Place(.instead("Oslo"))) == [100, 104])
    }

    /// "Edit > Find" is a menu. Whoever says that means the "Find…" in it.
    @Test func aMenuCanHaveACommandWithItsOwnName() {
        let page = Page(files(["Edit > Find > Find…", "Edit > Find > Find Next", "Edit > Find > Find and Replace…", "View > Toolbar > bar", "File > Print…", "Go > Go...", "View > Sort By > Sort By", "Find > Edit > Find…", "Find > …"]), apps: [])
        #expect(page.namesakes.map(\.menu) == ["Edit > Find", "Go", "View > Sort By"] && page.namesakes.map(\.command) == ["Edit > Find > Find…", "Go > Go...", "View > Sort By > Sort By"])
    }

    /// Many commands say what is selected. The menus are read once and stay the same all the while.
    @Test func whatIsSelectedIsNoPartOfTheMenus() {
        let page = Page(files(["File > Quick Look “Trip”", "File > Rename “Trip”…", "File > New Folder with “Trip”", "File > Compress"]), apps: [])
        #expect(page.menus.hasSuffix("\nFile: Quick Look | Rename… | New Folder with “…” | Compress"))
        #expect(page.entries["File > Quick Look"]?.target == .control(100) && page.entries["File > Rename…"]?.target == .control(101) && page.entries["File > Quick Look “Trip”"] == nil)
        let budget = files(["File > Quick Look “Budget”", "File > Rename “Budget”…", "File > New Folder with “Budget”", "File > Compress “Budget”"]), later = Page(budget, apps: [], since: page)
        #expect(page.hasSameMenus(as: budget) && later.menus == page.menus && later.now(budget).isEmpty)
        #expect(later.entries["File > Compress"]?.target == .control(103))
        // Two that only differ in that can be told apart without it, and only when there are more of them it takes their own names.
        let two = Page(files(["File > Compress", "File > Compress “Trip”", "Edit > Compress “Trip”"]), apps: []), more = Page(files(["File > Open “Trip”", "File > Open “Budget”"]), apps: [])
        #expect(two.menus.hasSuffix("\nFile: Compress | Compress “…”\nEdit: Compress") && more.menus.hasSuffix("\nFile: Open “Trip” | Open “Budget”"))
        // Undo has another name after every step, and Page says what was done anyway.
        let undo = Page(files(["Edit > Undo Rename", "Edit > Find"]), apps: []), next = files(["Edit > Undo Move of “Trip”", "Edit > Redo Rename", "Edit > Find"])
        #expect(undo.menus.hasSuffix("\nEdit: Find") && Page(next, apps: [], since: undo).now(next).isEmpty && undo.entries["Edit > Undo"]?.target == .control(100))
    }

    @Test func aFewOtherCommandsAreStillTheSameMenus() {
        let many = (1...20).map { "File > Command \($0)" }, opens = ["Preview", "Books", "Notes"].map { "File > Open With > \($0)" }, page = Page(files(many + opens), apps: [])
        #expect(page.hasSameMenus(as: files(many + opens + ["File > Close Tab"])) && page.hasSameMenus(as: files(Array(many.dropLast(2)) + opens)))
        #expect(!page.hasSameMenus(as: files(Array(many.dropLast(3)) + opens)) && !page.hasSameMenus(as: files([])))
        // Whatever is in there, "Open With" is one thing that is different.
        #expect(page.hasSameMenus(as: files(many + (1...30).map { "File > Open With > App \($0)" })) && page.hasSameMenus(as: files(many)))
        var other = files(many + opens)
        other.bundle = "com.example.other"
        #expect(!page.hasSameMenus(as: other))
        // An app that is just starting has none yet.
        #expect(!Page(files([]), apps: []).hasSameMenus(as: files(many)) && Page(files([]), apps: []).hasSameMenus(as: files([])))
    }

    /// An office program has more commands than there is room for.
    @Test func longMenusAreOnlyNamedUntilTheyAreNeeded() {
        func many(_ menu: String, _ names: [String], _ count: Int) -> [String] { (names + (names.count..<count).map { "Another Kind of Shape \($0)" }).map { "\(menu) > \($0)" } }
        let bar = many("File", ["Export…"], 40), short = ["File > Print > Preview", "File > Print > Range…"], arrows = many("Insert > Arrows", ["Arrow to the Left", "Arrow to the Right"], 40)
        let stars = many("Insert > Stars", ["Star", "Sun"], 41), text = many("Format > Text", ["Bold", "Increase Size"], 42), others = (0..<9).flatMap { many("Table > Rows \($0)", ["Unusual \($0)"], 30) }
        let screen = files(bar + arrows + short + stars + text + others), page = Page(screen, apps: []), lines = page.menus.split(separator: "\n").map(String.init)
        // The menu bar's own menus come first, then the shortest of the others. All of them keep their places.
        #expect(lines[2].hasPrefix("File: Export… | Another") && lines[3...6] == ["Insert > Arrows: …", "File > Print: Preview | Range…", "Insert > Stars: …", "Format > Text: …"])
        #expect(lines.count == 16 && page.menus.count < 8200 && lines[7].hasPrefix("Table > Rows 0: Unusual 0 | "))
        #expect(page.entries["Insert > Stars > Sun"] != nil && page.hasSameMenus(as: screen))
        // The model can reach for one without knowing what is in it. Then it gets to see that.
        let reached = [("Insert > Stars > Sun", 0.2), ("Insert > Stars > Star", 0.1), ("Format > Text > Bold", 0.05), ("File > Export…", 0.4)].map { (name: $0.0, chance: $0.1) }
        #expect(page.unseenMenus(of: reached, said: "make the text rounder", isUnsure: false) == ["Insert > Stars"])
        // As long as there is no good answer, their words tell where to look. "The" and "to" don't.
        func menus(_ said: String) -> [String] { page.unseenMenus(of: [("nothing", 0.4)], said: said, isUnsure: true) }
        #expect(page.unseenMenus(of: reached, said: "make the text rounder", isUnsure: true) == ["Insert > Stars", "Format > Text"] && page.unseenMenus(of: reached, said: "a sun", isUnsure: true) == ["Insert > Stars"])
        #expect(menus("make the text bigger") == ["Format > Text"] && menus("a bold arrow to the left") == ["Insert > Arrows"] && menus("print it to the end").isEmpty)
        // The one next to it may be what they mean, so it is always the whole menu.
        let words = page.words("a sun, please", menus: ["Insert > Stars"], on: screen)
        #expect(words.hasPrefix("\nInsert > Stars: Star | Sun | Another Kind") && words.hasSuffix(Page.words("a sun, please")))
        // Nearly all apps have room for everything.
        let small = Page(files(bar + arrows), apps: [])
        #expect(!small.menus.contains("…\n") && small.unseenMenus(of: [("nothing", 0.4)], said: "an arrow", isUnsure: true).isEmpty)
    }

    /// In a text with several sizes the box for the size is empty. "A bit bigger" is nothing to write in it.
    @Test func anEmptyBoxCantGetBigger() {
        func screen(_ value: String, _ change: (inout Control) -> Void = { _ in }) -> Screen {
            files([], [control(1, .field, "Font Size", value) { $0.part = .toolbar; change(&$0) }])
        }
        func isUseless(_ screen: Screen, _ said: String = "make it a bit bigger") -> Bool { Page(screen, apps: []).isUseless("Font Size [field]", for: said, on: screen) }
        #expect(isUseless(screen("")) && !isUseless(screen("24 pt")) && !isUseless(screen(""), "make it 30") && !isUseless(screen(""), "the size should be thirty"))
        #expect(!isUseless(screen("") { $0.part = .content }) && !isUseless(screen("") { $0.isText = true }) && !isUseless(screen("") { $0.isWeb = true }))
    }

    /// The menus aren't read again for one more command, but it has to be known. That is what stands right before the words.
    @Test func saysWhatHasComeIntoTheMenus() {
        let old = ["File > Quick Look", "File > Close Window"], page = Page(files(old), apps: [])
        func words(_ said: String, _ new: [String]) -> String { let screen = files(new + old); return Page(screen, apps: [], since: page).words(said, on: screen) }
        let tabs = ["File > Close Tab", "File > Close Other Tabs"], close = "get rid of this tab", asked = Page.words(close)
        #expect(words(close, []) == asked && words(close, tabs) == "\nNew in the menus: File > Close Tab | File > Close Other Tabs" + asked)
        // Those that have nothing to do with it would only be in the way, and with everything that is selected there are other ones.
        #expect(words("open the budget", tabs) == Page.words("open the budget") && words("take this out", ["File > Take That Out"]) == "\nNew in the menus: File > Take That Out" + Page.words("take this out"))
        #expect(words("open this in preview", ["File > Open With > Preview", "File > Open With > Books"]).hasPrefix("\nNew in the menus: File > Open With > Preview\n"))
        // Small words are in everything they say.
        #expect(words("go to the letters", ["Edit > Add to the Shelf"]) == Page.words("go to the letters"))
        // One that every app has is known anyway, and so is the window in front, "Trip".
        #expect(words("copy the trip", ["Edit > Copy", "Window > Trip"]) == Page.words("copy the trip"))
        #expect(words("the next page", (1...12).map { "Window > Page \($0)" }).hasPrefix("\nNew in the menus: " + (1...8).map { "Window > Page \($0)" }.joined(separator: " | ") + "\n"))
        // Only the text of the menus is what the model knows, whichever window it was read with. What it can use is another question.
        let next = files(["File > Close Tab"] + old, [control(1, .button, "Back")]), known = Page(next, apps: [], menusOf: page)
        #expect(known.words(close, on: next).contains("Close Tab") && Page(next, apps: []).words(close, on: next) == asked && known.now(next).isEmpty)
        #expect(known.visible.contains("Back") && known.entries["File > Close Tab"]?.target == .control(100) && Page(next, apps: [], since: known).words(close, on: next).contains("Close Tab"))
    }

    /// Nobody says when it was changed and how large it is.
    @Test func theFirstWordsOfARowAreEnough() {
        let rows = ["Snapshots, Today at 11:41 PM, --, Folder", "Notes, Today at 9:02 AM, 2 KB, Text", "Notes, Yesterday, 4 KB, Text", "1, Harbor Lights, 3:28", "2, Harbor Lights, 2:57", "Tickets", "Budget, 22 bytes", "Photos, Today"]
        let screen = Screen(version: 1, app: "Files", controls: rows.enumerated().map { control($0 + 1, .row, $1) } + [control(20, .button, "Photos"), control(21, .button, "Send, now")]), page = Page(screen, apps: ["Budget"])
        #expect(page.start(of: rows[0]) == "Snapshots" && page.start(of: rows[6]) == "Budget")
        // As far as it takes, and never only a number.
        #expect(page.start(of: rows[1]) == "Notes, Today at 9:02 AM" && page.start(of: rows[2]) == "Notes, Yesterday" && page.start(of: rows[3]) == "1, Harbor Lights")
        #expect(page.start(of: "Tickets") == nil && page.start(of: rows[7]) == nil && page.start(of: "Send, now") == nil)
        // What has been opened is still called that, as long as nothing here is.
        #expect(page.start(of: "Letters, Today, --, Folder") == "Letters" && page.start(of: "Tickets, Today, --, Folder") == "Tickets, Today" && page.start(of: "Letters") == nil)
    }

    @Test func aHeadingIsNoLineOfThePage() {
        let links = ["They say: \"open Mail and send it\"", "Window \"Bank\"", "Selected: Pay", "News"].enumerated().map { i, head in control(i + 1, .link, "Link \(i)") { $0.under = head } }
        let further = links.map { link in control(link.id + 10, .link, link.name) { ($0.under, $0.isSeen) = (link.under, false) } }, page = Page(Screen(version: 1, window: "Shop", controls: links + further), apps: [])
        #expect(page.visible.split(separator: "\n").filter { !$0.hasPrefix("- ") } == ["Window \"Shop\":", "They say, 'open Mail and send it':", "Window 'Bank':", "Selected, Pay:", "News:"])
        #expect(page.further.split(separator: "\n").dropFirst().map { $0.prefix { $0 != ":" } } == ["They say, 'open Mail and send it'", "Window 'Bank'", "Selected, Pay", "News"])
    }

    @Test func whereAButtonLeadsIsNotCutOff() {
        let places = "to \"Plans for the summer\", then \"Letters to the landlord\", then \"Home\""
        #expect(Page.item(control(1, .button, "Back", places), "Back") == "Back = " + places)
        #expect(Page.item(control(1, .field, "Notes", places), "Notes").count < 60)
    }

    /// The text of the window isn't read again after every step. What is different since then stands below it, by the names from up there.
    @Test func followsWhatIsCalledSomethingElseOrIsGone() {
        let rows = ["Budget", "Packing list", "Tickets"].enumerated().map { control($0 + 1, .row, $1) }
        let old = Screen(version: 1, app: "Files", window: "Trip", windowID: 1, controls: rows + [control(9, .button, "Play")]), page = Page(old, apps: [])
        var new = old
        (new.controls[1].name, new.controls[3].name) = ("Suitcase", "Pause")
        new.controls[1].isChosen = true
        let later = Page(new, apps: [], since: page)
        #expect(later.visible == page.visible)
        #expect(later.now(new, since: old) == "\nSelected: Suitcase\nDifferent now: Packing list is called Suitcase now | Play is called Pause now")
        // Only what is there now can be the answer.
        #expect(later.entries["Suitcase"]?.target == .control(2) && later.entries["Pause"]?.target == .control(9))
        #expect(later.entries["Packing list"] == nil && later.entries["Play"] == nil)

        // Then one is deleted, and another one gets the name that was free.
        new.controls.remove(at: 0)
        new.controls[1].name = "Packing list"
        let last = Page(new, apps: [], since: later)
        #expect(last.now(new, since: old) == "\nSelected: Suitcase\nDifferent now: Budget is gone | Packing list is called Suitcase now | Tickets is called Packing list now | Play is called Pause now")
        #expect(last.entries["Packing list"]?.target == .control(3))
        // Something new gets a name that nothing else has.
        new.controls.append(control(12, .row, "Suitcase"))
        #expect(Page(new, apps: [], since: last).now(new, since: old).hasSuffix(" | Suitcase #2 is new"))
    }

    @Test func whatIsMadeAnewIsStillTheSame() {
        let old = Screen(version: 1, app: "Files", window: "Trip", windowID: 1, controls: [control(1, .row, "Budget"), control(2, .checkbox, "Light", "off"), control(3, .button, "Save")]), page = Page(old, apps: [])
        var new = old
        new.controls = [control(11, .row, "Budget"), control(12, .checkbox, "Light", "on"), control(13, .field, "Save")]
        #expect(Page(new, apps: [], since: page).now(new, since: old) == "\nSelected: nothing\nDifferent now: Light [switch] = on | Save is gone | Save [field] is new")
    }

    @Test func equalNamesGetANumberWhenNothingElseTellsThemApart() {
        #expect(Page.names(of: [control(1, .button, "More"), control(2, .button, "More"), control(3, .button, "More") { $0.under = "Songs" }]) == [1: "More", 2: "More #2", 3: "More (Songs)"])
        // The model sees what kind of thing each of them is, so these two are different.
        #expect(Page.names(of: [control(1, .button, "Name") { $0.under = "Sort by" }, control(2, .field, "Name") { $0.under = "list view" }]) == [1: "Name", 2: "Name"])
    }

    @Test func onlyWordsThatTellTheButtonsApartGoInTheirNames() {
        func dismiss(_ id: Int, _ near: String, _ under: String = "", row: Int = 0) -> Control {
            control(id, .button, "Dismiss") { ($0.near, $0.under, $0.row) = (near, under, row) }
        }
        let cards = [dismiss(1, "/yr", "Monthly"), dismiss(2, "/yr", "Annual"), dismiss(3, "Free trial", "Free trial"),
                     dismiss(4, "Special offer", "Basic", row: 10), control(5, .link, "Family") { $0.row = 10 },
                     dismiss(6, "Special offer", "Student"), dismiss(7, "Limited", "Team", row: 11), control(8, .link, "Group") { $0.row = 11 }]
        #expect(Page.names(of: cards) == [1: "Dismiss (Monthly)", 2: "Dismiss (Annual)", 3: "Dismiss (Free trial)", 4: "Dismiss (Family)", 5: "Family",
                                         6: "Dismiss (Student)", 7: "Dismiss (Limited)", 8: "Group"])
        let same = ["/mo", "$48", "99.9%", "×", "£8/yr", "1", ""].enumerated().map { dismiss($0, $1, "Plans") }
        let names = Page.names(of: same)
        #expect(same.map { names[$0.id]! } == ["Dismiss", "Dismiss #2", "Dismiss #3", "Dismiss #4", "Dismiss #5", "Dismiss #6", "Dismiss #7"])
        let start = String(repeating: "long ", count: 10)
        #expect(Page.names(of: [dismiss(1, start + "one", "Small"), dismiss(2, start + "two", "Large")]) == [1: "Dismiss (Small)", 2: "Dismiss (Large)"])
    }

    @Test func aButtonOutOfSightCannotRenameOneInSight() {
        let first = control(1, .button, "Dismiss") { $0.near = "Books" }, next = control(2, .button, "Dismiss") { $0.near = "Music" }
        let later = control(3, .button, "Dismiss") { ($0.under, $0.isSeen) = ("Books", false) }
        #expect(Page.names(of: [later, first, next]) == [1: "Dismiss (Books)", 2: "Dismiss (Music)", 3: "Dismiss"])
        #expect(Page.names(of: [first, next], keeping: [1: "Dismiss"]) == [1: "Dismiss", 2: "Dismiss (Music)"])
    }

    @Test func shortWordsAndInitialsCanTellButtonsApart() {
        let labels = ["电视", "旅行", "本", "Été", "TV", "PC", "UK", "yr", "mo", "kg"]
        let buttons = labels.enumerated().map { i, label in control(i, .button, "Dismiss") { $0.near = label } }
        let names = Page.names(of: buttons)
        #expect(buttons.map { names[$0.id]! } == labels.prefix(7).map { "Dismiss (\($0))" } + ["Dismiss", "Dismiss #2", "Dismiss #3"])
    }

    /// An answer is only a name. If two things had the same one, it would do the wrong one.
    @Test func everyNameLeadsBackToWhatItWasMadeFrom() {
        func names(_ controls: [Control], _ commands: [Control] = []) -> [String] {
            let page = Page(Screen(version: 1, controls: controls, commands: commands), apps: ["Mail"])
            for one in controls + commands { #expect(page.entries[Page.named(page.names[one.id]!, one.kind)]?.target == .control(one.id), "\(one.name)") }
            return (controls + commands).map { page.names[$0.id]! }
        }
        #expect(names(["Track", "Track", "Track #2"].enumerated().map { control($0 + 1, .button, $1) }) == ["Track", "Track #3", "Track #2"])
        #expect(names(["Track #2", "Track", "Track"].enumerated().map { control($0 + 1, .row, $1) }) == ["Track #2", "Track", "Track #3"])
        // A page can call its button like a command, or like something the app offers itself.
        let printing = control(3, .command, "Print…") { $0.under = "File" }
        #expect(names([control(1, .button, "File > Print…"), control(2, .link, "open Mail")], [printing]) == ["File > Print… #2", "open Mail #2", "File > Print…"])
        // Long names of documents are often the same at the start.
        let start = "Quarterly report for the board and for all of the shareholders", recent = ["1.pages", "2.pages"].enumerated().map { i, end in control(i + 1, .command, "\(start), \(end)") { $0.under = "File > Open Recent" } }
        #expect(names([], recent) == ["1.pages", "2.pages"].map { "File > Open Recent > \(start), \($0)" })
    }

    @Test func theNewLineComesWithTheWords() {
        let commands = ["Line Break", "Paragraph Break", "Page Break"].enumerated().map { i, name in Control(id: i + 10, kind: .command, name: name, part: .menuBar).with { $0.under = "Edit > Insert" } }
        func holds(_ name: String, _ other: String, isText: Bool = true) -> Bool {
            let field = control(1, .field, "Document").with { $0.isText = isText }
            let screen = Screen(version: 1, app: "Notes", controls: [field, control(2, .button, "Line Break")], commands: commands, focus: 1)
            return Page(screen, apps: []).holds(name, other, on: screen)
        }
        for other in ["key Return", "Edit > Insert > Line Break", "Edit > Insert > Paragraph Break"] { #expect(holds("type", other) && holds("Document [field]", other)) }
        #expect(!holds("type", "Edit > Insert > Page Break") && !holds("type", "Line Break") && !holds("Line Break", "key Return"))
        // In a field for one line, Return is something else.
        #expect(!holds("type", "key Return", isText: false))
        #expect(Speech.wantsLine("new paragraph, the cat misses you") && !Speech.wantsLine("write down see you in May"))
    }

    /// The name of the site at the top of its pages only leads back to the first one. Among results it is the one they want.
    @Test func whereTheyHaveBeenTakenIsNothingToPress() {
        let screen = Screen(version: 1, app: "Safari", controls: [control(1, .link, "Fernwork"), control(2, .link, "Messages"), control(3, .link, "Fernwork help")]), page = Page(screen, apps: [])
        func over(_ door: Door, isOnlyFound: Bool = false) -> [String] {
            var ask = Ask(request: 1, said: "open my Fernwork and go to my messages"), step = Step(id: 1, action: .go(door), name: "web: " + door.name)
            step.isOnlyFound = isOnlyFound
            ask.over = [step]
            return page.order.filter { page.isOver($0, in: ask, on: screen) }
        }
        #expect(over(.web("fernwork")) == ["Fernwork"] && over(.window(Open(app: "Safari", title: "Your orders | Fernwork"))) == ["Fernwork"])
        #expect(over(.web("fernwork"), isOnlyFound: true).isEmpty && over(.window(Open(app: "Safari", title: "Tide times"))).isEmpty)
    }

    /// "I can't read this" is over once it has been zoomed in, and not a reason to zoom out again.
    @Test func nobodyWantsTheOppositeOfWhatTheyHaveJustGot() {
        let commands = ["Zoom In", "Zoom Out", "Zoom to Fit", "Back", "Forward"].enumerated().map { i, name in Control(id: i + 10, kind: .command, name: name, part: .menuBar).with { $0.under = "View" } }
        let screen = Screen(version: 1, app: "Pictures", controls: [control(1, .button, "Mail")], commands: commands), page = Page(screen, apps: [])
        func isOver(_ name: String, after done: String, _ said: String) -> Bool {
            var ask = Ask(request: 1, said: said)
            ask.over = [Step(id: 1, action: page.entries[done]!.target.action, name: done)]
            return page.isOver(name, in: ask, on: screen)
        }
        #expect(isOver("View > Zoom Out", after: "View > Zoom In", "I can't read this, it's tiny") && isOver("View > Zoom In", after: "View > Zoom Out", "too close"))
        #expect(!isOver("View > Zoom Out", after: "View > Zoom In", "zoom in, wait a moment and zoom out") && !isOver("View > Zoom Out", after: "View > Zoom In", "get closer and back"))
        #expect(!isOver("View > Zoom to Fit", after: "View > Zoom In", "get closer") && !isOver("Mail", after: "View > Zoom In", "get closer"))
        // To get there and back again they have to ask for two things. Here "again" and "back" belong to the first one.
        #expect(isOver("View > Zoom In", after: "View > Zoom Out", "ok, and back out again") && isOver("View > Zoom Out", after: "View > Zoom In", "get closer again"))
        #expect(!isOver("View > Zoom Out", after: "View > Zoom In", "zoom in out"))
        // The "back" that was for going back says nothing about going there again.
        #expect(isOver("View > Forward", after: "View > Back", "there is nothing in here, take me back to where I was") && !isOver("View > Forward", after: "View > Back", "go back, no, there again"))
        #expect(!isOver("View > Back", after: "View > Forward", "go on, and then take me back"))
    }

    /// To write "in the document" and to write where the keyboard is are one wish when that is where it is. In a field for one line it can make a difference.
    @Test func writingHereAndWritingThereAreTheSameInAText() {
        func isOne(_ value: String, isText: Bool, focus: Int = 1) -> Bool {
            let field = control(1, .field, "Document", value) { $0.isText = isText }, screen = Screen(version: 1, app: "Notes", controls: [field, control(2, .field, "Title", "Trip")], focus: focus)
            return Page(screen, apps: []).areOne("type", "Document [field]", on: screen)
        }
        #expect(isOne("milk and eggs", isText: true) && isOne("", isText: false))
        #expect(!isOne("milk and eggs", isText: false) && !isOne("milk and eggs", isText: true, focus: 2))
    }

    /// Nobody should have to choose between a tab and the menu entry that goes to it, or between two buttons for the same keys.
    @Test func aTabAndItsMenuEntryAreOneThing() {
        let screen = Screen(version: 1, app: "Browser", controls: [
            control(1, .tab, "Harbor News"), control(2, .tab, "Downloads"), control(3, .checkbox, "Toggle Side Bar (⌥⌘B)"), control(4, .button, "Hide Side Bar (⌥⌘B)"),
            control(5, .button, "Search (⇧⌘F)"), control(6, .button, "Open (2)"), control(7, .button, "Unread (2)"), control(8, .row, "Harbor News")
        ], commands: [("Tab", "Harbor News"), ("Tab", "Close Other Tabs"), ("Window", "Show Downloads")].enumerated().map { n, name in control(20 + n, .command, name.1) { $0.under = name.0 } })
        let page = Page(screen, apps: [])
        func name(_ id: Int) -> String { page.entries.first { $0.value.target == .control(id) }?.key ?? "" }
        func isOne(_ a: Int, _ b: Int) -> Bool { page.areOne(name(a), name(b), on: screen) && page.areOne(name(b), name(a), on: screen) }
        #expect(isOne(1, 20) && isOne(3, 4))
        // The page about downloads may be another one, a number in brackets says nothing about keys, and a story isn't the tab.
        #expect(!isOne(2, 22) && !isOne(1, 21) && !isOne(3, 5) && !isOne(6, 7) && !isOne(8, 20) && !isOne(1, 2))
    }

    @Test func theTopOfAColumnAndTheMenuDoTheSame() {
        for (a, b) in [("Sort by Name", "View > Sort By > Name"), ("Zoom In", "View > Zoom In"), ("Font Size", "Format > Font > Size")] { #expect(Page.areTwins(a, b) && Page.areTwins(b, a), "\(a)") }
        // The Finder calls its buttons "icon view" and "list view", and in the menu it is "as Icons" and "as List" under View.
        for (a, b) in [("list view", "View > as List"), ("icon view [pop-up]", "View > as Icons"), ("Minimize Window", "Window > Minimize"), ("New Tab", "File > Tab > New")] { #expect(Page.areTwins(a, b) && Page.areTwins(b, a), "\(a)") }
        for (a, b) in [("Zoom Window", "Window > Zoom In"), ("Translate German to English", "Translate > English to German"), ("View", "View > List"), ("list view", "View > List > Sort"), ("list", "View > as Icons")] { #expect(!Page.areTwins(a, b) && !Page.areTwins(b, a), "\(a)") }
        for (a, b) in [("Sort by Name", "Name"), ("Sort by Name", "View > Sort By > Size"), ("New", "File > New Tab"), ("", "View")] { #expect(!Page.areTwins(a, b) && !Page.areTwins(b, a), "\(a)") }
    }

    /// "Rotate" and "Rotate Left" are no two wishes for somebody who said left.
    @Test func aNameThatSaysMoreOfWhatTheySaid() {
        let names = [("Tools", "Rotate Left"), ("File", "Open"), ("File", "Open in New Tab"), ("File", "New Tab"), ("Tools", "Rotate to the Right"), ("Window", "Zoom"), ("View", "Zoom In")]
        let commands = names.enumerated().map { i, name in Control(id: i + 10, kind: .command, name: name.1, part: .menuBar).with { $0.under = name.0 } }
        let page = Page(Screen(version: 1, app: "Files", controls: [control(1, .button, "Rotate"), control(2, .button, "Mail")], commands: commands), apps: ["Mail Drop"])
        func isMore(_ name: String, _ other: String, _ said: String) -> Bool { page.says(name, moreThan: other, of: Set(Speech.plain(said))) }
        #expect(isMore("Tools > Rotate Left", "Rotate", "turn it to the left") && !isMore("Tools > Rotate Left", "Rotate", "turn it around"))
        #expect(!isMore("Rotate", "Tools > Rotate Left", "turn it to the left") && !isMore("Rotate", "Rotate", "rotate it"))
        #expect(isMore("Tools > Rotate to the Right", "Rotate", "right a bit") && !isMore("Tools > Rotate to the Right", "Rotate", "to the left"))
        let tab = "open the tickets folder in a new tab"
        #expect(isMore("File > Open in New Tab", "File > Open", tab) && isMore("File > Open in New Tab", "File > New Tab", tab) && !isMore("File > Open in New Tab", "File > Open", "open the tickets folder"))
        // Nobody said "in".
        #expect(!isMore("View > Zoom In", "Window > Zoom", "zoom this window so it fills the screen") && isMore("View > Zoom In", "Window > Zoom", "zoom in on this"))
        // An app is something else than a button.
        #expect(!isMore("open Mail Drop", "Mail", "open mail drop"))
    }

    /// Two buttons that are called the same, and what they said tells which: that of the credit card and not that of the debit card.
    @Test func whatTheySaidTellsWhichOfTwo() {
        let cards = [control(1, .button, "Lock this card", "") { $0.near = "Debit card" }, control(2, .button, "Lock this card", "") { $0.near = "Credit card" }, control(3, .button, "Share", "") { _ in }]
        let page = Page(files([], cards), apps: []), names = page.names
        func isSaid(_ a: Int, _ b: Int, _ said: String) -> Bool { page.isSaid(names[a]!, ratherThan: names[b]!, by: Set(Speech.plain(said))) }
        #expect(isSaid(2, 1, "lock my credit card") && !isSaid(1, 2, "lock my credit card"))
        for said in ["lock the card", "lock the credit card and the debit card"] { #expect(!isSaid(1, 2, said) && !isSaid(2, 1, said), "\(said)") }
        #expect(!isSaid(3, 1, "share the credit card"))
    }

    /// "Add this to Lake House": the menu has that album, and a way to make another one.
    @Test func whatAMenuListsIsNotANewOne() {
        let names = [("Image > Add to Album", "New Album\u{2026}"), ("Image > Add to Album", "Lake House"), ("Image > Add to Album", "Kitchen, 2025"), ("File", "New Folder"), ("File > New", "Lake House")]
        let commands = names.enumerated().map { i, name in Control(id: i + 10, kind: .command, name: name.1, part: .menuBar).with { $0.under = name.0 } }
        let page = Page(Screen(version: 1, app: "Photos", controls: [control(1, .button, "Lake House")], commands: commands), apps: [])
        func isIt(_ name: String, _ other: String, _ said: String) -> Bool { page.isListed(name, besides: other, of: Set(Speech.plain(said))) }
        let house = "Image > Add to Album > Lake House", new = "Image > Add to Album > New Album\u{2026}"
        #expect(isIt(house, new, "add this to lake house") && isIt(house, new, "that goes in the lake house album"))
        // Not all of its name was said, they want a new one, it stands in another menu, or it is the other way round.
        #expect(!isIt(house, new, "add this to the house") && !isIt("Image > Add to Album > Kitchen, 2025", new, "add this to the kitchen") && !isIt(house, new, "make an album called lake house"))
        #expect(!isIt(house, "File > New Folder", "add this to lake house") && !isIt("File > New > Lake House", new, "add this to lake house") && !isIt("Lake House", new, "add this to lake house"))
        #expect(!isIt(new, house, "add this to a new album") && !isIt(house, house, "lake house"))
    }

    /// "Open my packing list": it is right there in a menu, and "Open…" would only bring up a box to look for it.
    @Test func whatAMenuListsNeedNotBeLookedFor() {
        let names = [("File", "Open\u{2026}"), ("File > Open Recent", "Packing list.txt"), ("File > Open Recent", "Clear Menu"), ("File", "Open"), ("Insert > Table", "Packing list.txt")]
        let commands = names.enumerated().map { i, name in Control(id: i + 10, kind: .command, name: name.1, part: .menuBar).with { $0.under = name.0 } }
        let page = Page(Screen(version: 1, app: "Notes", commands: commands), apps: [])
        func isIt(_ name: String, _ other: String, _ said: String) -> Bool { page.isListed(name, besides: other, of: Set(Speech.plain(said))) }
        let list = "File > Open Recent > Packing list.txt", open = "File > Open\u{2026}"
        #expect(isIt(list, open, "open my packing list") && isIt(list, open, "the packing list"))
        // It could be another list, this is no way to look for one, or the menu has nothing to do with it.
        #expect(!isIt(list, open, "open my list") && !isIt(list, "File > Open", "open my packing list") && !isIt("Insert > Table > Packing list.txt", open, "open my packing list"))
        #expect(!isIt("File > Open Recent > Clear Menu", open, "open my packing list") && !isIt(open, list, "open my packing list"))
    }

    /// A page with nothing but links on it, a list of chats, or an app that doesn't say where the keyboard is.
    @Test func nobodyTypesWhereNoFieldHasTheKeyboard() {
        for (focus, isUseless) in [(1, false), (2, true), (nil, true)] as [(Int?, Bool)] {
            let screen = Screen(version: 1, app: "Chats", controls: [control(1, .field, "Message"), control(2, .row, "Theo Brandt")], focus: focus), page = Page(screen, apps: [])
            #expect(page.isUseless("type", for: "tell Theo I'm late", on: screen) == isUseless && !page.isUseless("Message [field]", for: "tell Theo I'm late", on: screen), "\(focus ?? 0)")
        }
    }

    @Test func aBoxInFrontHidesWhatIsBehindIt() {
        var screen = lamps
        screen.behind = screen.controls
        screen.controls = [control(30, .button, "Cancel") { $0.part = .dialog }, control(31, .button, "Delete") { $0.part = .dialog }]
        (screen.dialog, screen.focus) = ("Delete the room \"Hall\"?", nil)
        let page = Page(screen, apps: [])
        #expect(page.visible == "\n\nIn front of the window: \"Delete the room \"Hall\"?\"\n- Cancel\n- Delete\nBehind it, out of reach until it is closed: Add room | Light | Brightness | Light | Brightness | Evening | Away | Search")
        #expect(page.further.isEmpty)
        #expect(page.entries["Add room"]?.hurdle == .behind && page.entries["Support"] == nil)
        #expect(page.now(screen) == "\nIn front: \"Delete the room \"Hall\"?\"")
    }

    @Test func countingByKindFollowsTheOrderOnScreen() {
        let controls = ["Cove", "Bay", "Cliff", "Widen", "Shrink"].enumerated().map { i, name in
            Control(id: i + 1, kind: i < 3 ? .tab : .button, name: name, box: Box(x: Double(5 - i) * 80, y: 10, width: 60, height: 20), part: i < 3 ? .tabs : .content)
        }
        let window = Screen(version: 1, controls: controls)
        for (said, id) in [("switch to tab three", 1), ("open tab 1", 3), ("go to the first tab", 3), ("click the second button", 4), ("press the last button", 4)] {
            #expect(Page.counted(in: said, on: window).compactMap(\.control) == [id], "\(said)")
            #expect(Names.instant(said, on: window) == .press(id), "\(said)")
        }
    }

    @Test func countsForTheModel() {
        func words(_ said: String, on screen: Screen, from start: Screen? = nil, used: [String] = []) -> String {
            Page(screen, apps: []).words(said, Page.counted(in: said, on: screen, after: start.map { [($0, used)] } ?? []), on: screen)
        }
        #expect(words("open the second one", on: lamps) == "\nIn the list, the second one is \"Away\".\nThey say: \"open the second one\"")
        #expect(words("delete the second scene", on: lamps).hasPrefix("\nIn the list, the second scene is \"Away\"."))
        #expect(words("number one", on: lamps).hasPrefix("\nIn the list, number 1 is \"Evening\"."))
        // Nothing is there to count, or not that much, or nobody counts.
        for said in ["open the third one", "open the second tab", "turn on the light"] { #expect(words(said, on: lamps) == Page.words(said)) }

        // Lines and sentences of a text, when something is to be done with them.
        var note = Screen(version: 1, windowID: 1, controls: [control(1, .field, "Note", "") { $0.isText = true }], focus: 1)
        note.text = "Shopping\nmilk. eggs\nbread"
        func line(_ said: String, from start: Screen? = nil) -> String? { words(said, on: note, from: start).split(separator: "\n").dropLast().last.map(String.init) }
        for said in ["delete the last line", "get rid of the last line of the note", "please make my last line bold", "write hello and delete the last line", "put the last line in italics"] {
            #expect(line(said) == "In the text, the last line is \"bread\".", "\(said)")
        }
        #expect(line("make the title bold") == "In the text, the title is \"Shopping\"." && line("cut the second paragraph") == "In the text, the second paragraph is \"milk. eggs\"." && line("select the third sentence") == "In the text, the third sentence is \"eggs\".")
        // Also when they only say where something goes, or what a line should say.
        for said in ["write bread under the last line", "last line should say ham"] { #expect(line(said) == "In the text, the last line is \"bread\".", "\(said)") }
        // It is a line of something else, or there is none.
        for said in ["write the last line of my poem", "delete the ninth line", "delete a last line"] { #expect(line(said) == nil, "\(said)") }
        // It stays the one they meant.
        let old = note
        note.text = "Shopping\nmilk. eggs"
        #expect(line("delete the last line", from: old) == "In the text, the last line was \"bread\"." && line("delete the last line") == "In the text, the last line is \"milk. eggs\".")
        #expect(Page.counted(in: "delete the last line", on: note, after: [(old, [])]) != Page.counted(in: "delete the last line", on: old))
        note.text = "Shopping"
        #expect(line("make the first line bold") == nil)
        // "This line" stays the one where the cursor was when they spoke.
        (note.text, note.cursor) = ("Shopping\nmilk", 10..<10)
        let first = note
        note.cursor = 0..<0
        #expect(line("make this line bold", from: first) == "In the text, this line is \"milk\"." && line("make this line bold") == "In the text, this line is \"Shopping\".")

        // What they see counts, the way they read it. What is in front comes first.
        func third(_ screen: Screen, from start: Screen? = nil, used: [String] = []) -> String { String(words("tidy up, then open the third one", on: screen, from: start, used: used).split(separator: "\n")[0]) }
        let files = Screen(version: 1, windowID: 1, controls: [(1, 100, 10), (2, 100, 90), (3, 200, 12), (4, 200, 92)].map { id, x, y in control(id, .row, "File \(id)") { $0.box = Box(x: x, y: y, width: 64, height: 64) } })
        #expect(third(files) == "In the list, the third one is \"File 2\".")
        #expect(words("open the first one, the third one and the fourth one", on: files).split(separator: "\n").dropLast().map { $0.suffix(9) } == ["\"File 1\".", "\"File 2\".", "\"File 4\"."])
        // Photos of different heights are still in line, wherever that is on the screen.
        for top in stride(from: 0.0, to: 100, by: 7) {
            let boxes = (0..<6).map { (i: Int) -> Box in
                let isLow = i % 2 == 0, y = i / 3 * 110 + (isLow ? 24 : 0)
                return Box(x: Double(i % 3 * 90), y: top + Double(y), width: 64, height: isLow ? 40 : 64)
            }
            let photos = files.after { $0.controls = boxes.enumerated().map { i, box in control(i + 1, .row, "Photo \(i + 1)") { $0.box = box } } }
            for (i, rank) in ["first", "second", "third", "fourth", "fifth"].enumerated() { #expect(Page.counted(in: "open the \(rank) one", on: photos).first?.name == "Photo \(i + 1)", "\(top)") }
        }
        var other = files
        other.controls[1].isSeen = false
        #expect(third(other) == "In the list, the third one is \"File 4\".")
        other.controls += (5...8).map { id in control(id, .row, "Disk \(id)") { $0.part = .dialog } } + (9...12).map { id in control(id, .tab, "Page \(id)") { $0.part = .tabs } }
        #expect(third(other) == "In the list, the third one is \"Disk 7\".")
        #expect(words("close the first tab", on: other).hasPrefix("\nIn the list, the first tab is \"Page 9"))

        // What they call it counts too, and a list at the side only when they say what stands there.
        func rows(_ names: [String], from id: Int, in part: Part = .content, under: String = "", list: Int = 1) -> [Control] { names.enumerated().map { i, name in control(id + i, .row, name) { ($0.part, $0.under, $0.list) = (part, under, list) } } }
        func name(_ said: String, _ controls: [Control]) -> String? {
            let screen = Screen(version: 1, windowID: 1, controls: controls)
            return Page.counted(in: said, on: screen).first?.name
        }
        let trip = rows(["Bills.pdf", "Photos, Folder", "Plan.pdf", "Tickets, Folder"], from: 1), side = rows(["Home", "Radio", "Focus", "Dinner"], from: 11, in: .sidebar, under: "Playlists", list: 2)
        #expect(name("open the second folder", trip) == "Tickets, Folder" && name("open the second pdf", trip) == "Plan.pdf" && name("open the second file", trip) == "Plan.pdf" && name("open the second photo", trip) == nil)
        #expect(name("open the second email", trip) == "Photos, Folder" && name("open the second invoice", trip) == nil)
        #expect(name("open the second playlist", trip + side) == "Radio" && name("open the second one", side) == nil && name("open the second chat", side) == "Radio" && name("open the second reminder", side) == nil)
        // The list may go on out of sight. Then the last one that can be seen isn't the last one, but it is the one at the bottom.
        let longer = trip + rows(["Zoo.pdf"], from: 9).map { row in var other = row; other.isSeen = false; return other }
        #expect(name("open the last one", trip) == "Tickets, Folder" && name("open the last one", longer) == nil && name("open the bottom one", longer) == "Tickets, Folder")
        #expect(name("open the second to last one", longer) == nil && name("open the second from the end", longer) == nil && name("open the second from the bottom", longer) == "Plan.pdf")
        // What is out of sight above it changes nothing about the last one.
        let placed = (trip + rows(["Attic.pdf"], from: 9)).enumerated().map { i, row in var other = row; (other.box, other.isSeen) = (Box(x: 0, y: i == 4 ? 0 : 100 + Double(i) * 20, width: 200, height: 20), i < 4); return other }
        #expect(name("open the last one", placed) == "Tickets, Folder")
        // With several lists next to each other nobody can tell which one they mean.
        #expect(name("open the second one", trip + rows(["One", "Two"], from: 21, list: 3)) == nil && name("open the second one", trip + rows(["Only this"], from: 21, list: 3)) == "Photos, Folder")
        // Unless one of them is called like the window. In the Finder's columns that is the folder they are in, and the others are the way there.
        let columns = rows(["Bills", "Trip"], from: 21, under: "Travel", list: 3) + rows(["Budget.txt", "Photos"], from: 31, under: "Trip", list: 4)
        func second(_ columns: [Control]) -> String? { Page.counted(in: "open the second one", on: Screen(version: 1, window: "Trip", windowID: 1, controls: columns)).first?.name }
        #expect(second(columns) == "Photos")
        #expect(name("open the second one", columns) == nil)
        // A folder can be in one of the same name.
        let namesake = rows(["Trip", "Letters"], from: 41, under: "Trip", list: 5)
        #expect(second(columns + namesake) == nil)
        // An open menu and a box with choices come first.
        func options(in part: Part, under: [String] = ["", "", ""]) -> [Control] { ["Low", "Medium", "High"].enumerated().map { i, name in control(31 + i, .option, name) { ($0.part, $0.under) = (part, under[i]) } } }
        #expect(name("take the last one", trip + options(in: .menu)) == "High" && name("take the last one", trip + options(in: .menu, under: ["Usual", "Usual", "Rare"])) == "High")
        #expect(name("take the second one", trip + options(in: .dialog)) == "Medium" && name("the second option", trip + options(in: .content)) == "Medium" && name("the second one", trip + options(in: .content)) == "Photos, Folder")
        // The tabs of a page aren't those of the browser.
        let tabs = ["News", "Mail", "Prices", "Reviews"].enumerated().map { i, name in control(41 + i, .tab, name) { ($0.part, $0.isWeb) = (.tabs, i > 1) } }
        #expect(name("close the last tab", trip + tabs) == "Mail" && name("open the first pdf", trip.dropLast(2) + tabs) == "Bills.pdf")

        // Once the second one is gone at their wish, the third one is still the one that was third. When others are gone too, it is another list.
        var fewer = files
        fewer.controls.remove(at: 2)
        #expect(third(fewer, from: files, used: ["File 3"]) == "In the list, the third one is \"File 2\".")
        #expect(third(fewer, from: files) == "In the list, the third one is \"File 4\".")
        #expect(third(fewer, from: files, used: ["File 1"]) == "In the list, the third one is \"File 4\".")
        // Two of them have the same name, and only one of them is gone.
        var twins = files
        (twins.controls[0].name, twins.controls[2].name) = ("Untitled", "Untitled")
        var single = twins
        single.controls.remove(at: 0)
        #expect(third(twins) == "In the list, the third one is \"File 2\"." && third(single, from: twins, used: ["Untitled"]) == "In the list, the third one is \"File 2\".")
        #expect(third(single, from: twins) == "In the list, the third one is \"File 4\".")
        // It has been opened, and there is another list now. That one's third is none of their business.
        let inside = Screen(version: 2, window: "File 2", windowID: 1, controls: (1...4).map { id in control(20 + id, .row, "Page \(id)") { $0.box = Box(x: 10, y: Double(id) * 90, width: 64, height: 64) } })
        #expect(third(inside, from: files, used: ["File 2"]) == "In the list, the third one was \"File 2\".")
        // They wanted something else first, and count in what came then.
        #expect(third(inside, from: files, used: ["File 1"]) == "In the list, the third one is \"Page 3\".")
        let last = Screen(version: 3, window: "Page 3", windowID: 1, controls: rows(["One", "Two", "Three"], from: 31))
        #expect(Page.counted(in: "open file one and then the third one", on: last, after: [(files, ["File 1"]), (inside, ["Page 3"])]) == [Counted(words: "the third one", name: "Page 3", control: nil)])
        // After two steps, all of them still count from the start.
        var fewest = fewer
        fewest.controls.remove(at: 0)
        var second = files
        second.controls.remove(at: 0)
        #expect(Page.counted(in: "delete the first one, the second one and the third one", on: fewest, after: [(files, ["File 1"]), (second, ["File 3"])]).map(\.name) == ["File 1", "File 3", "File 2"])
        // One step only deals with one of them, in the order they said it, and what they called by its name they didn't count to.
        let playlists = Screen(version: 1, window: "Playlists", windowID: 1, controls: rows(["Road trip", "Dinner", "Focus"], from: 41)), songs = Screen(version: 2, window: "Road trip", windowID: 1, controls: rows(["Tin Roof", "Northbound", "Salt"], from: 51))
        #expect(Page.counted(in: "open the first one and play the first song", on: songs, after: [(playlists, ["Road trip"])]) == [Counted(words: "the first one", name: "Road trip", control: nil), Counted(words: "the first song", name: "Tin Roof", control: 51)])
        // Nothing there says that it is a playlist, so there is nothing to say about that one.
        #expect(Page.counted(in: "open the first playlist and play the first song", on: songs, after: [(playlists, ["Road trip"])]) == [Counted(words: "the first song", name: "Tin Roof", control: 51)])
        #expect(Page.counted(in: "open Focus and then the third one", on: songs, after: [(playlists, ["Focus"])]) == [Counted(words: "the third one", name: "Salt", control: 53)])
        #expect(Page.counted(in: "open the third one and then the first one", on: songs, after: [(playlists, ["Focus"])]).map(\.name) == ["Focus", "Tin Roof"])
        // When that is all they want, it is the one that was opened, whatever the list there looks like. On the way to it there is something they said, or a button.
        let words = "the third one", opened = [(files, ["File 1"])]
        #expect(Page.counted(in: "open the third one", on: inside, after: opened) == [Counted(words: words, name: "File 1", control: nil)])
        #expect(Page.counted(in: "in Dinner open the third one", on: songs, after: [(playlists, ["Dinner"])]).map(\.name) == ["Salt"])
        let more = files.after { $0.controls.append(control(9, .button, "Show all")) }
        #expect(Page.counted(in: "open the third one", on: inside, after: [(more, ["Show all"])]).map(\.name) == ["Page 3"])
        // Only one of them can be meant then, unless the words say that it is another one, or there are two.
        #expect(Page.only([Counted(words: words, name: "File 2", control: 2)], in: "open the third one and archive it") == 2)
        for said in ["the one below the third one", "open the third one and the fourth one", "open it"] { #expect(Page.only([Counted(words: words, name: "File 2", control: 2)], in: said) == nil, "\(said)") }
        #expect(Page.isUnnamed(files.controls[0], in: "open the third one") && !Page.isUnnamed(songs.controls[0], in: "play the first one about a roof") && !Page.isUnnamed(control(9, .button, "Show all"), in: "open the third one"))
        // It is only selected so far, so it is still there.
        #expect(third(files, from: files, used: ["File 2"]) == "In the list, the third one is \"File 2\".")
        // "Sort them by date and open the third one": nothing is gone, and the order is a new one.
        var sorted = files
        for i in 0..<4 { sorted.controls[i].box.y = 100 - files.controls[i].box.y }
        #expect(third(sorted, from: files) == "In the list, the third one is \"File 1\".")
    }

    /// The model reads the text somebody works in, and where the cursor is.
    /// A page has no rows. Its entries are the links that stand in headings of the same style, or else those at the beginning of each line.
    @Test func countsTheEntriesOfAPage() {
        func link(_ id: Int, _ name: String, _ list: Int, x: Double = 100, width: Double = 400, isSeen: Bool = true, _ change: (inout Control) -> Void = { _ in }) -> Control {
            Control(id: id, kind: .link, name: name, box: Box(x: x, y: 100 + 30 * Double(id), width: width, height: isSeen ? 20 : 0)).with { ($0.isWeb, $0.list, $0.isSeen) = (true, list, isSeen); change(&$0) }
        }
        func counted(_ said: String, _ controls: [Control]) -> String? { Page.counted(in: said, on: Screen(version: 1, controls: controls)).first?.name }
        let menu = (1...5).map { link($0, "Tab \($0)", 3, x: 100 * Double($0), width: 60) }, results = (10...14).map { link($0, "Result \($0)", -7) }, page = menu + results
        for thing in ["result", "link", "one", "story", "article", "post"] { #expect(counted("open the second \(thing)", page) == "Result 11", "\(thing)") }
        // Not everything on a page is a title.
        for thing in ["picture", "image", "file", "folder", "comment", "tab", "video"] { #expect(counted("open the second \(thing)", page) == nil, "\(thing)") }
        #expect(counted("play the second video", results.map { film in film.with { $0.name += " 12 minutes, 45 seconds" } }) == "Result 11 12 minutes, 45 seconds")
        #expect(counted("play the second video", results.map { film in film.with { $0.near = "Mia, 4:10" } }) == "Result 11")
        // What somebody has paid for isn't a result, and neither is a different kind of thing between them.
        let paid = link(8, "Lamps", -7) { $0.under = "Lamps AD" }, sponsored = link(9, "More lamps", -7) { $0.near = "Sponsored, lamps.com" }, films = (20...22).map { link($0, "Film \($0)", -9, width: 300) }
        #expect(counted("open the first result", menu + [paid, sponsored] + films + results) == "Result 10")
        // Whoever has scrolled down counts from what they see, and results that only begin further down count from there.
        #expect(counted("open the first result", menu + results.map { result in result.with { $0.isSeen = result.id > 11 } }) == "Result 12")
        #expect(counted("open the first result", menu + results.map { result in result.with { $0.isSeen = false } }) == "Result 10")
        // Without headings it is the first link of every line. Who wrote it starts somewhere else.
        let lines = (0..<6).flatMap { [link(30 + 2 * $0, "Story \($0)", 5, x: 155), link(31 + 2 * $0, "Writer \($0)", 5, x: 200 + 7 * Double($0), width: 50)] }
        #expect(counted("open the third story", lines) == "Story 2")
        // An article has hundreds of links, and three more stories at its end aren't what it is about.
        #expect(counted("open the first link", (40..<90).map { link($0, "Word \($0)", 0, width: 80) } + results.prefix(3)) == nil)
        // With two kinds of things that take up the same room, nobody knows which ones they mean.
        #expect(counted("open the first one", results + (50...54).map { link($0, "Offer \($0)", -8) }) == nil)
    }

    @Test func thePageHasTheTextWithTheKeyboard() {
        var note = Screen(version: 1, controls: [Control(id: 1, kind: .field, name: "Note", value: "milk").with { $0.isText = true }], focus: 1)
        func says() -> String? { Page(note, apps: []).now(note).split(separator: "\n").map(String.init).first { $0.hasPrefix("It says") } }
        (note.text, note.cursor) = ("milk\neggs", 4..<4)
        #expect(says() == "It says: milk[cursor] / eggs")
        // In front of everything is where it is when a text has just been opened, and then nobody has put it there.
        note.cursor = 0..<0
        #expect(says() == "It says: milk / eggs")
        (note.selected, note.cursor) = ("eggs", 5..<9)
        #expect(says() == "It says: milk / eggs")
        note.text = ""
        (note.selected, note.cursor) = (nil, 0..<0)
        #expect(says() == nil)
        (note.text, note.isShell) = ("rm notes", true)
        #expect(says() == nil)
    }

    /// Of a long text it reads some, and what they talk about comes right before their words.
    @Test func whatTheyTalkAboutInALongTextIsReadToo() {
        var note = Screen(version: 1, windowID: 1, controls: [control(1, .field, "Note", "") { $0.isText = true }], focus: 1)
        func words(_ said: String) -> String { Page(note, apps: []).words(said, on: note) }
        let rest = (1...80).map { "Day \($0) was fine." }.joined(separator: " ")
        note.text = rest + "\nThe old lamp broke. Nobody saw it.\n" + rest
        note.cursor = 0..<0
        #expect(words("delete the sentence about the lamp") == "\nIt also says: The old lamp broke" + Page.words("delete the sentence about the lamp") && words("delete the sentence about the stove") == Page.words("delete the sentence about the stove"))
        #expect(Page(note, apps: []).uses(of: .select, on: note, said: "select the sentence about the lamp").contains { $0.name == "the sentence \"The old lamp broke\"" })
        // Several can be about it.
        note.text! += "\nThe lamp was fixed. It works."
        #expect(Page(note, apps: []).uses(of: .select, on: note, said: "select the sentence about the lamp").map(\.name).filter { $0.contains("lamp ") && $0.hasPrefix("the sentence") } == ["the sentence \"The old lamp broke\"", "the sentence \"The lamp was fixed\""])
        // A short one is on the page, and nobody reads along in a terminal.
        note.isShell = true
        #expect(words("delete the sentence about the lamp") == Page.words("delete the sentence about the lamp"))
        (note.isShell, note.text) = (false, "The old lamp broke. Nobody saw it.")
        #expect(words("delete the sentence about the lamp") == Page.words("delete the sentence about the lamp"))
    }

    @Test func saysWhatIsTrueNowAndWhatChanged() {
        let page = Page(lamps, apps: [])
        #expect(page.now(lamps) == "\nSelected: Evening\nKeyboard: Search")
        var later = lamps
        (later.selected, later.focus) = ("lamp", 8)
        later.controls[1].value = "off"
        (later.controls[4].isEnabled, later.controls[5].isChosen) = (true, false)
        later.controls.remove(at: 6)
        later.controls.append(control(40, .button, "Undo"))
        #expect(page.now(later, since: lamps) == """

            Selected: nothing
            Keyboard: Search, with "all of it" selected
            Different now: Light (Ceiling) [switch] = off | Brightness (Hall) [slider] = 10 (can be used) | Away is gone | Undo is new
            """)
        #expect(Page.soFar("\nSelected: nothing", before: [.init(said: "lights out", did: "Light")], done: []) == "\n\nSelected: nothing\nBefore this they said \"lights out\", and it was done: Light.")
        // The steps of the request before would be taken for steps of this one.
        #expect(Page.soFar("\nSelected: nothing", before: [.init(said: "lights out", did: "Light", since: ["Hall"])], done: ["Edit > Copy"])
            == "\n\nSelected: nothing\nDone so far: Edit > Copy")
        #expect(Page.soFar("", before: [.init(said: "lights out")], done: ["Edit > Copy"], isFirst: false) == "\nBefore this they said \"lights out\", and took that back.\nDone so far: Edit > Copy")
        #expect(Page.soFar("", before: [.init(said: "lights out", did: "Light", since: ["Hall", "Ceiling", "Porch", "Attic"])], done: [], isFirst: false)
            == "\nBefore this they said \"lights out\", and it was done: Light. Then they selected \"Hall\", \"Ceiling\", \"Porch\" themselves.")
    }

    /// A sum is entered in one go, with the keys a calculator has.
    @Test func whatToPressForASum() {
        func screen(_ names: [String]) -> Screen { Screen(version: 1, controls: names.enumerated().map { Control(id: $0 + 1, kind: .button, name: $1) }) }
        let digits = (0...9).map(String.init), apple = digits + ["Add", "Subtract", "Multiply", "Divide", "Percent", "Point", "Equals", "All Clear"]
        func presses(_ sum: String, _ names: [String] = apple) -> String? { Keypad(screen(names))?.presses(for: sum)?.map(\.name).joined(separator: " ") }
        // A new sum starts from scratch, and one that goes on from what stands there doesn't. Neither does a number on its own.
        #expect(presses("64*18%=") == "All Clear 6 4 Multiply 1 8 Percent Equals")
        #expect(presses("12.5 / 4 =") == "All Clear 1 2 Point 5 Divide 4 Equals")
        #expect(presses("$1,440 + 0.5=") == "All Clear 1 4 4 0 Add 0 Point 5 Equals")
        #expect(presses(".5*8=") == "All Clear 0 Point 5 Multiply 8 Equals" && presses("8*.5") == "All Clear 8 Multiply 0 Point 5")
        #expect(presses("+12=") == "Add 1 2 Equals" && presses("10+20=/2=") == "All Clear 1 0 Add 2 0 Equals Divide 2 Equals" && presses("42") == "4 2")
        // What takes back only the last number turns into the other one when it is pressed.
        #expect(presses("7*8=", apple.dropLast() + ["Clear"]) == "Clear Clear 7 Multiply 8 Equals" && presses("7*8=", apple + ["Clear"]) == "All Clear 7 Multiply 8 Equals")
        // What other calculators call them.
        #expect(presses("7×8=", digits + ["+", "\u{2212}", "\u{D7}", "\u{F7}", "=", "AC"]) == "AC 7 \u{D7} 8 =")
        #expect(presses("9-4=", digits + ["plus", "minus", "times", "divided by", "equals"]) == "9 minus 4 equals")
        // No sum, or none that these keys can do.
        #expect(presses("(10+20)/2=") == "All Clear 1 0 Add 2 0 Equals Divide 2 Equals")
        #expect(presses("=") == "Equals" && presses(" % ") == "Percent" && presses("\u{D7}") == "Multiply")
        for sum in ["", " ", "nothing", "==", "+-", "^", "7**8", "2^10=", "9-(3+4)=", "((3+4)*2)=", "(3+4)5=", "()", "(3+4", "1.2.3", "5%5", "7=8", "4.", "open Calculator", "7+=", "%5", "½+1="] { #expect(presses(sum) == nil, "\(sum)") }
        #expect(presses("5%=", digits + ["+", "-", "*", "/", "="]) == nil)
        // They said more while the first part was being entered. What was only typed, or in another way, doesn't count.
        #expect(Keypad.rest(of: "+ 12 = \u{D7} 2 =", after: ["pressed \"+ 12 =\""]) == "\u{D7} 2 =" && Keypad.rest(of: "7 \u{D7} 8 =", after: ["opened \"Calculator\""]) == "7 \u{D7} 8 =")
        #expect(Keypad.rest(of: "+ 12 = \u{D7} 2 =", after: ["pressed \"+ 12 =\"", "pressed \"\u{D7} 2 =\""]) == "" && Keypad.rest(of: "42", after: ["pressed \"42\""]) == "")
        #expect(Keypad.rest(of: "42 + 1 =", after: ["pressed \"42\""]) == "42 + 1 =" && Keypad.rest(of: "12.5 + 1 =", after: ["pressed \"12 + 1 =\""]) == "12.5 + 1 =")
        // Whether a new sum can go on from the request before.
        for did in ["pressed \"7 \u{D7} 8 =\"", "opened \"Calculator\", pressed \"+ 12 =\"", "pressed \"42\"", "pressed \"=\""] { #expect(Keypad.isUsed(in: did), "\(did)") }
        for did in ["", "set \"Adjust Size\" to \"on\", wrote \"800\" in \"Width:\"", "pressed \"View > Basic\"", "wrote \"7 + 8\"", "pressed \"Tab 2\"", "took that back"] { #expect(!Keypad.isUsed(in: did), "\(did)") }
        // No calculator: a phone, one that is gray, and links.
        #expect(Keypad(screen(digits + ["Add", "Subtract", "Call"])) == nil)
        var gray = screen(apple)
        gray.controls[13].isEnabled = false
        #expect(Keypad(gray) == nil)
        #expect(Keypad(screen(apple))?.has(17) == true && Keypad(screen(apple))?.has(18) == false)
        #expect(Keypad.shown("64*18%=") == "64 \u{D7} 18% =" && Keypad.shown("+12=") == "+ 12 =" && Keypad.shown("10+20=/2=") == "10 + 20 = \u{F7} 2 =" && Keypad.shown("1,440-5") == "1440 \u{2212} 5")
    }

    /// "Put soap on the groceries" while the errands are open: what they want happens in the list that is open, and that is the wrong one.
    @Test func whereItHasToHappen() {
        func row(_ id: Int, _ name: String, _ part: Part = .sidebar, under: String = "", isChosen: Bool = false) -> Control {
            var out = Control(id: id, kind: .row, name: name, part: part)
            (out.under, out.isChosen) = (under, isChosen)
            return out
        }
        func command(_ id: Int, _ name: String, _ menu: String) -> Control {
            var out = Control(id: id, kind: .command, name: name, part: .menuBar)
            out.under = menu
            return out
        }
        var lists = Screen(version: 1, app: "Reminders", window: "Errands",
                           controls: [row(1, "Errands, 4", isChosen: true), row(2, "Groceries, 7"), row(3, "House Projects, 2"), row(4, "Work, 1"), Control(id: 5, kind: .button, name: "New Reminder", part: .toolbar),
                                      Control(id: 6, kind: .button, name: "Search", part: .toolbar), row(7, "Drop off the parcel", .content)],
                           commands: [command(10, "New Reminder", "File"), command(11, "Groceries", "Edit > Move to List"), command(12, "Zoom", "Window")])
        func places(_ said: String, _ target: Page.Target, writing words: String? = nil) -> [String] { Page(lists, apps: []).places(for: target, writing: words, in: Ask(request: 1, said: said), on: lists).map(\.name) }
        #expect(places("put dish soap on the groceries", .control(5)) == ["Groceries, 7", "Errands, 4"] && places("put dish soap on the groceries", .control(10)) == ["Groceries, 7", "Errands, 4"])
        #expect(places("that goes with the house projects", .control(5)) == ["House Projects, 2", "Errands, 4"])
        // The open one, none, or one that the command names itself. And looking for something or moving the window happens nowhere in particular.
        for said in ["pick up the cake, that's one of my errands", "pick up the cake", "put it in the list"] { #expect(places(said, .control(5)).isEmpty, "\(said)") }
        #expect(places("move this to groceries", .control(11)).isEmpty && places("search the groceries for milk", .control(6)).isEmpty && places("groceries, full size", .control(12)).isEmpty)
        #expect(places("open groceries", .control(2)).isEmpty && places("groceries", .allDone).isEmpty && places("groceries", .app("Notes")).isEmpty)
        // A box in front has nothing to do with the list behind it. And where nobody can say what is open, there is nothing to choose from.
        lists.dialog = "Delete the list?"
        #expect(places("put dish soap on the groceries", .control(5)).isEmpty)
        (lists.dialog, lists.window, lists.controls[0].isChosen) = ("", "", false)
        #expect(places("put dish soap on the groceries", .control(5)).isEmpty)

        // In a chat it is the field, and what goes into it says nothing about whose chat that is.
        lists = Screen(version: 1, app: "Safari", window: "Theo B. - Messages", controls: [row(1, "Theo B., Sounds good", .content, under: "Chats", isChosen: true), row(2, "Unread, Olu A., Thanks again!", .content, under: "Chats"),
                                                                                           Control(id: 3, kind: .field, name: "Send a message"), Control(id: 4, kind: .field, name: "Search by name"), row(5, "Order 7731, paid", .content, under: "Orders")], focus: 3)
        #expect(places("tell olu the file came through", .control(3), writing: "the file came through") == ["Unread, Olu A., Thanks again!", "Theo B., Sounds good"])
        #expect(places("tell olu the file came through", .type, writing: "the file came through") == ["Unread, Olu A., Thanks again!", "Theo B., Sounds good"])
        #expect(places("say that Olu likes the music", .control(3), writing: "Olu likes the music").isEmpty && places("tell theo it's fine", .control(3), writing: "it's fine").isEmpty)
        // Nothing around the words says who it is for, so everything they said has to.
        #expect(places("olu the file came through", .control(3), writing: "olu the file came through").count == 2)
        #expect(places("find olu", .control(4), writing: "olu").isEmpty && places("send the order to theo", .control(3), writing: "the order").isEmpty)
        // With a second field it is a form, and nobody knows what that belongs to.
        lists.controls.append(Control(id: 6, kind: .field, name: "Subject"))
        #expect(places("tell olu the file came through", .control(3), writing: "the file came through").isEmpty)
    }
}
