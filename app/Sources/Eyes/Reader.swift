import ApplicationServices
import Foundation
import Core

/// One pass over a window. Collects what a person could press, fill in or choose, and nothing they can't see.
struct Reader {
    struct Place {
        var part: Part
        var clip: CGRect
        var parent = "", around = CGRect.zero
        var isHidden = false
        /// Inside a web page. Rows and lists there are only a way to lay things out, nothing to press.
        var isWeb = false
        /// Inside one of the Finder's columns.
        var isInColumn = false
        /// Inside a control, whose texts are its own and not the label of what comes next.
        var isInside = false
        /// Inside a row of a list, and what that row is called.
        var list: String?
        /// The number of the list around it.
        var listNumber = 0
        /// The line of a list or a table on a page.
        var row = 0
        /// The style of the heading on a page that it stands in, or 0.
        var style = 0
        /// Which element it sits in. Everything directly inside the same one has the same number.
        var group = 0
        /// The part of a page that is there to search it, or 0.
        var search = 0
    }
    /// Something people write longer texts in, and the elements it is made of.
    struct Text { let id: Int, group: Int; var parts: [AXUIElement] }

    /// Gives an element its number, the same one every time.
    let number: (AXUIElement) -> Int
    /// What has the keyboard. Some apps don't answer that, and then it is the field that says so itself.
    private(set) var focus: AXUIElement?
    private let isFront: Bool
    private(set) var controls: [Control] = []
    private(set) var texts: [Text] = []
    private(set) var dialog = ""
    /// The button that Return presses in it.
    private(set) var mainButton: Int?
    /// The biggest area that scrolls, for "scroll down".
    private(set) var scroll: (element: AXUIElement, frame: CGRect, part: Part, isWeb: Bool)?
    private var listed: Set<Int> = []
    /// The fields in each part of a page that is there to search it.
    private var searches: [Int: [Int]] = [:]
    private var window = CGRect.zero
    private var squashed = 0
    /// The last field it came by in a row, and whether that row is a folder.
    private var lastField: AXUIElement?, holds = false
    /// The columns of the Finder and what is open in each, and those it came by.
    private var columns: [Key: String] = [:], passed: [(frame: CGRect, title: String)] = []
    private let deadline = ContinuousClock.now + .seconds(2)
    /// All the texts that are no controls, and where they are.
    private(set) var shown = Hasher()
    /// The app stopped answering, so this reading is not to be trusted.
    var stuck = false
    /// A page in it is still loading, and whether that is the one somebody has opened.
    private(set) var isLoading = false, isIncomplete = false, address = ""
    /// Also lists what is scrolled out of sight. On a long page that takes far longer than what can be seen.
    private let further: Bool
    /// The last heading, and the short texts since the last control. Together they say what the next control belongs to.
    private var heading = "", labels: [String] = [], isRun = false
    /// The texts that stand before controls without a name, and which control each one is for.
    private var beside: (names: [Key: String], texts: Set<Key>) = ([:], [])
    /// What the line of a list or a table says, apart from the controls in it.
    private var said: [String] = []
    /// The links in lists and tables, and where they lead.
    private var places: [Int: (address: String, element: AXUIElement)] = [:]
    /// The window's own title, which some apps also show as a text that can be pressed.
    private var title = ""
    private var groups = 0
    /// Everything it came by. Some apps say that a thing is inside of what it holds, and there would be no end to that.
    private var met: Set<Key> = []

    init(focus: AXUIElement?, isFront: Bool = true, further: Bool, number: @escaping (AXUIElement) -> Int) { (self.focus, self.isFront, self.further, self.number) = (focus, isFront, further, number) }

