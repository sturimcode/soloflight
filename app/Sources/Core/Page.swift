/// Everything the front app offers, written down for the model, and what each name on it stands for.
///
/// The text is cut into parts, from what hardly ever changes to what changes all the time, so only the parts after the first change have to be read again.
public struct Page: Sendable {
    /// What an answer stands for.
    public enum Target: Hashable, Sendable {
        case control(Int), app(String), key(String), scroll(Action.Way)
        /// Write their words where the keyboard is, or select some of what is written there.
        case type, select
        case allDone, takeBack, askWhich, answer, nothing
    }
    /// Why something can't be used right now, although it is what they want.
    public enum Hurdle: Sendable { case gray, behind, chosen }
    public struct Entry: Hashable, Sendable {
        public var target: Target
        public var hurdle: Hurdle?
    }

    /// The app and its menus, without what is gray or checked, because that changes with every click.
    public let menus: String
    /// What the commands were called when that was written, and the menus of those that there was no room for.
    private let listed: Set<String>, left: [String: Unseen], app: String, bundle: String
    private struct Unseen { let menu: String, words: [String] }
    /// What can be seen of the window, also behind an open box, and what is scrolled out of sight.
    public let visible: String, further: String
    /// What each control is called now. No two have the same name.
    public let names: [Int: String]
    /// What it called itself when it got that name, and what it is called in the text that was read, which may be a while ago.
    private let raw: [Int: String], written: [Int: String]
    /// What was out of sight when that was written.
    private let hidden: Set<Int>
    /// Everything that can be answered.
    public private(set) var entries: [String: Entry] = [:]
    /// The names in the order they were written, so that equal ones are always settled the same way.
    public private(set) var order: [String] = []
    /// The commands that are called what their menu is called. Whoever says "Edit > Find" means the "Find…" in there.
    public let namesakes: [(menu: String, command: String)]
    /// How the names of rows begin, as far as it takes to tell them from all others, and how often each name and each beginning is there.
    private var starts: [String: String] = [:], count: [Substring: Int] = [:]

    /// How many letters a name can have, how many are spent on what is out of sight, and how many on the menus or on what can be seen.
    static let longest = 60, budget = 4000, most = 4000
    static let kinds: [Control.Kind: String] = [.field: "field", .checkbox: "switch", .slider: "slider", .menu: "pop-up", .tab: "tab"]
    static let keys = ["Return", "Escape", "Space", "Delete", "Up", "Down", "Left", "Right"]
    static let always: [(String, Target)] = [("type", .type), (selectSome, .select)] + keys.map { ("key \($0)", .key($0.lowercased())) } + [
        ("scroll down", .scroll(.down)), ("scroll up", .scroll(.up)), ("scroll to the top", .scroll(.top)), ("scroll to the bottom", .scroll(.bottom)),
        (takeBack, .takeBack), (allDone, .allDone), ("ask which one", .askWhich), (nothing, .nothing), (question, .answer),
    ]
    public static let selectSome = "only select some of the text", takeBack = "take back the last step", allDone = "all done", nothing = "nothing", question = "just a question"

    /// Whether a command is called what the menu is called that it is in, like "Find…" in "Edit > Find".
    static func isNamesake(_ command: Control) -> Bool {
        let name = command.name.trimmingSuffix { $0 == "\u{2026}" || $0 == "." }
        return command.under == name || command.under.hasSuffix(" > " + name)
    }

    /// A name with what kind of thing it is, as the model knows it.
    static func named(_ name: String, _ kind: Control.Kind) -> String { name + (kinds[kind].map { " [\($0)]" } ?? "") }

    /// A name without what kind of thing it is: "Light (Kitchen)" for "Light (Kitchen) [switch]".
    public static func plain(_ name: String) -> String {
        for kind in kinds.values where name.hasSuffix(" [\(kind)]") { return String(name.dropLast(kind.count + 3)) }
        return name
    }

    /// Whether two of them come to the same. That is the case for a command in two places, like a button and an entry in a menu. A playlist called "Cooking"
    /// isn't "Add to Playlist > Cooking". And to write where the keyboard is means the field that has it. Only in a field for one line, what is in there makes
    /// a difference: the words would go in between, or take its place.
    public func areOne(_ a: String, _ b: String, on screen: Screen) -> Bool {
        if let field = screen.focus.flatMap(screen.control), field.kind == .field, field.isText || screen.isAllSelected || (screen.text ?? field.value).isEmpty,
           Set([a, b].compactMap { entries[$0]?.target }) == [.type, .control(field.id)] { return true }
        if selects(a, on: screen), selects(b, on: screen) { return true }
        func kind(_ name: String) -> Control.Kind? {
            guard case .control(let id)? = entries[name]?.target else { return nil }
            return (screen.control(id) ?? screen.behind.first { $0.id == id })?.kind
        }
        guard let mine = kind(a), let theirs = kind(b) else { return false }
        // Browsers list their tabs in a menu too.
        if Set([mine, theirs]) == [.tab, .command] { return Self.own(a) == Self.own(b) }
        let commands: Set<Control.Kind> = [.button, .command, .checkbox, .menu, .option]
        return commands.isSuperset(of: [mine, theirs]) && (Self.areTwins(a, b) || Self.keys(a) != nil && Self.keys(a) == Self.keys(b))
    }

    /// The keys that a name says do the same, like "Hide Side Bar (⌘B)". Whatever has the same ones is the same command, also when it is called "Toggle Side Bar".
    private static func keys(_ name: String) -> Substring? {
        let name = plain(name)
        guard name.hasSuffix(")"), let start = name.lastIndex(of: "(") else { return nil }
        let keys = name[start...]
        return keys.contains(where: "⌘⌥⌃⇧".contains) ? keys : nil
    }

    /// Whether all they want is something selected. In a text that goes for "Select All" too: how much of it they want is the next question.
    public func selects(_ name: String, on screen: Screen) -> Bool {
        guard entries[Self.selectSome] != nil else { return false }
        if name == Self.selectSome { return true }
        guard case .control(let id)? = entries[name]?.target, let control = screen.control(id), control.kind == .command else { return false }
        return Speech.plain(control.name) == ["select", "all"]
    }

    /// Whether this answer is about writing where the keyboard is, and there is a text there.
    public func writes(_ name: String, on screen: Screen) -> Bool {
        guard let field = screen.focus.flatMap(screen.control), field.isText, let target = entries[name]?.target else { return false }
        return target == .type || target == .control(field.id)
    }

    /// Whether all it does is to make a new line: Return, or "Insert > Paragraph Break".
    private func makesLine(_ name: String, on screen: Screen) -> Bool {
        switch entries[name]?.target {
        case .key("return")?: true
        case .control(let id)?: screen.control(id).map { $0.kind == .command && [["line", "break"], ["paragraph", "break"], ["new", "line"], ["new", "paragraph"]].contains(Speech.plain($0.name).suffix(2)) } ?? false
        default: false
        }
    }

