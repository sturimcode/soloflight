/// The instant route: plain code that knows what someone means when they simply say a name.
public enum Names {
    static let small: Set = ["the", "a", "an", "my", "this", "that", "to", "me", "please", "on", "in", "of", "for", "up", "um", "uh"]
    /// Words that are in nearly every sentence, so they don't tell which one is meant.
    static let common = small.union(["and", "or", "but", "not", "no", "so", "if", "is", "are", "was", "be", "it", "its", "at", "by", "as", "with", "from", "i", "you", "we", "he", "she", "they", "your", "our", "his", "her", "their",
                                     "will", "would", "can", "could", "do", "did", "does", "has", "have", "had", "there", "here", "where", "what", "who", "when", "which", "about", "wheres", "whats", "whos", "whens",
                                     "then", "than", "them", "also", "just"])
    /// "Baking" and "bake", "question" and "questions", but not "add" and "address".
    static func areAlike(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let same = zip(a, b).prefix { $0 == $1 }.count
        return same >= 3 && same * 3 >= min(a.count, b.count) * 2 && same * 2 >= max(a.count, b.count)
    }
    static let verbs: Set = ["open", "go", "show", "click", "press", "pick", "select", "play", "switch", "take", "put", "use", "grab", "choose", "hit",
                             "tap", "jump", "see", "view"]
    static let numbers = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9",
                          "ten": "10", "eleven": "11", "twelve": "12", "plus": "+", "minus": "-", "times": "×", "equals": "="]

    /// Whether a control still has its name. "Inbox (3)" may be "Inbox (4)" or "Inbox" by now, but "Chapter 1" is not "Chapter 2".
    public static func areSame(_ a: String, _ b: String) -> Bool { a == b || steady(a) == steady(b) }

    /// What a menu command is called, whatever is selected and whatever was done last: "Quick Look" for "Quick Look “Trip”", and "Undo" for "Undo Rename". What it
    /// would be about is told elsewhere, and so the menus stay the same. With `marked`, something stands where the name of the selection was, because there can be
    /// a "Compress" and a "Compress “Trip”" in the same menu.
    package static func general(_ command: String, marked: Bool = false) -> String {
        if let first = command.split(separator: " ").first, ["Undo", "Redo"].contains(first) { return String(first) }
        var out = "", rest = command[...]
        while let start = rest.firstIndex(where: "“„«".contains), let end = rest[rest.index(after: start)...].firstIndex(where: "”“»".contains) {
            out += rest[..<start]
            rest = rest[rest.index(after: end)...]
            // "New Folder with" would be half a name, and "Rename …" one with a hole in it.
            if marked && !Speech.plain(out + rest).isEmpty || Speech.plain(out).last.map(common.contains) ?? false { out += "“…”" } else if rest.first.map({ !$0.isWhitespace }) ?? true { out = String(out.reversed().drop(while: \.isWhitespace).reversed()) }
        }
        let words = (out + rest).split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? command : words.joined(separator: " ")
    }

    /// The name without counts, times, percentages and what a download has got so far.
    private static func steady(_ name: String) -> String {
        name.replacing(/\ ?[(\[]\d[\d,.]*\+?[)\]]$/, with: "").replacing(/^[(\[]\d[\d,.]*\+?[)\]]\ (?=\p{L})/, with: "").replacing(/\d+(:\d\d)+|\d+ ?%|\d[\d,.]*\+?(?= (unread|new|notification|message|item|update|alert|left|remaining|second|minute|hour)| ?[KMGTk]B\b| bytes)/, with: "#")
    }

    private static let opposites = [("in", "out"), ("up", "down"), ("left", "right"), ("next", "previous"), ("forward", "back"), ("forward", "backward"), ("bigger", "smaller"), ("larger", "smaller"), ("increase", "decrease"),
                                    ("show", "hide"), ("expand", "collapse"), ("open", "close"), ("start", "stop"), ("play", "pause"), ("on", "off"), ("enable", "disable"), ("add", "remove"), ("first", "last"),
                                    ("ascending", "descending"), ("raise", "lower"), ("faster", "slower"), ("more", "less"), ("louder", "quieter")]

    /// "Zoom In" and "Zoom Out" are the same but for one word, and that one is the opposite. So one of them takes back what the other does. Gives that word of
    /// `name`, or nil when they have nothing to do with each other.
    static func opposite(in name: String, of other: String) -> String? {
        let (a, b) = (Speech.plain(name), Speech.plain(other)), different = zip(a, b).filter { $0 != $1 }
        guard a.count == b.count, different.count == 1, let (one, two) = different.first else { return nil }
        return opposites.contains { $0 == (one, two) || $0 == (two, one) } || one == "un" + two || two == "un" + one ? one : nil
    }

    private static let articles: Set = ["the", "a", "an", "my"]
    private static let polite = [["can", "you"], ["could", "you"], ["would", "you"], ["will", "you"], ["i", "want", "to"], ["i", "need", "to"], ["id", "like", "to"], ["please"], ["lets"], ["hey"], ["okay"], ["ok"]]
    /// What people call something they can press says little about what it is: "the sport page" is a link. Only a tab is a tab, since one that is open is often
    /// called something longer.
    private static let kinds: [String: Set<Control.Kind>] = {
        let pressed: Set<Control.Kind> = [.button, .link, .tab, .option]
        return ["button": pressed, "link": pressed, "tab": [.tab], "page": pressed, "section": pressed, "folder": [.row], "app": []]
    }()

    /// The names somebody may have said: all of the words, or those after "open the" and "take me to my".
    private static func names(in said: [String], destination: ArraySlice<String>?) -> [[String]] {
        let whole = said.filter { !articles.contains($0) }
        var names = [whole]
        // A button may itself say "Back to the shelf".
        if said.first == "go", said.dropFirst().first == "back" { names.append(Array(whole.dropFirst())) }
        if let destination {
            let name = destination.filter { !articles.contains($0) }
            if !name.isEmpty {
                // "Take me to the end" also names a button called "Go to End".
                if said[destination.startIndex - 1] == "to", !whole.starts(with: ["go", "to"]) { names.append(["go", "to"] + name) }
                names.append(name)
            }
        } else if let verb = said.first, verbs.contains(verb), verb != "go" {
            let rest = said.dropFirst().drop { ["me", "to", "on", "up", "over"].contains($0) }
            let name = rest.filter { !articles.contains($0) }
            if !name.isEmpty { names.append(name) }
        }
        return names
    }

    /// Even a grayed-out or repeated name can contain "and then".
    static func namesSomething(_ text: String, on screen: Screen) -> Bool {
        let said = withoutManners(text)
        let names = names(in: said, destination: Speech.destination(said[...]))
        return !all(names, among: screen.controls + screen.commands, called: called(names, said)).isEmpty
    }

    /// What somebody gets right away for saying exactly what something is called: a control, an everyday command, a menu command or an app. Nothing
    /// is guessed here. With one word too many the model decides, because that word may be the one that matters.
    public static func instant(_ text: String, on screen: Screen, apps: [String] = [], afterStep: Bool = false) -> Action? {
        let said = withoutManners(text)
        guard !said.isEmpty, said.count > 1 || !verbs.contains(said[0]) else { return nil }  // "Select" is the start of a sentence, not the Select tool.

        if let found = switching(said, on: screen) { return found }
        let destination = Speech.destination(said[...])
        let names = names(in: said, destination: destination)
        let here = all(names, among: screen.controls + screen.behind, called: called(names, said))
        // Whoever wants to open Facebook doesn't mean the small link to what a shop has there.
        if here.contains(where: { Page.isOnlyNamed($0, on: screen) }), let verb = said.first, !["click", "press", "tap", "hit"].contains(verb) { return nil }
        // Only when nothing else goes by that name is it sure what they mean.
        if here.count == 1, here[0].isEnabled, isPressable(here[0]), screen.control(here[0].id) != nil { return .press(here[0].id) }
        // The menus may have the same command as a switch or a pop-up. With everything else of that name there is something to decide.
        guard here.isEmpty || here.count == 1 && here[0].isEnabled && [.checkbox, .menu].contains(here[0].kind) else { return nil }
        if let found = symbol(names, among: screen.controls) { return found }
        // Out of a box in front, there may be more than one way back. The model knows what is in the way.
        if let found = Common.match(said), !screen.isCovered || !Common.aboutTheWindow.contains(found) { return found }
        // Going to an app mustn't invoke a menu item with its name, such as File > Share > Notes.
        // After a step "open" may still be about something in that window. An explicit switch can name another app.
        if let destination, !afterStep || said[0] != "open" {
            let name = destination.filter { !articles.contains($0) && $0 != "app" }
            if !name.isEmpty, let app = app(name, in: apps) { return .open(app: app) }
        }
        let commands = all(names, among: screen.commands)
        guard commands.isEmpty else { return commands.count == 1 && commands[0].isEnabled ? .press(commands[0].id) : nil }
        if !afterStep, said[0] == "show", names.count > 1, let app = app(names[1].filter { $0 != "app" }, in: apps) { return .open(app: app) }
        guard here.isEmpty else { return nil }
        if let found = pointed(said, on: screen) { return found }
        if let found = counted(said, destination, on: screen) { return found }
        // "Make a New Tab" can itself be the name of a button. Only failing that does it mean "New Tab".
        guard let rest = making(said[...]) else { return nil }
        return instant(rest.joined(separator: " "), on: screen)
    }

    /// Words that only point at something.
    private static let pointers = articles.union(["it", "this", "that", "them", "these", "those", "to", "me", "us"])

    /// "Rotate it to the left" says no more than "Rotate Left", so nobody has to think about it. One word is too little to go by, and a name that ends in "…"
    /// is waiting for more, as after "save this as" and "go to that folder".
    private static func pointed(_ said: [String], on screen: Screen) -> Action? {
        let words = said.filter { !pointers.contains($0) }
        guard words.count > 1 else { return nil }
        func named(_ controls: [Control]) -> [Control] { all([words], among: controls, without: pointers).filter { !$0.name.hasSuffix("…") && !$0.name.hasSuffix("...") } }
        let here = named(screen.controls + screen.behind), found = here.isEmpty ? named(screen.commands) : here
        guard found.count == 1, found[0].isEnabled, here.isEmpty || isPressable(found[0]) && screen.control(found[0].id) != nil else { return nil }
        return .press(found[0].id)
    }

    static func making(_ said: ArraySlice<String>) -> ArraySlice<String>? {
        guard let first = said.first, ["make", "create", "start", "add", "begin"].contains(first) else { return nil }
        var rest = said.dropFirst()
        if ["me", "us"].contains(rest.first) { rest = rest.dropFirst() }
        if let word = rest.first, articles.contains(word) || word == "another" { rest = rest.dropFirst() }
        return rest.first == "new" && rest.count > 1 ? rest : nil
    }

    private static let pointing = [["click", "on"], ["tap", "on"], ["press", "on"], ["click"], ["press"], ["tap"], ["hit"], ["select"], ["pick"], ["choose"]]

    private static func counted(_ said: [String], _ destination: ArraySlice<String>?, on screen: Screen) -> Action? {
        guard screen.version > 0, !screen.isPartial, !screen.isLoading, !screen.isCovered else { return nil }
        var words: ArraySlice<String>
        if let destination { words = destination }
        else if let verb = pointing.first(where: { said.starts(with: $0) }) { words = said.dropFirst(verb.count) }
        else { return nil }
        if words.first == "the" { words = words.dropFirst() }
        guard words.count >= 2, let kind = Control.Kind(rawValue: words.last!) ?? (words.count == 2 ? Control.Kind(rawValue: words.first!) : nil) else { return nil }
        let name = "the " + words.joined(separator: " "), found = Page.counted(in: name, on: screen)
        guard found.count == 1, let one = found.first, one.isStillThere, let control = one.control.flatMap(screen.control),
              one.words == name || words.count == 2 && words.first == kind.rawValue && one.words.hasPrefix("number "),
              control.kind == kind, control.isSeen, control.isEnabled, isPressable(control), Page.isOnlyList(control, on: screen) else { return nil }
        return .press(control.id)
    }

    /// "Turn on the lamp", "switch the lamp off": the one switch of that name, and which way they want it. `Hands` leaves it alone when it is like that already.
    private static func switching(_ said: [String], on screen: Screen) -> Action? {
        guard said.count > 2, let verb = said.first, ["turn", "switch"].contains(verb) else { return nil }
        let ways: Set = ["on", "off"], isFirst = ways.contains(said[1])
        guard isFirst || ways.contains(said[said.count - 1]) else { return nil }
        let way = isFirst ? said[1] : said[said.count - 1], name = (isFirst ? said.dropFirst(2) : said.dropFirst().dropLast()).filter { !articles.contains($0) }
        let found = all([name], among: screen.controls + screen.behind)
        guard found.count == 1, found[0].kind == .checkbox, found[0].isEnabled, screen.control(found[0].id) != nil else { return nil }
        return .set(found[0].id, way)
    }

    /// Whether they want this opened or pressed, and nothing else: "open the snapshots one" for "Snapshots". Then it is done with that, and nobody has to think
    /// about what comes next. `counted` is how they counted to it, like "the third one".
    static func isAll(_ text: String, _ name: String, counted: [String] = []) -> Bool {
        let said = withoutManners(text)
        let destination = Speech.destination(said[...])
        guard let verb = said.first, destination != nil || ["show", "see", "view", "click", "press", "hit", "tap", "play"].contains(verb) else { return false }
        let things = content(destination ?? said.dropFirst())
        let places = Set(counted.flatMap(Speech.plain))
        return !things.isEmpty && things.allSatisfy { places.contains($0) || isAbout($0, name) }
    }

    /// What they say besides the name of this.
    public static func rest(of text: String, besides name: String) -> [String] { content(withoutManners(text)[...]).filter { !isAbout($0, name) } }

    private static func content(_ words: ArraySlice<String>) -> [String] {
        let kinds: Set = ["one", "ones", "folder", "file", "document", "button", "link", "tab", "window", "page", "app"]
        return words.filter { !common.contains($0) && !kinds.contains($0) }
    }

    private static func isAbout(_ word: String, _ name: String) -> Bool { Speech.plain(String(name.prefix { $0 != "," })).contains { areAlike($0, word) } }

    private static func withoutManners(_ text: String) -> [String] {
        var said = Speech.plain(text).filter { !Speech.isHum($0) }
        while let start = polite.first(where: { said.count > $0.count && said.starts(with: $0) }) { said.removeFirst(start.count) }
        while said.count > 1, Speech.courtesies.contains(said.last!) { said.removeLast() }
        return said
    }

    /// The name together with what kind of thing it is, "sport page", when that is how they say it. "Open the link" and "delete the page" only say what to do with something, and a new tab
    /// has nothing to do with the one that is called "New".
    private static func called(_ names: [[String]], _ said: [String]) -> [String]? {
        guard let name = names.last, name.count > 1, names.count > 1 || name.last == "button", !articles.contains(said[said.count - 2]), Common.match(said) == nil else { return nil }
        return name
    }

    /// Everything that goes by one of these names, whatever it is and also when it is grayed out.
    private static func all(_ names: [[String]], among controls: [Control], called: [String]? = nil, without small: Set<String> = articles) -> [Control] {
        controls.filter { control in
            let name = Speech.plain(control.kind == .row ? String(control.name.prefix { $0 != "," }) : control.name).filter { !small.contains($0) }
            return !name.isEmpty && (names.contains(name) || called.map { $0.dropLast() == name[...] && kinds[$0.last!]?.contains(control.kind) == true } ?? false)
        }
    }

    /// A row in a list may be meant to be opened or only to be selected. One in a sidebar has just one use.
    private static func isPressable(_ control: Control) -> Bool { [.button, .link, .tab, .option].contains(control.kind) || control.kind == .row && control.part == .sidebar }

    static let nicknames = ["settings": "system settings", "preferences": "system settings", "system preferences": "system settings", "vs code": "visual studio code", "code": "visual studio code",
                            "email": "mail", "imessage": "messages", "app store": "app store"]

    /// "Chrome" is Google Chrome and "settings" is System Settings.
    private static func app(_ said: [String], in apps: [String]) -> String? {
        let name = said.joined(separator: " "), wanted = [name, nicknames[name]]
        let plain = apps.map { ($0, Speech.plain($0)) }
        return (plain.first { wanted.contains($0.1.joined(separator: " ")) }
            ?? plain.first { ["google", "microsoft", "adobe"].contains($0.1.first ?? "") && $0.1.dropFirst().joined(separator: " ") == name })?.0
    }

    /// "Open calc" names Calculator, because people say the beginning of a name and leave out the rest. That only counts when it is all they want opened: "text Mom" has
    /// nothing to do with TextEdit.
    static func isShort(_ said: String, for app: String) -> Bool {
        let words = withoutManners(said), name = (words.count == 1 ? words[...] : Speech.destination(words[...]) ?? []).filter { !articles.contains($0) && $0 != "app" }
        return name.count == 1 && begins(app, with: name[0])
    }
    static func begins(_ app: String, with word: String) -> Bool { word.count > 2 && Speech.plain(app).contains { $0.count > word.count && $0.hasPrefix(word) } }

    /// The other app they want it done in, when they say so: "look it up in the dictionary", "add that to my calendar", "with Preview". "In the music library" is about
    /// a library, and "send it to my phone" is about the thing in their pocket. When something here goes by that name, they may mean that.
    package static func host(in said: String, apps: [String], on screen: Screen) -> String? {
        if Speech.wantsOpen(said), case .open(let app) = instant(said, on: screen, apps: apps) { return app }
        guard let app = host(in: said, apps: apps), app != screen.app else { return nil }
        // "Open my email" names a destination. "From the email" alone doesn't name the app.
        let heard = Speech.plain(said)
        guard Speech.plain(app).contains(where: heard.contains) else { return nil }
        let here = screen.controls + screen.behind + screen.commands
        return here.contains { Clues.areAll(app, in: $0.name) } ? nil : app
    }
    static func host(in said: String, apps: [String]) -> String? {
        let heard = said.split(separator: " ").map(String.init), words = heard.map { Speech.plain($0).joined() }
        for i in heard.indices.dropFirst() {
            let isTheirs = ["the", "my", "our"].contains(words[i - 1]), place = isTheirs ? (i > 1 ? words[i - 2] : "") : words[i - 1]
            // In small letters, "tag it with home" and "sign in with my email" may be about anything.
            guard heard[i].first?.isUppercase ?? false && (inside.contains(place) || means.contains(place)) || isTheirs && (inside.contains(place) || ["to", "from"].contains(place)) else { continue }
            for end in ((i + 1)...min(i + 3, heard.count)).reversed() {
                guard let app = app(Array(words[i..<end]), in: apps), !devices.contains(app.lowercased()) else { continue }
                if end == heard.count || ".,;:!?".contains(heard[end - 1].last!) || goesOn.contains(words[end]) { return app }
            }
        }
        return nil
    }
    private static let inside: Set = ["in", "on", "into"], means: Set = ["with", "using", "through", "via"], devices: Set = ["phone", "tv", "home"]
    /// What can come after a name without making it a part of a longer one.
    private static let goesOn = small.union(Speech.filler).union(["app", "application", "from", "about", "with", "at", "by", "called", "named", "saying", "or", "but", "if", "when", "instead", "again", "today", "tonight", "tomorrow", "yesterday"])

    /// Buttons named with a digit or a sign, such as the ones on a calculator.
    private static func symbol(_ names: [[String]], among controls: [Control]) -> Action? {
        guard let said = names.last, said.count == 1 else { return nil }
        let wanted = numbers[said[0]] ?? said[0], words = ["+": ["add", "plus"], "-": ["subtract", "minus"], "×": ["multiply", "times"], "=": ["equals", "equal"]][wanted] ?? []
        let hits = controls.filter { $0.kind == .button && ($0.name == wanted || words.contains($0.name.lowercased())) }
        return hits.count == 1 ? .press(hits[0].id) : nil
    }
}