    mutating func read(window element: AXUIElement) {
        guard let node = Node(element) else { return stuck = AX.isSilent(element) }
        (window, title) = (node.frame, node.title ?? "")
        // System Settings calls its whole window a dialog. A real one has no toolbar, or blocks the rest of the app.
        let isDialog = node.role == "AXSheet" || ["AXDialog", "AXSystemDialog"].contains(node.subrole)
            && (AX.one(element, kAXModalAttribute) as? Bool == true || !node.children.contains { AX.one($0, kAXRoleAttribute) as? String == "AXToolbar" })
        if isDialog, let title = node.title { dialog = title }
        if isDialog { findMainButton(of: element) }
        walk(all: node.children[...], Place(part: isDialog ? .dialog : .content, clip: window, parent: node.role, around: window), 0)
        // With several fields it is a form: where to, from when, how many guests.
        for fields in searches.values where fields.count == 1 {
            guard let i = controls.firstIndex(where: { $0.id == fields[0] }) else { continue }
            (controls[i].isSearch, controls[i].isText) = (true, false)
            texts.removeAll { $0.id == fields[0] }
        }
    }

    /// An open menu can reach outside its window, so it is only cut off by the edge of the menu itself.
    mutating func read(menu element: AXUIElement, _ depth: Int = 0) {
        guard let node = Node(element), Self.isVisible(node.frame) else { return }
        for child in node.children { walk(child, Place(part: .menu, clip: node.frame, parent: "AXMenu", around: node.frame), depth + 1) }
    }

