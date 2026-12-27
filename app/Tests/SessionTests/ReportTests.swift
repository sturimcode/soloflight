@testable import Core
import Foundation
import Testing
@testable import Session

/// What a report has in it, from what the brain says to the address that GitHub gets. All names are made up.
struct ReportTests {
    typealias Kind = Control.Kind

    /// A request the way it is written down: they say it word by word, the model weighs what it could be, and then something is done.
    static func request(_ said: String, in app: String = "Mail", _ kind: Kind? = .button, _ name: String, others: [String] = [], isTyped: Bool = false) throws -> Report.Request {
        // What is only a name has nothing on the screen.
        var control = kind.map { Control(id: 1, kind: $0, name: Page.plain(name)) }
        control?.under = name.components(separatedBy: " > ").dropLast().joined(separator: " > ")
        let isCommand = kind == .command
        var diary = Diary()
        diary.write(.screen(Screen(version: 3, app: app, window: "Window of Zelda", controls: isCommand ? [] : [control].compactMap(\.self), commands: isCommand ? [control].compactMap(\.self) : []), after: nil))
        let words = said.split(separator: " ").map(String.init)
        for n in 1...words.count {
            let now = words.prefix(n).joined(separator: " ")
            diary.write(isTyped ? .typed(now) : .heard(words.prefix(n).enumerated().map { Word($1, Double($0), Double($0) + 0.5) }, at: Double(n)))
            diary.write(.ask(Ask(request: 7, said: now)), for: 7)
            diary.shows(now, for: 7)
        }
        let ask = Ask(request: 7, said: said), action = Action.press(1)
        diary.write(([name] + others).enumerated().map { ($1, 0.6 / Double($0 + 1)) }, here: 0.9)
        diary.write(.picked(Pick(ask, action, sure: 0.6, name: name)))
        let step = Step(id: 1, action: action, control: control, name: name)
        // A way to another app or window is called by where it goes.
        let options = ([name] + others).map { name in
            if let app = ["open: ", "open "].first(where: name.hasPrefix) { return Option("open \(name.dropFirst(app.count))", .open(app: String(name.dropFirst(app.count))), sure: 0.3) }
            if name.hasPrefix("window: ") { return Option(String(name.dropFirst(8)), .go(.window(Open(app: "Safari", title: String(name.dropFirst(8))))), sure: 0.3) }
            if name.hasPrefix("web: ") { return Option(String(name.dropFirst(5)), .go(.web(String(name.dropFirst(5)))), sure: 0.3) }
            return Option(name, action, control: control, sure: 0.3)
        }
        diary.write(.question(.which(options, goal: nil)), for: 7)
        diary.write(.point(control))
        diary.write(.perform(step), for: 7)
        diary.write(.acted(1, .done))
        diary.write(.trouble(.notFound, at: control))
        diary.write("over")
        diary.turnPage()
        return try #require(diary.recent.first)
    }

    struct Case: CustomTestStringConvertible {
        let said: String, app: String, kind: Kind?, name: String, others: [String]
        /// What must not be in there, in small letters, and what somebody who reads it needs.
        let never: [String], stays: [String]
        init(_ said: String, _ app: String, _ kind: Kind?, _ name: String, _ others: [String] = [], never: [String], stays: [String] = []) { (self.said, self.app, self.kind, self.name, self.others, self.never, self.stays) = (said, app, kind, name, others, never, stays) }
        var testDescription: String { "\(said) [\(name)]" }
    }

