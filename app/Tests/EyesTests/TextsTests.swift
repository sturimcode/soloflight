import ApplicationServices
import Core
import Foundation
import Testing
@testable import Eyes

/// Only one recording can answer at a time, so these wait for the other tests of the reader.
extension ReaderTests {
    /// What a window says, read from small ones that are written out here.
    @Suite struct TextsTests {
        private struct Part { var role: String, box: [Double], says: [String: Any] = [:], inside: [Part] = [], does: [String] = [] }

        private func text(_ words: String, _ x: Double, _ y: Double, _ width: Double? = nil, high: Double = 16, _ says: [String: Any] = [:]) -> Part {
            Part(role: "AXStaticText", box: [x, y, width ?? Double(words.count) * 7, high], says: says.merging(["AXValue": words]) { a, _ in a })
        }
        private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, named name: String = "", role: String = "AXGroup", is kind: String = "", _ inside: [Part] = []) -> Part {
            Part(role: role, box: [x, y, width, height], says: [("AXSubrole", kind), ("AXDescription", name)].filter { !$0.1.isEmpty }.reduce(into: [:]) { $0[$1.0] = $1.1 }, inside: inside)
        }
        private func link(_ words: String, _ x: Double, _ y: Double, high: Double = 16) -> Part {
            Part(role: "AXLink", box: [x, y, Double(words.count) * 7, high], says: ["AXTitle": words], inside: [text(words, x, y, high: high)])
        }
        private func heading(_ words: String, _ y: Double, high: Double = 24) -> Part { Part(role: "AXHeading", box: [100, y, 600, high], says: ["AXTitle": words], inside: [text(words, 100, y, high: high)]) }
        private func control(_ role: String, _ x: Double, _ y: Double, _ says: [String: Any]) -> Part { Part(role: role, box: [x, y, 80, 20], says: ["AXFocused": false].merging(says) { _, b in b }) }
        private func page(_ inside: [Part]) -> Part { Part(role: "AXWebArea", box: [0, 80, 800, 520], says: ["AXTitle": "Harbor Cafe"], inside: inside) }