    /// Whether the second is only a part of the first when they want words on a line of their own: the new line comes with the words.
    public func holds(_ name: String, _ other: String, on screen: Screen) -> Bool { writes(name, on: screen) && makesLine(other, on: screen) }

    /// What a person may have to do before they can write in a text: look for the old words, call up the box that replaces them, or make a new line.
    public enum Preparation: Sendable { case find, replace, newLine }

    public func preparation(_ name: String, on screen: Screen) -> Preparation? {
        if makesLine(name, on: screen) { return .newLine }
        guard case .control(let id)? = entries[name]?.target, let command = screen.control(id), command.kind == .command else { return nil }
        let words = Speech.plain(command.name)
        return words.contains("replace") ? .replace : words.contains("find") || words.contains("search") ? .find : nil
    }

    /// Whether these words can be written in that place without this command. The app finds the old ones itself, and it makes the new line. When the old ones
    /// are there several times, or could be out of sight as well, "Find and Replace…" may be for all of them.
    public func isNeedless(_ name: String, toWrite words: String, at place: Place, in text: String, on screen: Screen) -> Bool {
        guard let preparation = preparation(name, on: screen), preparation != .newLine else { return place.isLine && makesLine(name, on: screen) }
        guard case .instead(let old) = place.spot, !Passage.areSame(old, words) else { return false }
        let count = Passage.places(of: old, in: text).count
        return preparation == .replace ? count == 1 && !screen.isTextPartial : count > 0
    }

    /// Whether using this would be one of these steps once more, in the same place or in another one that is called the same.
    public func repeats(_ steps: [Step], _ name: String) -> Bool {
        guard let action = entries[name]?.target.action else { return false }
        return steps.contains { action.repeats($0.action) || Self.areTwins(name, $0.name) }
    }

    /// Whether nothing can come of this here. Nobody can type as long as no field has the keyboard, so "tell Theo I'm late" on a page with chats begins with Theo.
    /// And a box in a toolbar can't get bigger or smaller for somebody who says nothing but that. The one for the size is empty when the selected text has several,
    /// and "a bit bigger" is nothing to write in it. The menus know how to go one step up from any size.
    public func isUseless(_ name: String, for said: String, on screen: Screen) -> Bool {
        if entries[name]?.target == .type { return screen.focus.flatMap(screen.control)?.kind != .field }
        guard Speech.saysHowMuchMore(said), case .control(let id)? = entries[name]?.target, let field = screen.control(id) else { return false }
        return field.kind == .field && field.part == .toolbar && !field.isText && !field.looksUp && !field.isWeb && Lesson.number(in: field) == nil
    }

    /// Whether whoever still wants this has got it already. A field is there to write in, also when what opened it had the same name, so it is only over
    /// once that has been done. And nobody who has got "Zoom In" wants "Zoom Out" next, unless they say so. For that they have to say two things: "back out again"
    /// is only one.
    public func isOver(_ name: String, in ask: Ask, on screen: Screen) -> Bool {
        if let field = field(name, on: screen) { return ask.over.contains { $0.field == field } }
        if let (word, done) = ask.over.lazy.compactMap({ step in Names.opposite(in: name, of: step.name).map { ($0, step.name) } }).first {
            // The "back" in "take me back" was for the step that went back.
            let said = Speech.plain(ask.said), signs = Set(["back", "again", "then", "undo", "reverse", "opposite", "other"]).subtracting(Speech.plain(done))
            if !said.contains(word), !Speech.couldHoldMore(ask.said) || signs.isDisjoint(with: said) { return true }
        }
        guard let id = entries[name]?.target.action.control else { return repeats(ask.over, name) }
        // Where they have been taken is where they are. The name of the site at the top of its pages only leads back to the first one. In a list of what was
        // found, the one with that name is still to be opened.
        if let called = raw[id], ask.over.contains(where: { !$0.isOnlyFound && $0.action.door?.hasOpened(called) ?? false }) { return true }
        return repeats(ask.over, name) && !ask.came.contains(id)
    }

    /// Whether this would write once more where they have already got what they wanted.
    public func isFilled(_ name: String, in ask: Ask, on screen: Screen) -> Bool { field(name, on: screen).map(ask.filled.contains) ?? false }

    /// The field that this writes in.
    private func field(_ name: String, on screen: Screen) -> Int? {
        guard let target = entries[name]?.target else { return nil }
        return (target == .type ? screen.focus : target.action.control).flatMap(screen.control).flatMap { $0.kind == .field ? $0.id : nil }
    }

    /// Whether two names say the same and only stand in different places, like the button "Zoom In" and "View > Zoom In", or the top of a column, "Sort by Name",
    /// and "View > Sort By > Name". Or an entry and its menu the other way round, like "list view" and "View > as List".
    public static func areTwins(_ a: String, _ b: String) -> Bool {
        let (mine, theirs) = (own(a), own(b))
        func isEnd(_ words: [String], of name: String) -> Bool { !words.isEmpty && Speech.plain(plain(name)).suffix(words.count).elementsEqual(words) }
        func isTurned(_ words: [String], _ name: String) -> Bool {
            let path = plain(name).split(separator: " > ").map { Speech.plain(String($0)) }
            guard path.count > 1, !path[path.count - 1].isEmpty, !path[path.count - 2].isEmpty else { return false }
            return words.elementsEqual(path[path.count - 1].filter { $0 != "as" } + path[path.count - 2]) { $0 == $1 || $0 + "s" == $1 || $1 + "s" == $0 }
        }
        return a == b || (mine.count >= theirs.count ? isEnd(mine, of: b) : isEnd(theirs, of: a)) || isTurned(mine, b) || isTurned(theirs, a)
    }

    /// Whether a name says everything another one says and more, and all of the rest was said too. "Turn it to the left" means "Rotate Left" and not "Rotate".
    /// Of small words it takes at least one that was said, or "Zoom" would turn into "Zoom In".
    public func says(_ name: String, moreThan other: String, of said: Set<String>) -> Bool {
        guard case .control = entries[name]?.target, case .control = entries[other]?.target else { return false }
        let (long, short) = (Self.own(name), Self.own(other))
        guard !short.isEmpty, long.count > short.count,
              let start = (0...(long.count - short.count)).first(where: { long[$0..<($0 + short.count)].elementsEqual(short) }) else { return false }
        let rest = long[..<start] + long[(start + short.count)...]
        return rest.contains(where: said.contains) && rest.allSatisfy { said.contains($0) || Self.little.contains($0) }
    }