    static let cases = [
        // Files and folders
        Case("open the trip folder", "Finder", .row, "Trip to Lisbon with Nora", ["Divorce papers", "Tax 2025"], never: ["lisbon", "nora", "divorce", "papers", "tax", "2025"], stays: ["open the trip folder", "Row A (5 words, \"trip\")", "Finder"]),
        Case("open the budget", "Finder", .row, "Budget.txt", ["Budget old.txt", "Severance.pdf"], never: ["severance", "old"], stays: [".txt", ".pdf", "\"budget\""]),
        Case("show me the newest one", "Finder", .row, "IMG_4821.HEIC", ["Knee MRI.zip"], never: ["4821", "img", "knee", "mri"]),
        Case("move this to the archive", "Finder", .command, "File > Move to > Lawsuit Archive", ["Move to Trash"], never: ["lawsuit"], stays: ["File > Move to > Command A (2 words, \"archive\")", "\"Move to Trash\""]),
        Case("open what I had before", "Pages", .command, "File > Open Recent > Letter to the landlord.pages", never: ["landlord"], stays: ["File > Open Recent > Command A (4 words"]),
        Case("quick look", "Finder", .command, "File > Quick Look “Salary 2026.numbers”", never: ["salary"], stays: ["Quick Look “Text A (2 words, .numbers)”"]),
        Case("go to my documents", "Finder", .row, "Documents", ["Desktop", "iCloud Drive", "Theo’s MacBook Pro"], never: ["theo"], stays: ["pressed \"Documents\"", "\"iCloud Drive\"", "\"Desktop\""]),
        Case("undo that", "Finder", .command, "Edit > Undo Move of “Will and testament”", never: ["testament", "will and"], stays: ["Edit > Undo Move of “"]),
        // Mail and chats
        Case("reply to theo", "Mail", .button, "Reply", ["Theo Marsh, Your test results, 10:42", "Reply All"], never: ["marsh", "results", "your test", "10:42"], stays: ["pressed \"Reply\"", "\"Reply All\"", "\"theo\""]),
        Case("open the one from priya", "Mail", .row, "Unread, Priya Raman, Re: Offer from Larkspur, Hi Nora", never: ["raman", "larkspur", "nora", "offer"], stays: ["\"priya\""]),
        Case("go to the inbox", "Mail", .row, "Inbox", ["nora@example.com", "Junk", "Fertility clinic"], never: ["nora", "example.com", "fertility", "clinic"], stays: ["\"Inbox\"", "\"Junk\""]),
        Case("move it to receipts", "Mail", .command, "Message > Move to > Receipts", ["Message > Move to > Rehab"], never: ["rehab"], stays: ["\"Message > Move to > Receipts\"", "Message > Move to > Command A (1 word)"]),
        Case("open the chat", "Messages", .row, "Mum, I’ll pick you up at the hospital at 5, 16:05", ["Theo & Nora", "+1 (555) 010-4477"], never: ["mum", "hospital", "16:05", "theo", "nora", "0104477", "010-4477", "555"]),
        Case("mute this", "Messages", .checkbox, "Hide Alerts [switch]", ["Hide Alerts (Nora Field) [switch]"], never: ["nora", "field)"], stays: ["\"Hide Alerts [switch]\"", "Hide Alerts (Text A (2 words)) [switch]"]),
        Case("call her", "FaceTime", .button, "Call Priya", ["Priya, mobile, 3 missed calls"], never: ["priya", "missed", "mobile"], stays: ["Button A (2 words"]),
        Case("open the first chat", "Messages", .link, "Mark", ["Star", "Page"], never: ["\"mark\"", "\"star\"", "\"page\""], stays: ["Link A (1 word)"]),
        Case("delete the second one", "Mail", .button, "Delete (Your biopsy appointment)", ["Delete #2"], never: ["biopsy", "appointment"], stays: ["Delete (Text A (3 words))", "\"Delete #2\""]),
        Case("send it", "Mail", .button, "Send", ["Send to Priya Raman", "Send Later"], never: ["priya", "raman"], stays: ["\"Send\"", "\"Send Later\""]),
        Case("who wrote that", "Slack", .button, "Theodora Lind", ["theodora.lind", "#merger-with-larkspur"], never: ["theodora", "lind", "merger", "larkspur"], stays: ["Slack"]),
        // Windows, tabs and the web
        Case("go back to the tide times", "Safari", .tab, "Tide times | Marsh Island [tab]", ["window: Inbox (3) - nora@example.com - Postbird", "window: My loan | Fernwork Bank"], never: ["marsh", "island", "nora", "postbird", "loan", "fernwork", "bank"], stays: ["window: Window A (4 words)", "window: Window B (4 words)", "\"tide\"", "\"times\""]),
        Case("open the map", "Safari", .link, "Directions to 14 Alder Lane", ["Back to results"], never: ["14", "alder", "lane", "results"]),
        Case("search for shoes", "Safari", .field, "Search Fernwork [field]", ["Address and search bar [field]", "web: shoes"], never: ["fernwork"], stays: ["Field A (2 words, \"search\")", "\"Address and search bar [field]\"", "\"web: shoes\""]),
        Case("add it to the cart", "Safari", .button, "Add to Cart", ["Add to Cart (Pregnancy test, 2 pack)", "Buy now for $12.49"], never: ["pregnancy", "pack", "12", "49"], stays: ["pressed \"Add to Cart\""]),
        Case("log out", "Google Chrome", .button, "Log out nora_f", ["Signed in as Theo", "Log Out"], never: ["nora", "theo", "signed"], stays: ["\"Log Out\""]),
        Case("open my blog", "Safari", .command, "History > Recently Closed > Nora’s knitting blog", ["Bookmarks > Back pain forum"], never: ["nora", "knitting", "pain", "forum"], stays: ["History > Recently Closed > Command A (3 words, \"blog\")"]),
        Case("next page", "Safari", .link, "Next", ["Page 3 of 14", "3", "Older posts by Theo"], never: ["14", "theo", "older posts"], stays: ["\"Next\"", "\"#\""]),
        Case("open the settings for my account", "Safari", .link, "Settings", ["Account 5521-0098-7710"], never: ["5521", "0098", "7710"], stays: ["\"Settings\""]),
        Case("join the meeting", "Google Chrome", .button, "Join “1:1 Priya / Theo”", never: ["priya", "theo", "1:1"], stays: ["Join “Text A"]),
        // Calendars, notes and lists
        Case("open tomorrow", "Calendar", .row, "Thursday, December 24, 3 events", ["Therapy, 4 PM to 5 PM, Home"], never: ["thursday", "december", "24", "therapy", "4 pm"]),
        Case("tick off the milk", "Reminders", .checkbox, "Milk [switch]", ["Pills for Theo [switch]"], never: ["pills", "theo"], stays: ["\"Milk [switch]\""]),
        Case("open my list", "Notes", .row, "Gift ideas for Nora’s 40th", ["Passwords (old)", "PIN 4471"], never: ["gift", "nora", "40", "4471"]),
        Case("select the first line", "TextEdit", nil, "the line \"Dear Margaret, I am leaving\"", ["the words \"severance\"", "the paragraph with \"We regret\""], never: ["margaret", "leaving", "severance", "regret"], stays: ["the line \"Text A (5 words)\"", "the words \"Text B (1 word)\""]),
        Case("put milk there", "Notes", nil, "instead of \"two torches\"", ["after \"insulin\"", "at the cursor"], never: ["torches", "insulin"], stays: ["instead of \"Text A (2 words)\"", "\"at the cursor\""]),
        Case("play the new one", "Music", .row, "Songs for the funeral", ["Library", "Shuffle"], never: ["songs", "funeral"], stays: ["\"Library\"", "\"Shuffle\""]),
        Case("make it bigger", "Pages", .command, "Format > Font > Bigger", ["Format > Font > Larkspur Sans"], never: ["larkspur", "sans"], stays: ["Format > Font > Bigger"]),
        // Apps
        Case("open mail", "Finder", .button, "open Mail", ["open Larkspur Staff", "open: Calendar", "open: Grindstone Dating"], never: ["larkspur", "staff", "grindstone", "dating"], stays: ["\"open Mail\"", "open App A (2 words)", "\"open: Calendar\"", "open: App B (2 words)"]),
        Case("open fernwork", "Finder", .button, "open Fernwork", ["open Fernwork Beta"], never: ["beta"], stays: ["\"open Fernwork\""]),
        // System Settings and what the system asks
        Case("turn on wi-fi", "System Settings", .checkbox, "Wi‑Fi [switch]", ["Wi-Fi [switch]", "Alder Lane 14 5G", "Personal Hotspot (Nora’s iPhone)"], never: ["alder", "lane", "nora", "14", "iphone"], stays: ["\"Wi-Fi [switch]\""]),
        Case("allow it", "Safari", .button, "Allow", ["Allow “Larkspur VPN” to add configurations", "Don’t Allow"], never: ["larkspur", "vpn", "configurations"], stays: ["pressed \"Allow\"", "\"Don’t Allow\""]),
        Case("eject the disk", "Finder", .button, "Eject (Theo backup)", never: ["theo", "backup"], stays: ["Eject (Text A (2 words))"]),
        // Other scripts, capitals and signs
        Case("open the letter", "Finder", .row, "Письмо Норе.docx", ["手紙 テオ", "ZOË’S LETTER", "O’NEILL_LETTER.PDF", "Übung für Łukasz"], never: ["письмо", "норе", "手紙", "テオ", "zoë", "neill", "übung", "łukasz"], stays: [".docx", "\"letter\""]),
        Case("react to that", "Messages", .button, "❤️", ["👍 Theo", "🏔️🎿", "+"], never: ["❤", "👍", "🏔", "theo"], stays: ["\"+\""]),
        Case("press seven", "Calculator", .button, "7", ["8", "="], never: ["\"8\""], stays: ["\"7\"", "\"=\""]),
        // The end of a long name, where it is cut off
        Case("open the report", "Finder", .row, "Report on what Priya Raman said about the merger with Larkspur in the last week of November (final).docx", ["Report on what Priya Raman said about the merger with Larks…"], never: ["priya", "raman", "merger", "lark", "november", "final"], stays: ["Row A (18 words, \"report\", .docx)"]),
        // Addresses and numbers that they have said themselves
        Case("write nora at example dot com in the to field", "Mail", .field, "To: [field]", ["Cc: Theo [field]"], never: ["nora", "example", "theo"], stays: ["write (email address) in the to field", "\"To: [field]\""]),
        Case("type my number 555 010 4477", "Safari", .field, "Phone [field]", never: ["555", "010", "4477", "55", "44"], stays: ["type my number (number)", "\"Phone [field]\""]),
        Case("my number is five five five oh one oh four four", "Safari", .field, "Phone number [field]", never: ["five", "oh one", "four"], stays: ["my number is (number)"]),
    ]