        /// `behind` is the window of the app when the one in front is only a small one.
        private func record(_ inside: [Part], behind: [Part]? = nil) throws -> Replay {
            var elements: [[String: Any]] = [[:]]
            func add(_ part: Part) -> Int {
                let number = elements.count
                elements.append([:])
                let children = part.inside.map { ["e": add($0)] }
                let own: [String: Any] = ["AXRole": part.role, "AXPosition": ["p": Array(part.box.prefix(2))], "AXSize": ["s": Array(part.box.suffix(2))], "AXChildren": children]
                elements[number] = ["values": part.says.merging(own) { a, _ in a }, "actions": part.does]
                return number
            }
            let front = add(Part(role: "AXWindow", box: [0, 0, 800, 600], says: ["AXTitle": "Trip"], inside: inside)), main = behind.map { add(Part(role: "AXWindow", box: [0, 0, 800, 600], says: ["AXTitle": "Lakes"], inside: $0)) }
            elements[0] = ["values": ["AXRole": "AXApplication", "AXFocusedWindow": ["e": front], "AXMainWindow": ["e": main ?? front]], "actions": []]
            return Replay(try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: ["app": "Cafe", "bundle": "", "elements": elements])))
        }
        private func window(_ inside: [Part], behind: [Part]? = nil) throws -> WindowText { try #require(Eyes.text(try record(inside, behind: behind))) }
        private func read(_ inside: [Part]) throws -> [String] { try window(inside).lines.map(\.words) }

        /// In apps made for iPhones an empty field has no value, and that isn't the same as one that keeps to itself what is in it: only of an empty one is it known that nothing has arrived.
        @Test func anEmptyFieldIsKnownToBeEmpty() throws {
            func holds(_ says: [String: Any], tappable: Bool = true) throws -> String? {
                var part = control("AXTextField", 100, 150, says)
                part.does = tappable ? ["AXPress"] : []
                let replay = try record([part])
                let field = try #require(replay.recording.elements.firstIndex { $0.values["AXRole"] == .text("AXTextField") })
                AX.replay = replay
                defer { AX.replay = nil }
                return AX.text(in: replay.element(field))
            }
            #expect(try holds(["AXNumberOfCharacters": 0]) == "" && holds(["AXValue": ""]) == "" && holds(["AXValue": "Hi Nora", "AXNumberOfCharacters": 7]) == "Hi Nora")
            #expect(try holds([:]) == nil && holds(["AXNumberOfCharacters": 7]) == nil)
            // Elsewhere, what doesn't say what it holds can say "0 letters" all the time.
            #expect(try holds(["AXNumberOfCharacters": 0], tappable: false) == nil && holds(["AXValue": ""], tappable: false) == "")
        }

        // MARK: pages

        /// "What does this mean?" with a sentence selected. A browser knows it by two marks in the page.
        @Test func whatIsSelectedOnAPage() throws {
            func selected(_ says: [String: Any], frame: [String: Any] = [:]) throws -> String? {
                var page = page([text("Bring a warm jacket.", 100, 150), Part(role: "AXWebArea", box: [100, 200, 300, 100], says: frame, inside: [text("Boats", 110, 210)])])
                page.says.merge(says) { _, new in new }
                return try window([page]).selected
            }
            func marks(_ words: String) -> [String: Any] { ["AXSelectedTextMarkerRange": "marks", "AXStringForTextMarkerRange": words] }
            #expect(try selected(marks("a warm jacket")) == "a warm jacket" && selected([:], frame: marks("Boats")) == "Boats")
            // The cursor stands somewhere, but nothing is selected.
            #expect(try selected(marks("")) == nil && selected(marks("\n")) == nil && selected([:]) == nil)
        }

        /// A field far down in a page is still one of the page, and not the address bar.
        @Test func aFieldFarDownInAPageIsInThePage() throws {
            func isInPage(under top: String, levels: Int) throws -> Bool {
                let roles = ["AXWindow", top] + [String](repeating: "AXGroup", count: levels) + ["AXTextField"]
                let elements = roles.enumerated().map { i, role in
                    var values: [String: Any] = ["AXRole": role]
                    if i > 0 { values["AXParent"] = ["e": i - 1] }
                    return ["values": values, "actions": []] as [String: Any]
                }
                let replay = Replay(try JSONDecoder().decode(Recording.self, from: JSONSerialization.data(withJSONObject: ["app": "Cafe", "bundle": "", "elements": elements])))
                return Loop.once {
                    AX.replay = replay
                    defer { AX.replay = nil }
                    return AX.isInPage(replay.element(roles.count - 1))
                }
            }
            #expect(try isInPage(under: "AXWebArea", levels: 3) && isInPage(under: "AXWebArea", levels: 60) && !isInPage(under: "AXToolbar", levels: 3))
        }

        /// The menu of a page says nothing about it. What stands around the text comes after it, and the foot comes last.
        @Test func aPageBeginsWithItsMainText() throws {
            let menu = box(0, 80, 800, 30, is: "AXLandmarkNavigation", ["Home", "Menu", "Jobs"].enumerated().map { link($1, 100 + 100 * Double($0), 90) })
            let main = box(100, 120, 500, 400, is: "AXLandmarkMain", [
                heading("Harbor Cafe", 120),
                box(100, 150, 500, 16, [text("We open at six. The ", 100, 150), link("menu", 240, 150), text(" changes every day", 268, 150), text(", and dogs are welcome.", 394, 150)]),
                box(100, 170, 500, 60, role: "AXList", is: "AXContentList", ["Take bus 12.", "Walk along the pier."].enumerated().map { i, words in
                    box(100, 170 + 20 * Double(i), 500, 20, [Part(role: "AXListMarker", box: [100, 170 + 20 * Double(i), 14, 16], says: ["AXValue": "\(i + 1). "]), text(words, 120, 170 + 20 * Double(i))])
                }),
                box(100, 240, 500, 60, role: "AXTable", [["Day", "Hours"], ["Friday", "6:30 AM to 7 PM"], ["Sunday", "closed"]].enumerated().map { i, cells in
                    box(100, 240 + 20 * Double(i), 500, 20, role: "AXRow", cells.enumerated().map { box(100 + 200 * Double($0), 240 + 20 * Double(i), 200, 20, role: "AXCell", [text($1, 105 + 200 * Double($0), 242 + 20 * Double(i))]) })
                }),
            ])
            let foot = box(0, 560, 800, 30, is: "AXLandmarkContentInfo", [text("Harbor Cafe, 12 Pier Road", 100, 570)]), beside = box(620, 120, 160, 100, [text("Nora sings on Friday", 620, 130)])
            let all = try window([page([menu, foot, beside, main])])
            #expect(all.lines.map(\.words) == ["Harbor Cafe", "We open at six. The menu changes every day, and dogs are welcome.", "1. Take bus 12.", "2. Walk along the pier.", "Day | Hours", "Friday | 6:30 AM to 7 PM", "Sunday | closed",
                                               "Nora sings on Friday", "Harbor Cafe, 12 Pier Road"])
            #expect(all.main == 7 && all.lines[0].isHeading && !all.lines[1].isHeading && !all.isPartial && (all.app, all.title) == ("Cafe", "Harbor Cafe"))

            // Many pages don't say where their text is. Then a long menu ends where something begins that leads nowhere.
            let links = ["Home", "Menu", "Jobs", "Shop", "Press", "Contact"].enumerated().map { link($1, 100, 90 + 20 * Double($0)) }
            let plain = try window([page(links.map { box($0.box[0], $0.box[1], 100, 20, [$0]) } + [heading("Harbor Cafe", 300)])])
            #expect(plain.lines.map(\.words) == ["Harbor Cafe", "Home", "Menu", "Jobs", "Shop", "Press", "Contact"] && plain.main == 1)
        }

        /// Chrome presses everything flat that is further down or in a list that scrolls. Pages do that to what they hide as well, but not at the edge.
        @Test func whatIsOutOfSightCountsAndWhatIsHiddenDoesNot() throws {
            let below = box(100, 600, 500, 0, [text("The ferry leaves", 100, 600, 480, high: 0), text(" at nine from the ", 100, 600, 400, high: 0), link("long pier", 300, 600, high: 0), text(", and nobody", 100, 600, 80, high: 0),
                                               text(" waits.", 180, 600, 50, high: 0)])
            let list = box(100, 200, 300, 200, [box(100, 200, 300, 100, [text("Nora is here", 100, 210)]), box(100, 400, 300, 0, [text("Theo comes later", 100, 400, high: 0)])])
            let hidden = [box(100, 150, 300, 0, [text("Cookies are fine", 100, 150, high: 0)]), box(300, 130, 1, 1, [text("Opens in a new tab", 300, 130, 1, high: 1)]), box(300, 130, 1, 1, [text("For screen readers", 300, 130)]),
                          box(800, 80, 0, 520, [text("Sign out", 800, 200, 0)]), text("Far away", -5000, 100)]
            let all = try window([page([heading("Lakes", 100)] + hidden + [list, below])])
            #expect(all.lines.map(\.words) == ["Lakes", "Nora is here", "Theo comes later", "The ferry leaves at nine from the long pier, and nobody waits."] && all.lines.map(\.isSeen) == [true, true, false, false])
        }

        @Test func piecesOfASentenceStayTogether() throws {
            // The quotes, the dash and the brackets stand right beside a link.
            let line = [text("Nora calls it \"", 100, 100), link("the wall", 205, 100), text("\" (or ", 261, 100), link("mole", 303, 100), text(")\u{2014}", 331, 100), link("Theo", 345, 100), text("'s idea", 373, 100)]
            // Only a wide gap keeps two things apart. A long text beside another one has a line of its own.
            let long = String(repeating: "The ferry is late. ", count: 6), beside = [box(100, 200, 70, 16, [text("2 hrs ago", 100, 200, 60)]), box(200, 200, 90, 16, [text("Harbor", 200, 200)])]
            #expect(try read([page([box(100, 100, 600, 16, line), box(100, 200, 300, 16, beside), box(100, 300, 90, 16, [text("A picture", 100, 300)]), box(300, 300, 400, 60, [text(long, 300, 300, 400, high: 60)])])])
                == ["Nora calls it \"the wall\" (or mole)\u{2014}Theo's idea", "2 hrs ago | Harbor", "A picture", long.trimmingCharacters(in: .whitespaces)])
            // A line break ends the line, and a price or a unit goes on.
            #expect(try read([page([box(100, 100, 600, 60, [text("Pier Road 12", 100, 100), text("\n", 184, 100, 0), text("Oslo", 100, 120), text("\n", 128, 120, 0), text("54.2", 100, 140), text("%", 128, 140)])])]) == ["Pier Road 12", "Oslo", "54.2%"])
            // Safari leaves out the space where a line ends for want of room.
            let wrapped = [text("Nora and Theo went to the old harbor to look at", 100, 100, 390), link("the lighthouse", 100, 120), text("and the museum.", 200, 120)]
            #expect(try read([page([box(100, 100, 400, 40, wrapped)])]) == ["Nora and Theo went to the old harbor to look at the lighthouse and the museum."])
            #expect(try read([page([box(100, 100, 400, 40, [text("Nora", 100, 100), text("Theo", 100, 120)])])]) == ["Nora", "Theo"])
        }

        /// The mark of a footnote isn't part of the sentence, and ten to the sixth isn't 106.
        @Test func smallLettersAboveALine() throws {
            func small(_ inside: [Part], _ kind: String = "AXSuperscriptStyleGroup") -> Part { box(inside[0].box[0], inside[0].box[1], 7, 10, is: kind, inside) }
            let line = [text("The lake has 10", 100, 100), small([text("6", 205, 95)]), text(" m", 212, 100), small([text("3", 226, 95)]), small([link("[1]", 233, 95)]), text(" of H", 254, 100), small([text("2", 289, 105)], "AXSubscriptStyleGroup"),
                        text("O", 296, 100), small([text("[", 303, 95), link("citation needed", 310, 95), text("]", 415, 95)]), text(" since the 1", 422, 100), small([text("st", 506, 95)]), text(" of May.", 520, 100)]
            #expect(try read([page([box(100, 90, 600, 30, line)])]) == ["The lake has 10^6 m3 of H2O since the 1st of May."])
        }

        @Test func nothingIsSaidTwice() throws {
            let card = Part(role: "AXLink", box: [100, 100, 300, 60], says: ["AXTitle": "Old harbor A guide"], inside: [heading("Old harbor", 100), box(100, 130, 200, 16, [text("A guide", 100, 130)])])
            let named = [text("Dogs are welcome", 130, 200), Part(role: "AXCheckBox", box: [100, 200, 16, 16], says: ["AXTitle": "Dogs are welcome", "AXValue": 1])]
            // The real check box behind one that is painted can be tiny.
            let painted = box(100, 230, 300, 20, [Part(role: "AXCheckBox", box: [100, 230, 1, 1], says: ["AXTitle": "Near the water", "AXValue": 0]), text("Near the water", 130, 230)])
            #expect(try read([page([card, box(100, 200, 300, 20, named), painted])]) == ["Old harbor", "A guide", "Dogs are welcome: on", "Near the water: off"])
            // A short number is spelled out where it is called something longer, and the name of a picture is nowhere to be seen.
            let views = [box(100, 100, 30, 16, named: "5.3 million views", [text("5.3M", 100, 100)]), Part(role: "AXButton", box: [100, 130, 60, 20], says: ["AXTitle": "like this together with 111,072 others"], inside: [box(100, 130, 20, 20, named: "thumb", role: "AXImage"), text("111K", 125, 132)])]
            #expect(try read([page([box(100, 90, 300, 60, views)])]) == ["5.3 million views", "like this together with 111,072 others"])
        }

        // MARK: messages

        /// Who wrote a message is often only in the name of the box around it.
        @Test func messagesSayWhoWroteThem() throws {
            let long = String(repeating: "We could take the early ferry and walk back. ", count: 6)
            func message(_ words: String, _ y: Double, by name: String) -> Part { box(300, y, 400, 40, named: "\(name), \(words), 9:41 AM", [text(words, 310, y + 5, 380, high: 30)]) }
            #expect(try read([message("I can't on Saturday.", 100, by: "Nora"), message(long, 200, by: "Theo")]) == ["Nora, I can't on Saturday., 9:41 AM", "Theo, \(long.trimmingCharacters(in: .whitespaces)) , 9:41 AM"])
            // On a page every message is an entry of a list.
            let entries = [("Nora", "I can't on Saturday."), ("Theo", "Sunday then?")].enumerated().map { i, one in
                box(100, 100 + 60 * Double(i), 500, 50, [box(100, 100 + 60 * Double(i), 200, 16, [text(one.0, 100, 100 + 60 * Double(i)), text("9:41 AM", 160, 100 + 60 * Double(i))]), box(100, 120 + 60 * Double(i), 500, 16, [text(one.1, 100, 120 + 60 * Double(i))])])
            }
            #expect(try read([page([box(100, 100, 500, 120, role: "AXList", entries)])]) == ["Nora | 9:41 AM | I can't on Saturday.", "Theo | 9:41 AM | Sunday then?"])
        }

        /// The folders of a mail app are there to get around. The other messages say something, but the open one comes first.
        @Test func theWidePartOfAWindowComesFirst() throws {
            func row(_ x: Double, _ y: Double, _ width: Double, _ words: [String]) -> Part { box(x, y, width, 50, role: "AXRow", [box(x, y, width, 50, role: "AXCell", words.enumerated().map { text($1, x + 5, y + 16 * Double($0)) })]) }
            let folders = box(0, 40, 150, 560, role: "AXScrollArea", [box(0, 40, 150, 560, role: "AXOutline", ["Inbox", "Drafts", "Sent"].enumerated().map { row(0, 50 + 50 * Double($0), 150, [$1]) })])
            let messages = box(150, 40, 250, 560, role: "AXScrollArea", [box(150, 40, 250, 560, role: "AXTable", [["Nora", "The kitchen", "The quote is ready."], ["Theo", "Saturday", "Shall we take the ferry?"]].enumerated().map { row(150, 50 + 50 * Double($0), 250, $1) })])
            let open = box(400, 40, 400, 560, role: "AXScrollArea", [text("Nora", 410, 50), text("The kitchen", 410, 70), Part(role: "AXWebArea", box: [400, 100, 400, 500], inside: [box(410, 110, 380, 16, [text("The quote is ready. It is 840 dollars.", 410, 110)])])])
            let all = try window([folders, messages, open])
            #expect(all.lines.map(\.words) == ["Nora", "The kitchen", "The quote is ready. It is 840 dollars.", "Nora | The kitchen | The quote is ready.", "Theo | Saturday | Shall we take the ferry?"] && all.main == 3)
            // Finder's columns are as wide as each other, and all of them say what is in a folder.
            let columns = [["Trips", "Letters"], ["Budget.txt", "Photos"]].enumerated().map { i, names in box(250 * Double(i), 40, 250, 560, role: "AXScrollArea", [box(250 * Double(i), 40, 250, 560, role: "AXList", names.enumerated().map { text($1, 250 * Double(i) + 10, 50 + 20 * Double($0)) })]) }
            #expect(try read(columns) == ["Trips", "Letters", "Budget.txt", "Photos"])
        }

        // MARK: controls

        /// What is set in a window stands behind what it is called. What can be done there is no text.
        @Test func aSettingStandsBehindItsName() throws {
            let bar = box(0, 0, 800, 40, role: "AXToolbar", [text("Search the settings", 100, 10)])
            let loud = [control("AXSlider", 500, 190, ["AXTitle": "Volume", "AXValue": 0.75, "AXMinValue": 0, "AXMaxValue": 1]), control("AXPopUpButton", 500, 220, ["AXValue": "Boop"]), control("AXTextField", 500, 250, ["AXValue": "Chairs"])]
            let small = [text("Liquid glass", 100, 100), text("How the windows look.", 100, 118), control("AXPopUpButton", 500, 105, ["AXValue": "Clear"])]
            let choice = Part(role: "AXRadioGroup", box: [100, 290, 300, 70], inside: [text("Show scroll bars", 100, 290)] + [("When scrolling", 1), ("Always", 0)].enumerated().map { control("AXRadioButton", 100, 310 + 22 * Double($0), ["AXTitle": $1.0, "AXValue": $1.1]) })
            let parts = small + [text("Play a sound", 100, 150), control("AXCheckBox", 500, 148, ["AXDescription": "Play a sound", "AXValue": 1]), text("Alert volume:", 100, 192), loud[0], text("Alert sound:", 100, 222), loud[1], text("Subject:", 100, 252), loud[2]]
                // This one is called by what stands behind it.
                + [choice, control("AXCheckBox", 100, 400, ["AXValue": 0]), text("Hide the Dock", 200, 402), text("Size:", 100, 430), control("AXTextField", 150, 430, ["AXValue": "72"]), control("AXPopUpButton", 240, 430, ["AXValue": "pixels"])]
            let secret = [text("Password:", 100, 460), control("AXTextField", 200, 460, ["AXSubrole": "AXSecureTextField", "AXValue": "hunter2"]), control("AXButton", 500, 500, ["AXTitle": "Cancel"]), control("AXButton", 600, 500, ["AXTitle": "OK"])]
            #expect(try read((parts + [bar] + secret).shuffled()) == ["Liquid glass: Clear", "How the windows look.", "Play a sound: on", "Alert volume: 75%", "Alert sound: Boop", "Subject: Chairs", "Show scroll bars: When scrolling (chosen) | Always", "Hide the Dock: off",
                                                                     "Size: 72 pixels", "Password:"])
        }

        /// Beside a list that goes from the top to the bottom, loose pieces still belong together row by row.
        @Test func loosePiecesAreReadRowByRow() throws {
            let list = box(0, 40, 200, 560, role: "AXScrollArea", [text("Macintosh HD", 10, 50)])
            let pieces = [("Type:", 250.0, 300.0), ("APFS", 440, 300), ("Owners:", 500, 300), ("Disabled", 740, 300), ("Used:", 250, 320), ("391 GB", 430, 320), ("Device:", 500, 320), ("disk3", 750, 320)].map { text($0.0, $0.1, $0.2, 40) }
            #expect(try read(pieces.reversed() + [list, text("Everything on this disk", 250, 100)]) == ["Everything on this disk", "Type: APFS | Owners: Disabled", "Used: 391 GB | Device: disk3"])
        }

        /// The head of a list can be one of its rows as well. And a day in a calendar says more than what can be read on it.
        @Test func listsAndCalendars() throws {
            let head = box(200, 40, 600, 20, role: "AXRow", [text("Name", 210, 42), text("Size", 500, 42)])
            let files = [("Budget.txt", "22 bytes"), ("Photos", "")].enumerated().map { i, file in box(200, 60 + 20 * Double(i), 600, 20, role: "AXRow", [control("AXTextField", 210, 60 + 20 * Double(i), ["AXValue": file.0]), text(file.1, 500, 62 + 20 * Double(i))]) }
            #expect(try read([box(200, 40, 600, 560, role: "AXOutline", [head] + files), text("2 items", 400, 580)]) == ["Name | Size", "Budget.txt | 22 bytes", "Photos", "2 items"])
            let day = [box(100, 100, 100, 40, named: "Dentist, December 24, 3 PM to 4 PM"), control("AXButton", 300, 100, ["AXDescription": "Lunch with Nora, noon"]), text("Ferry", 500, 100, 40, ["AXDescription": "Ferry, 9 AM"]), box(700, 100, 20, 20, named: "sidebar")]
            #expect(try read([box(0, 90, 800, 60, role: "AXList", day)]) == ["Dentist, December 24, 3 PM to 4 PM | Lunch with Nora, noon | Ferry, 9 AM | sidebar"])
        }

        // MARK: documents

        @Test func aDocumentIsReadLineByLine() throws {
            func document(_ words: String, _ says: [String: Any] = [:]) -> Part { Part(role: "AXTextArea", box: [100, 100, 600, 400], says: says.merging(["AXValue": words, "AXFocused": true]) { a, _ in a }) }
            #expect(try read([document("Dear Nora,\n\n  the ferry leaves\u{200B} at\u{A0}nine.\u{2028}\u{F8FF}Theo\n")]) == ["Dear Nora,", "the ferry leaves at nine.", "Theo"])
            // Of a long one, only some can be seen.
            let long = (0..<200).map { "This is line number \($0)." }, start = long[..<50].reduce(0) { $0 + $1.count + 1 }
            let seen = try window([document(long.joined(separator: "\n"), ["AXVisibleCharacterRange": ["r": [start + 5, 60]]])]).lines
            #expect(seen.map(\.words) == long && seen.indices.filter { seen[$0].isSeen } == [50, 51, 52])
            // In a PDF, lines end where the page does.
            let wrapped = "The lighthouse was built by people from the village,\nwho carried every single stone up there by hand, and\nit took them nine years.\nIt still works."
            #expect(try read([text(wrapped, 100, 100, 400, high: 80)]) == ["The lighthouse was built by people from the village, who carried every single stone up there by hand, and it took them nine years.", "It still works."])
        }

        // MARK: time

        /// It takes a second to read a long page, and an app can stop answering. What is in sight has been read by then.
        @Test func whatIsInSightComesFirst() throws {
            let far = (0..<100).map { box(100, 600, 500, 0, [text("Line \($0) further down", 100, 600, high: 0)]) }
            let replay = try record([page(far + [box(100, 300, 500, 16, [text("The ferry leaves at nine.", 100, 300)])])])
            let whole = try #require(Eyes.text(replay)), questions = replay.left.withLock { .max - $0 }
            #expect(whole.lines.count == 101 && !whole.isPartial && questions < 330)
            for left in [questions / 2, questions - 5] {
                replay.left.withLock { $0 = left }
                let some = try #require(Eyes.text(replay))
                #expect(some.isPartial && some.lines.map(\.words).contains("The ferry leaves at nine.") && some.lines.count < 101, "\(left)")
            }
            replay.left.withLock { $0 = .max }
            #expect(Eyes.text(replay, within: 0)?.isPartial == true)
            // Every question that isn't answered takes a while, so it doesn't go on asking. And it always says that something is missing.
            for left in 0..<questions {
                replay.left.withLock { $0 = left }
                #expect(Eyes.text(replay)?.isPartial != false && replay.left.withLock { $0 } >= -2, "\(left)")
            }
        }

        /// Whoever stops the app doesn't want anything to go on, and there is only so much that is worth reading.
        @Test func itCanBeStopped() throws {
            let replay = try record([text("The ferry leaves at nine.", 100, 100), text("Theo waits.", 100, 200)])
            let (stopped, short) = Loop.once {
                AX.replay = replay
                defer { AX.replay = nil }
                let texts = Texts(within: 60)
                texts.stop()
                return (texts.read(replay.element(0), called: ""), Texts(within: 60, letters: 10).read(replay.element(0), called: ""))
            }
            #expect(stopped?.lines.isEmpty == true && stopped?.isPartial == true && short?.lines.count == 2 && short?.isPartial == true)
        }

        // MARK: where it stands

        /// A line knows which elements it is made of, and where they are, as long as they can be seen.
        @Test func aLineKnowsItsPieces() throws {
            func pieces(_ inside: [Part]) throws -> [[String]] { try window(inside).lines.map { $0.pieces.map(\.words) } }
            #expect(try pieces([page([box(100, 100, 600, 16, [text("\u{2022} The", 100, 100), link("last boat", 134, 100), text("leaves at 22:15.", 204, 100)]), text("Far below", 100, 900)])]) == [["The", "last boat", "leaves at 22:15."], []])
            #expect(try pieces([page([text("1.", 80, 100), heading("Lakes", 100)])]) == [["1.", "Lakes"]])
            #expect(try pieces([text("Sound:", 100, 100), control("AXPopUpButton", 160, 100, ["AXValue": "Harbor"])]) == [["Sound:", "Harbor"]])
            let row = box(100, 100, 600, 20, role: "AXRow", [box(100, 100, 200, 20, role: "AXCell", [text("Trip", 104, 102)]), box(300, 100, 200, 20, role: "AXCell", [text("Tuesday", 304, 102)])])
            let line = try #require(try window([box(100, 80, 600, 300, role: "AXTable", [row])]).lines.first)
            #expect(line.words == "Trip | Tuesday" && line.pieces.map(\.box) == [Box(x: 104, y: 102, width: 28, height: 16), Box(x: 304, y: 102, width: 49, height: 16)])
        }

        /// The page has moved a little since it was read, or a lot, or something else stands there by now.
        @Test func findsALineAgain() throws {
            func replay(_ words: String, _ y: Double) throws -> Replay { try record([page([text(words, 100, y, 300)])]) }
            let boat = "The last boat leaves at 22:15.", now = try replay(boat, 200), spot = Spot(try #require(Eyes.text(now)?.lines.first).pieces)
            #expect(Eyes.find(spot, in: now)?.box == Box(x: 100, y: 200, width: 300, height: 16))
            let moved = try #require(Eyes.find(spot, in: try replay(boat, 260)))
            #expect(moved.box.y == 260 && moved.box.isClose(to: moved.box) && !moved.box.isClose(to: spot.box))
            #expect(try Eyes.find(moved, in: replay(boat, 260)) == moved)
            #expect(try Eyes.find(spot, in: replay(boat, 900)) == nil && Eyes.find(spot, in: replay(boat, 594)) == nil && Eyes.find(spot, in: replay("The first boat leaves at 6:10.", 200)) == nil)
        }

        /// A ring around a whole document would say nothing.
        @Test func aWholeDocumentIsNoPlace() throws {
            let note = try record([Part(role: "AXTextArea", box: [0, 80, 800, 500], says: ["AXValue": "Dear Nora,\nthe last boat leaves at 22:15.", "AXFocused": true])]), lines = try #require(Eyes.text(note)?.lines)
            #expect(lines.count == 2 && lines[1].pieces.count == 1 && Eyes.find(Spot(lines[1].pieces), in: note) == nil)
        }

        /// Some pages have a hundred boxes in each other.
        @Test func aDeepPageIsNoProblem() throws {
            let deep = (0..<110).reduce(text("The ferry leaves at nine.", 100, 100)) { one, _ in box(100, 100, 500, 300, [one]) }
            #expect(try read([page([deep])]) == ["The ferry leaves at nine."] && read([deep]).count <= 1)
            _ = try read([(0..<200).reduce(deep) { one, _ in box(100, 100, 500, 300, [one]) }])
        }

        // MARK: windows

        /// A question of the browser about notifications stands in front of the page, but it isn't what somebody reads. A box that has to be answered is.
        @Test func aSmallWindowInFrontIsNotAllThereIs() throws {
            let all = try window([text("Show notifications?", 100, 100)], behind: [page([heading("Lakes", 100)])])
            #expect(all.lines.map(\.words) == ["Show notifications?", "Lakes"] && all.title == "Harbor Cafe")
            #expect(try window([text("Show the ruler?", 100, 100)], behind: [text("Dear Nora", 100, 100)]).title == "Lakes")
            #expect(try read([page([heading("Lakes", 100)]), box(200, 40, 400, 200, role: "AXSheet", [text("Save the picture?", 220, 60)])]) == ["Save the picture?"])
        }
    }
}
