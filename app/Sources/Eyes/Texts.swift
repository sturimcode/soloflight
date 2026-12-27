import AppKit
import ApplicationServices
import Core
import Synchronization

extension Eyes {
    /// All that the window in front says, for a question about it. Nil when there is no window, or no answer. It is read on a thread of its own, so the readings
    /// of the controls go on, and it ends early when the task that asked for it is cancelled.
    public func text() async -> WindowText? {
        let texts = Texts(within: Self.longestReading)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in read(texts) { answer.resume(returning: $0) } }
        } onCancel: { texts.stop() }
    }

    /// The same for somebody who can wait for it on a thread of their own.
    public func textNow() -> WindowText? {
        let done = DispatchSemaphore(value: 0), found = Mutex<WindowText?>(nil)
        read(Texts(within: Self.longestReading)) { text in
            found.withLock { $0 = text }
            done.signal()
        }
        done.wait()
        return found.withLock(\.self)
    }

    /// Nobody wants to wait any longer than that. What is in sight comes first, and what has been read by then counts.
    private static let longestReading = 1.5
    private func read(_ texts: Texts, then: @escaping @Sendable (WindowText?) -> Void) {
        guard let pid = only ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return then(nil) }
        let loop = Loop("Eyes.text"), name = NSRunningApplication(processIdentifier: pid)?.name ?? ""
        loop.run {
            let app = AXUIElementCreateApplication(pid)
            withExtendedLifetime(loop) { then(AX.answers(app) ? texts.read(app, called: name) : nil) }
        }
    }

    package static func text(_ replay: Replay, within seconds: Double = 60) -> WindowText? {
        Loop.once {
            AX.replay = replay
            defer { AX.replay = nil }
            return Texts(within: seconds).read(replay.element(0), called: replay.recording.app)
        }
    }
}

/// One reading of everything a window says, in the order in which somebody would read it out. What can be used there is the business of `Reader`. Here a control
/// counts for what it says: what a switch is called, and whether it is on.
final class Texts: @unchecked Sendable {
    private struct Line {
        var words: String, box: CGRect, isHeading = false
        /// Whether all of it leads somewhere else, and whether some of it can be seen without scrolling.
        var isLink = true, isSeen = false
        /// Whether it stands beside the text that the window is about.
        var isAside = false
        var pieces: [WindowText.Piece] = []
    }

    private struct Place {
        /// What can be seen of the page or the list it is in, where it is, and the box that its text fills.
        var clip: CGRect, box: CGRect, column = CGRect.null, element: AXUIElement? = nil
        /// The parts of a page around it that are big enough to be scrolled by themselves.
        var parts: [CGRect] = []
        /// Whether it is in a page, in a link, and in a list or a table.
        var isWeb = false, isLink = false, isEntry = false, depth = 0
    }

    /// Those say nothing, or only what can be done or where else there is something.
    private static let skipped: Set = ["AXToolbar", "AXMenuBar", "AXMenu", "AXMenuItem", "AXScrollBar", "AXSplitter", "AXColumn", "AXIncrementor", "AXProgressIndicator", "AXBusyIndicator",
                                       "AXValueIndicator", "AXRuler", "AXGrowArea", "AXMatte", "AXTab"]
    private static let boxes: Set = ["AXGroup", "AXSplitGroup", "AXUnknown", "AXLayoutArea"]
    private static let switches: Set = ["AXCheckBox", "AXButton", "AXPopUpButton", "AXMenuButton", "AXSlider", "AXTextField", "AXComboBox"]

    private let deadline: ContinuousClock.Instant
    private let isStopped = Atomic(false)
    /// How many more letters there is room for.
    private var left: Int
    private var met: Set<Key> = [], lines: [Line] = [], window = CGRect.null, app: pid_t = 0
    /// What the page in the window is called, and what is selected on it. The window adds the name of the browser and of who is using it.
    private var title: String?, selected: String?
    /// The line that may still go on, where its last piece is, whether that was the value of a control, and whether a box has ended or begun since then.
    private var open: Line?, last = CGRect.null, isValue = false, isApart = false
    /// What the last control is called, because on many pages its name follows as a text of its own. And what a switch without a name says, until the text behind
    /// it turns out to be its name.
    private var named: [String] = [], waiting: String?
    /// Whether what is being read stands beside the text itself. The foot of a page comes last.
    private var isAside = false, foot: [AXUIElement] = []
    /// Whether only what can be seen without scrolling is wanted yet, and whether the time was up before the end.
    private var isFirst = true, isCut = false

    init(within seconds: Double, letters: Int = 1_000_000) { (deadline, left) = (.now + .seconds(seconds), letters) }

    func stop() { isStopped.store(true, ordering: .relaxed) }

    private var goesOn: Bool {
        if !isCut, left <= 0 || isStopped.load(ordering: .relaxed) || ContinuousClock.now >= deadline { isCut = true }
        return !isCut
    }

