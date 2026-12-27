import ApplicationServices
import Core
import Foundation
import Testing
@testable import Eyes

/// What the eyes make of a window, read from a small recording that is written out here.
@Suite(.serialized) struct ReaderTests {
    private struct Part {
        var role: String, box: [Double], says: [String: Any] = [:], inside: [Part] = [], actions: [String] = []
    }

    private func row(_ y: Double, _ level: Int, isOpen: Bool = false, x: Double = 200, _ inside: [Part]) -> Part {
        Part(role: "AXRow", box: [x, y, x == 0 ? 200 : 600, 20], says: ["AXSubrole": "AXOutlineRow", "AXDisclosureLevel": level, "AXDisclosing": isOpen], inside: inside)
    }
    private func text(_ y: Double, _ text: String, x: Double = 220) -> Part { Part(role: "AXStaticText", box: [x, y, 60, 16], says: ["AXValue": text]) }

    private func read(_ inside: [Part], apart: Part? = nil, isDialog: Bool = false) throws -> Screen { Eyes.read(Replay(try record(inside, apart: apart, isDialog: isDialog))) }

    /// `apart` has the keyboard without being part of any window.
    private func record(_ inside: [Part], apart: Part? = nil, menus: Part? = nil, front: Part? = nil, isDialog: Bool = false) throws -> Recording {
        var elements: [[String: Any]] = []
        func add(_ part: Part) -> Int {
            let number = elements.count
            // One that is gone says nothing any more.
            if part.role.isEmpty { elements.append(["values": [:], "actions": []]); return number }
            elements.append([:])
            let children = part.inside.map(add)
            var values = part.says.merging(["AXRole": part.role, "AXPosition": ["p": Array(part.box.prefix(2))], "AXSize": ["s": Array(part.box.suffix(2))], "AXChildren": children.map { ["e": $0] }]) { a, _ in a }
            for (mark, name) in [("isHeader", "AXHeader"), ("isMain", "AXDefaultButton")] { if let i = part.inside.firstIndex(where: { $0.says[mark] != nil }) { values[name] = ["e": children[i]] } }
            for (mark, name) in [("isColumn", "AXColumns"), ("isPicked", "AXSelectedChildren")] { values[name] = zip(part.inside, children).filter { $0.0.says[mark] != nil }.map { ["e": $0.1] } }
            elements[number] = ["values": values, "actions": part.actions]
            return number
        }
        let window = Part(role: "AXWindow", box: [0, 0, 800, 600], says: ["AXSubrole": isDialog ? "AXDialog" : "AXStandardWindow", "AXTitle": "Trip"], inside: inside)
        _ = add(Part(role: "AXApplication", box: [0, 0, 0, 0], says: ["AXFocusedWindow": ["e": 1], "AXMainWindow": ["e": 1]], inside: [window]))
        for (name, part) in [("AXFocusedUIElement", apart), ("AXMenuBar", menus), ("AXFocusedWindow", front)] {
            if let part, case let number = add(part), var app = elements[0]["values"] as? [String: Any] {
                app[name] = ["e": number]
                elements[0]["values"] = app
            }
        }
        return try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: ["app": "Finder", "bundle": "com.apple.finder", "elements": elements]))
    }

    /// "Save password?" hangs at the edge of Chrome's window, and what a page asks in a box of its own has to be answered first.
    @Test func aNoteAtTheEdgeOfAWindowIsNoBox() throws {
        func box(_ subrole: String, _ button: String) -> Part {
            Part(role: "AXGroup", box: [500, 60, 280, 150], says: ["AXSubrole": subrole, "AXTitle": "Harbor asks"], inside: [text(80, "Harbor asks", x: 520), Part(role: "AXButton", box: [520, 160, 80, 22], says: ["AXTitle": button])])
        }
        func window(_ box: Part) -> Part { Part(role: "AXWindow", box: box.box, says: ["AXSubrole": "AXUnknown", "AXTitle": "Harbor asks"], inside: [box]) }
        let page = Part(role: "AXWebArea", box: [0, 50, 800, 550], says: ["AXTitle": "Trip"], inside: [Part(role: "AXButton", box: [20, 300, 80, 22], says: ["AXTitle": "Book"])])
        let note = box("AXApplicationAlertDialog", "Allow"), question = box("AXApplicationDialog", "OK")
        for front in [nil, window(note)] {
            let screen = Eyes.read(Replay(try record([note, page], front: front)))
            #expect(screen.window == "Trip" && screen.dialog.isEmpty && !screen.isCovered && screen.controls.map(\.name) == ["Allow", "Book"])
        }
        let screen = Eyes.read(Replay(try record([question, page], front: window(question))))
        #expect(!screen.dialog.isEmpty && screen.isCovered)
        // A page means something else by the same word.
        let onPage = try read([Part(role: "AXWebArea", box: [0, 50, 800, 550], says: ["AXTitle": "Trip"], inside: [note])])
        #expect(onPage.isCovered)
    }

    @Test func onlyScrollingAPageCanBringItsWindowForward() async throws {
        for role in ["AXScrollArea", "AXWebArea"] {
            let replay = Replay(try record([Part(role: role, box: [0, 40, 800, 560])]))
            AX.replay = replay
            defer { AX.replay = nil }
            let eyes = Eyes(pid: AX.pid(replay.element(0)))
            _ = await eyes.look()
            #expect(eyes.scrollArea?.isWeb == (role == "AXWebArea"))
        }
    }

    /// Many buttons in a toolbar open a menu, and only their role says so.
    @Test func itSaysWhatOpensAMenu() throws {
        let box = { (x: Double) in [x, 100, 80, 22] }
        let screen = try read([Part(role: "AXPopUpButton", box: box(20), says: ["AXValue": "inches"]), Part(role: "AXMenuButton", box: box(120), says: ["AXTitle": "Group"]),
                               Part(role: "AXButton", box: box(220), says: ["AXTitle": "Share"])])
        #expect(screen.controls.map(\.name) == ["inches", "Group", "Share"] && screen.controls.map(\.opensMenu) == [true, true, false])
    }

    /// The box for the size of a picture in Preview hands over its three fields first and what they are called after that.
    @Test func aFieldIsCalledByWhatStandsBeforeIt() throws {
        func field(_ y: Double, _ value: String, x: Double = 300, _ role: String = "AXTextField", _ says: [String: Any] = [:]) -> Part {
            Part(role: role, box: [x, y, 100, 22], says: says.merging(["AXValue": value, "AXFocused": false]) { a, _ in a })
        }
        let width = text(103, "Width:"), height = text(133, "Height:"), resolution = text(163, "Resolution:")
        let lock = Part(role: "AXCheckBox", box: [410, 118, 20, 20], says: ["AXTitle": "lock", "AXValue": 1]), unit = field(116, "inches", x: 440, "AXPopUpButton")
        let screen = try read([width, field(100, "22.22"), field(130, "12"), field(160, "72"), height, resolution, lock, unit, field(190, "Custom", "AXPopUpButton"), text(193, "Fit into:")], isDialog: true)
        #expect(screen.controls.map(\.name) == ["Width:", "Height:", "Resolution:", "lock", "inches", "Fit into:"] && screen.controls.map(\.value) == ["22.22", "12", "72", "on", "inches", "Custom"])
        #expect(screen.controls.allSatisfy { $0.near.isEmpty })

        // A field behind another one isn't called by what stands before both, and a text can say too much for a name.
        #expect(try read([field(130, "12"), field(130, "5", x: 440), height]).controls.map(\.name) == ["Height:"])
        #expect(try read([field(130, "12"), text(133, "This is how high the picture gets once it has been put on the page.")]).controls.isEmpty)
        // It has a name of its own, and what stands before it still belongs to whatever comes next.
        let named = try read([field(130, "12", "AXTextField", ["AXDescription": "Size"]), height, lock]).controls
        #expect(named.map(\.name) == ["Size", "lock"] && named[1].near == "Height:")
        // Below it, behind it, and a page, where the order can be trusted.
        #expect(try read([field(130, "12"), text(160, "Resolution:")]).controls.isEmpty && read([field(130, "12"), text(133, "points", x: 420)]).controls.isEmpty)
        #expect(try page([field(130, "12"), height]).isEmpty)
    }

    @Test func theFieldForANewNameIsCalledName() throws {
        let list = Part(role: "AXOutline", box: [200, 40, 600, 560], says: ["AXDescription": "list view"], inside: [row(60, 0, [text(60, "Budget.txt")]), row(80, 0, [text(80, "Today at 6:15 PM")])])
        // Finder writes the title of the window into its bar, as the last text of all.
        let bar = Part(role: "AXToolbar", box: [200, 0, 600, 40], inside: [Part(role: "AXButton", box: [210, 10, 20, 20], says: ["AXDescription": "back"]), text(10, "Trip", x: 260)])
        let field = Part(role: "AXTextField", box: [222, 80, 120, 18], says: ["AXValue": "untitled folder"])
        let screen = try read([list, bar, text(580, "2 items")], apart: field), name = try #require(screen.controls.first { $0.kind == .field })
        #expect(name.name == Eyes.nameInList && name.value == "untitled folder" && name.under == "list view" && name.near.isEmpty && name.isInPlace && name.isInRow)
        #expect(screen.focus == name.id && !screen.isFocusElsewhere)
        // The name is only in the field for as long as that is open, and the row is still called the same.
        #expect(screen.controls.filter { $0.kind == .row }.map(\.name) == ["Budget.txt", "untitled folder, Today at 6:15 PM"])

        // Some apps keep a field without any size for the keyboard. Nobody can see that one.
        let hidden = try read([list, bar], apart: Part(role: "AXTextField", box: [222, 80, 1, 1], says: ["AXValue": ""]))
        #expect(!hidden.controls.contains { $0.kind == .field } && hidden.isFocusElsewhere)

        // The name of an icon stands below it, or beside it. One that isn't selected has nothing to do with the field.
        let icons = [("Budget.txt", 300.0), ("untitled folder", 420)].map { name, x in Part(role: "AXImage", box: [x, 100, 64, 64], says: ["AXTitle": name, "AXFilename": name, "AXSelected": x > 400]) }
        for (box, isIts) in [([410.0, 171, 82, 15], true), ([490, 124, 82, 15], true), ([290, 171, 82, 15], false), ([410, 260, 82, 15], false)] {
            let field = Part(role: "AXTextField", box: box, says: ["AXValue": "untitled folder"])
            let screen = try read([Part(role: "AXList", box: [200, 40, 600, 560], says: ["AXDescription": "icon view"], inside: icons), bar], apart: field)
            #expect(screen.controls.last { $0.kind == .field }?.name == (isIts ? Eyes.nameInList : Eyes.namelessField), "\(box)")
        }
    }

    @Test func aTitleInAListIsNotARow() throws {
        let sidebar = Part(role: "AXOutline", box: [0, 40, 200, 560], says: ["AXDescription": "sidebar"], inside: [
            row(50, 0, x: 0, [text(50, "Recents", x: 20)]), row(70, 0, isOpen: true, x: 0, [text(70, "Favorites", x: 20), Part(role: "AXButton", box: [160, 70, 20, 16], says: ["AXTitle": "Add"])]), row(90, 1, x: 0, [text(90, "Desktop", x: 20)]),
            row(110, 1, x: 0, [text(110, "Documents", x: 20)]), row(130, 0, x: 0, [text(130, "Trash", x: 20)]),
            // Only a row can be selected, whatever else it says about itself.
            Part(role: "AXRow", box: [0, 150, 200, 20], says: ["AXSubrole": "AXOutlineRow", "AXDisclosureLevel": 0, "AXDisclosing": true, "AXSelected": true], inside: [text(150, "Shared", x: 20)]),
        ])
        // Finder shows the names of the columns twice: as buttons in a header without any height, and as the first row.
        let sort = ["Name", "Size"].enumerated().map { i, name in Part(role: "AXButton", box: [200 + Double(i) * 300, 40, 300, 20], says: ["AXSubrole": "AXSortButton", "AXTitle": name]) }
        let list = Part(role: "AXOutline", box: [200, 40, 600, 560], says: ["AXDescription": "list view"], inside: [
            row(40, 0, isOpen: true, [text(40, "Name"), text(40, "Size", x: 520)]), row(60, 1, [text(60, "Budget.txt"), text(60, "22 bytes", x: 520)]),
            row(80, 1, isOpen: true, [Part(role: "AXDisclosureTriangle", box: [205, 80, 10, 10]), text(80, "Photos")]), row(100, 2, [text(100, "Harbor.jpg")]),
            Part(role: "AXGroup", box: [200, 40, 600, 0], says: ["isHeader": true], inside: sort),
        ])
        let screen = try read([sidebar, Part(role: "AXScrollArea", box: [200, 40, 600, 560], inside: [list])]), rows = screen.controls.filter { $0.kind == .row }
        #expect(rows.map(\.name) == ["Recents", "Desktop", "Documents", "Trash", "Shared", "Budget.txt, 22 bytes", "Photos", "Harbor.jpg"])
        #expect(rows.map(\.under) == ["sidebar", "Favorites", "Favorites", "sidebar", "sidebar", "list view", "list view", "list view"])
        #expect(Set(rows.prefix(5).map(\.list)).count == 1 && Set(rows.suffix(3).map(\.list)).count == 1 && rows[0].list != rows[5].list && rows[0].list != 0)
        // What a title says stands above its rows, and not beside them.
        #expect(Set(rows.map(\.near)) == [""])
        // A button in a title is still there.
        #expect(screen.controls.filter { $0.name == "Add" }.map(\.under) == ["Favorites"])
        // Just "Name" could be the field for one.
        #expect(screen.controls.filter { $0.name.hasPrefix("Sort by") }.map { "\($0.name) \($0.isSeen) \($0.own ?? "")" } == ["Sort by Name true Name", "Sort by Size true Size"])

        // On a web page nothing says how a row is closed, so there every row stays one.
        let page = Part(role: "AXWebArea", box: [200, 40, 600, 560], inside: [Part(role: "AXOutline", box: [200, 40, 600, 560], inside: [row(60, 0, isOpen: true, [text(60, "src")]), row(80, 1, [text(80, "main.swift")])])])
        #expect(try read([page]).controls.filter { $0.kind == .row }.map(\.name) == ["src", "main.swift"])
    }

    @Test func aBoxSaysWhichButtonReturnPresses() throws {
        func button(_ name: String, _ x: Double, _ says: [String: Any] = [:]) -> Part { Part(role: "AXButton", box: [x, 300, 80, 20], says: says.merging(["AXTitle": name]) { a, _ in a }) }
        let sheet = Part(role: "AXSheet", box: [200, 100, 400, 300], inside: [text(120, "How wide?"), button("Cancel", 300), button("OK", 400, ["isMain": true])])
        let screen = try read([button("Adjust Size", 20), sheet])
        #expect(screen.mainButton.flatMap(screen.control)?.name == "OK" && screen.dialog == "How wide?")
        #expect(try read([button("Adjust Size", 20)]).mainButton == nil)
        // A window can be a box itself.
        let window = try read([text(120, "How wide?"), button("Cancel", 300), button("OK", 400, ["isMain": true])], isDialog: true)
        #expect(window.mainButton.flatMap(window.control)?.name == "OK" && window.mainButton.flatMap(window.control)?.part == .dialog)
    }

    @Test func aTitleCanStandUnderATitle() throws {
        let list = Part(role: "AXOutline", box: [200, 40, 600, 560], says: ["AXDescription": "letters"], inside: [
            row(40, 0, isOpen: true, [text(40, "2026")]), row(60, 1, isOpen: true, [text(60, "May")]), row(80, 2, [text(80, "To Priya")]), row(100, 1, [text(100, "Undated")]), row(120, 0, [text(120, "Drafts")]),
        ])
        let rows = try read([list]).controls.filter { $0.kind == .row }
        #expect(rows.map(\.name) == ["To Priya", "Undated", "Drafts"] && rows.map(\.under) == ["May", "2026", "letters"])
    }

    @Test func aRowThatCanBeClosedIsNoTitle() throws {
        // Finder puts the triangle into the first cell of the row.
        let cell = Part(role: "AXCell", box: [200, 60, 600, 20], inside: [Part(role: "AXDisclosureTriangle", box: [205, 60, 10, 10]), text(60, "Photos")])
        let list = Part(role: "AXOutline", box: [200, 40, 600, 560], says: ["AXDescription": "list view"], inside: [row(60, 0, isOpen: true, [cell]), row(80, 1, [text(80, "Harbor.jpg")]), row(100, 0, isOpen: true, [text(100, "Shared"), text(100, "2 people", x: 520)]), row(120, 1, [text(120, "Plan.pdf")])])
        let rows = try read([list]).controls.filter { $0.kind == .row }
        #expect(rows.map(\.name) == ["Photos", "Harbor.jpg", "Plan.pdf"] && rows.map(\.under) == ["list view", "list view", "Shared, 2 people"])
    }

    /// A double click on a folder shows what is in it, in the same window. On a file or an app it starts something else.
    @Test func knowsAFolderWhenItSeesOne() throws {
        let files = [("Snapshots", "Trip/Snapshots/", true), ("Budget.txt", "Trip/Budget.txt", false), ("Paint.app", "Trip/Paint.app/", false), ("Old .things", "Trip/Old%20.things/", false), (".hidden", "Trip/.hidden/", true), ("Makefile", "Trip/Makefile", false)]
        func field(_ y: Double, _ name: String, _ place: String) -> Part { Part(role: "AXTextField", box: [240, y, 200, 16], says: ["AXValue": name, "AXFilename": name, "AXURL": "file:///Users/sam/" + place]) }
        func holding(_ inside: [Part]) throws -> [String] { try read(inside).controls.filter { $0.kind == .row && $0.holds }.map(\.name) }
        // In a list the triangle says that something is in there, and the address before it that it is a folder. A mailbox has a triangle too.
        let rows = files.enumerated().map { i, file in row(60 + 20 * Double(i), 0, [Part(role: "AXCell", box: [200, 60 + 20 * Double(i), 300, 20], inside: [field(60 + 20 * Double(i), file.0, file.1)] + (file.1.hasSuffix("/") ? [Part(role: "AXDisclosureTriangle", box: [205, 62 + 20 * Double(i), 12, 12])] : []))]) }
        let mail = row(220, 0, [Part(role: "AXCell", box: [200, 220, 300, 20], inside: [text(220, "Work"), Part(role: "AXDisclosureTriangle", box: [205, 222, 12, 12])])])
        #expect(try holding([Part(role: "AXOutline", box: [200, 40, 600, 560], says: ["AXDescription": "list view"], inside: rows + [mail])]) == files.filter(\.2).map(\.0))
        let icons = files.enumerated().map { i, file in Part(role: "AXImage", box: [210 + 90 * Double(i), 100, 64, 64], says: ["AXTitle": file.0, "AXFilename": file.0, "AXURL": "file:///Users/sam/" + file.1]) }
        #expect(try holding(icons) == files.filter(\.2).map(\.0))
    }

    /// A list can use the same element for another line a moment later, and then the wrong one would be pressed.
    @Test func noticesWhenItIsSomethingElseByNow() async throws {
        func window(_ name: String) throws -> Replay {
            let file = Part(role: "AXTextField", box: [220, 20, 100, 16], says: ["AXValue": name, "AXFilename": name, "AXFocused": false])
            let column = Part(role: "AXScrollArea", box: [200, 0, 160, 600], says: ["isColumn": true], inside: [Part(role: "AXList", box: [200, 0, 160, 600], inside: [Part(role: "AXGroup", box: [200, 20, 150, 20], inside: [file])])])
            let chat = Part(role: "AXGroup", box: [400, 100, 200, 40], inside: [Part(role: "AXStaticText", box: [410, 110, 60, 16], says: ["AXValue": name])], actions: ["AXPress"])
            let button = Part(role: "AXButton", box: [400, 200, 200, 40], inside: [Part(role: "AXStaticText", box: [410, 210, 60, 16], says: ["AXValue": name])])
            return Replay(try record([Part(role: "AXBrowser", box: [200, 0, 160, 600], inside: [column]), chat, button, Part(role: "AXStaticText", box: [400, 300, 60, 16], says: ["AXValue": name], actions: ["AXPress"]),
                                      row(400, 0, x: 400, [Part(role: "AXStaticText", box: [410, 400, 60, 16], says: ["AXValue": name])]), Part(role: "AXTextArea", box: [400, 500, 200, 40], says: ["AXFocused": true, "AXValue": name])]))
        }
        AX.replay = try window("Theo")
        defer { AX.replay = nil }
        let eyes = Eyes(pid: 1_000_000), controls = await eyes.look().controls
        #expect(controls.map(\.kind) == [.row, .button, .button, .button, .row, .field] && controls.allSatisfy(eyes.isStill))
        AX.replay = try window("Nora")
        // What is written in a document doesn't make it another one.
        #expect(controls.map(eyes.isStill) == [false, false, false, false, false, true])
    }

    /// The Finder can show a folder next to the one it is in. A file there is only a picture and a name, and what is selected in one column is open in the next.
    @Test func columnsAreCalledByWhatIsOpenInThem() throws {
        /// The one that is picked in the last column with a choice is the one that is selected.
        func column(_ x: Double, _ files: [String], picked: String = "", isLast: Bool = false) -> Part {
            let entries = files.enumerated().map { i, file in
                let y = 20 + 20 * Double(i), name = file.hasSuffix("/") ? String(file.dropLast()) : file
                // A name that can't be changed says nothing about the keyboard.
                let says: [String: Any] = ["AXValue": name, "AXFilename": name, "AXSelected": isLast && name == picked, "AXURL": "file:///Users/sam/" + file].merging(i > 0 ? ["AXFocused": false] : [:]) { $1 }
                return Part(role: "AXGroup", box: [x, y, 150, 20], says: name == picked ? ["isPicked": true] : [:], inside: [
                    Part(role: "AXImage", box: [x, y, 16, 16]), Part(role: "AXTextField", box: [x + 20, y, 100, 16], says: says)])
            }
            return Part(role: "AXScrollArea", box: [x, 0, 160, 600], says: ["isColumn": true], inside: [Part(role: "AXList", box: [x, 0, 160, 600], inside: entries)])
        }
        func rows(_ columns: [Part]) throws -> [Control] {
            let controls = try read([Part(role: "AXBrowser", box: [0, 0, 800, 600], inside: columns), Part(role: "AXButton", box: [700, 580, 60, 20], says: ["AXTitle": "Share"])]).controls
            #expect(controls.last?.name == "Share" && controls.last?.under == "")
            return controls.filter { $0.kind == .row }
        }
        let open = try rows([column(200, ["Letters/", "Trips/"], picked: "Trips"), column(360, ["Paris/", "Rome/"], picked: "Rome", isLast: true), column(520, ["Budget.txt", "Photos/"])])
        #expect(open.map(\.name) == ["Letters", "Trips", "Paris", "Rome", "Budget.txt", "Photos"] && open.map(\.under) == ["", "", "Trips", "Trips", "Rome", "Rome"])
        // Only the last one is selected. The others are the way there.
        #expect(open.allSatisfy { $0.part == .content } && Set(open.map(\.list)).count == 3)
        #expect(open.filter(\.isChosen).map(\.name) == ["Rome"] && open.filter { !$0.holds }.map(\.name) == ["Budget.txt"])
        let file = try rows([column(360, ["Paris/", "Rome/"], picked: "Rome"), column(520, ["Budget.txt", "Photos/"], picked: "Budget.txt", isLast: true)])
        #expect(file.map(\.under) == ["", "", "Rome", "Rome"] && file.filter(\.isChosen).map(\.name) == ["Budget.txt"])
        // Narrow and at the edge of the window it still is no sidebar.
        #expect(try rows([column(0, ["Budget.txt", "Photos/"])]).map(\.part) == [.content, .content])

        // A new name is typed on top of a column, and until it counts the entry is only a picture.
        let browser = Part(role: "AXBrowser", box: [0, 0, 800, 600], inside: [column(200, ["Rome/"], picked: "Rome", isLast: true), column(360, ["Budget.txt"])])
        for (x, isIts) in [(380.0, true), (560, false)] {
            let naming = try read([browser], apart: Part(role: "AXTextField", box: [x, 42, 87, 16], says: ["AXValue": "untitled folder"])), name = try #require(naming.controls.last { $0.kind == .field })
            #expect(name.isInPlace == isIts && name.under == (isIts ? "Rome" : "") && name.name == (isIts ? Eyes.nameInList : Eyes.namelessField) && naming.focus == name.id)
        }

        // Only what is in the column's own box can be seen. Of thousands, only those around it are asked at all.
        func long(_ count: Int, from top: Double) throws -> [Control] {
            var files = column(200, (0..<count).map { "\($0).txt" })
            func moved(_ part: Part) -> Part { Part(role: part.role, box: [part.box[0], part.box[1] + top] + part.box[2...], says: part.says, inside: part.inside.map(moved)) }
            let list = files.inside[0]
            files = Part(role: files.role, box: [200, 100, 160, 200], says: files.says, inside: [Part(role: list.role, box: [200, top, 160, 20 * Double(count) + 20], inside: list.inside.map(moved))])
            return try rows([files])
        }
        let some = try long(100, from: -500), many = try long(5000, from: -50000)
        #expect(some.count == 100 && some.filter(\.isSeen).map(\.name) == (29...38).map { "\($0).txt" })
        #expect(many.count == 300 && many.filter(\.isSeen).map(\.name) == (2504...2513).map { "\($0).txt" })
    }

    @Test func whatStandsAboveATableIsReadToo() throws {
        // The header can be a button itself, and the columns hold everything in the rows once more.
        let header = Part(role: "AXButton", box: [200, 40, 600, 20], says: ["isHeader": true, "AXTitle": "Sort by price"])
        let column = Part(role: "AXColumn", box: [200, 40, 600, 560], inside: [Part(role: "AXButton", box: [700, 300, 60, 20], says: ["AXTitle": "Resize"])])
        let table = Part(role: "AXTable", box: [200, 40, 600, 560], inside: [Part(role: "AXRow", box: [200, 60, 600, 20], inside: [text(60, "Lamp")]), column, header])
        #expect(try read([table]).controls.map(\.name) == ["Sort by price", "Lamp"])
    }

    private func page(_ inside: [Part]) throws -> [Control] { try read([Part(role: "AXWebArea", box: [0, 0, 800, 600], inside: inside)]).controls }
    private func link(_ y: Double, _ name: String, to place: String = "a", isWritten: Bool = true, x: Double = 220, _ inside: [Part] = []) -> Part {
        Part(role: "AXLink", box: [x, y, 200, 20], says: ["AXTitle": name, "AXURL": "https://example.com/\(place)"], inside: inside + (isWritten ? [text(y, name, x: x)] : [Part(role: "AXImage", box: [x, y, 60, 20], says: ["AXTitle": name])]))
    }
    private func list(_ lines: [[Part]]) -> Part { Part(role: "AXList", box: [200, 0, 600, 600], inside: lines.map { Part(role: "AXGroup", box: [200, $0[0].box[1], 600, 60], inside: $0) }) }

    @Test func aCardWithoutAHeadingHasItsFirstLine() throws {
        func card(_ y: Double, _ title: String, heading: String? = nil) -> Part {
            let head = heading.map { [Part(role: "AXHeading", box: [220, y, 200, 20], says: ["AXTitle": $0])] } ?? []
            return Part(role: "AXGroup", box: [200, y, 500, 140], inside: head + [
                text(y + 20, title), text(y + 40, "All features included"), text(y + 60, "$48"), text(y + 60, "/yr", x: 280),
                Part(role: "AXButton", box: [220, y + 90, 100, 22], says: ["AXTitle": "Dismiss"])])
        }
        let controls = try page([card(10, "Individual"), card(160, "Family"), card(310, "For groups", heading: "Team")])
        let names = Page(Screen(version: 1, controls: controls), apps: []).names
        #expect(controls.map { names[$0.id] } == ["Dismiss (Individual)", "Dismiss (Family)", "Dismiss (Team)"])
    }

    /// "What do you need?" looks something up, whatever it is called. A page says so itself. Where to and from when are things to fill in.
    @Test func aFieldInTheSearchPartOfAPageLooksThingsUp() throws {
        func field(_ y: Double, _ name: String, _ role: String = "AXTextField", kind: String = "") -> Part { Part(role: role, box: [200, y, 200, 20], says: ["AXTitle": name, "AXSubrole": kind, "AXFocused": false]) }
        func search(_ fields: Part...) -> Part { Part(role: "AXGroup", box: [200, 40, 400, 200], says: ["AXSubrole": "AXLandmarkSearch"], inside: fields) }
        for (parts, looksUp) in [([search(field(60, "What do you need?"))], [true]), ([field(60, "What do you need?")], [false]), ([field(60, "What do you need?", kind: "AXSearchField")], [true]),
                                 ([search(field(60, "Where to?"), field(100, "From when?"))], [false, false]), ([search(field(60, "What do you need?", "AXTextArea")), field(300, "Your email")], [true, false])] {
            let controls = try page(parts)
            #expect(controls.map(\.looksUp) == looksUp && controls.allSatisfy { $0.kind == .field && !$0.isText }, "\(controls)")
        }
    }

    @Test func onlyALinkToTheCurrentPageGetsTheShortWait() throws {
        let address = "https://page.test/plan", long = Wait(seconds: 3, forSomethingNew: true)
        for (url, expected) in [(address, Wait(seconds: 0.35)), (address + "#details", long), ("javascript:void(0)", long),
                                (address + "?year=1", Wait(seconds: 3, forSomethingNew: true, atMost: 15))] {
            let link = Part(role: "AXLink", box: [220, 60, 200, 20], says: ["AXTitle": "Overview", "AXURL": url])
            let screen = try read([Part(role: "AXWebArea", box: [0, 40, 800, 560], says: ["AXURL": address], inside: [link])])
            var brain = Brain()
            _ = brain.handle(.screen(screen, after: nil))
            _ = brain.handle(.typed("click overview"))
            let steps = brain.handle(.entered)
            let step = try #require(steps.compactMap { if case .perform(let step) = $0 { step } else { nil } }.first)
            let effects = brain.handle(.acted(step.id, .done))
            #expect(effects.contains(.settle(expected, after: step.id)), "\(url) \(effects)")
        }
    }

    /// A page can hold others, such as a map or an advertisement.
    @Test func theAddressIsThatOfThePageItself() throws {
        let inner = Part(role: "AXWebArea", box: [0, 300, 400, 200], says: ["AXURL": "https://ads.example.com/1"])
        let page = Part(role: "AXWebArea", box: [0, 40, 800, 560], says: ["AXURL": "https://www.example.com/tides?day=5"], inside: [link(60, "Tides"), Part(role: "AXGroup", box: [0, 300, 400, 200], inside: [inner])])
        #expect(try read([text(10, "Tides"), page]).address == "https://www.example.com/tides?day=5")
        #expect(try read([text(10, "Tides")]).address.isEmpty)
    }

    /// Tabs say more than the window, which is called like the one in front. A page with tabs of its own has nothing to do with that.
    @Test func otherTabsAndWindowsHaveNames() throws {
        func tab(_ x: Double, _ name: String) -> Part { Part(role: "AXRadioButton", box: [x, 0, 100, 30], says: ["AXSubrole": "AXTabButton", "AXTitle": name]) }
        func open(_ inside: [Part]) throws -> [String] {
            var recording = try record(inside)
            recording.elements[0].values["AXWindows"] = .list([.element(1)])
            return Eyes.others(in: Replay(recording)).map(\.title)
        }
        let inPage = Part(role: "AXWebArea", box: [0, 40, 800, 560], inside: [Part(role: "AXTabGroup", box: [0, 40, 800, 30], inside: [tab(0, "Overview"), tab(100, "Prices")])])
        let bar = Part(role: "AXGroup", box: [0, 0, 800, 40], inside: [Part(role: "AXTabGroup", box: [0, 0, 800, 30], inside: [tab(0, "Tide times"), tab(100, "Garden chairs"), Part(role: "AXButton", box: [200, 0, 30, 30], says: ["AXTitle": "New Tab"])])])
        #expect(try open([bar, inPage]) == ["Tide times", "Garden chairs"])
        #expect(try open([inPage]) == ["Trip"])
    }

    /// What a picture is called is nowhere to be seen.
    @Test func whatIsWrittenBeatsAPictureOfTheSameThing() throws {
        let picture = "A soldier looks at a monitor in a dark room", lines = [[link(10, picture, isWritten: false), link(20, "Starlink limited")], [link(110, "Aries", to: "b"), link(120, "Thumbnail for Aries", to: "b", isWritten: false)]]
        #expect(try page([list(lines)]).map(\.name) == ["Starlink limited", "Aries"])
        // A price or an address says less than the picture.
        #expect(try page([list([[link(10, "Red lamp", isWritten: false), link(20, "$12")], [link(110, "https://lamps.com", to: "b"), link(120, "Blue lamp", to: "b", isWritten: false)]])]).map(\.name) == ["Red lamp", "Blue lamp"])
        // Two written ones: the title is longer than the address, and both stay when they lead to different places.
        #expect(try page([list([[link(10, "lamps"), link(20, "All about lamps")], [link(110, "Shop", to: "b"), link(120, "Prices", to: "c")]])]).map(\.name) == ["All about lamps", "Shop", "Prices"])
    }

    @Test func theTitlesOnAPageBelongTogether() throws {
        func heading(_ y: Double, _ style: String, _ inside: [Part]) -> Part { Part(role: "AXHeading", box: [220, y, 400, 20], says: ["AXDOMClassList": [style, "x\(y)"], "AXTitle": inside[0].says["AXTitle"] ?? inside[0].says["AXValue"] ?? ""], inside: inside) }
        // A heading can be in the link, or the link in the heading.
        let long = "Harbor opens again after the storm, and the ferries go twice a day from now on until spring"
        let controls = try page([heading(10, "title", [link(10, "Harbor")]), heading(40, "title", [link(40, "Ferry")]), heading(70, "film", [link(70, "Storm")]), link(100, long, [heading(100, "title", [text(100, "Harbor opens again")])]), link(140, "Imprint")])
        #expect(controls.map(\.name) == ["Harbor", "Ferry", "Storm", "Harbor opens again", "Imprint"])
        let lists = controls.map(\.list)
        #expect(lists[0] < 0 && lists[1] == lists[0] && lists[3] == lists[0] && lists[2] < 0 && lists[2] != lists[0] && lists[4] == 0)
        // Without headings it is the first link with a word in every line.
        let lines = try page([list([[link(10, "1.", to: "a"), link(10, "Harbor", to: "b", x: 300), link(30, "Mia", to: "c")], [link(110, "Ferry", to: "d"), link(130, "Sam", to: "e")]])])
        #expect(lines.map { $0.list != 0 } == [false, true, false, true, false])
        #expect(lines[1].list == lines[3].list && lines[1].list > 0)
    }

    /// Some pages have forty boxes in each other, and every one of them needs room while it is read.
    @Test func aPageCanBeVeryDeep() throws {
        #expect(try page([(0..<70).reduce(link(10, "Harbor")) { inside, _ in Part(role: "AXGroup", box: [0, 0, 800, 600], inside: [inside]) }]).map(\.name) == ["Harbor"])
    }

    /// Some apps get it wrong what is inside of what. A menu that held itself was a crash, and a group that did took all the time there is.
    @Test func whatHoldsItselfIsReadOnce() throws {
        for role in ["AXGroup", "AXMenu", "AXList"] {
            // The window holds the first of three. Each of those holds all three, and a button.
            let all = (2...4).map { ["e": $0] }, place: [String: Any] = ["AXPosition": ["p": [0, 0]], "AXSize": ["s": [800, 600]]]
            let parts = [["AXRole": "AXApplication", "AXFocusedWindow": ["e": 1]], ["AXRole": "AXWindow", "AXChildren": [["e": 2]]]] + (0..<3).map { ["AXRole": role, "AXChildren": all + [["e": 5 + $0]]] }
                + (0..<3).map { ["AXRole": "AXButton", "AXTitle": "Button \($0)"] }
            let elements = parts.map { ["values": $0.merging(place) { a, _ in a }, "actions": []] }, start = ContinuousClock.now
            let screen = Eyes.read(Replay(try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: ["app": "", "bundle": "", "elements": elements]))))
            #expect(Set(screen.controls.filter { $0.kind == .button }.map(\.name)) == ["Button 0", "Button 1", "Button 2"] && .now - start < .seconds(1), "\(role)")
        }
    }

    /// An app without a window in front still has those that are in the Dock, and nobody can see what is in them.
    @Test func aWindowInTheDockIsNotRead() throws {
        func read(isInDock: [Bool]) throws -> [String] {
            let windows = isInDock.enumerated().map { i, isIn in ["AXRole": "AXWindow", "AXMinimized": isIn, "AXChildren": [["e": 1 + isInDock.count + i]]] as [String: Any] }
            let buttons = isInDock.indices.map { ["AXRole": "AXButton", "AXTitle": "Button \($0)"] as [String: Any] }
            let parts = [["AXRole": "AXApplication", "AXWindows": isInDock.indices.map { ["e": 1 + $0] }]] + windows + buttons
            let elements = parts.map { ["values": $0.merging(["AXPosition": ["p": [0, 0]], "AXSize": ["s": [80, 60]]]) { a, _ in a }, "actions": []] }
            return Eyes.read(Replay(try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: ["app": "", "bundle": "", "elements": elements])))).controls.map(\.name)
        }
        #expect(try read(isInDock: [false, false]) == ["Button 0"] && read(isInDock: [true, false]) == ["Button 1"] && read(isInDock: [true, true]) == [])
    }

    /// LibreOffice hands over every paragraph by itself, and only says which one has the keyboard while the app has it.
    @Test func aDocumentInPartsStillKnowsWhereItsCursorIs() throws {
        func document(_ cursors: [ClosedRange<Double>?], focused: Int? = nil, beside: [Part] = [], apart: Part? = nil) throws -> Screen {
            let lines = zip(["Harbor walk", "Bring a jacket", "Last ferry: 9:40"], cursors).enumerated().map { i, line in
                Part(role: "AXTextArea", box: [220, 60 + 20 * Double(i), 400, 18], says: ["AXValue": line.0, "AXSelectedText": "", "AXFocused": focused == i,
                                                                                          "AXSelectedTextRange": ["r": line.1.map { [$0.lowerBound, $0.upperBound - $0.lowerBound] } ?? [Double(Int.max), 0]]])
            }
            return try read([Part(role: "AXGroup", box: [200, 40, 600, 200], inside: lines)] + beside, apart: apart)
        }
        let there = try document([nil, 6...6, nil], focused: 1), away = try document([nil, 6...6, nil]), all = try document([0...11, 0...14, 0...16])
        #expect(there.text == "Harbor walk\nBring a jacket\nLast ferry: 9:40" && there.cursor == 18..<18 && there.focus != nil)
        #expect(away.focus == there.focus && away.cursor == there.cursor && away.controls.filter { $0.kind == .field }.count == 1)
        #expect(all.cursor == 0..<43)
        #expect(try document([nil, 6...14, 0...4]).cursor == 18..<31)
        // A box that has just closed may still be named as what has the keyboard.
        let closed = try document([nil, 6...6, nil], apart: Part(role: "", box: []))
        #expect(closed.focus == there.focus && closed.cursor == there.cursor && !closed.isFocusElsewhere)
        // Nobody can say where the cursor is when all of them claim to have it, or none does.
        #expect(try document([0...0, 0...0, 0...0]).cursor == nil && document([nil, nil, nil]).cursor == nil)
        // A document with one line is one text like any other. In a window without a second one, typing can only go there. On a page nothing may have the keyboard.
        let line = Part(role: "AXTextArea", box: [220, 60, 400, 40], says: ["AXTitle": "Letter", "AXValue": "Hi", "AXFocused": false, "AXSelectedTextRange": ["r": [2, 0]]])
        let single = try read([line]), page = try read([Part(role: "AXWebArea", box: [0, 0, 800, 600], inside: [line])])
        #expect(single.focus == single.controls[0].id && single.cursor == 2..<2 && page.controls.count == 1 && page.focus == nil)
        // Beside another text, only the one with the cursor can be meant.
        let note = Part(role: "AXGroup", box: [200, 280, 600, 200], inside: [Part(role: "AXTextArea", box: [220, 300, 400, 40], says: ["AXTitle": "Note", "AXValue": "Hi", "AXFocused": false, "AXSelectedTextRange": ["r": [0, 0]]])])
        #expect(try document([nil, 6...6, nil], beside: [note]).focus == there.focus && document([nil, nil, nil], beside: [note]).focus == nil)
    }

    /// Some of these were enough to crash.
    @Test func anAppCanAnswerAnyNumber() throws {
        func value(_ says: [String: Any]) throws -> [String] { try read([Part(role: "AXSlider", box: [20, 20, 200, 20], says: says.merging(["AXTitle": "Volume"]) { a, _ in a })]).controls.map(\.value) }
        #expect(try value(["AXValue": 40]) == ["40"] && value(["AXValue": 1e30]) == [""] && value(["AXValue": "nan"]) == [""] && value(["AXValue": 1e30, "AXMaxValue": 1]) == [""])
        // A place like this is no place. It isn't in the middle of the window either.
        for number in [Double.infinity, -.infinity, .nan, 1e300] {
            var place = CGPoint(x: number, y: 20), size = CGSize(width: 80, height: 20)
            #expect(AX.frame(AXValueCreate(.cgPoint, &place), AXValueCreate(.cgSize, &size)) == .zero)
        }
        #expect(try read([Part(role: "AXButton", box: [-1e300, -1e300, 2e300, 2e300], says: ["AXTitle": "Send"])]).controls.filter(\.isSeen).isEmpty)
        // The cursor behind the end of a text, and a selection that goes on forever.
        #expect(Reader.cursor(in: ["Hi", "there"], [2..<2, nil]) == 2..<2 && Reader.cursor(in: ["Hi", "there"], [90..<90, 0..<0]) == nil && Reader.cursor(in: ["Hi"], [1..<3]) == nil)
        var recording = try JSONDecoder().decode(Recording.self, from: Data(#"{"app":"","bundle":"","elements":[{"values":{},"actions":[]}]}"#.utf8))
        for (range, cursor) in [(Recording.Value.range(1, 2), 1..<3), (.range(1, .max), nil), (.range(.max, 0), nil), (.range(-1, 0), nil), (.range(1, -1), nil)] as [(Recording.Value, Range<Int>?)] {
            recording.elements[0].values["AXSelectedTextRange"] = range
            let replay = Replay(recording)
            AX.replay = replay
            #expect(AX.cursor(in: replay.element(0)) == cursor)
        }
        AX.replay = nil
    }

    /// In LibreOffice the box for a size has a text in it, and that one gets the keyboard.
    @Test func theTextInABoxHasTheKeyboardForAllOfIt() throws {
        func size(_ says: [String: Any]) -> Part {
            let inside = Part(role: "AXTextArea", box: [300, 10, 40, 20], says: ["AXValue": "24 pt", "AXSelectedText": "24"].merging(says) { a, _ in a })
            return Part(role: "AXComboBox", box: [300, 10, 60, 20], says: ["AXDescription": "Font Size", "AXValue": "24 pt", "AXFocused": false], inside: [inside])
        }
        let bar = { (says: [String: Any]) in Part(role: "AXToolbar", box: [200, 0, 600, 40], inside: [size(says)]) }
        let screen = try read([bar(["AXFocused": true])]), box = try #require(screen.controls.first)
        #expect(screen.controls.count == 1 && box.name == "Font Size" && screen.focus == box.id && !screen.isFocusElsewhere)
        #expect(try read([bar(["AXFocused": false])]).focus == nil)
    }

    /// Where somebody has been is nobody's business, and the tabs show in the window. What clears the history is a command like any other.
    @Test func pagesInTheMenusOfABrowserAreLeftOut() throws {
        func entry(_ name: String, _ kind: String, _ inside: [Part] = []) -> Part {
            Part(role: "AXMenuItem", box: [0, 0, 0, 0], says: ["AXTitle": name, "AXIdentifier": kind], inside: inside.isEmpty ? [] : [Part(role: "AXMenu", box: [0, 0, 0, 0], inside: inside)])
        }
        let entries = [entry("Back", "commandDispatch:"), entry("Show Full History", "commandDispatch:"), entry("3 Tabs", "openHistoryMenuItem:", [entry("Fernwork", "openHistoryMenuItem:")]), entry("Tides", "openHistoryMenuItem:"),
                       entry("Clear History", "_clearHistoryAndKeepWebsiteDataFromMenu:"), entry("Larkspur", "_takeLocationFromHistoryEntry:"), entry("Your orders", "activateTab:"), entry("Mute Site", "")]
        let menus = Part(role: "AXMenuBar", box: [0, 0, 0, 0], inside: ["Apple", "History"].map { Part(role: "AXMenuBarItem", box: [0, 0, 0, 0], says: ["AXTitle": $0], inside: [Part(role: "AXMenu", box: [0, 0, 0, 0], inside: entries)]) })
        let screen = Eyes.read(Replay(try record([Part(role: "AXButton", box: [20, 20, 80, 20], says: ["AXTitle": "Send"])], menus: menus)))
        #expect(screen.commands.map(\.name) == ["Back", "Show Full History", "Clear History", "Mute Site"], "\(screen.commands.map(\.name))")
    }

    /// There is only one thing in a search field, also when it is made of a whole text area. A message on the same page is a text.
    @Test func aSearchFieldIsNoText() throws {
        let fields = try page(["Search", "Search or ask", "Write a message", "What to search for"].enumerated().map { i, name in Part(role: "AXTextArea", box: [220, 60 + 80 * Double(i), 400, 40], says: ["AXDescription": name, "AXValue": "tides", "AXFocused": false]) })
        #expect(fields.map(\.isText) == [false, false, true, true], "\(fields.map(\.name))")
    }

    /// Every question that a frozen app leaves unanswered takes a second, and nobody else gets to ask anything until then.
    @Test func anAppThatFreezesIsLeftAlone() async throws {
        let menus = Part(role: "AXMenuBar", box: [0, 0, 0, 0], inside: ["Apple", "File", "Edit", "View"].map { menu in
            Part(role: "AXMenuBarItem", box: [0, 0, 0, 0], says: ["AXTitle": menu], inside: [Part(role: "AXMenu", box: [0, 0, 0, 0], inside: (1...5).map { Part(role: "AXMenuItem", box: [0, 0, 0, 0], says: ["AXTitle": "\(menu) \($0)"]) })])
        })
        let list = Part(role: "AXOutline", box: [200, 40, 600, 560], says: ["AXDescription": "list view"], inside: (0..<10).map { row(60 + 20 * Double($0), 0, [text(60 + 20 * Double($0), "Trip \($0)")]) })
        let replay = Replay(try record([list, Part(role: "AXButton", box: [20, 20, 80, 20], says: ["AXTitle": "Send"])], menus: menus))
        let whole = Eyes.read(replay), questions = replay.left.withLock { .max - $0 }
        #expect(whole.controls.count == 11 && whole.commands.count == 15 && questions > 60)
        for left in 0..<questions {
            replay.left.withLock { $0 = left }
            _ = Eyes.read(replay)
            #expect(replay.left.withLock { $0 } >= -2, "\(left)")
        }

        // What was read before still stands, and that goes for the menus too. They are read one at a time, with the window in between.
        AX.replay = replay
        defer { AX.replay = nil }
        replay.left.withLock { $0 = .max }
        let eyes = Eyes(pid: AX.pid(replay.element(0))), first = await eyes.look()
        #expect(first.controls.count == 11 && first.commands.count == 15)
        for left in 0..<3 * questions {
            AX.replay = replay  // As if a second had passed.
            replay.left.withLock { $0 = left }
            eyes.rereadCommands()
            for _ in 0..<4 {
                let now = await eyes.look()
                #expect(now.controls == first.controls && now.commands == first.commands, "\(left)")
            }
        }
        // As soon as it answers again it is read again.
        replay.left.withLock { $0 = questions }
        _ = await eyes.look()
        #expect(replay.left.withLock { $0 } < questions / 2)

        // Nobody looks at anything once the person has closed the app, whatever was still on its way.
        eyes.rereadCommands()
        eyes.stop()
        let last = replay.left.withLock { $0 }
        try await Task.sleep(for: .milliseconds(30))
        #expect(replay.left.withLock { $0 } == last)
    }

    /// Somebody asks for something while the app is busy for a moment. Nothing has been read yet, and nothing tells when it answers again.
    @Test func anAppThatWasBusyIsReadAsSoonAsItAnswers() async throws {
        let replay = Replay(try record([Part(role: "AXButton", box: [20, 20, 80, 20], says: ["AXTitle": "Send"])]))
        AX.replay = replay
        defer { AX.replay = nil }
        replay.left.withLock { $0 = 0 }
        let eyes = Eyes(pid: AX.pid(replay.element(0))), start = ContinuousClock.now
        eyes.watch { _ in }
        try await Task.sleep(for: .milliseconds(200))
        #expect(eyes.latest?.controls.isEmpty == true)
        replay.left.withLock { $0 = .max }
        while eyes.latest?.controls.isEmpty ?? true, .now - start < .seconds(5) { try await Task.sleep(for: .milliseconds(50)) }
        eyes.stop()
        #expect(eyes.latest?.controls.map(\.name) == ["Send"])
    }

    /// Every question is a trip to the other app, and those are what a reading takes its time for.
    @Test func nothingIsAskedTwice() throws {
        let rows = (0..<20).map { i in row(60 + 20 * Double(i), 0, [Part(role: "AXCell", box: [200, 60 + 20 * Double(i), 600, 20], inside: [text(60 + 20 * Double(i), "Trip \(i)"), text(60 + 20 * Double(i), "Today at 6:15 PM", x: 400)])]) }
        let replay = Replay(try record([Part(role: "AXOutline", box: [200, 40, 600, 560], says: ["AXDescription": "list view"], inside: rows)]))
        #expect(Eyes.read(replay).controls.count == 20)
        // It was 329 while the texts in a row were asked once for its name and once for themselves.
        #expect(replay.left.withLock { .max - $0 } < 220)
        // Pages are full of groups with nothing in them. There is no name for those, so nobody needs to know whether they can be pressed.
        func questions(_ groups: Int) throws -> Int {
            let replay = Replay(try record((0..<groups).map { Part(role: "AXGroup", box: [200 + 10 * Double($0), 40, 8, 8]) }))
            _ = Eyes.read(replay)
            return replay.left.withLock { .max - $0 }
        }
        #expect(try questions(20) == questions(10) + 10)
    }

    /// A page in Safari has a process of its own. When only that one hangs, two questions take all the time there is, and half of the page is no page.
    @Test func halfAWebPageIsNoReading() async throws {
        let inside = ["Book", "Cancel", "Help"].enumerated().map { i, name in Part(role: "AXButton", box: [20, 60 + 30 * Double(i), 200, 20], says: ["AXTitle": name], actions: ["AXPress"]) }
        let replay = Replay(try record([Part(role: "AXButton", box: [20, 10, 80, 20], says: ["AXTitle": "Reload"]), Part(role: "AXWebArea", box: [0, 40, 800, 560], says: ["AXTitle": "Lakes"], inside: inside)]))
        AX.replay = replay
        defer { AX.replay = nil }
        replay.page.withLock { $0 = 3 }
        let eyes = Eyes(pid: AX.pid(replay.element(0))), first = await eyes.look()
        #expect(first.controls.map(\.name) == ["Reload", "Book", "Cancel", "Help"])
        replay.wait.withLock { $0 = 1 }
        // It hangs at a question that isn't the first one about something.
        replay.left.withLock { $0 = 1 }
        let now = await eyes.look()
        #expect(now.controls == first.controls && now.version == first.version)
    }

    @Test func thereIsAsMuchRoomToReadAnAppThatRuns() async {
        let loop = Loop()
        #expect(await withCheckedContinuation { answer in loop.run { answer.resume(returning: pthread_get_stacksize_np(pthread_self())) } } >= 4 << 20)
    }

    /// Shops say where a long word may break, some apps say which way each name runs, and icon fonts draw pictures with letters.
    @Test func namesHaveNothingInThemThatNobodySees() {
        #expect(AX.line("Ver\u{AD}öffent\u{AD}lichen") == "Veröffentlichen")
        #expect(AX.line("\u{202A}Play\u{202C}") == "Play" && AX.line("\u{2067}שליחה\u{2069}") == "שליחה")
        #expect(AX.line("\u{F8FF} Send\n  to\u{A0}Theo\u{200B}") == "Send to Theo" && AX.line("\u{FFFC}\u{AD}") == nil)
    }

    @Test func aTerminalSaysThatItRunsWhatIsWritten() {
        #expect(Eyes.isShell(URL(filePath: "/System/Applications/Utilities/Terminal.app")))
        for app in ["TextEdit", "Notes", "Utilities/Script Editor", "Nothing"] { #expect(!Eyes.isShell(URL(filePath: "/System/Applications/\(app).app")), "\(app)") }
    }

    /// What didn't work is done once more with the mouse, and what did work must not be.
    @Test func onlyARealNoMeansThatNothingHappened() {
        for answer in [AXError.success, .cannotComplete, .attributeUnsupported] { #expect(AX.didWork(answer)) }
        for answer in [AXError.actionUnsupported, .failure, .invalidUIElement] { #expect(!AX.didWork(answer)) }
    }
}
