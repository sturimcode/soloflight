/// A second, much shorter lesson for one question about a request that needs no window: where the thing is that they want. The model reads it once, on a copy of
/// its own.
public enum Aside {
    private static let task = """
        Somebody talks to their Mac. You say where to go for what they want, and nothing else. You read which window is in front of them, the thing in it that \
        fits best, what it says about it, which of their words show nowhere in it, and what they say.

        Answer with one line:
        here, when it can be done in the window in front or with the menus of that app.
        answer, when they want to know something that the window in front says, or want it told in short.
        window and its title, when it is open in another window or tab.
        open and an app, when it belongs in another app on this Mac. The switches for Wi-Fi, Bluetooth, Focus, sound and screen are in Control Center.
        files and their words for it, when it is a file or a folder of theirs.
        web and their words for it, when it is a website or something that anybody could look up.
        settings and their words for it, when it is about how the whole Mac looks, sounds or behaves.
        nothing, when they talk to somebody else, give it up, or want something that no computer can do.

        Only the first place counts, even when they want more after that. The words are always theirs, and only the ones that name the thing. When the thing that \
        fits best here is what they mean, it is here.
        """

    /// The app and its window ; the best thing there ; their words that show nowhere ; what they say ; where that is. After a ~ comes what the window says about
    /// it, after a + what no app is called, after an @ what is open elsewhere, and after a # a file of theirs.
    private static let places = """
        Notes, "Groceries" ; Find… (menu) ; recipe, banana, bread ; look up a recipe for banana bread ; web: recipe for banana bread
        TextEdit, "Letter.txt" ; Find… (menu) ; ; find the word tomorrow ; here
        Safari, "Garden chairs | Meadow Shop" ; Search products (field) ; cushions ; do they have cushions ; here
        Safari, "Garden chairs | Meadow Shop" ; Search products (field) ~ The shop in Ghent is open today until six. ; high, tide ; when's high tide today ; web: high tide today
        Safari, "Ferry strike ends after eleven days" ; Share (button) ; ; give me the short version ; answer
        Mail, "Inbox" ; New Message (button) ; Larkspur + Larkspur ; log in to my Larkspur and show me the invoices ; web: Larkspur
        Safari, "Ferry strike ends after eleven days" ; nothing ; cold ; close the window, it's cold in here ; nothing
        Mail, "Inbox" ; Search (field) ; landlord ; look for the one from my landlord ; here
        Safari, "Garden chairs | Meadow Shop" ; Orders (link) ; rental, agreement ; where's the rental agreement ; files: rental agreement
        TextEdit, "Letter.txt" ; Share… (menu) ; guest, Nora ; send the guest list to Nora ; files: guest list
        Notes, "Summer" ; Share Note (button) ; ; give this to Nora ; here
        Safari, "Ferry strike ends after eleven days" ; Search (field) ~ The boats run again from Monday morning. ; ; do I have anything on Monday ; open: Calendar
        Calendar, "December 2026" ; Today (button) ~ Thursday 10: Haircut, 4 PM ; ; when's my haircut ; answer
        Mail, "Inbox" ; nothing ; dad ; coming, dad, I'm just finishing this ; nothing
        Calendar, "December 2026" ; New Event (button) ; dentist ; dentist on the ninth at ten ; here
        TextEdit, "Letter.txt" ; nothing ; Theo ; write to Theo that the chairs are here ; open: Messages
        Safari, "Lamps | Meadow Shop" ; Zoom In (menu) ; yellow, night ; my screen is too yellow at night ; settings: screen is too yellow at night
        System Settings, "Sound" ; Output volume (slider) ; ; turn it down ; here
        TextEdit, "Letter.txt" ; Find… (menu) ; tide, times @ Safari, "Tide times | Marsh Island" ; back to the tide times ; window: Tide times | Marsh Island
        Finder, "Downloads" ; Search (field) ; poem, grandma ; the poem I wrote for grandma ; files: poem
        Finder, "Trip" ; New Folder (menu) ; ; oh forget it, I'll do that another time ; nothing
        Finder, "Downloads" ; Rename (menu) ; Summer ; call this one Summer ; here
        Finder, "Downloads" ; New Folder (menu) ; dish, soap ; we need more dish soap, write that down ; open: Reminders
        Preview, "Manual.pdf" ; Find… (menu) ~ Before you start: Charge the lamp for three hours. ; ; how long do I have to charge it ; answer
        Google Chrome, "Inbox - Postbird" ; Search mail (field) ; bus ; open another tab with the bus times ; web: bus times
        Mail, "Re: Chairs" ; Reply (button) ; ; what did she decide ; answer
        Mail, "Inbox" ; nothing ; computer, reading ; stop the computer reading everything to me ; settings: reading everything
        TextEdit, "Letter.txt" ; nothing ; dog ; could you take the dog out for a minute ; nothing
        Music, "Library" ; Search (field) ; Paper, Boats ; put on the Paper Boats ; here
        Mail, "Inbox" ; nothing ; jazz ; play some jazz ; open: Music
        TextEdit, "Letter.txt" ; nothing ; bluetooth ; switch bluetooth off ; open: Control Center
        Safari, "Tide times | Marsh Island" ; Add Bookmark… (menu) ; notes ; keep this for later, in my notes ; open: Notes
        Finder, "Trip" ; Search (field) ; cycling ; who won the cycling yesterday ; web: who won the cycling yesterday
        Mail, "Inbox" ; New Message (button) ; presentation, Monday ; open the presentation for Monday ; files: presentation
        Notes, "Summer" ; nothing ; Priya ; call Priya back ; open: FaceTime
        Mail, "Inbox" ; New Message (button) ; letter @ Pages, "Letter to the school" ; let me finish that letter ; window: Letter to the school
        Finder, "Trip" ; Open With (menu) ; link ; change what opens when I click a link ; settings: opens when I click a link
        Notes, "Summer" ; nothing ; pictures, lake ; show me the pictures from the lake ; open: Photos
        Calendar, "December 2026" ; Search (field) ~ Friday 18: Train to Ghent, 8:12 AM ; far ; how far is it to Ghent ; open: Maps
        Pages, "Letter to the school" ; Bigger (menu) ; ; make this bigger ; here
        Safari, "Garden chairs | Meadow Shop" ; nothing ; wake, seven ; wake me at seven ; open: Clock
        Music, "Library" ; Search (field) ; plan # Garden plan 2026.pages ; I'd like to go on with my garden plan ; files: garden plan
        Safari, "Lamps | Meadow Shop" ; Search products (field) ; Lisbon, call # Lisbon call notes.txt ; when's the Lisbon call ; open: Calendar
        Mail, "Inbox" ; Find… (menu) ; parcel, reminder ; move the parcel reminder to Monday ; open: Reminders
        TextEdit, "Letter.txt" ; nothing ; paint, colors ; paint colors list ; open: Notes
        TextEdit, "Letter.txt" ; nothing ~ It isn't necessary to bring anything. ; spell ; how do you spell necessary ; web: how do you spell necessary
        """

