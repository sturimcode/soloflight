import AppKit
import ApplicationServices
import Core
import Synchronization

/// Small, careful wrappers around the accessibility calls. What another app answers can be of any type or missing, so everything is checked.
package enum AX {
    /// A recording that answers in place of the apps, for tests and tools.
    package nonisolated(unsafe) static var replay: Replay? { didSet { silent.withLock { $0 = [:] } } }
    /// The processes that have just let two questions run out of time, and until when they get no more. Each one would cost another second.
    /// A page in Safari has a process of its own, so this can also be a part of an app.
    private static let silent = Mutex<[pid_t: ContinuousClock.Instant]>([:])
    private static func process(of element: AXUIElement) -> pid_t { replay?.process(of: element) ?? pid(element) }

    /// Whether it let the last questions run out of time, so that something may be missing.
    package static func isSilent(_ element: AXUIElement) -> Bool { silent.withLock { $0[process(of: element)].map { .now < $0 } ?? false } }
    /// Whether anything did, such as the page in a window that goes on answering itself.
    static var isAnySilent: Bool { silent.withLock { $0.values.contains { .now < $0 } } }

    /// Asking our own app runs its interface code on the calling thread, which is only safe on the main one. Every other app is asked right here.
    private static func ask<T>(_ element: AXUIElement, _ work: () -> T) -> T {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid == getpid() && !Thread.isMainThread ? DispatchQueue.main.sync(execute: work) : work()
    }

    /// An app that has just quit can't complete anything either, but that is known at once.
    private static func timed(_ element: AXUIElement, _ work: () -> AXError) -> (error: AXError, isLate: Bool) {
        if let replay, !replay.answers(element) { Thread.sleep(forTimeInterval: replay.wait.withLock { $0 }); return (.cannotComplete, true) }
        let start = ContinuousClock.now, error = replay == nil ? ask(element, work) : .success
        return (error, error == .cannotComplete && .now - start > .milliseconds(500))
    }

    /// When listing other windows, even a label inside a tab has its own timeout. Stop asking after the list has gone back.
    final class Search: Sendable {
        let end: DispatchTime
        let missed = Mutex(false)
        init(until end: DispatchTime) { self.end = end }
    }
    @TaskLocal static var search: Search?

    /// Every question but `answers` goes through here. One that takes too long can be the fault of that question, so the shortest there is comes after it.
    private static func question(_ element: AXUIElement, _ work: () -> AXError) -> AXError {
        if let search {
            guard .now() < search.end else { return .cannotComplete }
            AXUIElementSetMessagingTimeout(element, 0.15)
        }
        let (error, isLate) = isSilent(element) ? (AXError.cannotComplete, false) : timed(element, work)
        if error == .cannotComplete { search?.missed.withLock { $0 = true } }
        if isLate, search == nil { answers(element) }
        return error
    }

    package static func many(_ element: AXUIElement, _ names: [String]) -> (values: [Any], error: AXError) {
        var out: CFArray?
        let error = question(element) { AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &out) }
        if error == .success, let replay { return (names.map { replay.value(of: element, $0) ?? NSNull() }, error) }
        guard error == .success, let values = out as? [Any], values.count == names.count else { return ([], error) }
        return (values, error)
    }

    package static func one(_ element: AXUIElement, _ name: String) -> Any? {
        var out: CFTypeRef?
        guard question(element, { AXUIElementCopyAttributeValue(element, name as CFString, &out) }) == .success else { return nil }
        return replay.map { $0.value(of: element, name) } ?? out
    }

    /// The words between two marks in a page. That is how browsers say what is selected.
    static func words(_ page: AXUIElement, at marks: AnyObject) -> String? {
        let name = "AXStringForTextMarkerRange"
        if let replay { return replay.value(of: page, name) as? String }
        var out: CFTypeRef?
        guard question(page, { AXUIElementCopyParameterizedAttributeValue(page, name as CFString, marks, &out) }) == .success else { return nil }
        return out as? String
    }

    /// Where some of the letters of a text stand. Nil when the app can't tell, and a recording never can.
    static func box(of letters: Range<Int>, in text: AXUIElement) -> CGRect? {
        var range = CFRange(location: letters.lowerBound, length: letters.count), out: CFTypeRef?, box = CGRect.zero
        guard replay == nil, let marks = AXValueCreate(.cfRange, &range), question(text, { AXUIElementCopyParameterizedAttributeValue(text, kAXBoundsForRangeParameterizedAttribute as CFString, marks, &out) }) == .success,
              let out, CFGetTypeID(out) == AXValueGetTypeID() else { return nil }
        return AXValueGetValue(out as! AXValue, .cgRect, &box) ? box : nil
    }

    /// False when the app is frozen or too busy to reply within the time limit. Asking this also wakes up Chrome: it only shows its pages
    /// after somebody asks the app for its role by itself.
    @discardableResult package static func answers(_ element: AXUIElement) -> Bool {
        var out: CFTypeRef?
        let (error, isLate) = timed(element) { AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &out) }
        silent.withLock { $0[process(of: element)] = isLate ? .now + .seconds(1) : nil }
        return error != .cannotComplete
    }

    package static func set(_ element: AXUIElement, _ name: String, _ value: CFTypeRef) -> AXError {
        ask(element) { AXUIElementSetAttributeValue(element, name as CFString, value) }
    }

    /// Whether something can be put there. Nil when nobody wrote it down in a recording.
    package static func canSet(_ element: AXUIElement, _ name: String) -> Bool? {
        var can: DarwinBoolean = false
        guard question(element, { AXUIElementIsAttributeSettable(element, name as CFString, &can) }) == .success else { return false }
        guard let replay else { return can.boolValue }
        return replay.value(of: element, Recording.settable).flatMap { $0 as? [Any] }.map { $0.contains { $0 as? String == name } }
    }

    static func listen(_ app: AXUIElement, for name: String, _ observer: AXObserver, _ link: UnsafeMutableRawPointer) -> AXError {
        question(app) { AXObserverAddNotification(observer, app, name as CFString, link) }
    }

    package static func act(_ element: AXUIElement, _ action: String) -> AXError {
        ask(element) { AXUIElementPerformAction(element, action as CFString) }
    }

    /// Whether an action did work, as far as its answer tells. Doing it once more with the mouse would open or press twice.
    /// No answer usually means that it did: something opened, and the app is busy with that. And Finder opens what it is asked to, and then says that it
    /// doesn't know such an attribute.
    package static func didWork(_ answer: AXError) -> Bool { [.success, .cannotComplete, .attributeUnsupported].contains(answer) }

    package static func actions(_ element: AXUIElement) -> [String] {
        var out: CFArray?
        guard question(element, { AXUIElementCopyActionNames(element, &out) }) == .success else { return [] }
        if let replay { return replay.number(of: element).map { replay.recording.elements[$0].actions } ?? [] }
        return out as? [String] ?? []
    }

    /// The topmost element at a point, in one app or on the whole screen.
    package static func hit(_ root: AXUIElement, _ x: Double, _ y: Double) -> AXUIElement? {
        var out: AXUIElement?
        _ = ask(root) { AXUIElementCopyElementAtPosition(root, Float(x), Float(y), &out) }
        return out
    }

    /// Whose window is in front there. What floats above all windows doesn't count, like the Dock, a menu, or our own ring.
    package static func owner(ofWindowAt point: CGPoint) -> pid_t? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? [], levels = 0..<Int(CGWindowLevelForKey(.dockWindow))
        return all.first { window in
            guard let level = window[kCGWindowLayer] as? Int, levels.contains(level), window[kCGWindowAlpha] as? Double ?? 1 > 0, let box = window[kCGWindowBounds] as? NSDictionary else { return false }
            return CGRect(dictionaryRepresentation: box)?.contains(point) ?? false
        }?[kCGWindowOwnerPID] as? pid_t
    }

    package static func pid(_ element: AXUIElement) -> pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    // MARK: turning answers into Swift values

    package static func element(_ value: Any?) -> AXUIElement? {
        guard let value = value as CFTypeRef?, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)  // Safe: the type was checked above.
    }

    package static func elements(_ value: Any?) -> [AXUIElement] { (value as? [Any])?.compactMap { element($0) } ?? [] }

    package static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init) }

    /// One line without the invisible marks that web pages and chat apps put in their text, and without the letters that icon fonts draw as pictures.
    package static func line(_ value: Any?) -> String? {
        guard let text = (value as? String) ?? (value as? NSAttributedString)?.string else { return nil }
        var clean = String.UnicodeScalarView()
        clean.append(contentsOf: text.unicodeScalars.prefix(1000).filter { !isInvisible($0) && $0.properties.generalCategory != .privateUse })
        let line = String(clean).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : String(line.prefix(200))
    }

    /// Where a word may break, which way the text runs, and where a picture stands in it.
    static func isInvisible(_ letter: Unicode.Scalar) -> Bool {
        switch letter.value {
        case 0xAD, 0x200B, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF, 0xFFFC: true
        default: false
        }
    }

    /// Where a link leads. Recordings hold it as text.
    static func address(_ value: Any?) -> String? { (value as? URL)?.absoluteString ?? value as? String }

    /// Some elements are nowhere, and say so with a place that is infinite or no number at all. Those have no size either.
    package static func frame(_ position: Any?, _ size: Any?) -> CGRect {
        var point = CGPoint.zero, extent = CGSize.zero
        if let value = position as CFTypeRef?, CFGetTypeID(value) == AXValueGetTypeID() { AXValueGetValue(value as! AXValue, .cgPoint, &point) }
        if let value = size as CFTypeRef?, CFGetTypeID(value) == AXValueGetTypeID() { AXValueGetValue(value as! AXValue, .cgSize, &extent) }
        return [point.x, point.y, extent.width, extent.height].allSatisfy { abs($0) < 1e9 } ? CGRect(origin: point, size: extent) : .zero
    }

    package static func range(_ value: Any?) -> CFRange? {
        guard let value = value as CFTypeRef?, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue, .cfRange, &range) ? range : nil
    }

    /// Which letters of a text an app means. Where there are none, some answer with -1, and some with the biggest number there is.
    package static func letters(_ name: String, of text: AXUIElement) -> Range<Int>? {
        range(one(text, name)).flatMap { [$0.location, $0.length].allSatisfy((0..<Int.max / 4).contains) ? $0.location..<($0.location + $0.length) : nil }
    }

    /// Fields in apps made for iPhones can be tapped. Asked for the keyboard instead, some of them say from then on that they have it, and it never gets there.
    package static func isTappable(_ field: AXUIElement) -> Bool {
        actions(field).contains(kAXPressAction) && [kAXTextFieldRole, kAXTextAreaRole].contains(one(field, kAXRoleAttribute) as? String)
    }

    /// What is in a text field. Nil when it doesn't say. In apps made for iPhones an empty one has no value, and says that there are no letters in it. Elsewhere that
    /// can also be a field that never says anything.
    package static func text(in field: AXUIElement) -> String? {
        one(field, kAXValueAttribute) as? String ?? (isTappable(field) && number(one(field, kAXNumberOfCharactersAttribute)) == 0 ? "" : nil)
    }

    /// Where the cursor is in a text, or what of it is selected. Nil when that is in another part of the same text.
    package static func cursor(in text: AXUIElement) -> Range<Int>? { letters(kAXSelectedTextRangeAttribute, of: text) }

    /// What an app says has the keyboard. When a box has just closed, LibreOffice names what is left of it, and that isn't anything any more.
    package static func focused(in app: AXUIElement) -> AXUIElement? {
        guard let found = element(one(app, kAXFocusedUIElementAttribute)), one(found, kAXRoleAttribute) is String else { return nil }
        guard pid(app) == getpid() else { return found }
        // In our own windows it can be the field a request is typed into. Nobody means that one.
        return element(one(app, kAXMainWindowAttribute)).flatMap { main in element(one(found, kAXWindowAttribute)).map { CFEqual($0, main) } } == true ? found : nil
    }

    package static func frame(of element: AXUIElement) -> CGRect {
        let values = many(element, [kAXPositionAttribute, kAXSizeAttribute]).values
        return values.count == 2 ? frame(values[0], values[1]) : .zero
    }

    /// Core's scale for a slider, from the lowest and highest value the slider gives.
    package static func scale(_ element: AXUIElement) -> Scale {
        let values = many(element, [kAXMinValueAttribute, kAXMaxValueAttribute]).values
        let low = number(values.first) ?? 0, high = number(values.last) ?? 100
        return high > low && low.isFinite && high.isFinite ? Scale(low: low, high: high) : Scale(low: 0, high: 100)
    }

    /// The window a person would say they are looking at.
    package static func window(of app: AXUIElement) -> AXUIElement? {
        // Our own pill can have the keyboard, but it is never the window someone wants to work in.
        let order = pid(app) == getpid() ? [kAXMainWindowAttribute] : [kAXFocusedWindowAttribute, kAXMainWindowAttribute]
        // One in the Dock is on this list too, with everything in it at the place where it was.
        return order.firstAnswer { element(one(app, $0)).flatMap { isNote($0) ? nil : $0 } } ?? elements(one(app, kAXWindowsAttribute)).first { one($0, kAXMinimizedAttribute) as? Bool != true && !isNote($0) }
    }

    /// Whether a window only hangs at the edge of another one. Chrome asks there about a password or about notifications, and goes on without an answer. All of it
    /// can be found in the window it belongs to as well.
    private static func isNote(_ window: AXUIElement) -> Bool {
        one(window, kAXSubroleAttribute) as? String == kAXUnknownSubrole && elements(one(window, kAXChildrenAttribute)).first.map { one($0, kAXSubroleAttribute) as? String == note } ?? false
    }

    /// What Chrome calls a box of its own that doesn't take the keyboard. One that does is an "AXApplicationDialog". On a page both have to be dealt with first.
    package static let note = "AXApplicationAlertDialog"

    /// Whether it is somewhere in a web page. Some pages have more than forty levels, so only a way up that ends is one that leads out of the page.
    package static func isInPage(_ element: AXUIElement) -> Bool {
        var next: AXUIElement? = element
        for _ in 0..<200 {
            guard let around = next else { return false }
            if one(around, kAXRoleAttribute) as? String == "AXWebArea" { return true }
            next = AX.element(one(around, kAXParentAttribute))
        }
        return true
    }
}

