/// Where the back buttons lead. The buttons don't say it, and nothing else on the screen does. But "go back to the list" means one of them only
/// for somebody who still knows that the list was there before.
///
/// This remembers what a window has shown while the app was watching, the way a browser does, and writes it on its two buttons.
public struct Trail: Sendable {
    /// Every window has a history of its own, and so has every tab in it.
    private struct Way: Hashable { var window: Int, tabs: Set<Int> }
    /// `titles` are all it has shown, in the order of its history, and `at` is the one it shows now. `address` is that of the page in a browser.
    private struct History { var titles: [String], at = 0, since: Double, address: String?, last: Screen }
    private var histories: [Way: History] = [:]

    public init() {}

    /// Looks at one more reading. `time` is in seconds, counted from anywhere.
    public mutating func follow(_ screen: Screen, at time: Double) {
        let title = Self.title(of: screen)
        // A box in front is no page of its own. Behind it, everything is still where it was.
        guard screen.windowID != 0, !title.isEmpty, !screen.isCovered, Self.buttons(on: screen).back != nil else { return }
        let way = Self.way(of: screen), canGoOn = Self.leadsOn(screen)
        let address = Self.address(on: screen)
        guard var history = histories[way] else {
            if histories.count > 30, let oldest = histories.min(by: { $0.value.since < $1.value.since })?.key { histories[oldest] = nil }
            histories[way] = History(titles: [title], since: time, address: address, last: screen)
            return
        }
        let at = history.at
        if Self.isSamePage(history, screen, title, address) {
            history.titles[at] = title
            history.address = address ?? history.address
        } else {
            if at > 0, history.titles[at - 1] == title, canGoOn { history.at -= 1 }
            else if at + 1 < history.titles.count, history.titles[at + 1] == title { history.at += 1 }
            else if !canGoOn {
                // Something new is always the end of the history. A page in a browser that sends them on at once isn't in it.
                let isWeb = screen.controls.contains { $0.isWeb && $0.part == .content }
                history.titles = history.titles.prefix(isWeb && time - history.since < 1 ? at : at + 1).suffix(20) + [title]
                history.at = history.titles.count - 1
            } else if at == 0, history.titles.count > 1 || !Self.leadsOn(history.last) { history.titles.insert(title, at: 0) }  // They went back to what was there before the app was watching.
            else { (history.titles, history.at) = ([title], 0) }  // Back or forward, to a page nobody has seen.
            (history.since, history.address) = (time, address)
        }
        history.last = screen
        histories[way] = history
    }

    /// Writes on the back and the forward button of the window where they lead, as far as that is known.
    public func mark(_ screen: inout Screen) {
        guard let history = histories[Self.way(of: screen)], history.titles[history.at] == Self.title(of: screen) else { return }
        func places(_ titles: some Sequence<String>) -> String { titles.prefix(3).map { "\"\(Page.line($0, 50))\"" }.joined(separator: ", then ") }
        let (back, forward) = Self.buttons(on: screen)
        if let back, history.at > 0, screen.controls[back].isEnabled { screen.controls[back].value = "to " + places(history.titles[..<history.at].reversed()) }
        if let forward, history.at + 1 < history.titles.count, screen.controls[forward].isEnabled { screen.controls[forward].value = "to " + places(history.titles[(history.at + 1)...]) }
    }

    /// Whether this is one of them. They lead somewhere, whatever is selected.
    static func isWay(_ control: Control, on screen: Screen) -> Bool {
        let (back, forward) = buttons(on: screen)
        return [back, forward].contains { $0.map { screen.controls[$0].id == control.id } ?? false }
    }