    /// Whether they mean something that a menu lists, and not the way to make another one in the same menu: "Add to Album > Lake House" and "Add to Album > New Album…",
    /// for whoever names the lake house and never says "new". Nor the way to look for one: "Open Recent > Trip.txt" and "Open…".
    public func isListed(_ name: String, besides other: String, of said: Set<String>) -> Bool {
        guard case .control = entries[name]?.target, case .control = entries[other]?.target else { return false }
        let (a, b) = (Self.plain(name).split(separator: " > "), Self.plain(other).split(separator: " > ")), (mine, new) = (Self.own(name), Self.own(other))
        if a.count == b.count + 1, a.dropLast(2) == b.dropLast(), other.hasSuffix("\u{2026}"), !new.isEmpty, Speech.plain(String(a[a.count - 2])).starts(with: new) {
            // What a file is called ends in what kind of file it is, and hardly anybody says that.
            let file = String(a.last!), name = Speech.plain(String(file.dropLast(Written.ending(of: file)?.count ?? 0)))
            return name.contains(where: said.contains) && name.allSatisfy { said.contains($0) || Self.little.contains($0) }
        }
        guard a.count > 1, a.dropLast() == b.dropLast(), let first = new.first, ["new", "create"].contains(first), said.isDisjoint(with: ["new", "create", "make", "start"]) else { return false }
        return mine.contains(where: said.contains) && mine.allSatisfy { said.contains($0) || Self.little.contains($0) }
    }

    /// Whether only one of two things that are called the same goes by what they said: the "Lock this card" next to the credit card, for whoever has said "credit" and
    /// not "debit".
    public func isSaid(_ name: String, ratherThan other: String, by said: Set<String>) -> Bool {
        guard case .control(let a)? = entries[name]?.target, case .control(let b)? = entries[other]?.target, a != b, let same = raw[a], same == raw[b] else { return false }
        let (mine, theirs) = (Set(Speech.plain(Self.plain(name))).subtracting(Self.little), Set(Speech.plain(Self.plain(other))).subtracting(Self.little))
        return !mine.subtracting(theirs).isDisjoint(with: said) && theirs.subtracting(mine).isDisjoint(with: said)
    }

    /// Words that say nothing about which one it is.
    private static let little: Set = ["a", "an", "the", "to", "in", "on", "of", "for", "with", "and"]

    /// What something is called itself, without the menus it is in.
    private static func own(_ name: String) -> [String] { Speech.plain(String(plain(name).split(separator: " > ").last ?? "")) }