    /// A text field that isn't part of any window. It lies on top of the row it is about, and for an icon below it or beside it.
    mutating func field(_ element: AXUIElement, over controls: inout [Control]) -> Control? {
        guard let node = Node(element), node.isField, Self.isVisible(node.frame) else { return nil }
        let count = self.controls.count, frame = node.frame, rows = controls.filter { $0.kind == .row }
        let row = rows.first { $0.box.holds((frame.midX, frame.midY)) } ?? rows.first { $0.isChosen && ($0.box.holds((frame.midX, frame.minY - 10)) || $0.box.holds((frame.minX - 10, frame.midY))) }
        // In a column there is no row as long as its name is being changed.
        let column = passed.first { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
        (heading, labels, isRun) = (row?.under ?? column?.title ?? "", [], false)  // What was read last in the window says nothing about it.
        add(node, .field, frame, false, Place(part: .content, clip: frame, list: row?.name ?? column.map { _ in "" }), isText: node.role == "AXTextArea")
        guard self.controls.count > count, let field = self.controls.last else { return nil }
        // While it is open, the name is only in there, and the row is left with a date and a size.
        if let row, !field.value.isEmpty, !row.name.contains(field.value), let i = controls.firstIndex(where: { $0.id == row.id }) { controls[i].name = "\(field.value), \(row.name)" }
        return field
    }

    private mutating func findMainButton(of box: AXUIElement) { mainButton = AX.element(AX.one(box, kAXDefaultButtonAttribute)).map(number) ?? mainButton }

    private static func isVisible(_ frame: CGRect) -> Bool { frame.width > 2 && frame.height > 2 }

    private mutating func walk(all children: ArraySlice<AXUIElement>, _ place: Place, _ depth: Int) {
        let before = beside
        defer { beside = before }
        beside = place.isWeb || children.count > 200 ? ([:], []) : Self.beside(children)
        for child in children { walk(child, place, depth) }
    }

    /// What the fields, pop-up menus and sliders in here are called that have no name of their own. In a box made with Apple's tools the texts come in any order,
    /// such as all three fields first and then their labels. But each stands before its field, in the same line and with nothing in between.
    private static func beside(_ children: ArraySlice<AXUIElement>) -> (names: [Key: String], texts: Set<Key>) {
        var out: (names: [Key: String], texts: Set<Key>) = ([:], [])
        let nodes = children.compactMap { Node($0) }.filter { isVisible($0.frame) }
        let nameless = nodes.filter { ($0.isField || ["AXPopUpButton", "AXSlider", "AXIncrementor"].contains($0.role)) && $0.name == nil && !$0.isOnlyText }
        guard !nameless.isEmpty else { return out }
        let texts = nodes.filter { $0.role == "AXStaticText" }, others = nodes.filter { !["AXStaticText", "AXImage"].contains($0.role) }
        for node in nameless {
            let frame = node.frame
            func isInLine(_ other: CGRect) -> Bool { (frame.minY...frame.maxY).contains(other.midY) || (other.minY...other.maxY).contains(frame.midY) }
            /// How far it is from there to here, or nil when it doesn't come first.
            func gap(_ other: CGRect) -> CGFloat? {
                let gap = readsLeft ? other.minX - frame.maxX : frame.minX - other.maxX
                return isInLine(other) && gap > -4 ? gap : nil
            }
            guard let text = texts.compactMap({ text in gap(text.frame).map { (node: text, gap: $0) } }).min(by: { $0.gap < $1.gap }),
                  let name = Self.label(text.node.value as? String ?? text.node.title ?? text.node.about),
                  !others.contains(where: { !CFEqual($0.element, node.element) && gap($0.frame).map { $0 < text.gap } ?? false }) else { continue }
            out.names[Key(element: node.element)] = name
            out.texts.insert(Key(element: text.node.element))
        }
        return out
    }

    private mutating func walk(_ element: AXUIElement, _ place: Place, _ depth: Int = 0) {
        guard depth < 80, !stuck, ContinuousClock.now < deadline, met.insert(Key(element: element)).inserted else { return }
        guard let node = Node(element) else { return stuck = AX.isSilent(element) }  // If the app still answers, just this element is gone.
        guard !["AXMenuBar", "AXScrollBar", "AXSplitter"].contains(node.role) else { return }
        let seen = node.frame.intersection(place.clip)
        var isHidden = place.isHidden
        if Self.isVisible(node.frame) {
            guard Self.isVisible(seen) || further else { return }
            isHidden = isHidden || !Self.isVisible(seen)
        } else if further {
            isHidden = isHidden || node.frame.minY >= place.clip.maxY - 2 || node.frame.maxY <= place.clip.minY + 2
        } else if node.frame.minY >= place.clip.maxY - 2 || node.frame.maxY <= place.clip.minY + 2 {
            // Chrome wraps pages in boxes without any height, so those have to be looked into. But it also squashes everything out of
            // sight flat against the edge of the page, which is most of a long article, so stop after a while.
            squashed += 1
            guard squashed < 300 else { return }
        }
        if node.role == "AXMenu" { return read(menu: element, depth) }
        // Only what other things are in has a triangle, and the name of a file stands right before it.
        if node.role == "AXTextField" { lastField = element } else if node.role == "AXDisclosureTriangle" { holds = lastField.map(Self.isFolder) ?? false }

        var here = place
        here.part = part(of: node, in: place)
        (here.parent, here.around, here.isHidden) = (node.role, node.frame, isHidden)
        if here.part == .dialog, place.part != .dialog { findMainButton(of: element) }
        if here.part == .dialog, node.role == "AXStaticText", dialog.count < 500, let text = AX.line(node.value) ?? node.title ?? node.about {
            dialog = String((dialog.isEmpty ? text : dialog + " " + text).prefix(500))
        }
        if node.role == "AXHeading" {
            (heading, labels) = (node.title ?? AX.line(Node.texts(under: element, most: 2).joined(separator: " ")) ?? heading, [])
            if place.isWeb { here.style = Node.style(of: element) }
        }
        let isFocus = focus.map { CFEqual($0, element) } ?? false
        // A file in one of the Finder's columns is only a picture and a name next to it.
        let file = node.role == "AXTextField" && place.isInColumn ? AX.line(AX.one(element, kAXFilenameAttribute)) : nil
        if node.role == "AXBrowser" { findColumns(of: element) }
        let column = columns[Key(element: element)]
        if column != nil { here.isInColumn = true }
        if node.role == "AXStaticText" || !isFocus && file == nil && node.isOnlyText {
            guard !place.isInside else { return }
            let text = node.value as? String ?? node.title ?? node.about
            if !isHidden { shown.combine(text); shown.combine(seen.minX); shown.combine(seen.minY) }
            if place.row != 0, let line = AX.line(text), line.count <= Self.longestLabel, line.contains(where: { $0.isLetter || $0.isNumber }), text?.first?.isWhitespace == false, text?.last?.isWhitespace == false { said.append(line) }
            if let name = AX.line(text), name != title, name.count <= Self.longestLabel, AX.actions(element).contains(kAXPressAction) { return add(node, .button, seen, isHidden, here, as: name) }
            return beside.texts.contains(Key(element: element)) ? () : label(text)
        }
        if ["AXScrollArea", "AXWebArea"].contains(node.role), Self.isVisible(seen) {
            here.clip = seen
            let isBigger = scroll.map { seen.width * seen.height > $0.frame.width * $0.frame.height } ?? true
            if here.part == scroll?.part ? isBigger : scroll == nil || here.part == .dialog || (here.part == .content && scroll?.part != .dialog) {
                scroll = (element, seen, here.part, place.isWeb || node.role == "AXWebArea")
            }
        }
        if let column {
            passed.append((seen, column))
            (heading, labels) = (column, [])
            return visit(node, here, depth)
        }

        here.isWeb = place.isWeb || node.role == "AXWebArea"
        if here.isWeb, node.subrole == "AXLandmarkSearch" { here.search = number(element) }
        if node.role == "AXWebArea" {
            // A page can have others inside it. The outermost is the one that somebody has opened.
            if AX.one(element, "AXLoaded") as? Bool == false { (isLoading, isIncomplete) = (true, isIncomplete || !place.isWeb) }
            if !place.isWeb, address.isEmpty { address = node.address ?? "" }
        }
        if place.isWeb, node.role == "AXRow" ? node.subrole != "AXOutlineRow" && !AX.actions(element).contains(kAXPressAction) : place.parent == "AXList" || node.subrole == "AXDocumentArticle" { return visitLine(node, here, depth) }
        guard let kind = file != nil ? .row : node.kind(in: place.parent), Self.isVisible(seen) || further else {
            // What is in a group with a name belongs to that name, and what comes after it doesn't. The same goes for the parts of a window.
            let first = controls.count
            defer { if controls.count == first, ["AXGroup", "AXUnknown", "AXImage", "AXCell"].contains(node.role) { addPressable(node, seen, isHidden, here) } }
            let isPart = ["AXToolbar", "AXSplitGroup", "AXScrollArea", "AXWebArea"].contains(node.role), name = isPart || node.role == "AXHeading" ? nil : node.title ?? node.about
            guard isPart || name.map({ $0.count <= Self.longestLabel }) ?? false else { return visit(node, here, depth) }
            let before = (heading, labels)
            (heading, labels) = (name ?? "", [])
            visit(node, here, depth)
            (heading, labels) = before
            return
        }
        let at = controls.count
        if kind == .tab, here.part != .dialog { here.part = .tabs }
        add(node, kind, seen, isHidden, here, as: file, isText: node.role == "AXTextArea" && place.parent != "AXComboBox" && here.part != .toolbar)
        switch kind {
        case .row: visitRow(node, here, depth, from: at)
        case .menu, .button, .option: // Only for a menu that hangs open below it.
            guard node.role != "AXButton", node.role != "AXRadioButton", node.role != "AXDisclosureTriangle" else { return }
            here.isInside = true
            for child in node.children { walk(child, here, depth + 1) }
        default: return
        }
    }

    private static let longestLabel = 60

    /// A text that can be what something next to it is called.
    private static func label(_ text: String?) -> String? {
        AX.line(text).flatMap { $0.count <= longestLabel && $0.contains(where: \.isLetter) ? $0 : nil }
    }

    /// Remembers a short text as the label of what comes next. Pieces of a paragraph have a space at one of their ends.
    private mutating func label(_ text: String?) {
        guard let text, let line = AX.line(text) else { return }
        guard text.first?.isWhitespace == false, text.last?.isWhitespace == false || line.hasSuffix(":") else { return (labels, isRun) = ([], false) }
        guard text.count <= Self.longestLabel, line.contains(where: \.isLetter) else { return }
        // Keep the first line of a card as well as the two nearest labels.
        if !isRun { labels = [] }
        if labels.count == 3 { labels.remove(at: 1) }
        labels.append(line)
        isRun = true
    }

    private mutating func visit(_ node: Node, _ here: Place, _ depth: Int) {
        var here = here
        groups += 1
        here.group = groups
        // The text right before a list on a page says what the list is about.
        let before = heading
        defer { heading = before }
        if here.isWeb, node.role == "AXList", isRun, let label = labels.last { heading = label }
        // Long lists hold every row, also the thousands out of sight. Every web element answers this too, so only real lists are asked.
        let isList = ["AXTable", "AXOutline", "AXList"].contains(node.role)
        if isList { here.listNumber = number(node.element) }
        let rows = isList ? AX.elements(AX.one(node.element, further ? kAXRowsAttribute : kAXVisibleRowsAttribute)) : []
        guard !rows.isEmpty else { return walk(all: here.isInColumn ? Self.near(here.clip, of: node) : node.children[...], here, depth + 1) }
        let first = controls.count, isOutline = node.role == "AXOutline" && !here.isWeb, whole = heading
        if let header = AX.element(AX.one(node.element, kAXHeaderAttribute)) {
            // The one in Finder has no height, although the buttons in it have.
            let parts = here.isWeb ? [] : AX.elements(AX.one(header, kAXChildrenAttribute))
            for part in parts.isEmpty ? [header] : parts { walk(part, here, depth + 1) }
        }
        let columns = Set(controls[first...].map { $0.own ?? $0.name })
        var titles: [(level: Int, name: String?)] = []
        for row in rows.prefix(300) {
            if isOutline, case let known = AX.many(row, [kAXDisclosureLevelAttribute, kAXDisclosingAttribute, kAXSelectedAttribute]).values, known.count == 3, let level = known[0] as? Int {
                // It ends where the next row of its own level begins.
                while let last = titles.last, level <= last.level {
                    titles.removeLast()
                    heading = titles.last?.name ?? whole
                }
                if known[1] as? Bool == true, known[2] as? Bool != true, !Self.hasTriangle(row) {
                    // Finder also shows what the columns are called as such a row.
                    let texts = Node.texts(under: row, most: 6).filter { !columns.contains($0) }.prefix(2)
                    let title = texts.isEmpty ? whole : texts.joined(separator: ", ")
                    heading = title
                    // It may have a button of its own, such as "Show" or a plus.
                    if !texts.isEmpty { for child in Node(row)?.children ?? [] { walk(child, here, depth + 1) } }
                    titles.append((level, title))
                    (heading, labels, isRun) = (title, [], false)
                    continue
                }
            }
            walk(row, here, depth + 1)
        }
    }

    /// The files in one of the Finder's columns around the ones in sight. There can be thousands, and a column doesn't say which ones it shows. But they all
    /// have the same height.
    private static func near(_ clip: CGRect, of list: Node, most: Int = 300) -> ArraySlice<AXUIElement> {
        let all = list.children[...]
        guard all.count > most, list.frame.height > 0 else { return all }
        let middle = min(max(0, (clip.midY - list.frame.minY) / list.frame.height), 1) * Double(all.count), start = min(max(0, Int(middle) - most / 2), all.count - most)
        return all[start..<start + most]
    }

    /// An open row without a triangle to close it is the title of those below it, like "Favorites" in Finder. Nobody can choose it.
    private static func hasTriangle(_ element: AXUIElement, _ depth: Int = 0) -> Bool {
        guard let node = Node(element) else { return false }
        return node.role == "AXDisclosureTriangle" || depth < 4 && node.children.prefix(8).contains { hasTriangle($0, depth + 1) }
    }

    /// Lists what is inside a row when it can do something the row itself can't.
    private mutating func visitRow(_ node: Node, _ here: Place, _ depth: Int, from start: Int) {
        let row = controls.count > start ? controls[start] : nil, first = controls.count, before = (heading, labels)
        var here = here
        here.list = row?.name ?? ""
        (lastField, holds) = (nil, node.role != "AXRow" && Self.isFolder(node.element))
        for child in node.children { walk(child, here, depth + 1) }
        if row != nil { controls[start].holds = holds }
        (heading, labels) = before
        guard let row else { return }
        var inside = Array(controls[first...])
        controls.removeSubrange(first...)
        if inside.contains(where: { $0.kind == .link && $0.name == row.name }) { controls.removeLast() } else { inside.removeAll { $0.name == row.name } }
        controls += inside.prefix(4)
    }

    /// The Finder can show a folder next to the one that it is in, and that next to the one above. What is selected in one column is open in the next, so that
    /// is what the next one is called.
    private mutating func findColumns(of browser: AXUIElement) {
        var title = ""
        for column in AX.elements(AX.one(browser, kAXColumnsAttribute)) {
            columns[Key(element: column)] = title
            let list = AX.elements(AX.one(column, kAXChildrenAttribute)).first { AX.one($0, kAXRoleAttribute) as? String == "AXList" }
            let entry = list.flatMap { AX.elements(AX.one($0, kAXSelectedChildrenAttribute)).first }
            title = entry.flatMap { AX.elements(AX.one($0, kAXChildrenAttribute)).firstAnswer { AX.one($0, kAXFilenameAttribute) as? String } } ?? ""
        }
    }

    /// The address of a folder ends in a slash. So does that of an app, but its name has an ending of its own.
    private static func isFolder(_ element: AXUIElement) -> Bool {
        guard let place = AX.address(AX.one(element, kAXURLAttribute)), place.hasSuffix("/"), let name = place.split(separator: "/").last else { return false }
        return !name.dropFirst().contains(".")
    }

    /// A line of a list or a table on a page. What else it says tells what the buttons and links in it are for.
    private mutating func visitLine(_ node: Node, _ here: Place, _ depth: Int) {
        var here = here
        here.row = number(node.element)
        let first = controls.count, before = (heading, labels, said)
        (labels, isRun, said) = ([], false, [])
        visit(node, here, depth)
        dropDoubles(from: first)
        let line = first..<controls.count, names = Set(controls[line].map(\.name)), near = said.filter { !names.contains($0) }.prefix(2).joined(separator: ", ")
        for i in line where controls[i].row == here.row { controls[i].near = near }
        // What has no heading is called by the first link in it.
        let links = line.filter { controls[$0].kind == .link && controls[$0].row == here.row && here.isWeb }
        if !links.contains(where: { controls[$0].list != 0 }), let title = links.first(where: { Self.words(controls[$0].name) > 0 }) { controls[title].list = here.listNumber }
        (heading, labels, said) = before
    }

    /// Results of a search often have two links to the same page: its address and its title, or a picture and its title. The one that reads better stays.
    private mutating func dropDoubles(from first: Int) {
        var best: [String: Int] = [:], gone: Set<Int> = []
        for i in first..<controls.count where controls[i].kind == .link {
            guard let place = places[controls[i].id]?.address else { continue }
            guard let other = best[place] else { best[place] = i; continue }
            // A title has more words than an address. But what a picture is called is nowhere to be seen, so there any written word is better.
            let (here, there) = (Self.words(controls[i].name), Self.words(controls[other].name)), (isPicture, wasPicture) = (isPicture(controls[i].id), isPicture(controls[other].id))
            let isBetter = isPicture == wasPicture ? here > there : isPicture ? there == 0 : here > 0
            gone.insert(isBetter ? other : i)
            if isBetter { best[place] = i }
        }
        guard !gone.isEmpty else { return }
        controls = controls.indices.filter { !gone.contains($0) }.map { controls[$0] }
    }

    /// Whether this link is a picture without any words in it.
    private func isPicture(_ link: Int) -> Bool { places[link].map { Node.isPicture($0.element) } ?? false }

    /// LibreOffice only says where the keyboard is while it has it, and not while somebody writes in this app's own field. But it gets it back, and then what is
    /// typed goes into its document, where the cursor is.
    mutating func findKeyboard() {
        guard isFront, focus == nil else { return }
        let native = texts.filter { text in controls.first { $0.id == text.id }.map { !$0.isWeb && $0.part == .content } ?? false }
        let split = native.compactMap { text in text.parts.count > 1 ? text.parts.first { AX.cursor(in: $0) != nil } : nil }
        focus = split.count == 1 ? split[0] : native.count == 1 ? native[0].parts[0] : nil
    }

    /// Where the cursor is in a text of several parts, or what of it is selected. `cursors` is what each part says about itself: only those where it is know.
    static func cursor(in texts: [String], _ cursors: [Range<Int>?]) -> Range<Int>? {
        guard let first = cursors.firstIndex(where: { $0 != nil }), let last = cursors.lastIndex(where: { $0 != nil }) else { return nil }
        // The text and the cursor are two questions. Whoever deletes something in between leaves the cursor behind the end.
        guard zip(texts, cursors).allSatisfy({ $1?.upperBound ?? 0 <= $0.utf16.count }) else { return nil }
        // Selected across several of them, it goes on to the end of one and from the start of the next.
        for i in first...last {
            guard let cursor = cursors[i], i == last || cursor.upperBound >= texts[i].utf16.count, i == first || cursor.lowerBound == 0 else { return nil }
        }
        let starts = texts.reduce(into: [0]) { $0.append($0.last! + $1.utf16.count + 1) }
        return (starts[first] + cursors[first]!.lowerBound)..<(starts[last] + cursors[last]!.upperBound)
    }

    private static func words(_ name: String) -> Int { name.contains("://") ? 0 : name.split(separator: " ").count { $0.contains(where: \.isLetter) } }

    /// Something that can be pressed although it doesn't call itself a button. Web pages and new Mac apps are full of those.
    private mutating func addPressable(_ node: Node, _ seen: CGRect, _ isHidden: Bool, _ place: Place) {
        // What has neither a name nor anything in it can't be called anything.
        let own = node.title ?? node.about
        guard !place.isInside, own != nil || !node.children.isEmpty, node.frame.width < window.width * 0.9 || node.frame.height < window.height * 0.5, AX.actions(node.element).contains(kAXPressAction),
              let name = own ?? AX.line(Node.texts(under: node.element, most: 4).joined(separator: ", ")) else { return }
        add(node, .button, seen, isHidden, place, as: name)
    }

    /// `isText` is for documents, messages and notes, where new words go in at the cursor. The box for a font can be a text area too, but it only holds one line.
    private mutating func add(_ node: Node, _ kind: Control.Kind, _ seen: CGRect, _ isHidden: Bool, _ here: Place, as given: String? = nil, isText: Bool = false) {
        if isFront, focus == nil, kind == .field, node.focused == true { focus = node.element }
        // The text inside a box for a font or a size has the keyboard for the whole box.
        if isFront, node.role == "AXComboBox", node.children.contains(where: { inside in focus.map { CFEqual($0, inside) } ?? (AX.one(inside, kAXFocusedAttribute) as? Bool == true) }) { focus = node.element }
        let hasKeyboard = focus.map { CFEqual($0, node.element) } ?? false
        let beside = beside.names[Key(element: node.element)], label = beside ?? (isRun && [.field, .menu, .slider, .checkbox].contains(kind) ? labels.last : nil)
        // A pop-up without any name is called by what it is set to.
        let headline = node.mayHoldHeadline(isWeb: here.isWeb) ? node.headline : nil
        let shown = kind == .menu ? AX.line(node.value) : nil, own = node.name(headline?.words) ?? given
        // A name in a list that can be changed is called by what is written in it, and that is what the row is called already.
        let isInPlace = kind == .field && here.list != nil && !here.isWeb, title = isInPlace && own == AX.line(node.value) ? nil : own
        let nameless = node.isPassword ? Eyes.namelessPassword : node.role == "AXTextArea" ? Eyes.namelessText : node.isField && hasKeyboard ? isInPlace ? Eyes.nameInList : Eyes.namelessField : nil
        // Some apps hand over a document paragraph by paragraph. It still is one text, and the first of them stands for all of it.
        if isText, title == nil, label == nil, !here.isWeb, let text = texts.last, text.group == here.group, text.id == controls.last?.id { return texts[texts.count - 1].parts.append(node.element) }
        guard let called = given ?? title ?? label ?? shown ?? nameless else { return }
        // The top of a column sorts a list by it. Just "Name" would be the field for a name to anybody who only reads the words.
        let name = node.subrole == "AXSortButton" ? "Sort by \(called)" : called
        isRun = false
        let id = number(node.element)
        guard listed.insert(id).inserted else { return }
        let place = Self.isVisible(seen) ? seen : node.frame, box = Box(x: place.minX, y: place.minY, width: place.width, height: place.height)
        var control = Control(id: id, kind: kind, name: name, value: node.shown(as: kind), box: box, part: here.part, isSecret: node.isPassword)
        (control.isEnabled, control.isChosen, control.isSeen) = (node.enabled, node.selected && [.row, .tab, .option, .button].contains(kind), Self.isVisible(seen) && !isHidden)
        (control.under, control.row) = (heading, here.row)
        if kind == .row { control.list = here.listNumber } else if kind == .link, here.isWeb { control.list = -(here.style != 0 ? here.style : headline?.style ?? 0) }
        // A label that is already the name of one control says nothing about the next.
        if beside != nil || labels.last == called { labels = [] }
        control.near = labels.suffix(2).joined(separator: ", ")
        if here.isWeb, kind == .button, here.row == 0, labels.count > 1 {
            if let last = labels.last, !Page.describes(last) { control.near = labels[labels.count - 2] }
            if heading.isEmpty, labels.count == 3 { control.under = labels[0] }
        }
        if kind == .slider { control.scale = AX.scale(node.element) }
        control.opensMenu = ["AXPopUpButton", "AXMenuButton"].contains(node.role)
        // Google's search field is made of a whole text area, and still there is only one thing in it, and Return looks that up.
        control.isSearch = kind == .field && node.subrole == "AXSearchField"
        if kind == .field, here.search != 0 { searches[here.search, default: []].append(id) }
        let isSearch = here.isWeb && (control.isSearch || ["search", "find", "filter"].contains(Speech.plain(name).first ?? ""))
        (control.isText, control.own) = (isText && !isSearch, own == name ? nil : own ?? "")
        if control.isText { texts.append(Text(id: id, group: here.group, parts: [node.element])) }
        (control.isInPlace, control.isInRow, control.isWeb) = (isInPlace && hasKeyboard, here.list != nil && kind != .row, here.isWeb)
        if kind == .link, let there = node.address {
            if here.row != 0 { places[id] = (there, node.element) }
            (control.leadsOn, control.isAbroad, control.isActing) = (here.isWeb && Clues.isPage(there, besides: address), here.isWeb && Clues.isInside(there, from: address), here.isWeb && Clues.isNowhere(there))
            control.isCurrentPage = here.isWeb && !control.isActing && there == address && (there.hasPrefix("https://") || there.hasPrefix("http://"))
        }
        controls.append(control)
    }

    private func part(of node: Node, in place: Place) -> Part {
        if node.subrole == AX.note, !place.isWeb, place.part == .content { return .toolbar }
        if place.part == .dialog || node.role == "AXSheet" || ["AXApplicationDialog", "AXApplicationAlertDialog", "AXDialog", "AXSystemDialog"].contains(node.subrole) { return .dialog }
        if place.part != .content || place.isInColumn { return place.part }
        if node.role == "AXToolbar" { return .toolbar }
        // The narrow column on the leading side, which is the right one in Arabic and Hebrew.
        let isColumn = place.parent == "AXSplitGroup" || ["AXOutline", "AXList", "AXTable"].contains(node.role)
        let whole = place.parent == "AXSplitGroup" ? place.around : window
        let gap = min(abs(node.frame.minX - whole.minX), Self.readsLeft ? abs(node.frame.maxX - whole.maxX) : .infinity)
        return isColumn && gap < 24 && node.frame.width > 40 && node.frame.width < whole.width * 0.4 && node.frame.height > whole.height * 0.4 ? .sidebar : .content
    }

    static let readsLeft = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en").characterDirection == .rightToLeft
}