/// An element as a dictionary key: two references to the same control count as one.
package struct Key: Hashable, @unchecked Sendable {
    let element: AXUIElement
    package static func == (a: Key, b: Key) -> Bool { CFEqual(a.element, b.element) }
    package func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}

/// What is asked about every element. The value isn't here, because it is only read once we know this isn't a password field.
package struct Node {
    static let wanted = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, kAXPlaceholderValueAttribute,
                         kAXTitleUIElementAttribute, kAXEnabledAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute, kAXSelectedAttribute, kAXFocusedAttribute, kAXURLAttribute]
    static let fields: Set = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    /// Closing has its own action, and the rest are in the Window menu.
    private static let windowButtons: Set = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"]
    private static let namedByTexts: Set = ["AXRow", "AXCell", "AXButton", "AXMenuButton", "AXLink", "AXRadioButton", "AXTab"]

    package let element: AXUIElement
    package let role, subrole: String
    let title, about, help, hint: String?
    let label: AXUIElement?
    package let enabled: Bool
    let selected: Bool
    /// Whether it has the keyboard. Nil when it doesn't say.
    let focused: Bool?
    package let frame: CGRect
    package let children: [AXUIElement]
    /// Where a link leads, or where a page or a file is.
    package let address: String?

    /// What has been asked during one reading, so that nothing is asked twice. A row is called by the texts in it, and those get their turn after it.
    final class Known: @unchecked Sendable { var nodes: [Key: Node] = [:], values: [Key: Any?] = [:] }
    @TaskLocal static var known: Known?

    package init?(_ element: AXUIElement) {
        if let node = Self.known?.nodes[Key(element: element)] {
            self = node
            return
        }
        let a = AX.many(element, Self.wanted).values
        guard a.count == Self.wanted.count, let role = a[0] as? String else { return nil }
        (self.element, self.role, subrole) = (element, role, a[1] as? String ?? "")
        (title, about, help, hint) = (AX.line(a[2]), AX.line(a[3]), AX.line(a[4]), AX.line(a[5]))
        (label, enabled, frame, children, selected, focused) = (AX.element(a[6]), a[7] as? Bool ?? true, AX.frame(a[8], a[9]), AX.elements(a[10]), a[11] as? Bool ?? false, a[12] as? Bool)
        address = AX.address(a[13])
        Self.known?.nodes[Key(element: element)] = self
    }

    package var isPassword: Bool { subrole == "AXSecureTextField" || role == "AXSecureTextField" }
    package var isField: Bool { Self.fields.contains(role) || isPassword }
    /// Some texts call themselves fields although nobody can write there, such as the words the Mac finds in a picture.
    /// A real field always says whether it has the keyboard, and lets somebody put the keyboard or a text there.
    var isOnlyText: Bool {
        guard Self.fields.contains(role), !isPassword else { return false }
        return focused == nil || AX.canSet(element, kAXFocusedAttribute) == false && AX.canSet(element, kAXValueAttribute) == false
    }
    var value: Any? {
        guard !isPassword else { return nil }
        if let value = Self.known?.values[Key(element: element)] { return value }
        let value = AX.one(element, kAXValueAttribute)
        Self.known?.values[Key(element: element)] = .some(value)
        return value
    }

    /// Many pages make one big link out of a picture, a headline and a summary, and people call it by the headline.
    private var isLong: Bool { ["AXLink", "AXButton"].contains(role) && (title ?? about ?? "").count > 60 }
    /// A headline takes more than a line of words.
    func mayHoldHeadline(isWeb: Bool) -> Bool { isLong || isWeb && role == "AXLink" && (children.count > 1 || frame.height > 28) }

    package var name: String? { name(isLong ? headline?.words : nil) }
    /// What something without a name is called by: a file by its name on the disk, and everything else by what is written in it.
    var words: String? {
        if let file = AX.line(AX.one(element, kAXFilenameAttribute)) { return file }
        return role == "AXStaticText" || isField ? AX.line(value) : AX.line(Self.texts(under: element, most: 4).joined(separator: ", "))
    }

    func name(_ headline: String?) -> String? {
        if let headline, isLong { return headline }
        // Chrome adds how much memory a page uses to the name of its tab, and that changes all the time.
        if subrole == "AXTabButton", let name = title ?? about { return name.replacing(/\ [-–—] [^-–—]+ [-–—] [\d.,\s]+[KMGT]?B$/, with: "") }
        // Some apps give a control its name twice: "Output volume, Output volume".
        if let name = title ?? about, case let half = name.prefix((name.count - 2) / 2), name.count > 4, name == half + ", " + half { return String(half) }
        if let name = title ?? about ?? label.flatMap({ Self.texts(under: $0, most: 1).first }) ?? help ?? hint { return name }
        guard Self.namedByTexts.contains(role) else { return nil }
        return AX.line(Self.texts(under: element, most: 4).joined(separator: ", "))
    }

    /// The headline in it, and its style.
    var headline: (words: String, style: Int)? {
        var left = 30
        func find(_ element: AXUIElement, _ depth: Int) -> (String, Int)? {
            left -= 1
            guard left > 0, depth < 6, let node = Node(element) else { return nil }
            if node.role == "AXHeading", let words = node.title ?? AX.line(Self.texts(under: element, most: 2).joined(separator: " ")) { return (words, Self.style(of: element)) }
            return node.children.firstAnswer { find($0, depth + 1) }
        }
        return find(element, 0)
    }

    /// A number for how the page styles this heading. The titles of all results have the same style, and those of the videos in between have another one.
    static func style(of heading: AXUIElement) -> Int {
        let name = (AX.one(heading, "AXDOMClassList") as? [String])?.first ?? ""
        return 1 + Int(name.utf8.reduce(5381 as UInt32) { $0 &* 33 &+ UInt32($1) } % 1_000_000)
    }

    /// The first few texts inside, in reading order. Stops as soon as there are enough, since every element costs a call.
    static func texts(under element: AXUIElement, most: Int) -> [String] {
        var found: [String] = [], pictures: [String] = [], buttons: [String] = [], left = 60
        func go(_ element: AXUIElement, _ depth: Int) {
            guard found.count < most, depth < 8, left > 0, let node = Node(element) else { return }
            left -= 1
            // A picture's name only helps when there are no words.
            if node.role == "AXImage" { return pictures += [node.title ?? node.about].compactMap(\.self) }
            // What a button in a row says is about the button and not about the row.
            if depth > 0, ["AXButton", "AXCheckBox", "AXPopUpButton", "AXMenuButton"].contains(node.role) { return buttons += [node.title ?? node.about].compactMap(\.self) }
            // Finder keeps file names in text fields, so those count as text too.
            let own = ["AXStaticText", "AXTextField"].contains(node.role) ? AX.line(node.value) ?? node.title ?? node.about : node.title ?? node.about
            if let own { if !found.contains(own) { found.append(own) } } else { node.children.prefix(30).forEach { go($0, depth + 1) } }
        }
        go(element, 0)
        return found.isEmpty ? Array((pictures + buttons).prefix(most)) : found
    }

    /// Whether there is a picture in it and nothing written.
    static func isPicture(_ element: AXUIElement) -> Bool {
        var left = 20, pictures = 0
        func isWritten(_ element: AXUIElement, _ depth: Int) -> Bool {
            guard left > 0, depth < 6, let node = Node(element) else { return false }
            left -= 1
            if node.role == "AXImage" { pictures += 1 }
            return node.role == "AXStaticText" && AX.line(node.value) != nil || node.children.contains { isWritten($0, depth + 1) }
        }
        return !isWritten(element, 0) && pictures > 0
    }

    func kind(in parent: String) -> Control.Kind? {
        if isField { return .field }
        if Self.windowButtons.contains(subrole) { return nil }
        switch role {
        case "AXButton", "AXMenuButton", "AXDisclosureTriangle": return ["AXSwitch", "AXToggle"].contains(subrole) ? .checkbox : subrole == "AXTabButton" ? .tab : .button
        case "AXPopUpButton": return .menu
        case "AXLink": return .link
        case "AXCheckBox": return subrole == "AXTabButton" ? .tab : .checkbox
        case "AXSlider", "AXIncrementor": return .slider
        case "AXTab": return .tab
        case "AXRadioButton": return subrole == "AXTabButton" || parent == "AXTabGroup" ? .tab : .option
        case "AXRow": return .row
        case "AXMenuItem": return .option
        // LibreOffice doesn't say what its number fields are, only what they are called and what is in them.
        case "AXUnknown": return title ?? about != nil && AX.line(value) != nil ? .field : nil
        case "AXImage": return AX.one(element, kAXFilenameAttribute) as? String != nil ? .row : nil  // A file in one of Finder's icon views.
        default: return nil
        }
    }

    func shown(as kind: Control.Kind) -> String {
        switch kind {
        case .checkbox: return AX.number(value) == 1 ? "on" : "off"
        case .tab, .option: return role != "AXMenuItem" && AX.number(value) == 1 ? "on" : ""
        case .slider: return AX.number(value).map(AX.scale(element).shown) ?? ""
        case .field, .menu: return AX.line(value) ?? ""
        default: return ""
        }
    }
}