    /// `old` is the page the model has read, when only a little is different since. Its text stays, and what still calls itself the same keeps its name.
    /// `known` is one with the same menus, when only the window is new.
    public init(_ screen: Screen, apps: [String], since old: Page? = nil, menusOf known: Page? = nil) {
        // The app's own answers come first. Nothing on a page can take their place by being called the same.
        let own = Self.always.filter { $0.1 != .select || screen.writing != nil && !screen.isShell } + apps.map { ("open \($0)", .app($0)) }
        let raw = Dictionary(screen.controls.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        self.raw = raw
        // By its old name, "Play" would be the button that says "Pause" now.
        let same = old.map { old in old.names.filter { id, _ in old.raw[id] == raw[id] } } ?? [:]
        let paths = Self.paths(screen.commands)
        var names = Self.names(of: screen.controls, keeping: same, besides: own.map(\.0) + paths.map(\.whole))
        for (command, path) in zip(screen.commands, paths) { names[command.id] = path.whole }
        (app, bundle) = (screen.app, screen.bundle)
        (menus, listed, left) = (old ?? known).map { ($0.menus, $0.listed, $0.left) } ?? Self.menus(screen)
        let window = Self.window(screen, names), hidden = Set(screen.controls.filter { !$0.isSeen }.map(\.id))
        visible = old?.visible ?? window.visible
        // What is out of sight is found a little later than the window, and more of it may load after that.
        let isKnown = old.map { $0.hidden.symmetricDifference(hidden).count <= $0.hidden.count / 4 } ?? false
        (further, self.hidden) = isKnown ? (old!.further, old!.hidden) : (window.further, hidden)
        self.names = names
        written = old?.written ?? names
        namesakes = screen.commands.filter(Self.isNamesake).map { ($0.under, names[$0.id]!) }
        for (name, target) in own { add(name, target, nil) }
        for command in screen.commands { add(names[command.id]!, .control(command.id), command.isEnabled ? nil : .gray) }
        for control in screen.controls {
            let name = Self.named(names[control.id]!, control.kind)
            add(name, .control(control.id), !control.isEnabled ? .gray : control.isChosen && control.kind != .field ? .chosen : nil)
        }
        for control in screen.behind where control.isSeen { add(Self.line(control.name, 40), .control(control.id), .behind) }
        let parts = order.map { ($0, Self.parts(of: $0)) }
        for (name, parts) in parts { for part in parts + [name[...]] { count[part, default: 0] += 1 } }
        let rows = Set(screen.controls.filter { $0.kind == .row }.map { names[$0.id]! })
        for (name, parts) in parts where rows.contains(name) { starts[name] = first(parts, count: 1) }
    }

    /// How a name of several parts begins, as far as it takes to tell it from all others: "Snapshots" of "Snapshots, Today at 11:41 PM, --, Folder". Hardly
    /// anybody would say more than that about a row, or about something that isn't there any more because it has been opened.
    public func start(of name: String) -> String? { entries[name] == nil ? first(Self.parts(of: name), count: 0) : starts[name] }

    private func first(_ parts: [Substring], count wanted: Int) -> String? {
        parts.first { (count[$0] ?? 0) == wanted && $0.contains(where: \.isLetter) }.map(String.init)
    }

    private static func parts(of name: String) -> [Substring] { name.ranges(of: ", ").map { name[..<$0.lowerBound] } }

    private mutating func add(_ name: String, _ target: Target, _ hurdle: Hurdle?) {
        guard entries[name] == nil else { return }
        entries[name] = Entry(target: target, hurdle: hurdle)
        order.append(name)
    }

    /// Whether the app still has the menus that were read, but for a few entries that come and go, such as the tabs that are open. A menu within a menu can hold
    /// something else for everything that is selected, like "Open With", so it only counts once.
    public func hasSameMenus(as screen: Screen) -> Bool {
        guard bundle == screen.bundle, app == screen.app else { return false }
        let new = Set(Self.paths(screen.commands).map(\.whole))
        let other = Set(listed.symmetricDifference(new).map { path in Self.menu(of: path).map { $0.contains(" > ") ? $0 : path } ?? path })
        return other.count <= max(listed.count, new.count) / 10
    }

    /// Whether this is still the window that was read, with a few things different. If not, it has to be read again.
    public static func isSameWindow(_ old: Screen, _ new: Screen) -> Bool {
        guard old.bundle == new.bundle, old.windowID == new.windowID else { return false }
        let now = Dictionary(new.controls.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), before = Dictionary(old.controls.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let seen = old.controls.filter(\.isSeen), lost = seen.count { now[$0.id]?.isSeen != true }, come = new.controls.count { $0.isSeen && before[$0.id]?.isSeen != true }
        let other = seen.count { control in now[control.id].map { $0.name != control.name || $0.value != control.value } ?? false }
        return lost + come + other <= max(3, seen.count / 4)
    }

    // MARK: names

    /// One line, cut off where it gets too long.
    static func line(_ text: String, _ most: Int) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count <= most ? line : line.prefix(most - 1) + "…"
    }

    /// Its first words, as many as there is room for.
    static func opening(_ text: String, _ most: Int) -> String {
        let line = line(text, .max)
        guard line.count > most else { return line }
        let start = line.prefix(most - 1), last = line[start.endIndex] == " " ? nil : start.lastIndex(of: " ")
        return (last.map { start[..<$0] } ?? start) + "\u{2026}"
    }

    /// "Output volume, Output volume" is one name.
    static func once(_ name: String) -> String {
        let parts = name.split(separator: ", ", omittingEmptySubsequences: false)
        return parts.count > 1 && Set(parts).count == 1 ? String(parts[0]) : name
    }

    package static func describes(_ text: String) -> Bool {
        text.split { !$0.isLetter }.contains { word in
            word.contains { !$0.isASCII } || word.count >= 2 && word.allSatisfy(\.isUppercase) || word.count >= 3 && !Units.isSaid(word.lowercased())
        }
    }

    /// When two things have the same name, what stands next to them or the heading above them tells them apart. A number does it if nothing else can.
    /// `besides` are names that are taken already.
    static func names(of controls: [Control], keeping old: [Int: String] = [:], besides taken: [String] = []) -> [Int: String] {
        var same: [String: [Int]] = [:], used: [String: Int] = [:], rows: [Int: [String]] = [:], out: [Int: String] = [:]
        var given = Set(taken).union(controls.compactMap { control in old[control.id].map { named($0, control.kind) } })
        let short = controls.map { line(once($0.name), longest) }
        // What can be seen gets its names first, so that nothing found out of sight later changes them.
        for seen in [true, false] {
            let group = controls.indices.filter { controls[$0].isSeen == seen }
            guard !group.isEmpty else { continue }
            for i in group {
                let control = controls[i]
                same[named(short[i], control.kind), default: []].append(i)
                if control.row != 0 { rows[control.row, default: []].append(short[i]) }
            }
            var details: [Int: String] = [:]
            for peers in same.values where peers.count > 1 && controls[peers.last!].isSeen == seen {
                var count: [String: Int] = [:]
                let choices = peers.map { i in
                    let control = controls[i], row = rows[control.row]?.first { $0 != short[i] }
                    let texts = [control.near, row ?? "", control.under].filter { !$0.isEmpty && $0 != short[i] }.map { line($0, 50) }
                    for text in Set(texts) { count[text, default: 0] += 1 }
                    return texts
                }
                for (i, texts) in zip(peers, choices) { details[i] = texts.first { count[$0] == 1 && describes($0) } }
            }
            for i in group {
                let control = controls[i], plain = short[i]
                if let name = old[control.id] { out[control.id] = name; continue }
                let name = details[i].map { "\(plain) (\($0))" } ?? plain
                // "Search [field]" and the button "Search" can't be mixed up.
                func whole(_ name: String) -> String { named(name, control.kind) }
                func numbered() -> String { used[whole(name)] == 1 ? name : "\(name) #\(used[whole(name)]!)" }
                // Something can call itself "Track #2", and then no other one gets that name.
                repeat { used[whole(name), default: 0] += 1 } while used[whole(name)]! > 1 && same[whole(numbered())] != nil || !given.insert(whole(numbered())).inserted
                out[control.id] = numbered()
            }
        }
        return out
    }

    // MARK: the app

    /// The commands nearly every Mac app has. They stand in the instructions once, so they don't have to be read again for every app.
    public static let usual: [(String, [String])] = [
        ("Edit", ["Undo", "Redo", "Cut", "Copy", "Paste", "Delete", "Select All", "Start Dictation", "Emoji & Symbols"]),
        ("Edit > Writing Tools", ["Show Writing Tools", "Proofread", "Rewrite", "Make Friendly", "Make Professional", "Make Concise", "Summarize", "Create Key Points", "Make List", "Make Table", "Compose…"]),
        ("Edit > AutoFill", ["Contact…", "Passwords…", "Credit Card…"]),
        ("Window", ["Minimize", "Minimize All", "Zoom", "Zoom All", "Fill", "Center", "Bring All to Front", "Arrange in Front", "Remove Window from Set"]),
        ("Window > Move & Resize", ["Left", "Right", "Top", "Bottom", "Top Left", "Top Right", "Bottom Left", "Bottom Right", "Left & Right", "Right & Left", "Top & Bottom", "Bottom & Top", "Quarters",
                                    "Left & Quarters", "Right & Quarters", "Top & Quarters", "Bottom & Quarters", "Halves", "Arrange", "Return to Previous Size"]),
        ("Window > Full Screen Tile", ["Left of Screen", "Right of Screen"]),
    ]
    private static let isUsual = Set(usual.flatMap { menu, commands in commands.map { "\(menu) > \($0)" } })

    /// What the commands are called, after the menus they are in. Only those that can't be told apart any other way keep their own names.
    private static func paths(_ commands: [Control]) -> [(menu: String, name: String, whole: String)] {
        let short = commands.map { [Names.general($0.name), Names.general($0.name, marked: true), $0.name].map { line($0, 60) } }
        var count: [[String]: Int] = [:]
        for (command, names) in zip(commands, short) { for name in Set(names) { count[[command.under, name], default: 0] += 1 } }
        return zip(commands, short).map { command, short in
            // The names of two documents can be the same up to there, and then it takes all of them.
            let name = short.first { count[[command.under, $0]] == 1 } ?? line(command.name, .max)
            return (command.under, name, "\(command.under) > \(name)")
        }
    }

    /// The menu a command is in, with the ones that one is in.
    private static func menu(of path: String) -> String? { path.ranges(of: " > ").last.map { String(path[..<$0.lowerBound]) } }

    /// The menus of a big app don't all fit. What is in the menu bar's own menus comes first, and then the shortest of the menus within them: those with dozens
    /// of entries are mostly shapes, symbols or languages. The others are only named, and shown once the model reaches for something in them.
    private static func menus(_ screen: Screen) -> (text: String, listed: Set<String>, left: [String: Unseen]) {
        var lines: [(text: String, menu: String, paths: [String])] = []
        let paths = paths(screen.commands)
        for (menu, name, path) in paths where !isUsual.contains(path) {
            if menu == lines.last?.menu {
                lines[lines.count - 1].text += " | \(name)"
                lines[lines.count - 1].paths.append(path)
            } else { lines.append(("\(menu): \(name)", menu, [path])) }
        }
        var room = most, isIn: Set<Int> = []
        func size(_ i: Int) -> (Int, Int, Int) { (lines[i].menu.contains(" > ") ? 1 : 0, lines[i].text.count, i) }
        for i in lines.indices.sorted(by: { size($0) < size($1) }) where lines[i].text.count < room {
            room -= lines[i].text.count + 1
            isIn.insert(i)
        }
        let text = lines.indices.map { isIn.contains($0) ? lines[$0].text : "\(lines[$0].menu): \u{2026}" }.joined(separator: "\n")
        let left = lines.indices.filter { !isIn.contains($0) }.flatMap { i in
            let menu = lines[i].menu, above = Self.menu(of: menu).map { $0.count + 3 } ?? 0
            return lines[i].paths.map { ($0, Unseen(menu: menu, words: Speech.plain(String($0.dropFirst(above))))) }
        }
        return ("App: \(screen.app)\n\nMenus, besides the usual ones:\n" + text, Set(paths.map(\.whole)), Dictionary(left, uniquingKeysWith: { a, _ in a }))
    }

    /// The menus that the model has to see before it can tell, when it has only read what they are called: those that its answers are in, and as long as none of
    /// its answers is a good one, those with their words in them.
    public func unseenMenus(of answers: [(name: String, chance: Double)], said: String, isUnsure: Bool) -> [String] {
        guard !left.isEmpty else { return [] }
        var sums: [String: Double] = [:]
        for one in answers { if let unseen = left[one.name] { sums[unseen.menu, default: 0] += one.chance } }
        let reached = sums.filter { $0.value >= 0.1 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key)
        return Array((reached + (isUnsure ? unseenMenus(with: said).filter { !reached.contains($0) } : [])).prefix(3))
    }

    /// The ones with a command that has the most of their words in it, or in the name of its menu. All of the menu is shown then, because the command next to it
    /// can be the one they mean. That takes time to read, so it is never more than two.
    private func unseenMenus(with said: String) -> [String] {
        let heard = Set(Speech.plain(said)).filter { !Speech.empty.contains($0) && !Names.common.contains($0) }
        var best: [String: (count: Int, share: Double)] = [:]
        for unseen in left.values {
            let count = heard.count { word in unseen.words.contains { Names.areAlike($0, word) } }, share = Double(count) / Double(unseen.words.count)
            if count > 0, (count, share) > best[unseen.menu] ?? (0, 0) { best[unseen.menu] = (count, share) }
        }
        let most = best.values.map(\.count).max()
        return best.filter { $0.value.count == most }.sorted { ($1.value.share, $0.key) < ($0.value.share, $1.key) }.prefix(2).map(\.key)
    }

    /// What is in one of the menus.
    func menu(_ menu: String, on screen: Screen) -> String {
        "\(menu): " + screen.commands.filter { $0.under == menu }.compactMap { names[$0.id].map { String($0.dropFirst(menu.count + 3)) } }.joined(separator: " | ")
    }

    /// Drops whole lines from the end of a text that is too long. What stood there can still be named.
    private static func cut(_ text: String) -> String {
        guard text.count > most else { return text }
        return text.prefix(most).split(separator: "\n").dropLast().joined(separator: "\n")
    }

    // MARK: the window

    /// One control as it stands in the text: "Light (Kitchen) [switch] = on".
    static func item(_ control: Control, _ name: String) -> String {
        var out = named(name, control.kind)
        // A button has none, but for the two that say where they lead.
        if !control.value.isEmpty { out += " = " + line(control.value, control.kind == .button ? 170 : 40) }
        // Which rows are selected stands beside the words, together with everything else that changes often.
        if control.isChosen, control.kind != .row { out += " (selected)" }
        if !control.isEnabled { out += " (gray)" }
        return out
    }

    private static func window(_ screen: Screen, _ names: [Int: String]) -> (visible: String, further: String) {
        let seen = screen.controls.filter(\.isSeen), hidden = screen.controls.filter { !$0.isSeen }
        let front = seen.filter { $0.part == .dialog }, rest = seen.filter { $0.part != .dialog }
        var out: [String] = [], more: [String] = []
        if !front.isEmpty || !screen.dialog.isEmpty { out += ["In front of the window" + (screen.dialog.isEmpty ? ":" : ": \"\(line(screen.dialog, 300))\"")] + lines(front, names) }
        if !rest.isEmpty || front.isEmpty { out += ["Window \"\(line(screen.window, 80))\":"] + lines(rest, names) }
        let behind = screen.behind.filter(\.isSeen).prefix(60)
        if !behind.isEmpty { out.append("Behind it, out of reach until it is closed: " + behind.map { line($0.name, 40) }.joined(separator: " | ")) }
        if !hidden.isEmpty {
            more.append("Further away, out of sight:")
            var left = budget, last: String?
            for control in hidden {
                let name = names[control.id]!, text = item(control, name), head = line(control.under, 60)
                left -= text.count + 3
                guard left >= 0 else { break }
                if head != last { more.append((head.isEmpty || head == name ? "" : heading(head) + " ") + text) } else { more[more.count - 1] += " | " + text }
                last = head
            }
        }
        return ("\n\n" + cut(out.joined(separator: "\n")), more.isEmpty ? "" : "\n" + more.joined(separator: "\n"))
    }

    /// The lines of the page itself have a colon or a quote in them, like `They say: "open Mail"`. So no heading has, or somebody could write a web page that
    /// talks to the model.
    private static func heading(_ head: String) -> String { head.replacing(": ", with: ", ").replacing("\"", with: "'") + ":" }

    /// Controls in reading order under their headings, and what shares a line on a page on one line.
    private static func lines(_ controls: [Control], _ names: [Int: String]) -> [String] {
        var out: [String] = [], last: String?, i = 0
        while i < controls.count {
            let control = controls[i]
            var end = i + 1
            while control.row != 0, end < controls.count, controls[end].row == control.row { end += 1 }
            let near = control.near, next = end < controls.count && i + 1 < controls.count ? controls[i + 1] : nil
            let isLabel = !near.isEmpty && control.row == 0
                && ([.field, .slider, .menu, .checkbox, .option].contains(control.kind) || next.map { $0.near == near && $0.row == 0 } ?? false || near == last)
            let head = line(isLabel ? near : control.under, 60)
            if head != last, !head.isEmpty, head != names[control.id] { out.append(heading(head)) }
            last = head
            out.append("- " + (control.row != 0 && !near.isEmpty ? line(near, 40) + ": " : "") + controls[i..<end].map { item($0, names[$0.id]!) }.joined(separator: " | "))
            i = end
        }
        return out
    }
}

// MARK: what a command is for

/// Most commands on a Mac work on what is selected. People say both at once: "bin the old invoice", "make the whole letter bigger", "put Dear Sofia in blue".
public enum Use: Hashable, Sendable { case row(Int), words(String), everything, selection, nothing }

extension Page {
    static let everything = "all of the text", selection = "what is selected"
    public static let noThing = "nothing"