    /// All of it, with the marks of the chat format.
    public static let lesson: String = {
        var out = "<|im_start|>system\n\(task)\(Lesson.ends)\n"
        func turn(_ question: String, _ answer: some StringProtocol) { out += Lesson.asks + question + Lesson.answers + answer + Lesson.ends + "\n" }
        for line in places.split(separator: "\n") {
            let parts = line.split(separator: ";", omittingEmptySubsequences: false).map { $0.trimming(" ") }
            func pieces(_ text: String, _ mark: Character) -> [String] { text.split(separator: mark, omittingEmptySubsequences: false).map { $0.trimming(" ") } }
            let best = pieces(parts[1], "~"), file = pieces(parts[2], "#"), open = pieces(file[0], "@"), words = pieces(open[0], "+")
            turn(ask(in: parts[0], best: best[0], says: best.count > 1 ? best[1] : nil, nowhere: words[0], unknown: words.count > 1 ? words[1] : nil, open: Array(open.dropFirst()), file: file.count > 1 ? file[1] : nil, said: parts[3]), parts[4])
        }
        return out
    }()

    /// The question where something is. `best` is what fits best in the window, `says` what the window says about it, and `file` one of theirs that is called like
    /// something they said.
    public static func whereIs(_ said: String, best: String, says: String? = nil, clues: Clues, file: String? = nil, on screen: Screen) -> String {
        ask(in: "\(screen.app), \"\(Page.line(screen.window, 80))\"", best: best, says: says.map { Page.line($0, 200) }, nowhere: clues.nowhere.prefix(8).joined(separator: ", "), unknown: clues.unknown,
            open: clues.open.map { "\($0.app), \"\(Page.line($0.title, 80))\"" }, file: file.map { Page.line($0, 80) }, said: said)
    }