    private func nodes(_ all: [AXUIElement]) -> [Node] { all.prefix { _ in goesOn }.compactMap { Node($0) } }

    func read(_ app: AXUIElement, called name: String) -> WindowText? {
        Node.$known.withValue(Node.Known()) {
            guard let front = AX.window(of: app), let node = Node(front) else { return nil }
            self.app = AX.pid(app)
            // A box that has to be answered first is all that counts. Everything else in front leaves the window as it is, like a small panel or the question
            // of a web page about notifications.
            let blocks = node.role == "AXSheet" || AX.one(front, kAXModalAttribute) as? Bool == true
            let behind = blocks ? nil : AX.element(AX.one(app, kAXMainWindowAttribute)).flatMap { CFEqual($0, front) ? nil : Node($0) }
            // What is in sight comes first, because the time may not be enough for more. Nothing is asked twice, so that costs next to nothing.
            for window in [node, behind].compactMap(\.self) { read(window: window) }
            let seen = lines
            (isFirst, lines, met) = (false, [], [])
            for window in [node, behind].compactMap(\.self) { read(window: window) }
            if isCut, case let known = Set(lines.map(\.words)) { lines += seen.filter { !known.contains($0.words) } }
            lines = lines.filter { !$0.isAside } + lines.filter(\.isAside)
            return WindowText(app: name, title: title ?? (behind ?? node).title ?? "", lines: lines.map { .init($0.words, isHeading: $0.isHeading, isSeen: $0.isSeen, pieces: $0.pieces) }, main: lines.count { !$0.isAside }, isPartial: isCut, selected: selected)
        }
    }

    private func read(window node: Node) {
        (window, last, named) = (node.frame, .null, [])
        let all = nodes(node.children), title = node.title ?? ""
        /// The name of the window is known already. Some show it in two parts.
        func isTitle(_ node: Node) -> Bool { node.role == "AXStaticText" && AX.line(node.value).map { title == $0 || title.hasPrefix($0 + " ") || title.hasSuffix(" " + $0) } ?? false }
        read(all.first { $0.role == "AXSheet" }.map { [$0] } ?? all.filter { !isTitle($0) }, Place(clip: node.frame, box: node.frame))
        end()
        // Once the app, or only the page in it, has stopped answering, everything there looks as if it had nothing to say.
        if AX.isAnySilent { isCut = true }
    }

    // MARK: the order