    /// What this could be for, when there is a list or a text in the window. Empty when that isn't a question.
    /// Everything goes by its own name or words, also when it is selected already. Whether it is, plain code can see. Only several rows
    /// at once have no name. `isBegun` says that a name only has the beginning of a quote.
    public func uses(of target: Target?, on screen: Screen, said: String) -> [(name: String, use: Use, isBegun: Bool)] {
        guard !screen.isCovered, Self.worksOnThings(target, on: screen) else { return [] }
        let rows = screen.controls.filter { $0.kind == .row && $0.part != .sidebar && !$0.isWeb && $0.isEnabled }, text = screen.writing
        guard !rows.isEmpty || text != nil else { return [] }
        if target == .select { return texts(of: screen, said: said, in: [(Self.everything, .everything, false)]) }
        var out: [(name: String, use: Use, isBegun: Bool)] = rows.count(where: \.isChosen) > 1 ? [(Self.selection, .selection, false)] : []
        out += (text != nil ? [(Self.everything, .everything, false)] : []) + [(Self.noThing, .nothing, false)] + rows.compactMap { row in names[row.id].map { ($0, .row(row.id), false) } }
        // With nothing selected, "this folder" is the one that is open.
        if rows.contains(where: \.holds), !rows.contains(where: \.isChosen), !screen.window.isEmpty, !out.contains(where: { $0.name == screen.window }) { out.append((screen.window, .nothing, false)) }
        return texts(of: screen, said: said, in: out)
    }