    private static func ask(in window: String, best: String, says: String?, nowhere: String, unknown: String?, open: [String], file: String?, said: String) -> String {
        "\nIn front: \(window)\nBest thing here: \(best)" + (says.map { "\nIt says: \"\($0)\"" } ?? "") + (nowhere.isEmpty ? "" : "\nNowhere here: \(nowhere)") + (unknown.map { "\nNo app is called \($0)" } ?? "")
            + open.map { "\nAlso open: \($0)" }.joined() + (file.map { "\nAlso a file: \($0)" } ?? "") + Page.words(said)
    }

    /// What an answer says about where something is.
    public enum Place: Hashable, Sendable {
        /// In the window in front, as something to use or as something to read.
        case here, answer
        /// It isn't for the Mac at all.
        case nothing
        /// How the Mac looks, sounds or behaves. All of that has its place in System Settings, also what is in Control Center.
        case settings
        case door(Door), app(String)

        /// Whichever of their words go there.
        public func isSame(as other: Place) -> Bool {
            switch (self, other) {
            case (.door(.web), .door(.web)), (.door(.files), .door(.files)): true
            default: self == other
            }
        }

        /// How to get there. Nil when there is nowhere to go for it.
        func way(from screen: Screen) -> Action? {
            switch self {
            case .here: nil
            case .answer: .answer
            case .nothing: nil
            case .settings: screen.app == Aside.settings ? nil : .open(app: Aside.settings)
            case .door(let door): .go(door)
            case .app(let app): screen.app == app ? nil : .open(app: app)
            }
        }
    }

    /// Everything that can be said about where something is, with what it means. The words that go somewhere are always a run of theirs.
    public static func answers(to said: String, apps: [String], open: [Open]) -> [(text: String, place: Place)] {
        var out: [(text: String, place: Place)] = [("here", .here), ("answer", .answer), (Page.nothing, .nothing)]
        for app in apps where app != controlCenter { out.append(("open: \(app)", .app(app))) }
        out.append(("open: \(controlCenter)", .settings))
        if !apps.contains(settings) { out.append(("open: \(settings)", .settings)) }
        for one in open { out.append(("window: \(Page.line(one.title, 80))", .door(.window(one)))) }
        for words in Page.runs(of: said) { out += [("web: \(words)", .door(.web(words))), ("files: \(words)", .door(.files(words))), ("settings: \(words)", .settings)] }
        return out
    }

    /// What a name stands for that no app has. People, places, days and music are looked for in apps: "open the Nora chat". Nobody opens an app by the name of
    /// something else, so then it is on the web or among their files, whatever else they want there.
    /// Many pages have a part that is called like a site: "News", "Help", "Friends".
    public static let kinds = ["site", "app", "file", "person", "place", "day", "music", "other", "page"]
    public struct Kind: Sendable, Equatable {
        /// How likely it is that it is a site or something else that people have an account with, and the likeliest thing that is found in an app. A name that could
        /// be a place, a day or a song all alike is one that nobody has heard of, so it is most likely none of them.
        public var isSite = 0.0, isInApps = 1.0
        /// `chances` are those of the `kinds`, and `rest` is what may be left for those that aren't among them.
        public init(_ chances: [Int: Double], rest: Double = 0) {
            let all = chances.values.reduce(rest, +)
            guard all > 0 else { return }
            isSite = ((chances[0] ?? 0) + (chances[1] ?? 0)) / all
            isInApps = (chances.filter { (3...7).contains($0.key) }.values.max() ?? 0) / all
        }
    }

    /// The question for that, with examples of its own.
    public static func kind(of name: String, in said: String) -> String {
        let ask = { (said: String, name: String) in Lesson.asks + Page.words(said) + "\n\(name) is a" + Lesson.answers }
        let known = [("open my Larkspur and pay the bill", "Larkspur", "site"), ("open the Nora chat", "Nora", "person"), ("show me the Rome pictures", "Rome", "place"), ("go to Pictures", "Pictures", "page")]
        return "<|im_start|>system\nSomebody talks to their Mac, and no app on it has the name they say. You say what that name stands for: site, person, place, day, file, music or other.\(Lesson.ends)\n"
            + known.map { ask($0.0, $0.1) + $0.2 + Lesson.ends + "\n" }.joined() + ask(said, name)
    }