    /// What stands in a window, row by row, and side by side where the rows of one part don't go with those of the other. Apps hand it over in any order.
    private func read(_ all: [Node], _ place: Place) {
        guard place.depth < 120 else { return }
        let nodes = all.filter { !Self.skipped.contains($0.role) && ($0.role != "AXImage" || place.isEntry) && !isLater($0, place) }
        guard nodes.count > 1 else { return nodes.forEach { read($0.element, place) } }
        let rows = Self.cut(nodes, \.minY, \.maxY)
        guard rows.count == 1 else { return rows.forEach { read($0.nodes, place) } }
        var columns = Self.cut(nodes, \.minX, \.maxX)
        if Reader.readsLeft { columns.reverse() }
        if columns.count > 1 {
            // What keeps the rows from being cut is a box that goes from the top to the bottom, like the list beside a text. Everything between two of those
            // stays together.
            let tall = max(window.height * 0.4, 150)
            var parts: [(nodes: [Node], isTall: Bool)] = []
            for (nodes, _) in columns {
                let isTall = nodes.contains { $0.frame.height > tall }
                if !isTall, parts.last?.isTall == false { parts[parts.count - 1].nodes += nodes } else { parts.append((nodes, isTall)) }
            }
            if parts.count > 1 {
                let boxes = parts.map { $0.nodes.reduce(CGRect.null) { $0.union($1.frame) } }, main = boxes.indices.max { boxes[$0].width < boxes[$1].width }!
                read(parts[main].nodes, place)
                end()
                let before = isAside
                isAside = before || !lines.isEmpty
                for i in parts.indices where i != main {
                    let all = apart { read(parts[i].nodes, place) }
                    // Plain names in a narrow list, like the folders of a mail app, are there to get around. A list of messages says more than that.
                    if !parts[i].isTall || boxes[i].width * 2 > boxes[main].width || Self.letters(all) > all.count * 25 { put(all) }
                }
                return isAside = before
            }
            // One row. A switch stands beside its name, and the small print below that comes after it.
            let widest = columns.indices.dropFirst().max { columns[$0].gap < columns[$1].gap }!, sides = [columns[..<widest], columns[widest...]].map { $0.flatMap(\.nodes) }
            let texts = Self.cut(sides[0], \.minY, \.maxY)
            if texts.count > 1, sides[1].allSatisfy({ Self.switches.contains($0.role) }) { return [texts[0].nodes, sides[1], texts.dropFirst().flatMap(\.nodes)].forEach { read($0, place) } }
            return sides.forEach { read($0, place) }
        }
        // Boxes on top of each other, so what is in the big ones goes by its own place.
        func size(_ node: Node) -> CGFloat { Self.boxes.contains(node.role) && !node.children.isEmpty ? node.frame.width * node.frame.height : -1 }
        if let most = nodes.map(size).max(), most >= 0 {
            var place = place
            place.depth += 1
            return read(nodes.flatMap { size($0) * 2 > most || size($0) == most ? self.nodes($0.children) : [$0] }, place)
        }
        nodes.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }.forEach { read($0.element, place) }
    }

    /// Cuts between them where nothing is in the way, and says how wide each gap is. Boxes may touch each other a little.
    private static func cut(_ nodes: [Node], _ low: KeyPath<CGRect, CGFloat>, _ high: KeyPath<CGRect, CGFloat>) -> [(nodes: [Node], gap: CGFloat)] {
        var out: [(nodes: [Node], gap: CGFloat)] = [], end = -CGFloat.infinity
        for node in nodes.sorted(by: { $0.frame[keyPath: low] < $1.frame[keyPath: low] }) {
            let from = node.frame[keyPath: low], to = node.frame[keyPath: high], slack = min((to - from) / 4, 5)
            if from + slack >= end { out.append(([node], from - end)) } else { out[out.count - 1].nodes.append(node) }
            end = max(end, to - slack)
        }
        return out
    }

    // MARK: the elements

    private func read(_ element: AXUIElement, _ around: Place) {
        guard around.depth < 120, goesOn, met.insert(Key(element: element)).inserted, let node = Node(element) else { return }
        guard !Self.skipped.contains(node.role), !node.isPassword, !isLater(node, around) else { return }
        var place = around
        (place.element, place.depth) = (element, around.depth + 1)
        // The real check box behind one that a page draws by itself can be tiny.
        if node.frame.size != .zero, !place.isWeb || !["AXCheckBox", "AXRadioButton"].contains(node.role) || max(node.frame.width, node.frame.height) > 2 { place.box = node.frame }
        if !Self.isInline(node) { place.column = place.box }
        /// All that is in it, in the order of the page, or in that of the window.
        func inside() {
            if place.isWeb { node.children.forEach { read($0, place) } } else { read(nodes(node.children), place) }
        }
        switch node.role {
        case "AXStaticText" where place.isWeb && !node.children.isEmpty: inside()
        case "AXStaticText", "AXListMarker":
            if let text = Self.text(of: node) { say(text, at: place.box, place) }
        case "AXHeading": heading(node, place)
        case "AXWebArea": page(node, place)
        case "AXTable", "AXOutline": table(node, place)
        case "AXRow":
            end()
            place.isEntry = true
            let all = node.children.flatMap { cell in apart { read(cell, place) } }
            // A page can be held together by a table. Then a row is no line.
            put(all.isEmpty || place.isWeb && (Self.letters(all) > 500 || all.contains(where: \.isHeading) || Self.holds(["AXTable"], node)) ? all : [Self.joined(all)])
        case "AXList", "AXOpaqueProviderGroup", "AXGrid": list(nodes(node.children), place)
        case "AXRadioGroup":
            // All there is to choose from is one thing: "Show scroll bars: When scrolling (chosen) | Always"
            let all = apart(inside), hasName = all.count > node.children.count { Node($0)?.role == "AXRadioButton" }
            guard !all.isEmpty, Self.letters(all) < 300, !all.contains(where: \.isHeading) else { return add(all, place) }
            tell(node.title ?? node.about ?? (hasName ? all[0].words : nil), all.dropFirst(hasName ? 1 : 0).map(\.words).joined(separator: " | "), at: place.box, place)
        case "AXImage":
            // A file in one of Finder's icon views. Everything else that a picture is called can't be seen.
            if !place.isWeb, let name = AX.one(element, kAXFilenameAttribute) as? String { say(name, at: place.box, place) } else { skip(at: place.box) }
        case "AXLink":
            place.isLink = true
            if !place.isWeb, node.children.isEmpty, let name = node.title ?? node.about { say(name, at: place.box, place) } else { inside() }
        case "AXButton", "AXMenuButton", "AXDisclosureTriangle", "AXPopUpButton", "AXCheckBox", "AXRadioButton", "AXSlider", "AXDateField", "AXTimeField", "AXDateTimeArea": control(node, place, inside)
        case _ where node.isField: control(node, place, inside)
        case "AXUnknown" where !place.isWeb && node.children.isEmpty && AX.line(node.value) != nil: control(node, place, inside)
        default:
            if node.subrole == "AXLandmarkNavigation" { return }
            if node.subrole == "AXLandmarkContentInfo" { return foot.append(element) }
            if ["AXSuperscriptStyleGroup", "AXSubscriptStyleGroup"].contains(node.subrole) { return raised(node, place, inside) }
            if Self.isInline(node) { return inside() }
            if place.isWeb {
                // Only there for a screen reader.
                if node.frame.size != .zero, max(node.frame.width, node.frame.height) <= 2 { return }
                // A menu that waits beside the page, and everything in it.
                if node.frame.width <= 2, node.frame.height > 2, node.frame.minX >= place.clip.maxX - 2 || node.frame.maxX <= place.clip.minX + 2 { return }
                if node.frame.width > 150, node.frame.height > 150 { place.parts.append(node.frame) }
            } else if node.role == "AXScrollArea", node.frame.size != .zero { place.clip = place.clip.intersection(node.frame) }
            isApart = true
            if var name = node.about ?? node.title, name.contains(" ") || node.children.isEmpty {
                let all = apart(inside)
                // A long message is cut there, and who wrote it would be lost.
                if name.count >= 200, let whole = AX.one(element, node.about == nil ? kAXTitleAttribute : kAXDescriptionAttribute) as? String { name = Self.lines(of: whole).joined(separator: " ").trimmed }
                if Self.says(name, more: all) || Self.isNumber(all) && name.contains(where: \.isNumber) || all.isEmpty && !place.isWeb && (place.isEntry || Self.isContent(name)) { say(name, at: place.box, place) } else { add(all, place) }
            } else { inside() }
            isApart = true
        }
    }

    /// Small letters above or below the line. A link there, or a remark in brackets, is the mark of a footnote.
    private func raised(_ node: Node, _ place: Place, _ inside: () -> Void) {
        if node.subrole == "AXSuperscriptStyleGroup", node.children.count == 1, Node(node.children[0])?.role == "AXLink" { return }
        let before = isApart, all = apart(inside), words = all.map(\.words).joined(separator: " ")
        isApart = before
        guard !words.isEmpty, node.subrole != "AXSuperscriptStyleGroup" || !words.hasPrefix("[") else { return }
        guard let line = open?.words else { return say(words, at: place.box, place) }
        // Ten to the sixth isn't 106.
        open!.words = line + (node.subrole == "AXSuperscriptStyleGroup" && [line.last, words.first].allSatisfy { $0?.isNumber == true } ? "^" : "") + words
        open!.pieces += all.flatMap(\.pieces)
        last = last.union(place.box)
    }

    private static func text(of node: Node) -> String? {
        let value = node.value, text = value as? String ?? (value as? NSAttributedString)?.string ?? (value as? NSNumber)?.stringValue ?? ""
        // An entry of a calendar shows what it is called, and says when it is as well.
        if let about = node.about, about.count > text.count, about.contains(text.split(whereSeparator: \.isWhitespace).joined(separator: " ")) { return about }
        return text.isEmpty ? node.title : text
    }

    private func heading(_ node: Node, _ place: Place) {
        // The number in front of it belongs to it.
        let mark = open.flatMap { Self.isMark($0.words) ? $0.words.trimmed + " " : nil }, before = mark == nil ? [] : open!.pieces
        if mark != nil { open = nil } else { end() }
        named = []
        let all = apart { node.children.forEach { read($0, place) } }
        let words = all.isEmpty ? Self.lines(of: node.title ?? node.about ?? node.value as? String ?? "").joined(separator: " ") : all.map(\.words).joined(separator: " ")
        guard isThere(place.box, place), words.contains(where: \.isWord) else { return }
        put([Line(words: (mark ?? "") + words, box: place.box, isHeading: true, isLink: false, isSeen: isSeen(place.box, place), isAside: isAside,
                  pieces: before + (all.isEmpty ? pieces(words, at: place.box, place) : all.flatMap(\.pieces)))])
    }

    private func table(_ node: Node, _ place: Place) {
        end()
        if !place.isWeb, let head = AX.element(AX.one(node.element, kAXHeaderAttribute)).flatMap({ Node($0) }) {
            let names = nodes(head.children).compactMap { $0.title ?? $0.about }
            if !names.isEmpty { put([Line(words: names.joined(separator: " | "), box: head.frame, isLink: false, isSeen: true, isAside: isAside)]) }
        }
        let rows = place.isWeb ? [] : AX.elements(AX.one(node.element, isFirst ? kAXVisibleRowsAttribute : kAXRowsAttribute))
        (rows.isEmpty ? node.children : rows).forEach { read($0, place) }
        end()
    }

    /// The entries of a list. One in several short pieces is one line, like a message with who wrote it.
    private func list(_ nodes: [Node], _ place: Place) {
        end()
        // In the grid of a window, what stands right below something belongs to it.
        let isGrid = !place.isWeb && zip(nodes, nodes.dropFirst()).contains { $1.frame.maxY < $0.frame.midY }
        var entries: [[Node]] = [], place = place
        place.isEntry = true
        for node in nodes {
            let above = entries.last?.last?.frame ?? .null, isBelow = isGrid && node.frame.minY > above.midY && node.frame.midX > above.minX && node.frame.midX < above.maxX
            if isBelow || !entries.isEmpty && ["AXDefinition", "AXDescription"].contains(node.subrole) { entries[entries.count - 1].append(node) } else { entries.append([node]) }
        }
        for entry in entries {
            let all = apart { for node in entry { read(node.element, place) } }
            isApart = true
            guard all.count > 1 else { add(all, place); continue }
            end()
            put(all.count > 6 || Self.letters(all) > 300 || all.contains(where: \.isHeading) || entry.contains { Self.holds(["AXList", "AXTable"], $0) } ? all : [Self.joined(all)])
        }
        end()
    }

    private static func holds(_ roles: Set<String>, _ node: Node, _ depth: Int = 0) -> Bool {
        depth < 5 && node.children.prefix(20).contains { Node($0).map { roles.contains($0.role) || holds(roles, $0, depth + 1) } ?? false }
    }

    private static func letters(_ all: [Line]) -> Int { all.reduce(0) { $0 + $1.words.count } }

    private static func joined(_ all: [Line]) -> Line {
        all.dropFirst().reduce(all[0]) { a, b in
            Line(words: a.words + (isMark(a.words) ? " " : " | ") + b.words, box: a.box.union(b.box), isLink: a.isLink && b.isLink, isSeen: a.isSeen || b.isSeen, isAside: a.isAside, pieces: a.pieces + b.pieces)
        }
    }

    /// The number of an entry: "3" or "3."
    private static func isMark(_ words: String) -> Bool {
        let words = words.trimmed, number = words.prefix(while: \.isNumber)
        return !number.isEmpty && number.count < 4 && (words.count == number.count || words.count == number.count + 1 && ".)".contains(words.last!))
    }

    /// Whether the name of a box says everything that is in it, and more, like who wrote a message.
    private static func says(_ name: String, more all: [Line]) -> Bool {
        let name = Speech.plain(name), parts = all.map { Speech.plain($0.words) }
        return !all.isEmpty && name.count > parts.reduce(0) { $0 + $1.count }
            && parts.allSatisfy { part in part.count <= name.count && (0...(name.count - part.count)).contains { name[$0..<($0 + part.count)].elementsEqual(part) } }
    }

    /// Whether it is only a number, like the "111K" beside a thumb. It says nothing without its name: "like this video along with 111,072 other people"
    private static func isNumber(_ all: [Line]) -> Bool { all.count == 1 && all[0].words.contains(where: \.isNumber) && all[0].words.count(where: \.isLetter) < 3 }

    /// Whether the name of something is more than what it does, like "Dentist, 3 PM". A sign on its own is only a picture.
    private static func isContent(_ name: String) -> Bool {
        name.count > 2 && !name.hasSuffix("\u{2026}") && name.contains(where: \.isWord) && (name.contains(", ") || name.contains { $0.isNumber || $0.isSymbol })
    }

    // MARK: pages

    /// The main text of a page comes first, then what stands around it, and then its foot. The way to other pages is left out.
    private func page(_ area: Node, _ around: Place) {
        guard area.frame.width > 2 else { return }
        end()
        if isFirst, selected == nil, let marks = AX.one(area.element, "AXSelectedTextMarkerRange"), let words = AX.words(area.element, at: marks as AnyObject), words.contains(where: { $0.isLetter || $0.isNumber }) {
            selected = words
        }
        var place = around
        (place.clip, place.isWeb, place.isEntry) = (around.clip.intersection(area.frame), true, false)
        guard !around.isWeb else {
            area.children.forEach { read($0, place) }
            return end()
        }
        title = title ?? area.title
        let start = lines.count, before = isAside
        if let text = find("AXLandmarkMain", in: area, place) { read(text.element, place); end() }
        isAside = before || lines.count > start
        let hasMain = isAside
        area.children.forEach { read($0, place) }
        end()
        // Without a mark for it, the text begins where the menu ends.
        if !hasMain, let text = lines[start...].firstIndex(where: { !$0.isLink }), text - start > 4 { for i in start..<text { lines[i].isAside = true } }
        isAside = true
        for one in foot { Node(one)?.children.forEach { read($0, place) }; end() }
        (foot, isAside) = ([], before)
    }

    private func find(_ mark: String, in area: Node, _ place: Place) -> Node? {
        var next = [area], left = 300
        while !next.isEmpty, left > 0, goesOn {
            let level = next.flatMap(\.children).prefix(left).compactMap { Node($0) }
            left -= level.count
            if let found = level.first(where: { $0.subrole == mark }) { return found }
            next = level.filter { $0.role == "AXGroup" && !$0.subrole.hasPrefix("AXLandmark") && ($0.frame.size == .zero || isSeen($0.frame, place)) }
        }
        return nil
    }

    // MARK: controls

    private func control(_ node: Node, _ place: Place, _ inside: () -> Void) {
        guard isThere(place.box, place) else { return }
        // A picture that it is called by can't be read.
        let label = node.label.flatMap { Node($0) }, name = node.title == nil && node.about == nil && label?.role != "AXStaticText" ? nil : node.name, value = AX.number(node.value)
        /// What is written on it.
        func words() {
            if !place.isWeb {
                // One that is chosen among others, and one that says more than what it does, like an app in a store.
                if let name { if node.selected { tell(nil, name, at: place.box, place) } else if Self.isContent(name) { say(name, at: place.box, place) } }
                return
            }
            let all = apart(inside)
            if all.isEmpty { return skip(at: place.box) }
            isApart = true
            if Self.isNumber(all), let name, name.contains(" ") { say(name, at: place.box, place) } else { add(all, place) }
            isApart = true
        }
        switch node.role {
        case "AXButton", "AXMenuButton", "AXDisclosureTriangle": words()
        case "AXCheckBox":
            if node.subrole == "AXToggleButton" { words() } else if !["AXTabButton", "AXToggle"].contains(node.subrole) { tell(name, value == 1 ? "on" : "off", at: place.box, place, isSwitch: true) }
        case "AXRadioButton":
            if node.subrole != "AXTabButton", let name { say(name + (value == 1 ? " (chosen)" : ""), at: place.box, place) }
        case "AXSlider":
            let scale = AX.scale(node.element)
            tell(name, node.value as? String ?? value.map { scale.shown($0) + (scale.high - scale.low <= 1 ? "%" : "") } ?? "", at: place.box, place)
        case "AXPopUpButton":
            if let value = AX.line(node.value) { tell(name, value, at: place.box, place) } else { words() }
        default:
            guard let text = node.value as? String, text.contains(where: { !$0.isWhitespace }) else { return skip(at: place.box) }
            if node.isOnlyText { say(text, at: place.box, place) }
            else if node.role != "AXTextArea" || name != nil && text.utf8.count < 200 && !text.contains(where: \.isNewline) { tell(name, text, at: place.box, place) }
            else { document(text, node, place) }
        }
    }

    private func document(_ text: String, _ node: Node, _ place: Place) {
        end()
        var text = text
        text.makeContiguousUTF8()
        // Of a long one, only a part is in sight.
        var parts = [(text[...], isSeen(place.box, place))]
        if text.utf8.count > 2000, let seen = AX.letters(kAXVisibleCharacterRangeAttribute, of: node.element), !seen.isEmpty {
            let all = text.utf16, from = all.index(all.startIndex, offsetBy: seen.lowerBound, limitedBy: all.endIndex) ?? all.endIndex, to = all.index(from, offsetBy: seen.count, limitedBy: all.endIndex) ?? all.endIndex
            let start = text[..<from].lastIndex(where: \.isNewline) ?? text.startIndex, end = text[to...].firstIndex(where: \.isNewline) ?? text.endIndex
            parts = [(text[..<start], false), (text[start..<end], true), (text[end...], false)]
        }
        for (part, isSeen) in parts where isSeen || !isFirst {
            for words in Self.lines(of: part) where words.contains(where: { !$0.isWhitespace }) {
                guard goesOn else { return }
                left -= isFirst ? 0 : words.utf8.count
                put([Line(words: words.trimmed, box: place.box, isLink: false, isSeen: isSeen, isAside: isAside, pieces: isSeen ? pieces(words, at: place.box, place) : [])])
            }
        }
    }

    /// What is set somewhere, behind what it is called. Mostly that stands beside it or above it already.
    private func tell(_ name: String?, _ value: String, at box: CGRect, _ place: Place, isSwitch: Bool = false) {
        guard !value.isEmpty else { return }
        let value = Self.lines(of: value).joined(separator: " ").trimmed, name = name.map { Self.lines(of: $0).joined(separator: " ").trimmed } ?? "", words = name == value ? [] : Speech.plain(name)
        if open == nil, !words.isEmpty, let line = lines.last, !line.isHeading, Speech.plain(line.words) == words { open = lines.removeLast() }
        if let line = open?.words.trimmed, words.isEmpty ? isBeside(last, box) : Speech.plain(line).suffix(words.count).elementsEqual(words) {
            // Behind another value it is only the unit: "72 pixels/inch"
            open!.words = (line.hasSuffix(".") ? String(line.dropLast()) : line) + (line.hasSuffix(":") || words.isEmpty && isValue ? " " : ": ") + value
            open!.isLink = false
            open!.pieces += pieces(value, at: box, place)
        } else if words.isEmpty, isSwitch {
            end()
            waiting = value
        } else { say(words.isEmpty ? value : name + (name.hasSuffix(":") ? " " : ": ") + value, at: box, place) }
        (last, isValue, isApart, named) = (box, true, true, words)
    }

    // MARK: lines

    /// Adds a piece of text to the line that is open, or begins a new one with it.
    private func say(_ text: String, at box: CGRect, _ place: Place) {
        let pieces = place.isWeb ? Self.lines(of: text) : Self.unwrapped(Self.lines(of: text))
        if pieces.count == 1, pieces[0] != " ", !isThere(box, place) { return }
        for (i, piece) in pieces.enumerated() {
            guard goesOn else { return }
            if i > 0 { end() }
            if piece.isEmpty { continue }
            if piece == " " { if let line = open { open!.words = line.words.hasSuffix(" ") ? line.words : line.words + " "; last = last.union(box) }; continue }
            left -= isFirst ? 0 : piece.utf8.count
            if !named.isEmpty, Speech.plain(piece) == named { named = []; continue }
            named = []
            add([Line(words: piece, box: box, isLink: place.isLink, isSeen: isSeen(box, place), isAside: isAside, pieces: self.pieces(piece, at: box, place))], place)
            isApart = false
        }
    }

    /// Adds a line to the one that is open, if they belong together. Several stay what they are.
    private func add(_ all: [Line], _ place: Place) {
        guard all.count == 1, var line = all.first, !line.isHeading else {
            if !all.isEmpty { end() }
            return put(all)
        }
        if let value = waiting, open == nil, isBeside(last, line.box) { line.words = line.words.trimmed + ": " + value }
        waiting = nil
        if let before = open, let gap = joint(before.words, line.words, at: line.box, place) {
            open = Self.joined([before, line])
            open!.words = (gap.isEmpty ? before.words : before.words.trimmed) + gap + (before.words.hasSuffix(" ") || !gap.isEmpty ? String(line.words.drop { $0 == " " }) : line.words)
        } else {
            end()
            open = line
        }
        (last, isValue, isApart) = (line.box, false, true)
    }

    private func end() {
        waiting = nil
        guard var line = open else { return }
        (open, isApart) = (nil, false)
        line.words = Self.bare(line.words)
        if line.words.unicodeScalars.contains(where: { $0.properties.isAlphabetic || $0.properties.numericType != nil || $0.properties.isEmojiPresentation }) { put([line]) }
    }

    /// Without the dot in front of an entry.
    private static func bare(_ words: String) -> String { String(words.drop { " \u{2022}\u{25E6}\u{25AA}\u{2023}\u{00B7}|".contains($0) }).trimmed }

    /// How to find this text again, if it can be seen.
    private func pieces(_ words: String, at box: CGRect, _ place: Place) -> [WindowText.Piece] {
        guard isSeen(box, place), let element = place.element, case let words = Self.bare(words), !words.isEmpty else { return [] }
        return [.init(words, box: Box(box), view: Box(place.clip), key: Mark(key: Key(element: element), app: app))]
    }

    /// The same words again are the same thing: a link around a heading, or the head of a list that is a row of it as well.
    private func put(_ all: [Line]) {
        for line in all where line.words != lines.last?.words { lines.append(line) }
    }

    /// Something without words stands here, so what follows is a piece of its own.
    private func skip(at box: CGRect) {
        guard let line = open else { return }
        open!.words = line.words.trimmed
        (last, isApart) = (box, true)
    }

    /// What is read in there, without adding it to the rest.
    private func apart(_ work: () -> Void) -> [Line] {
        let before = (lines, open, last)
        (lines, open) = ([], nil)
        work()
        end()
        defer { (lines, open, last, isApart) = (before.0, before.1, before.2, true) }
        return lines
    }

    /// Whether they share a line. Chrome presses what is out of sight flat, and then only their sides tell.
    private func isBeside(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = min(a.maxY, b.maxY) - max(a.minY, b.minY), height = min(a.height, b.height, 16)
        return height > 2 ? overlap > height / 2 : overlap >= -1
    }

    /// What goes between the open line and a piece of text that follows it, or nil when that begins a new line.
    private func joint(_ a: String, _ b: String, at box: CGRect, _ place: Place) -> String? {
        guard let end = a.last, let start = b.first, !place.isWeb || end != " " && start != " " else { return "" }
        let isLeft = (a.suffix(20) + b.prefix(20)).unicodeScalars.contains { (0x590...0x8FF).contains($0.value) }, gap = isLeft ? last.minX - box.maxX : box.minX - last.maxX
        if gap < 40 || b.count == 1, Self.closes(b, isApart: isApart) { return "" }
        if gap < 8, !isApart, Self.opens(a) { return "" }
        guard isBeside(last, box) else {
            // The same text goes on in the next line when there was no room for another word. Safari leaves out the space there.
            let room = isLeft ? last.minX - place.column.minX : place.column.maxX - last.maxX
            return place.isWeb && !isApart && last.height > 2 && abs(box.minY - last.maxY) < 12 && room < Double(b.prefix { $0 != " " }.count + 1) * 8 ? " " : nil
        }
        if !place.isWeb { return gap < -3 ? nil : end == ":" ? " " : " | " }
        let isFlat = min(last.height, box.height) <= 2
        if gap < -1 { return isApart || isFlat ? nil : " " }
        if isApart, max(a.count, b.count) > (isFlat ? 60 : 100) { return nil }
        if gap < 2 { return isApart && end.isWord && start.isWord || ":;,".contains(end) && start.isLetter ? " " : "" }
        return gap < 10 || end == ":" ? " " : " | "
    }

    /// Whether it only goes on with what is before it, like a comma, the end of a quote, or the "'s" behind a name.
    private static func closes(_ text: String, isApart: Bool) -> Bool {
        let signs = text.prefix { !$0.isWord }, next = text.dropFirst()
        guard let first = signs.first else { return false }
        if ")]}\u{201D}\u{00BB}%".contains(first) { return true }
        if "'\u{2019}".contains(first) { return ["", "s", "t", "re", "ve", "ll", "d", "m"].contains(next.prefix { $0.isWord }) }
        if ".,;:!?\"".contains(first) { return signs.count > 1 || next.isEmpty }
        return !isApart && "-\u{2013}\u{2014}".contains(first) && next.first?.isWhitespace == false && (first != "-" || signs.count > 1)
    }

    /// Whether something has to follow, like behind a bracket or the beginning of a quote.
    private static func opens(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        return "([{\u{201C}\u{2018}\u{00AB}-\u{2014}/#@$\u{20AC}\u{00A3}".contains(last) || "\"'".contains(last) && text.dropLast().last.map { " ([".contains($0) } ?? true
    }

    /// Whether somebody would find this by looking or by scrolling. Chrome presses what is out of sight flat against the edge of the page or of the part that
    /// scrolls. Pages hide things by making them tiny, by pressing them flat somewhere else, or by putting them beside the page.
    private func isThere(_ box: CGRect, _ place: Place) -> Bool {
        let clip = place.clip
        if box.width > 2, box.height > 2 { return !place.isWeb || box.maxX > clip.minX + 2 && box.minX < clip.maxX - 2 }
        guard place.isWeb else { return false }
        if box.width <= 2 { return box.height > 2 && box.minX > clip.minX + 2 && box.maxX < clip.maxX - 2 }
        return box.minY >= clip.maxY - 2 || box.maxY <= clip.minY + 2 || place.parts.contains { abs(box.minY - $0.maxY) <= 2 || abs(box.maxY - $0.minY) <= 2 }
    }

    private func isSeen(_ box: CGRect, _ place: Place) -> Bool { box.height > 2 && box.width > 2 && box.intersects(place.clip) }

    /// Whether it has to wait until everything in sight is read. A piece of a text goes by the box that it is in.
    private func isLater(_ node: Node, _ place: Place) -> Bool {
        isFirst && node.frame.size != .zero && !isSeen(node.frame, place) && !Self.isInline(node)
    }

    private static func isInline(_ node: Node) -> Bool { ["AXStaticText", "AXLink"].contains(node.role) || node.subrole.hasSuffix("StyleGroup") && node.subrole != "AXPreformattedStyleGroup" || node.subrole == "AXTimeGroup" }

    /// The lines of a text without the marks that nobody sees and without the pictures of icon fonts. A space at either end stays, because it says that
    /// something goes on there.
    private static func lines(of text: some StringProtocol) -> [String] {
        var out: [String] = [], line = String.UnicodeScalarView(), hasSpace = false
        func end() {
            if hasSpace { line.append(" ") }
            out.append(String(line))
            (line, hasSpace) = (String.UnicodeScalarView(), false)
        }
        for letter in text.unicodeScalars {
            switch letter.value {
            case 0x21...0x7E: break
            case 0x20, 0x09, 0xA0: hasSpace = true; continue
            case 0x0A...0x0D, 0x85, 0x2028, 0x2029: end(); continue
            default:
                if AX.isInvisible(letter) { continue }
                if letter.properties.isWhitespace { hasSpace = true; continue }
                if letter.properties.generalCategory == .privateUse { continue }
            }
            if hasSpace { line.append(" ") }
            hasSpace = false
            line.append(letter)
        }
        end()
        return out
    }

    /// A break behind a line that is about as long as the longest one is only there because the text was too wide.
    private static func unwrapped(_ lines: [String]) -> [String] {
        let most = lines.map(\.count).max() ?? 0
        var out: [String] = [], before = 0
        for line in lines {
            if before > 40, before * 5 > most * 4, !line.trimmed.isEmpty { out[out.count - 1] = out.last!.trimmed + " " + line.trimmed } else { out.append(line) }
            before = line.count
        }
        return out
    }
}

private extension Character { var isWord: Bool { isLetter || isNumber } }

private extension String {
    var trimmed: String {
        guard hasPrefix(" ") || hasSuffix(" ") else { return self }
        return String(drop { $0 == " " }.reversed().drop { $0 == " " }.reversed())
    }
}