    /// Everything in the text that has the keyboard, behind what there is besides.
    private func texts(of screen: Screen, said: String, in all: [(name: String, use: Use, isBegun: Bool)]) -> [(name: String, use: Use, isBegun: Bool)] {
        guard let text = screen.writing else { return all }
        var out = all
        /// All of a long text would have to be compared for that, so its length comes first.
        func isEverything(_ words: String) -> Bool { words.utf8.count > text.utf8.count / 3 && Passage.areSame(words, text) }
        /// Each goes by its first words, and by the kind of thing it is. What people call a line can be a sentence, and one sentence can be a paragraph.
        /// When they say themselves that it is a sentence or a paragraph, that is what counts.
        func add(_ kind: String, _ things: [(title: Range<String.Index>, all: Range<String.Index>)], in text: String, least: Int = 4) {
            for (title, thing) in zip(Passage.titles(of: things.map(\.title), in: text, least: least), things) {
                // The model says "the words" for a single one too, like in the examples.
                let words = Self.line(String(text[thing.all]), .max), name = "the \(kind == "word" ? "words" : kind) \"\(title)\""
                guard !title.isEmpty, !out.contains(where: { $0.name == name }), !isEverything(words) else { continue }
                // They say "Dear Sofia", and the line is "Dear Sofia,". Selecting either one takes the comma along, so these are two names for one thing.
                let same = out.lazy.compactMap { if case .words(let other) = $0.use, abs(other.utf8.count - words.utf8.count) < 5, Passage.areSame(other, words) { other } else { nil } }.first
                out.append((name, .words(same ?? words), true))
            }
        }
        if screen.hasSelectedText, !screen.isAllSelected, let words = screen.selected { add("words", [(words.startIndex..<words.endIndex, words.startIndex..<words.endIndex)], in: words, least: 9) }
        for words in Passage.quotes(from: said, in: text) { add("words", [(words.startIndex..<words.endIndex, words.startIndex..<words.endIndex)], in: words, least: 9) }
        let counted = Speech.lines(in: said, of: text, at: screen.cursor?.lowerBound)
        for kind in ["word", "sentence", "line", "paragraph"] { add(kind, counted.filter { $0.kind == kind }.map { ($0.place, $0.place) }, in: text) }
        let sentences = Passage.about(said, in: text) + Passage.main(of: text), starts = sentences.filter { !$0.isLine && $0.words.lowerBound == $0.line.lowerBound }, extent = Speech.extent(in: said)
        func meant(_ one: Passage.Sentence, as kind: String) -> (title: Range<String.Index>, all: Range<String.Index>) { (one.words, (extent ?? kind) == "paragraph" ? one.line : one.words) }
        add("sentence", sentences.map { meant($0, as: "sentence") }, in: text)
        add("line", sentences.map { meant($0, as: "line") } + starts.map { ($0.line, extent == "sentence" ? $0.words : $0.line) }, in: text)
        add("paragraph with", sentences.map { meant($0, as: "paragraph") }, in: text)
        return out
    }

    /// What can be used in the menus and around the list while nothing is selected in it, like "New Folder" and "Sort by Name", and what can't, like "Rename".
    /// The first kind works in the folder that is open, and not on what is selected. Every app keeps that up to date by itself, only a little late. And what is
    /// selected can be out of sight. Whether Copy can be used shows if there is really nothing. Empty when this isn't a moment to tell.
    public func usableForNothing(on screen: Screen) -> [String: Bool] {
        let rows = screen.controls.filter { $0.kind == .row && $0.part != .sidebar }
        guard screen.hasFreshCommands, !rows.isEmpty, !rows.contains(where: \.isChosen), !screen.hasFieldInFocus,
              screen.commands.contains(where: { $0.name == "Copy" && !$0.isEnabled }) else { return [:] }
        let all = (screen.commands + screen.controls).filter { Self.worksOnThings(.control($0.id), on: screen) && !Self.takesTheFolder($0.name) }
        return Dictionary(all.compactMap { one in names[one.id].map { (Self.named($0, one.kind), one.isEnabled) } }) { a, _ in a }
    }

    /// With nothing selected, these take the folder that is open instead. Some say so themselves, like "Quick Look “Trip”". If one is missing here, the folder
    /// they name gets opened first, and then the command is about that one as well.
    private static func takesTheFolder(_ command: String) -> Bool {
        Names.general(command) != command || ["Open", "Open in New Tab", "Open in New Window", "Get Info", "Show Inspector", "Get Summary Info", "Add to Sidebar", "Add to Dock", "Share…"].contains(command)
    }

    /// The folders in the list that they have named, and the one that is open. That is where a command can happen that needs nothing selected. Empty when they
    /// haven't named one, and nil when the list doesn't say what is a folder. In Finder's columns the open one is in the list too.
    public func folders(in ask: Ask, on screen: Screen) -> [(name: String, use: Use, isBegun: Bool)]? {
        let all = screen.controls.filter { $0.kind == .row && $0.part != .sidebar && $0.holds }, heard = Speech.plain(ask.said), counted = Set(ask.counted.compactMap(\.control))
        guard !all.isEmpty, !screen.window.isEmpty else { return nil }
        let others = all.filter { !($0.isChosen && $0.name == screen.window) }
        let named = others.filter { counted.contains($0.id) || Self.isMentioned(String($0.name.prefix { $0 != "," }), by: heard) }.compactMap { row in names[row.id].map { ($0, Use.row(row.id), false) } }
        return named.isEmpty ? [] : named + [(screen.window, .nothing, false)]
    }