    /// The place at the top right of the screen with the switches people use most, and the app that has all of them.
    static let controlCenter = "Control Center"
    public static let settings = "System Settings"

    /// The way to something with this name that isn't in an app and isn't a file. When it is open already, that is where they want to go. With several tabs that have
    /// it in their title it is the first page of that site, "Fernwork - Find help" and not "Your orders | Fernwork". Otherwise it is a new one.
    public static func way(to name: String, open: [Open]) -> (door: Door, name: String) {
        let words = Speech.plain(name), hits = open.filter { Clues.areAll(name, in: $0.title) }
        // "(3) Fernwork" has three new messages.
        func beginnings(_ one: Open) -> [[String]] { [one.title, String(one.title.drop { !$0.isLetter })].map(Speech.plain).filter { $0.starts(with: words) } }
        let one = hits.count == 1 ? hits.first : hits.first { beginnings($0).contains(words) } ?? hits.first { !beginnings($0).isEmpty }
        return one.map { (.window($0), "window: \(Page.line($0.title, 80))") } ?? (.web(name), "web: \(name)")
    }

    /// The browser alone is only the way to what they want on the web, and the Finder is only the way to their files, unless they have named it. And "Photos" is only
    /// a part of "Heron photos", when that is what a `file` of theirs is called that goes by those `words`. Nobody on the web knows who "he" is or what
    /// "they" are, so whoever asks that asks about what is in front of them.
    public static func joined(_ places: [(place: Place, name: String, chance: Double)], said: String, file: (words: String, name: String)? = nil, isNotHere: Bool = false) -> [(place: Place, name: String, chance: Double)] {
        func isFiles(_ place: Place) -> Bool { if case .door(.files) = place { true } else { false } }
        func isWeb(_ place: Place) -> Bool { if case .door(.web) = place { true } else { false } }
        var out = places
        for (i, one) in places.enumerated() {
            guard case .app(let app) = one.place else { continue }
            let isNamed = Clues.areAny(said, in: app), isPart = file.map { Set(Speech.plain(app)).isStrictSubset(of: Speech.plain($0.name)) } ?? false
            let isAmongFiles = isPart || app == finder && !isNamed
            // Whoever looked for the likeliest place may have stopped before the file came up.
            if isAmongFiles, let file, !out.contains(where: { isFiles($0.place) }) { out.append((.door(.files(file.words)), "files: \(file.words)", 0)) }
            guard isAmongFiles || browsers.contains(app) && !isNamed, let to = out.firstIndex(where: { isAmongFiles ? isFiles($0.place) : isWeb($0.place) }) else { continue }
            out[to].chance += one.chance
            out[i].chance = 0
        }
        // Nor what "this" is, or whose menu "their menu" is: "can I get this in Spanish".
        for (i, one) in out.enumerated() {
            guard case .door(.web(let words)) = one.place, Speech.points(words) || Speech.saysTheir(words) else { continue }
            out[i].chance = 0
            if let to = out.firstIndex(where: { $0.place == .here }) { out[to].chance += one.chance } else { out.append((.here, "here", one.chance)) }
        }
        if case let asked = Speech.first(of: said), Speech.asksAboutSomebody(asked) || Speech.asksAboutThis(asked), case let web = out.reduce(0, { $0 + (isWeb($1.place) ? $1.chance : 0) }), web > 0 {
            out.removeAll { isWeb($0.place) }
            if let to = out.firstIndex(where: { $0.place == .answer }) { out[to].chance += web } else { out.append((.answer, "answer", web)) }
        }
        // The window has been read already and doesn't say it. They still want to know, and then the web does.
        if isNotHere, let answer = out.firstIndex(where: { $0.place == .answer }), let web = out.firstIndex(where: { isWeb($0.place) }) {
            out[web].chance += out[answer].chance
            out[answer].chance = 0
        } else if isNotHere { out.removeAll { $0.place == .answer } }
        return out.filter { $0.chance > 0 }
    }
    private static let finder = "Finder"
    /// The bar at the top of a browser, for an address or for something to look up. There are more browsers than anybody can list, but each one has a page below it.
    public static func isAddressBar(_ control: Control, on screen: Screen) -> Bool {
        let name = Speech.plain(control.name), isBrowser = browsers.contains(screen.app) || !screen.address.isEmpty && name.contains { ["address", "url"].contains($0) }
        return control.kind == .field && control.part == .toolbar && !control.isWeb && isBrowser && control.looksUp && !(name.contains("find") && !name.contains("address"))
    }
    private static let browsers: Set = ["Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Arc", "Brave Browser", "Opera", "Vivaldi", "DuckDuckGo", "Orion", "Zen", "Chromium", "Comet", "Dia"]