    /// The two buttons in the bar of the window. A mail program has a "Forward" too, but no "Back" beside it.
    private static func buttons(on screen: Screen) -> (back: Int?, forward: Int?) {
        /// `rest` is what else their names say: "go" for "Go Back (\u{2303}-)", and "in history" for "Back in history".
        func named(_ way: String) -> [(index: Int, rest: [String])] {
            screen.controls.indices.compactMap { i in
                // Only for these few it is worth taking the name apart: a window can have thousands of other things.
                guard screen.controls[i].kind == .button, screen.controls[i].part == .toolbar, screen.controls[i].name.count < 30 else { return nil }
                let words = Speech.plain(String(screen.controls[i].name.prefix { $0 != "(" }))
                return words.first == way || words.starts(with: ["go", way]) ? (i, words.filter { $0 != way }) : nil
            }
        }
        let back = named("back"), forward = named("forward")
        for one in back { if let other = forward.first(where: { $0.rest == one.rest }) { return (one.index, other.index) } }
        // One without the other has to say nothing else, or it is something like "Back Up Now".
        return (back.first { $0.rest.isEmpty || $0.rest == ["go"] }?.index, nil)
    }

    private static func leadsOn(_ screen: Screen) -> Bool { buttons(on: screen).forward.map { screen.controls[$0].isEnabled } ?? false }

    private static func way(of screen: Screen) -> Way {
        Way(window: screen.windowID, tabs: Set(screen.controls.filter { $0.kind == .tab && $0.part == .tabs && $0.isChosen }.map(\.id)))
    }

    /// Whether the second one shows the same tab of the same window. Not every browser says which one is in front.
    static func isSameTab(_ old: Screen, _ new: Screen) -> Bool {
        let (old, new) = (way(of: old), way(of: new))
        return old.window == new.window && (old.tabs.isEmpty || old.tabs == new.tabs)
    }

    /// Many apps add their own name to every title, and a browser may add who is using it: "Parachute - Google Chrome - Sam".
    static func title(of screen: Screen) -> String {
        let (title, app) = (screen.window, screen.app)
        guard !app.isEmpty else { return title }
        for dash in [" - ", " \u{2013} ", " \u{2014} "] {
            let starts = [dash, dash + "Mozilla "]
            guard let name = title.ranges(of: app).last(where: { name in starts.contains { title[..<name.lowerBound].hasSuffix($0) } }) else { continue }
            return String(title[..<title[..<name.lowerBound].ranges(of: dash).last!.lowerBound])
        }
        return title
    }

    /// Whether it still shows the page it showed before. The title alone doesn't say it: "Inbox, 2 unread" is the same page as "Inbox, 3 unread", a page that
    /// has just loaded gets its real title a little later, and a folder can have the same name as the one it is in.
    private static func isSamePage(_ history: History, _ screen: Screen, _ title: String, _ address: String?) -> Bool {
        let old = history.titles[history.at], isKnown = address != nil && history.address != nil
        if isKnown, address == history.address { return true }
        func content(_ screen: Screen) -> [Int: String] { Dictionary(screen.controls.filter { $0.isSeen && $0.part == .content }.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) }
        let now = content(screen), before = content(history.last), kept = now.count { before[$0.key] == $0.value }
        if title != old { return !isKnown && isOnlyCounted(title, old) && kept > 0 && kept * 2 >= max(now.count, before.count) }
        // The same title over something else altogether is another page if the address or one of the two buttons says so, too. Otherwise they have only scrolled.
        func ways(_ screen: Screen) -> [Bool] { let (back, forward) = buttons(on: screen); return [back, forward].map { $0.map { screen.controls[$0].isEnabled } ?? false } }
        return kept > 0 || now.isEmpty || before.isEmpty || !isKnown && ways(screen) == ways(history.last)
    }

    /// The address of the page in a browser. Nil while they are typing in it, and when it only shows whose page it is.
    private static func address(on screen: Screen) -> String? {
        screen.controls.first { $0.part == .toolbar && $0.looksUp && $0.id != screen.focus && $0.value.contains("/") && !$0.value.contains(" ") }?.value
    }

    /// Whether the title may be the same but for a number or something at its end: "Inbox, 2 unread" after "Inbox, 3 unread", or "… - Audio playing".
    private static func isOnlyCounted(_ a: String, _ b: String) -> Bool {
        let (a, b) = (a.filter(\.isLetter), b.filter(\.isLetter))
        return a.hasPrefix(b) || b.hasPrefix(a)
    }
}