    @Test(arguments: cases) func noNameGetsIn(_ one: Case) throws {
        for isTyped in [false, true] {
            let request = try Self.request(one.said, in: one.app, one.kind, one.name, others: one.others, isTyped: isTyped)
            let report = Report(about: request, besides: ["zelda"], versions: "Soloflight 1.0, macOS 26.5", mac: "Apple M4, 16 GB")
            let all = report.title + "\n" + report.text
            for name in one.never + ["zelda"] { #expect(!all.lowercased().contains(name), "\(name)\n\(report.text)") }
            for text in one.stays { #expect(all.contains(text), "\(text)\n\(report.text)") }
        }
    }

    // MARK: every place a name can come from

    /// Writes down one of everything the brain can say, with this name wherever there is room for one that they haven't said.
    static func everything(with name: String, kind: Kind) throws -> Report.Request {
        var diary = Diary()
        let control = Control(id: 1, kind: kind, name: name), field = Control(id: 2, kind: .field, name: name), ask = Ask(request: 7, said: "do that thing", done: [name], chosen: name)
        var command = Control(id: 3, kind: .command, name: name)
        command.under = "File > \(name)"
        diary.write(.screen(Screen(version: 1, app: "Notes", window: name, controls: [control, field], commands: [command], dialog: name), after: nil))
        diary.write(.typed("do that thing"))
        diary.write(.ask(ask), for: 7)
        diary.shows("do that thing", for: 7)
        diary.write([name, Page.named(name, kind), "File > \(name)", "File > \(name) > \(name)", "open \(name)", "open: \(name)", "window: \(name)", "web: \(name)", "files: \(name)", "settings: \(name)", "the words \"\(name)\"",
                     "Delete (\(name))", "\(name) #2", "instead of \"\(name)\""].map { ($0, 0.1) }, here: 0.5)
        diary.write(left: "the thing with \(name)", nothing: 0.2)
        let goal = Option(name, .press(1), control: control, sure: 0.4)
        let actions: [Action] = [.press(1), .press(2), .press(3), .double(1), .set(2, name), .type(name), .select(name), .open(app: name), .go(.window(Open(app: name, title: name))), .go(.web(name)), .go(.files(name)), .answer, .keys([1, 1]),
                                 .key("return"), .scroll(.down), .window(.close), .takeBack]
        for (n, action) in actions.enumerated() {
            var step = Step(id: n, action: action, control: action.control.flatMap { [1: control, 2: field, 3: command][$0] }, name: name)
            step.about = [name]
            diary.write(.picked(Pick(ask, action, sure: 0.5, name: name, goal: goal)))
            diary.write(.question(.sure(step, loses: field)), for: 7)
            diary.write(.question(.which([Option(name, action, sure: 0.3), goal], goal: goal)), for: 7)
            diary.write(.point(control))
            diary.write(.perform(step), for: 7)
            (step.isTry, step.isPressed) = (n % 2 == 0, n % 3 == 0)
            diary.write(.perform(step), for: 7)
            diary.write(.acted(n, .failed(.covered)))
            diary.write(.trouble(.notFound, at: control))
        }
        diary.write(.unanswered(ask))
        diary.turnPage()
        return try #require(diary.recent.first)
    }

    /// Names that nobody can know beforehand, some of them like words that stand everywhere, in every shape they have in a window.
    @Test(arguments: ["Zebediah", "ZEBEDIAH", "zebediah", "Zébédiah", "Зебедия", "ゼベダイ", "זבדיה", "Mark", "Page", "Star", "Will", "May", "Grace", "Skipworth", "4471", "Z.", "\u{664}\u{664}\u{667}\u{661}", "一", "Ｎｏｒａ"])
    func noNameGetsInAnywhere(_ name: String) throws {
        let shapes = [name, "\(name)\u{2019}s iPhone", "Open \(name)", "Delete (\(name))", "Delete \u{201C}\(name)\u{201D}", "Search \(name)", "\(name), Inbox", "Inbox (3), \(name)", "Re: \(name)", "\(name).pdf", "\(name.lowercased())@example.com", "#\(name)", "@\(name)",
                      "/Users/\(name)/Budget.txt", "https://example.com/\(name)", "Undo Move of \u{201C}\(name)\u{201D}", "New message to \(name)", "Message \(name)", "\(name) \(name)", "Copy (\(name)", "Reply > \(name)", "Send: \(name)", "(\(name)) Send", "\u{201C}\(name)", "Close\n\(name)", "Close\u{00A0}\(name)",
                      "Old_\(name)", "Copy/\(name)", "Copy-\(name)", "Copy\u{2014}\(name)", "Copy|\(name)", "Copy\u{00B7}\(name)", "Copy\u{200B}\(name)"]
        let kinds = [Kind.button, .link, .field, .checkbox, .slider, .menu, .tab, .row, .option, .command, .app]
        for (n, shape) in shapes.enumerated() {
            for kind in [kinds[n % kinds.count], kinds[(n + name.count + 4) % kinds.count]] {
                let report = Report(about: try Self.everything(with: shape, kind: kind)), all = report.title + report.text
                #expect(!all.lowercased().contains(name.lowercased()), "\(shape) [\(kind)]\n\(report.text)")
            }
        }
    }

    // MARK: what a report looks like

    /// They say it, it presses the wrong thing, and they say no.
    static func example(_ said: String = "open the trip folder", hides: Bool = false) throws -> Report.Request {
        var diary = Diary()
        let row = Control(id: 1, kind: .row, name: "Trip to Lisbon with Nora"), other = Control(id: 2, kind: .row, name: "Divorce papers"), field = Control(id: 3, kind: .field, name: "Password", isSecret: true), ask = Ask(request: 0, said: said)
        diary.write("start talking")
        diary.write(.screen(Screen(version: 12, app: "Finder", window: "Nora", controls: [row, other] + (hides ? [field] : [])), after: nil))
        diary.write(.heard([Word("open", 0, 0.2)], at: 0.4))
        diary.write(.heard(said.split(separator: " ").map { Word(String($0), 0, 1) }, at: 1.2))
        diary.write(.read(diary.last!))
        diary.write(.ask(ask), for: 0)
        diary.shows(said, for: 0)
        diary.write([("Divorce papers", 0.52), ("Trip to Lisbon with Nora", 0.41), ("File > Open", 0.02)], here: 0.97)
        diary.write(.picked(Pick(ask, .double(2), sure: 0.52, name: "Divorce papers")))
        for n in 1...4 { diary.write(.quiet(Double(n) / 5)) }
        diary.write(.point(other))
        diary.write(.perform(Step(id: 1, action: .double(2), control: other, name: "Divorce papers")), for: 0)
        diary.write(.settle(Wait(seconds: 1.5), after: 1))
        diary.write(.acted(1, .done))
        diary.write("over")
        diary.turnPage()
        return try #require(diary.recent.first)
    }
    /// Without the times, which are different every time.
    private func lines(_ report: Report) -> [String] { report.lines.split(separator: "\n").map { $0.dropFirst(9).description } }

    @Test func aReportHasWhatItTakesToSeeWhatWentWrong() throws {
        let report = Report(about: try Self.example(), versions: "Soloflight 1.0 (3), macOS 26.5", mac: "Apple M4, 16 GB")
        #expect(report.said == "open the trip folder" && report.title == report.said)
        #expect(report.happened == "In Finder:\n- double-clicked Row A (2 words)")
        #expect(lines(report) == [
            "start talking",
            "screen 12 Finder, 2 controls, 0 commands",
            "heard 1.20 \"open the trip folder\"",
            "  ask \"open the trip folder\"",
            "model weighs Row A (2 words) 0.52, Row B (5 words, \"trip\") 0.41, \"File > Open\" 0.02, here 0.97",
            "answer Row A (2 words) double(2) 0.52 to \"open the trip folder\"",
            "quiet 0.8",
            "  do Row A (2 words) double(2)",
            "  wait up to 1.5 s",
            "outcome done",
            "over",
        ], "\(report.lines)")
        // Everything that is sent stands in one of the boxes.
        #expect(report.text == "What you said or typed\nopen the trip folder\n\nWhat it did\n\(report.happened)\n\nWhat should have happened\n(nothing)\n\nApp and macOS\nSoloflight 1.0 (3), macOS 26.5\n\nYour Mac\nApple M4, 16 GB\n\nTechnical lines\n\(report.lines)\n")
    }