    /// Whether it is most likely in the window in front, or something they want to know from it.
    public static func isHere(_ places: [(place: Place, name: String, chance: Double)], on screen: Screen) -> Bool {
        places.reduce(0) { $0 + ($1.place != .nothing && [nil, .answer].contains($1.place.way(from: screen)) ? $1.chance : 0) } >= Gate.enough(.free)
    }

    /// How likely a file or an app has to be when something here could be meant as well.
    private static let clearlyAway = 0.7

    /// What comes of it: a way there when that is likely enough, the answer to the usual question when it is here after all, and otherwise everything it could
    /// be, for them to choose.
    public static func choose(among places: [(place: Place, name: String, chance: Double)], instead here: Pick, on screen: Screen) -> Pick {
        var isHere = 0.0, isNothing = 0.0, elsewhere: [Option] = []
        for one in places {
            if one.place == .nothing { isNothing += one.chance; continue }
            guard let action = one.place.way(from: screen) else { isHere += one.chance; continue }
            elsewhere.append(Option(one.name, action, sure: one.chance))
        }
        let ways = Set(elsewhere.map(\.action))
        let local = here.goal?.action ?? here.action
        if isHere >= Gate.enough(.free), !ways.contains(local) { return here }
        // "Here" has its own list of chances. The same way can turn up on both lists.
        let ours: [Option]
        if here.goal != nil || here.options.isEmpty && ways.contains(local) {
            ours = [Option(here.goal?.name ?? here.name, local, control: here.goal?.control, sure: here.sure)]
        } else { ours = here.options.filter { $0.action != .answer || ways.contains(.answer) } }
        let weighted = ours.map { one in
            var one = one
            one.sure *= isHere
            return one
        }
        let options = Option.merged(weighted + elsewhere)
        elsewhere = options.filter { ways.contains($0.action) }
        // "Add the lighthouse to the list" can just as well mean what is right here. Then a file or an app of theirs has to be clearly likelier.
        let couldBeHere = here.sure >= Gate.worthAsking && (here.goal != nil || here.action.doesSomething || here.action == .answer)
        func enough(_ way: Action) -> Double {
            let enough = Gate.enough(Safety.level(of: way, on: screen))
            // An answer is read from this window and changes nothing.
            return if couldBeHere, way != local, way.leaves, way.door?.isWeb != true { max(enough, Self.clearlyAway) } else { enough }
        }
        if let best = elsewhere.first, best.sure >= enough(best.action) { return Pick(here.ask, best.action, sure: best.sure, name: best.name, options: elsewhere) }
        // It knows what to do here, and only guesses that it could be somewhere else.
        if isHere >= Gate.enough(.free) || couldBeHere && here.sure >= Gate.surely { return here }
        // Whoever only talks to somebody in the room is left alone, also when that is just the likeliest of all.
        if isNothing > 0, isNothing >= max(isHere, elsewhere.first?.sure ?? 0) { return Pick(here.ask, .finished, sure: isNothing, name: Page.nothing, options: options) }
        // A little of everything is no reason to give up on what fits here. But what leads away isn't here either, and what only searches this window is why this was asked.
        guard let first = options.first, let best = elsewhere.first, best.sure >= Gate.worthAsking || here.action.leaves || here.onlyLooks else { return here }
        // Likely enough to go there, if nothing here could be meant.
        if couldBeHere, first.action == best.action, first.sure >= Gate.enough(.free) { return Pick(here.ask, .askWhich, sure: first.sure, name: first.name, options: options) }
        return Pick(here.ask, first.action, sure: first.sure, name: first.name, options: options)
    }
}