    /// The chats, lists and albums they have named, and the one that is open, for what happens in the open one: "put soap on the groceries" while the errands are open.
    /// `words` are what goes into a field, and a name in there is only written. Empty when they haven't named another one, or when this happens nowhere in particular.
    public func places(for target: Target, writing words: String? = nil, in ask: Ask, on screen: Screen) -> [(name: String, use: Use, isBegun: Bool)] {
        let field = words == nil ? nil : target == .type ? screen.focus.flatMap(screen.control) : target.action.control.flatMap(screen.control)
        guard screen.dialog.isEmpty, !screen.controls.contains(where: { $0.part == .dialog || $0.part == .menu }) else { return [] }
        if let field { if field.looksUp || field.isInRow || field.part == .toolbar || field.isInPlace { return [] } } else { guard Self.happensInside(target, on: screen) else { return [] } }
        // Beside a list with one chosen entry, the only field there is belongs to that one, also when the list isn't a sidebar.
        let isAlone = field.map { field in !screen.controls.contains { $0.kind == .field && $0.id != field.id && !$0.looksUp && $0.part != .toolbar } } ?? false
        let lists = Dictionary(grouping: screen.controls.filter { $0.kind == .row && !$0.holds }) { [$0.part == .sidebar ? "sidebar" : "\($0.part)", $0.part == .sidebar ? "" : $0.under] }
        let rows = lists.filter { key, rows in key[0] == "sidebar" || isAlone && rows.count(where: \.isChosen) == 1 }.flatMap(\.value).sorted { $0.id < $1.id }
        let now = rows.filter(\.isChosen), open = now.first.flatMap { names[$0.id] } ?? screen.window
        guard !rows.isEmpty, now.count < 2, !open.isEmpty else { return [] }
        // What goes into the field says nothing about where that is, unless it is just all they have said.
        let outside = words.map { Names.rest(of: ask.said, besides: $0) } ?? [], heard = outside.isEmpty ? Speech.plain(ask.said) : outside
        // "Move to > Receipts" says itself where that is.
        let command = Speech.plain(target.action.control.flatMap(screen.control).map { "\($0.under) \($0.name)" } ?? "")
        let named = rows.filter { row in
            let title = Self.title(of: row.name)
            return !row.isChosen && !Names.areSame(title, screen.window) && Self.isMentioned(title, by: heard) && !Set(Speech.plain(title)).isSubset(of: command)
        }.compactMap { row in names[row.id].map { ($0, Use.row(row.id), false) } }
        return named.isEmpty ? [] : named + [(open, .nothing, false)]
    }

    /// What an entry is called, without what is only told about it: "Priya Raman" of "Unread, Priya Raman, Haha ok".
    package static func title(of row: String) -> String {
        let parts = row.split(separator: ",").map { $0.trimming(" ") }
        return parts.first { !["unread", "pinned", "new", "muted", "draft"].contains($0.lowercased()) } ?? row
    }

    /// Menu commands and buttons for what a chat, a list or an album holds. Those that show something else, and those around the window, happen nowhere in it.
    private static func happensInside(_ target: Target, on screen: Screen) -> Bool {
        guard case .control(let id) = target, let control = screen.control(id), !control.isInRow, !looks(control) else { return false }
        return switch control.kind {
        case .command: !["Window", "Help", "Go", "History", screen.app].contains(control.under.split(separator: " > ").first.map(String.init) ?? "")
        case .button: !Trail.isWay(control, on: screen)
        default: false
        }
    }

    /// Whether they said a word of this name. Words like "the" and "in" don't count.
    package static func isMentioned(_ name: String, by heard: [String]) -> Bool {
        Speech.plain(name).contains { word in heard.contains { Names.areAlike($0, word) && !Names.common.contains($0) } }
    }

    /// Menu commands do, and what stands in a toolbar, and the buttons around a list. A button in one of its rows is about that row.
    private static func worksOnThings(_ target: Target?, on screen: Screen) -> Bool {
        if [.key("delete"), .select].contains(target) { return true }
        guard case .control(let id) = target, let control = screen.control(id), !control.isInRow, !control.isWeb else { return false }
        // Fonts, sizes and colors stand above a text or beside it. Around a list, only what is in the toolbar is about the rows.
        let isNearText = screen.writing != nil && control.part != .sidebar
        switch control.kind {
        case .command: return true
        case .button: return control.part == .toolbar && !Trail.isWay(control, on: screen) || control.part == .content
        case .checkbox, .menu: return control.part == .toolbar || isNearText
        case .option, .slider: return isNearText
        case .field: return isNearText && !control.isText && !control.looksUp
        case .link, .tab, .row, .app: return false
        }
    }

    /// Whether using it does something in this window, other than looking for things. Those say nothing about where a thing is.
    public func isHere(_ name: String, on screen: Screen) -> Bool {
        guard let target = entries[name]?.target, target.action.doesSomething else { return false }
        if case .open = target.action { return false }
        let control = target.action.control.flatMap(screen.control) ?? (target == .type ? screen.focus.flatMap(screen.control) : nil)
        return control.map { !Self.looks($0) } ?? true
    }
    private static let searches: Set = ["find", "search", "filter", "lookup"]
    private static func looks(_ control: Control) -> Bool { control.looksUp || !Set(Speech.plain(control.name)).isDisjoint(with: searches) }

    /// What can lead somewhere else on this site: its links, its buttons and what is in its lists. Empty when the window doesn't show a web page.
    public func ways(on screen: Screen) -> [String] {
        order.filter { name in
            guard case .control(let id) = entries[name]?.target, let control = screen.control(id), control.isWeb, control.isEnabled else { return false }
            return [.link, .button, .tab, .row].contains(control.kind) && !Self.looks(control)
        }
    }

    /// Whether this only leads to a search in the window or in its app. What somebody types at the top of a browser leads to the web.
    public static func onlyLooks(_ action: Action, on screen: Screen) -> Bool {
        let id: Int? = if case .type = action { screen.focus } else { action.control }
        return id.flatMap(screen.control).map { looks($0) && ($0.part != .toolbar || Set(Speech.plain($0.name)).isDisjoint(with: ["address", "url"])) } ?? false
    }

    /// What fits best here, the way the second lesson has it: "Find… (menu)", "Search (field)". Another app isn't here.
    public func short(_ pick: Pick, on screen: Screen) -> String {
        let real = pick.goal ?? (pick.action.doesSomething ? Option(pick.name, pick.action, sure: 0) : pick.options.first { $0.action.doesSomething })
        switch real?.action {
        case .press(let id), .double(let id), .set(let id, _): return screen.control(id).map(called) ?? Self.nothing
        case .type: return screen.focus.flatMap(screen.control).map(called) ?? Self.nothing
        default: return Self.nothing
        }
        func called(_ control: Control) -> String {
            let kind = switch control.kind { case .command, .menu, .tab, .app: "menu"; case .button, .option: "button"; case .checkbox: "switch"; case .field: "field"; case .slider: "slider"; case .row: "row"; case .link: "link" }
            return "\(Self.line(control.name, 50)) (\(kind))"
        }
    }