/// Everyday commands that work in every app.
enum Common {
    /// These do nothing while a box is open in front of the window.
    static let aboutTheWindow: Set<Action> = Set(["back", "forward", "reload", "new tab", "close tab", "save", "zoom in", "zoom out"].map(Action.key) + [.window(.close), .window(.left), .window(.right)])

    static let keys: [String: String] = [
        "enter": "return", "return": "return", "escape": "escape", "tab": "tab", "space": "space", "spacebar": "space", "space bar": "space",
        "delete": "delete", "backspace": "delete", "page down": "page down", "page up": "page up", "up": "up", "down": "down", "left": "left", "right": "right",
    ]
    static let phrases: [String: Action] = {
        var all: [String: Action] = [
            "scroll down": .scroll(.down), "scroll": .scroll(.down), "scroll up": .scroll(.up), "scroll bit": .scroll(.down), "scroll down bit": .scroll(.down),
            "scroll up bit": .scroll(.up), "scroll to top": .scroll(.top), "go to top": .scroll(.top), "go back up": .scroll(.up), "scroll to bottom": .scroll(.bottom), "go to bottom": .scroll(.bottom), "scroll to end": .scroll(.bottom),
            "scroll all way down": .scroll(.bottom), "scroll all way up": .scroll(.top), "page down": .key("page down"), "page up": .key("page up"),
            "close window": .window(.close), "move window left": .window(.left), "move window right": .window(.right),
            "go back": .key("back"), "go forward": .key("forward"), "reload": .key("reload"), "reload page": .key("reload"), "refresh": .key("reload"),
            "refresh page": .key("reload"), "new tab": .key("new tab"), "open new tab": .key("new tab"), "close tab": .key("close tab"),
            "select all": .key("select all"), "select everything": .key("select all"), "zoom in": .key("zoom in"), "zoom out": .key("zoom out"),
        ]
        for verb in ["copy", "paste", "cut", "undo", "redo", "save"] {
            for rest in ["", " it", " here", " it here"] { all[verb + rest] = .key(verb) }
        }
        return all
    }()

    /// "Close this window" is about the one in front, like "close the window".
    static let skip: Set = ["the", "a", "an", "my", "this", "that", "just"]

    static func match(_ words: [String]) -> Action? {
        let said = words.filter { !skip.contains($0) }
        if let found = phrases[said.joined(separator: " ")] { return found }
        guard said.count > 1, ["press", "hit"].contains(said[0]) else { return nil }
        let name = said.dropFirst().filter { $0 != "key" }.joined(separator: " ")
        return keys[name].map { .key($0) }
    }
}

extension Screen {
    /// The button that works out what these steps have entered in a calculator. "Seven times eight" is only done once "Equals" has been pressed.
    public func equals(after steps: [Step]) -> Int? {
        guard let equals = controls.first(where: { $0.kind == .button && $0.isEnabled && ($0.name == "=" || Speech.plain($0.name) == ["equals"]) }) else { return nil }
        let keys = steps.reversed().prefix { $0.control?.id != equals.id }.compactMap { $0.action == .press($0.control?.id ?? -1) ? $0.control?.name : nil }
        return keys.count > 1 && keys.contains { Int($0) != nil } ? equals.id : nil
    }
}