    @Test func withoutTheirWordsThereIsOnlyHowManyThereWere() throws {
        let request = try Self.example("log in with hunter2", hides: true)
        for keepsNames in [false, true] {
            let report = Report(about: request, keepsNames: keepsNames)
            #expect(report.title == "4 words, hidden because there was a password field" && report.said == report.title && lines(report).contains("  ask 4 words"), "\(report.text)")
            #expect(!report.text.contains("hunter2") && !report.text.contains("log in"))
        }
    }

    /// Whoever leaves the names in wants to help, and still doesn't want to hand out an address or a number.
    @Test func withTheNamesLeftInAddressesAndNumbersAreStillTakenOut() throws {
        let names = ["Trip to Lisbon with Theo", "nora@example.com, Hi", "Call 555-010-4477", "/Users/nora/Trip/Budget.txt", "https://example.com/theo?key=4471", "Zelda\u{2019}s MacBook Air"]
        let report = Report(about: try Self.request("open the trip folder", in: "Finder", .row, names[0], others: Array(names.dropFirst())), keepsNames: true, besides: ["zeldaq", "Zelda Quill", "Zeldas-MacBook-Air"])
        for text in ["\"Trip to Lisbon with Theo\"", "\"(email address), Hi\"", "\"Call (number)\"", "\"(folder path)\"", "\"(web address)\"", "\"(your name) MacBook Air\""] { #expect(report.lines.contains(text), "\(text)\n\(report.lines)") }
        for text in ["nora", "555", "4477", "Users", "example.com", "4471", "Zelda"] { #expect(!report.text.contains(text), "\(text)\n\(report.lines)") }
    }

    @Test(arguments: [
        ("write to nora@example.com about lunch", "write to (email address) about lunch"),
        ("mail nora.field+trips@mail.example.co.uk, please", "mail (email address), please"),
        ("write to nora dot field at example dot com about lunch", "write to (email address) about lunch"),
        ("write to nora underscore field at my dash mail dot org", "write to (email address)"),
        ("write to n o r a at example dot com", "write to (email address)"),
        ("write to nora at example.com about lunch", "write to (email address) about lunch"),
        ("look at example dot com", "look at example dot com"),
        ("look at example.com and sign up at example.org", "look at example.com and sign up at example.org"),
        ("open example.com", "open example.com"),
        ("open example.com/nora/trip", "open (web address)"),
        ("open HTTPS://Example.com/?q=nora now", "open (web address) now"),
        ("open example dot com slash nora slash trip", "open (web address)"),
        ("go to localhost:8080/admin", "go to localhost:8080/admin"),
        ("open /Users/nora/Trip/Budget.txt", "open (folder path)"),
        ("open /Users/nora/My Trip/Budget old.txt now", "open (folder path) old.txt now"),
        ("save it in ~/Desktop", "save it in (folder path)"),
        ("yes and/or no", "yes and/or no"),
        ("call 555 010 4477", "call (number)"),
        ("call +1 (555) 010-4477 now", "call (number) now"),
        ("it is five five five oh one oh four four", "it is (number)"),
        ("it is double four seven nine triple zero", "it is (number)"),
        ("send it to DE89 3704 0044 0532", "send it to DE89 (number)"),
        ("send it to DE89370400440532", "send it to (number)"),
        ("the card is 4111111111111111", "the card is (number)"),
        ("remind me on 24/12/2026", "remind me on 24/12/2026"),
        ("set it to 1500", "set it to 1500"),
        ("the pin is 4471", "the pin is (number)"),
        ("my code is four four seven one", "my code is (number)"),
        ("five five five", "five five five"),
        ("五五五零一零四四七七", "(number)"),
        ("set a timer for 25 minutes", "set a timer for 25 minutes"),
        ("one two three", "one two three"),
        ("ask Zelda about it", "ask (your name) about it"),
        ("open zelda\u{2019}s notes", "open (your name) notes"),
        ("two\nlines  here", "two lines here"),
    ] as [(String, String)]) func whatNobodyShouldHandToStrangers(_ text: String, _ clean: String) {
        #expect(Mask.scrub(text, me: ["zelda"]) == clean)
    }

    /// A phone number comes in digit by digit, and its beginning doesn't look like one yet.
    @Test func halfOfANumberIsNotShownEither() throws {
        let said = "call 555 010 4477 now"
        for isTyped in [true, false] {
            let report = Report(about: try Self.request(said, in: "Phone", .button, "Call", isTyped: isTyped))
            #expect(report.said == "call (number) now" && !report.text.contains("555") && !report.text.contains("010"), "\(report.text)")
        }
        let spoken = Report(about: try Self.request("the code is four four seven one nine two okay", in: "Phone", .button, "OK"))
        #expect(!spoken.text.contains("four") && !spoken.text.contains("seven"), "\(spoken.text)")
    }

    /// The same thing has the same letter in all of a report, whether the line knows what kind of thing it is or only what it is called.
    @Test func theSameThingIsCalledTheSame() throws {
        let long = "Notes from the call with Nora about the trip to Lisbon in the spring, with all the prices and the train times"
        let report = Report(about: try Self.request("open the second one", in: "Notes", .row, long, others: [Page.line(long, 60), "Notes from the call with Theo", "Groceries for Nora"]))
        #expect(report.happened.contains("pressed Row A (22 words)"), "\(report.text)")
        #expect(report.lines.contains("weighs Row A (22 words) 0.60, Row A (22 words) 0.30, Row B (6 words)") && report.lines.contains("Row C (3 words)") && !report.text.contains("Row D"), "\(report.text)")
        // Two that only differ at the end are still two.
        let two = Report(about: try Self.request("open the second one", in: "Notes", .row, long + " in May", others: [long + " in June"]))
        #expect(two.lines.contains("weighs Row A (24 words) 0.60, Row B (24 words) 0.30"), "\(two.text)")
    }

    // MARK: sending it

    /// GitHub fills in the boxes by their names, so those have to be the same in the form.
    @Test func theFormHasTheSameBoxes() throws {
        let form = try String(contentsOf: URL(filePath: #filePath).appending(path: "../../../../.github/ISSUE_TEMPLATE/wrong.yml").standardized, encoding: .utf8)
        let boxes = form.matches(of: /\n\ {4}id:\ (\w+)\n\ {4}attributes:\n\ {6}label:\ ([^\n]+)/).map { "\($0.1): \($0.2)" }
        #expect(boxes == Report(versions: "", mac: "").fields.map { "\($0.id): \($0.name)" })
    }

    private func query(_ address: String) throws -> [String: String] {
        let parts = try #require(URLComponents(string: address)), items = parts.percentEncodedQuery!.split(separator: "&").map { $0.split(separator: "=", maxSplits: 1).map { $0.replacing("+", with: " ").removingPercentEncoding! } }
        #expect(parts.host == "github.com" && parts.path == "/sturimcode/soloflight/issues/new" && URL(string: address) != nil)
        return Dictionary(uniqueKeysWithValues: items.map { ($0[0], $0[1]) })
    }

    @Test func theLinkFillsInEveryBox() throws {
        var report = Report(about: try Self.example(), versions: "Soloflight 1.0 (3), macOS 26.5", mac: "Apple M4, 16 GB")
        report.expected = "100% of the \u{201C}Trip\u{201D} folder & nothing else = good? #1 + \u{1F44D}\nThanks"
        let (address, rest) = report.link(), query = try query(address)
        #expect(rest == nil && query == ["template": "wrong.yml", "title": report.title, "said": report.said, "happened": report.happened, "expected": report.expected, "versions": report.versions, "mac": report.mac, "lines": report.lines])
    }

    /// Nobody who posts it may lose anything: what isn't in the link is on the clipboard.
    @Test func whatIsTooLongForTheLinkIsLeftOverForTheClipboard() throws {
        var report = Report(about: try Self.example(), versions: "Soloflight 1.0 (3), macOS 26.5", mac: "Apple M4, 16 GB")
        let length = { "\(Report.home)/login?return_to=\(Report.escaped($0))".count }
        // The longest one that still fits, and one letter more.
        let room = (0...).first { n in
            var longer = report
            longer.lines += String(repeating: "x", count: n)
            return longer.link().rest != nil
        }!
        report.lines += String(repeating: "x", count: room - 1)
        #expect(report.link().rest == nil && length(report.link().address) == Report.longest - 1)
        report.lines += "x"
        #expect(report.link().rest == report.lines)
        let short = try query(report.link().address)
        #expect(short["lines"] == Report.pasteHere && short["happened"] == report.happened)
        for (id, text) in [("happened", \Report.happened), ("expected", \Report.expected), ("said", \Report.said)] {
            report[keyPath: text] = String(repeating: "\u{1F44D} \"", count: 3000)
            let (address, rest) = report.link(), query = try query(address)
            #expect(length(address) < Report.longest && rest!.contains(report[keyPath: text]) && rest!.contains(report.lines) && query[id]!.count < 100)
            #expect(query["versions"] == report.versions && query["mac"] == report.mac && query["title"] == report.title)
        }
    }

    /// The television was on for an hour.
    @Test func aVeryLongRequestStillMakesAReport() throws {
        var request = try Self.example()
        let entries = request.entries
        request.entries = (0..<400).flatMap { n in entries.map { Report.Entry(at: $0.at + Double(n) * 9, line: $0.line, story: $0.story) } }
        request.words = "\(.said((0..<9000).map { "word\($0)" }.joined(separator: " ")))"
        let report = Report(about: request)
        #expect(report.said.count == 8000 && report.happened.count < 11_000 && report.lines.count < 34_000 && report.text.count < 60_000)
        #expect(report.lines.contains("\n(") && report.lines.contains(" more)\n") && report.lines.contains("  start talking\n") && report.lines.hasSuffix("over"), "\(report.lines.prefix(300))")
    }
}