    /// What is selected at this moment, in a few words.
    public func selected(on screen: Screen) -> String {
        let rows = screen.controls.filter { $0.kind == .row && $0.part != .sidebar && $0.isChosen }.prefix(3).map { Self.line(names[$0.id] ?? $0.name, 50) }
        if screen.writing != nil, let text = screen.selected, screen.hasSelectedText { return screen.isAllSelected ? Self.everything : "\"\(Self.line(text, 40))\"" }
        return rows.isEmpty ? "nothing" : rows.joined(separator: ", ")
    }
}

extension Page.Target {
    /// What using it does, as long as nothing more is known: how far, which words, or whether to open it.
    public var action: Action {
        switch self {
        case .control(let id): .press(id)
        case .app(let name): .open(app: name)
        case .key(let key): .key(key)
        case .scroll(let way): .scroll(way)
        case .type: .type("")
        case .select: .select("")
        case .takeBack: .takeBack
        case .allDone, .nothing: .finished
        case .askWhich: .askWhich
        case .answer: .answer
        }
    }
}

// MARK: right now

/// Something that was asked for before, with what was done about it. Nothing means that they took it back.
public struct Earlier: Hashable, Sendable {
    public var said: String, did: String
    /// What they have selected by hand since then.
    public var since: [String]
    public init(said: String, did: String = "", since: [String] = []) { (self.said, self.did, self.since) = (said, did, since) }

    var line: String {
        let selected = since.isEmpty ? "" : " Then they selected \(since.prefix(3).map { "\"\(Page.line($0, 50))\"" }.joined(separator: ", ")) themselves."
        return "\nBefore this they said \"\(said)\", " + (did.isEmpty ? "and took that back." : "and it was done: \(did).") + selected
    }
}

extension Page {
    /// What changes with every step, in a few short lines that stand right before the words: what is open in front, what is selected, where
    /// the keyboard is, and what is different since the window was read.
    public func now(_ screen: Screen, since base: Screen? = nil) -> String {
        func called(_ control: Control) -> String { Self.line(names[control.id] ?? control.name, 50) }
        var out: [String] = []
        let front = screen.controls.filter { $0.part == .dialog }, rows = screen.controls.filter { $0.kind == .row }, picked = rows.filter(\.isChosen)
        if !front.isEmpty || !screen.dialog.isEmpty {
            let buttons = front.filter { $0.kind == .button }
            out.append("In front: " + (screen.dialog.isEmpty ? "a box with " + (buttons.isEmpty ? front : buttons).prefix(5).map(called).joined(separator: ", ") : "\"\(Self.line(screen.dialog, 60))\""))
        } else if screen.controls.contains(where: { $0.part == .menu }) { out.append("In front: an open menu") }
        if !rows.isEmpty { out.append("Selected: " + (picked.isEmpty ? "nothing" : picked.prefix(4).map(called).joined(separator: ", ") + (picked.count > 4 ? " and \(picked.count - 4) more" : ""))) }
        if let control = screen.focus.flatMap({ id in screen.controls.first { $0.id == id } }), control.kind != .row {
            var line = "Keyboard: " + called(control)
            if control.kind == .field, let text = screen.selected {
                line += text.allSatisfy(\.isWhitespace) ? ", nothing selected in it" : ", with \"\(screen.isAllSelected ? "all of it" : Self.line(text, 40))\" selected"
            }
            out.append(line)
            if control.isText, !screen.isShell, let text = screen.writing { out.append("It says: " + Passage.shown(text, cursor: screen.placedCursor)) }
        }
        if let base { out += [differences(from: base, to: screen)].compactMap(\.self) }
        return out.map { "\n" + $0 }.joined()
    }

    /// The commands that weren't there when the menus were read, like "Close Tab" once there is a second one. Some come and go with everything that is
    /// selected, so it is only about those that have a word of what they said. Any other one can be the answer all the same. The window in front has an entry
    /// in many apps too, and nobody has to go there.
    func news(for said: String, on screen: Screen) -> [String] {
        let heard = Speech.plain(said)
        return Array(screen.commands.filter { command in
            guard let path = names[command.id], !listed.contains(path), !Self.isUsual.contains(path), command.name != screen.window else { return false }
            return Self.isMentioned(command.name, by: heard)
        }.compactMap { names[$0.id] }.prefix(8))
    }

    /// What is different in the window since it was read, so that it doesn't have to be read again after every click.
    private func differences(from old: Screen, to new: Screen) -> String? {
        let now = Dictionary(new.controls.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), known = Set(old.controls.map(\.id))
        var out: [String] = [], come = new.controls.filter { $0.isSeen && !known.contains($0.id) }
        for before in old.controls where before.isSeen {
            guard let name = written[before.id] else { continue }
            // Some apps make everything anew each time, and then it is still the same to whoever looks at it.
            let after = now[before.id] ?? come.firstIndex { $0.kind == before.kind && names[$0.id] == name }.map { come.remove(at: $0) }
            guard let after else { out.append("\(name) is gone"); continue }
            // Which rows are selected has its own line.
            let isChosenElsewhere = after.isChosen != before.isChosen && before.kind != .row
            guard after.name != before.name || after.value != before.value || after.isEnabled != before.isEnabled || isChosenElsewhere else { continue }
            if after.name != before.name { out.append("\(name) is called \(names[after.id] ?? after.name) now"); continue }
            out.append(Self.item(after, name) + (before.isChosen && isChosenElsewhere ? " (not selected)" : after.isEnabled && !before.isEnabled ? " (can be used)" : ""))
        }
        for control in come { out.append(Self.item(control, names[control.id] ?? control.name) + " is new") }
        return out.isEmpty ? nil : "Different now: " + out.joined(separator: " | ")
    }

    /// The lines between the window and the words. What was done before tells where "a bit more" and "this one too" are going. Once the request is under
    /// way it is left out, or it would be taken for steps of this one.
    public static func soFar(_ now: String, before: [Earlier], done: [String], isFirst: Bool = true) -> String {
        (isFirst ? "\n" : "") + now + before.filter { done.isEmpty || $0.did.isEmpty }.map(\.line).joined() + (done.isEmpty ? "" : "\nDone so far: " + done.joined(separator: ", "))
    }

    public static func words(_ said: String) -> String { "\nThey say: \"\(said)\"" }
}

// MARK: their words

extension Page {
    /// Every run of these words, as they could go into a field: without the signs around it. The longest from each word comes first. One that is longer
    /// than most sentences can only end where the words go to the end, or where a sentence does.
    public static func runs(of said: String, most: Int = 30) -> [String] {
        let text = said.split(whereSeparator: \.isWhitespace).joined(separator: " "), words = text.split(separator: " "), around: Set<Character> = [" ", ",", ".", ";", ":", "!", "?", "\"", "'", "\u{201C}", "\u{201D}", "\u{2019}"]
        let ends = words.indices.map { $0 == words.count - 1 || ".!?,;".contains(words[$0].last!) || Speech.joins.contains(Speech.plain(String(words[$0 + 1])).first ?? "") }
        var out: [String] = [], known: Set<String> = []
        for from in words.indices {
            for to in words.indices[from...].reversed() where ends[to] || to - from < most {
                let run = String(text[words[from].startIndex..<words[to].endIndex].trimmingSuffix(while: around.contains).drop(while: around.contains))
                if !run.isEmpty, known.insert(run).inserted { out.append(run) }
            }
        }
        return out
    }
}
