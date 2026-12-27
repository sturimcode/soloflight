import AppKit
import ApplicationServices
import Core
import Eyes

/// Carries out one step at a time and says honestly what came of it.
public final class Hands: @unchecked Sendable {
    /// The control isn't what it was, so nothing was pressed or typed.
    struct Changed: Error {
        let line: Int
        init(line: Int = #line) { self.line = line }
    }

    private let eyes: Eyes
    let input: Input
    private let queue = DispatchQueue(label: "Hands", qos: .userInitiated)
    /// The line where the last step gave up, for the log. "Did not work" can mean twenty different things.
    public private(set) var gaveUpAt: Int?
    /// The button that took something away that lay on top of what the last step was for.
    public private(set) var closed: String?
    /// What was still covered after something had been closed for it. Nothing else is closed for that, or a step that is tried again would go on pressing what nobody has asked for.
    private var inVain: AXUIElement?
    /// The field that this step has tapped already. A second tap right behind the first one would select a word.
    private var tapped: AXUIElement?
    /// What was typed last in more than one go, and where.
    private var typed: (field: AXUIElement, words: Typed, web: WebTarget?)?

    public convenience init(eyes: Eyes) { self.init(eyes: eyes, reach: .front) }

    package init(eyes: Eyes, reach: Reach) { (self.eyes, input) = (eyes, Input(reach)) }

    /// The number of everything that is done from here on. After `cancel` it is worth nothing, so that a step decided before that is never done, however
    /// late it gets here.
    public func begin() -> Int { input.begin() }

    /// How often the person has pressed a key or a button of the mouse so far.
    public var presses: Int { Input.presses }

    public func perform(_ step: Step, run: Int) async -> Outcome {
        await withCheckedContinuation { answer in
            queue.async { [self] in answer.resume(returning: outcome(of: step, run)) }
        }
    }

    /// Comes back when nobody holds Command, Option or another such key any more, or has held it for long.
    public func waitForKeys(run: Int) async {
        await withCheckedContinuation { done in
            queue.async { [self] in
                input.enter(run)
                try? input.waitForKeys()
                done.resume()
            }
        }
    }

    public func cancel() { input.cancel() }

    func gaveUp(line: Int = #line) -> Trouble {
        gaveUpAt = line
        return .didNotWork
    }

    private func outcome(of step: Step, _ run: Int) -> Outcome {
        input.enter(run)
        (gaveUpAt, closed, tapped) = (nil, nil, nil)
        do {
            try input.go()
            try act(step)
            inVain = nil
            return .done
        } catch let trouble as Trouble {
            return .failed(trouble)
        } catch {
            gaveUpAt = (error as? Changed)?.line
            return .changed
        }
    }

    private func act(_ step: Step) throws {
        if case .open(let name) = step.action {
            let url = try app(called: name)
            guard let ours = Eyes.onlyApps else { return try open(url) }
            guard let app = NSWorkspace.shared.runningApplications.first(where: { ours.contains($0.processIdentifier) && $0.bundleURL?.path == url.path }) else { throw gaveUp() }
            return try bring(app)
        }
        guard step.action.doesSomething else { return }
        let isAllowed = Eyes.allowed
        input.maySend(isAllowed)
        try input.waitForKeys()
        let app = try target(step)
        // What is in its own windows, every app may press.
        guard isAllowed || app == getpid() else { throw Trouble.noAccessibility }
        if case .go(let door) = step.action { return try go(through: door, from: app) }
        // From now on Undo is about this step.
        switch step.action { case .key("undo"), .key("copy"), .select, .scroll, .window: break; default: typed = nil }
        // Keys and clicks wait in an app that is frozen. It would do all of them later, when nobody expects that any more. A page in Safari can freeze alone.
        for element in [AXUIElementCreateApplication(app)] + [step.control, step.focus].compactMap({ $0.flatMap { eyes.element($0.id) } }) {
            AX.answers(element)
            guard !AX.isSilent(element) else { throw Changed() }
        }
        switch step.action {
        case .press: try press(check(step), step, in: app)
        case .keys(let keys):
            _ = try check(step)
            let buttons = keys.compactMap(eyes.element)
            guard buttons.count == keys.count else { throw Changed() }
            for (n, button) in buttons.enumerated() {
                // Once the first one is pressed, trying it all again would put the first digits in twice.
                do { guard try pressed(button) else { throw gaveUp() } } catch is Changed where n > 0 { throw gaveUp() }
            }
        case .double: try double(check(step), step, in: app)
        case .set(_, let value): try set(check(step), to: value, step, in: app)
        case .key(let key):
            guard Safety.knownKeys.contains(key), let combo = Keyboard.combo(for: key) else { throw Trouble.unknownKey }
            try ready(app)
            try check(keyboardFor: step, in: app)
            if key == "undo", let typed { return try takeBack(typed.words, from: typed.field, with: combo, in: app, web: typed.web) }
            try input.press(combo)
            if key == "select all" { try makeSureOfAll(in: app) }
        case .type(let text):
            try ready(app)
            let web = try check(keyboardFor: step, in: app), field = step.focus.flatMap { eyes.element($0.id) }
            if web == nil, let field, eyes.parts(of: field).count == 1, AX.isTappable(field), Self.count(field) == 0 { _ = try tap(field) }
            try write(text, in: app, field, step, web: web)
        case .select(let words):
            let web = try check(keyboardFor: step, in: app)
            try select(words, near: step.place.near, goes: step.goes, in: app, step.focus.flatMap { eyes.element($0.id) }, web: web)
        case .scroll(let way): try scroll(way, in: app)
        case .window(let move): try window(move, step, in: app)
        case .open, .go, .takeBack, .finished, .askWhich, .answer: break
        }
    }

    // MARK: checking first

    private func target(_ step: Step) throws -> pid_t {
        if let only = eyes.only { return only }
        guard let front = NSWorkspace.shared.frontmostApplication, step.bundle.isEmpty || front.bundleIdentifier == step.bundle else { throw Changed() }
        return front.processIdentifier
    }

    /// The control, if it is still there, still has its name and can be used.
    private func check(_ step: Step) throws -> AXUIElement {
        guard let control = step.control, let element = eyes.element(control.id) else { throw Changed() }
        guard eyes.isStill(control) else {
            if control.kind == .command { eyes.rereadCommands() }
            throw Changed()
        }
        guard AX.one(element, kAXEnabledAttribute) as? Bool != false else { throw Trouble.grayedOut }
        if !control.isSeen { try reveal(element) }
        return element
    }

    enum KeyboardTarget { case native, field, click, page }
    enum KeyboardFocus { case go, makeMain, no }

    static func keyboard(_ target: KeyboardTarget, focused: @autoclosure () -> Bool, app: Bool?, sameWindow: Bool?, restore: Bool = true, moved: Bool = false) -> KeyboardFocus {
        if target != .native {
            if sameWindow == false { return restore && !moved ? .makeMain : .no }
            if moved && sameWindow != true { return .no }
            if target == .page { return .go }
            if let app { return app ? .go : .no }
            if target == .click || moved { return .no }
        }
        return focused() ? .go : .no
    }

    struct WebTarget {
        let element: AXUIElement, window: AXUIElement?

        init(_ element: AXUIElement) {
            self.element = element
            window = AX.element(AX.one(element, kAXWindowAttribute))
        }
    }

    static func replacesField(_ frame: CGRect, at place: CGRect?) -> Bool { !frame.isEmpty && place == frame }

    /// A button or a link can have the keyboard in its own right, and Return would press it. Nothing happens to a suggestion below the field: the letters still go into
    /// the field. Browsers call each of those a text or a group, and other apps a row of a list.
    static func acceptsLetters(_ role: String, inside: @autoclosure () -> Bool, suggestion: @autoclosure () throws -> Bool) rethrows -> Bool {
        let isListed = ["AXStaticText", "AXGroup", "AXList", "AXOutline", "AXTable", "AXRow", "AXCell", "AXMenu", "AXMenuItem"].contains(role)
        return try isListed && (inside() || suggestion())
    }

    /// A control can be focused inside a window that doesn't get the keys. Ask the app about both at once. `hasTyped` when it had the keyboard and what was typed since
    /// then has arrived in it.
    private func receiver(_ target: WebTarget, in app: pid_t, for use: KeyboardTarget = .field, waits: Bool = false, restore: Bool = true, place: CGRect? = nil, hasTyped: Bool = false) throws -> AXUIElement? {
        let root = AXUIElementCreateApplication(app), element = target.element
        var moved = false, found: AXUIElement?
        func check() throws -> Bool {
            let pair = AX.many(root, [kAXFocusedUIElementAttribute, kAXFocusedWindowAttribute]).values
            found = nil
            let sameWindow = target.window.flatMap { window in AX.element(pair.last).map { CFEqual(window, $0) } }
            let current = AX.element(pair.first)
            func local() -> Bool {
                found = eyes.holders(of: element).first { AX.one($0, kAXFocusedAttribute) as? Bool == true }
                return found != nil
            }
            var field: AXUIElement?
            let matches = sameWindow == false || use == .page ? nil : current.map { current in
                if use == .click { return CFEqual(current, element) }
                guard let node = Node(current) else { return false }
                // A page can replace the field as the person types.
                if node.isField {
                    field = current
                    return isSame(current, element) || Self.replacesField(node.frame, at: place)
                }
                // As long as nothing in it has been chosen, the page has the keyboard itself. With suggestions below a field, browsers say that one of those has it.
                // The letters still go into the field then. Safari's says so itself, and with Chrome it can be seen from the letters.
                return Self.acceptsLetters(node.role, inside: isInside(current, element, levels: 3), suggestion: AX.isInPage(current) && (hasTyped || local()))
            }
            switch Self.keyboard(use, focused: local(), app: matches, sameWindow: sameWindow, restore: restore, moved: moved) {
            case .go: found = field ?? found ?? element; return true
            case .no: return false
            case .makeMain:
                guard let window = target.window else { return false }
                try input.go()
                guard input.reaches(app) else { throw Changed() }
                moved = true
                _ = AX.set(window, kAXMainAttribute, kCFBooleanTrue)
                return false
            }
        }
        if waits { _ = try wait(0.3, until: check) }
        else if try !check(), moved { _ = try wait(0.3, until: check) }
        if moved {
            guard found != nil else { throw Trouble.covered }
            guard input.reaches(app) else { throw Changed() }
        }
        return found
    }

    /// Letters and keys go to whatever has the keyboard, so the window and the field have to be what they were when this was decided. What an app doesn't
    /// say can't be checked.
    @discardableResult private func check(keyboardFor step: Step, in app: pid_t) throws -> WebTarget? {
        // A key asked for on its own belongs to whoever has the keyboard.
        let targetsField = switch step.action { case .type, .select: true; default: false }
        if targetsField, let focus = step.focus, focus.isWeb {
            guard let element = eyes.element(focus.id) else { throw Changed() }
            let target = WebTarget(element)
            if step.windowID != 0, let meant = eyes.element(step.windowID),
               let window = target.window ?? AX.window(of: AXUIElementCreateApplication(app)), !CFEqual(window, meant) { throw Changed() }
            guard try receiver(target, in: app, waits: true) != nil else { throw Changed() }
            return target
        }
        if step.windowID != 0, let meant = eyes.element(step.windowID), let now = AX.window(of: AXUIElementCreateApplication(app)), !CFEqual(now, meant) { throw Changed() }
        guard let focus = step.focus else { return nil }
        guard let meant = eyes.element(focus.id) else { throw Changed() }
        // Our own typing bar may have had it until just now.
        guard try wait(0.3, until: { eyes.focus(of: app, or: meant).map { isSame($0, meant) } ?? true }) else { throw Changed() }
        return nil
    }

    /// Whether both are the same field, or one of them is a part of the other.
    private func isSame(_ a: AXUIElement, _ b: AXUIElement) -> Bool { isInside(a, b, levels: 3) || isInside(b, a, levels: 3) || eyes.parts(of: b).contains { CFEqual($0, a) } }

    /// Scrolls to something that is out of sight, so that the person sees what happens and a click can reach it.
    private func reveal(_ element: AXUIElement) throws {
        if AX.actions(element).contains("AXScrollToVisible") { _ = AX.act(element, "AXScrollToVisible") } else {
            var area = AX.element(AX.one(element, kAXParentAttribute)), levels = 0
            while let now = area, levels < 80, AX.one(now, kAXRoleAttribute) as? String != "AXScrollArea" { (area, levels) = (AX.element(AX.one(now, kAXParentAttribute)), levels + 1) }
            guard let area, let bar = AX.element(AX.one(area, kAXVerticalScrollBarAttribute)), let page = AX.elements(AX.one(area, "AXContents")).first else { return }
            let room = AX.frame(of: area), whole = AX.frame(of: page), place = AX.frame(of: element), more = whole.height - room.height
            guard more > 1 else { return }
            _ = AX.set(bar, kAXValueAttribute, min(1, max(0, (place.midY - whole.minY - room.height / 2) / more)) as CFNumber)
        }
        // Some apps glide there.
        var last = CGRect.null
        _ = try wait(0.6) {
            defer { last = AX.frame(of: element) }
            return last == AX.frame(of: element)
        }
    }

    /// Mouse and keyboard events go to whatever is in front, so the right app has to be. Also gives way to the person.
    func ready(_ app: pid_t) throws {
        try input.waitForPerson()
        guard input.reaches(app) else { throw Changed() }
    }

    /// Looks every 20 ms until something is true.
    func wait(_ seconds: Double, until isTrue: () throws -> Bool) throws -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        repeat {
            if try isTrue() { return true }
            try input.pause(0.02)
        } while ContinuousClock.now < end
        return try isTrue()
    }

    // MARK: pressing

    private func press(_ element: AXUIElement, _ step: Step, in app: pid_t) throws {
        switch step.control?.kind {
        case .row: try select(element, step, in: app)
        case .field: try focus(element, step, in: app)
        // A click in the middle of a slider would move it.
        case .slider: guard AX.set(element, kAXFocusedAttribute, kCFBooleanTrue) == .success else { throw gaveUp() }
        case .command: guard try pressed(element) else { throw gaveUp() }
        default: if try !pressed(element) { try click(element, step, in: app) }
        }
    }

    /// False when the control can't be pressed this way and it is safe to try the mouse.
    func pressed(_ element: AXUIElement) throws -> Bool {
        guard AX.actions(element).contains(kAXPressAction) else { return false }
        try input.go()
        // A press that opens a menu or a dialog often isn't answered until that closes, so don't wait for long.
        AXUIElementSetMessagingTimeout(element, 0.4)
        defer { AXUIElementSetMessagingTimeout(element, 0) }
        let answer = AX.act(element, kAXPressAction)
        guard answer != .invalidUIElement else { throw Changed() }
        return AX.didWork(answer)
    }

    private func select(_ row: AXUIElement, _ step: Step, in app: pid_t) throws {
        let isSelected = { AX.one(row, kAXSelectedAttribute) as? Bool == true }
        // The list comes first. A row in Finder's sidebar that is told by itself lights up, and nothing opens. In Finder's columns it is what the name is in.
        var table = AX.element(AX.one(row, kAXParentAttribute)), entry = row
        for _ in 0..<3 {
            guard let list = table else { break }
            try input.go()
            if AX.set(list, kAXSelectedRowsAttribute, [row] as CFArray) == .success, try wait(0.2, until: isSelected) { return }
            if AX.set(list, kAXSelectedChildrenAttribute, [entry] as CFArray) == .success, try wait(0.2, until: isSelected) { return }
            (table, entry) = (AX.element(AX.one(list, kAXParentAttribute)), list)
        }
        if AX.set(row, kAXSelectedAttribute, kCFBooleanTrue) == .success, try wait(0.2, until: isSelected) { return }
        try click(row, step, in: app)
    }

    @discardableResult private func focus(_ field: AXUIElement, _ step: Step, in app: pid_t) throws -> WebTarget? {
        let web = step.control?.isWeb == true ? WebTarget(field) : nil
        let holders = web == nil ? eyes.holders(of: field) : []
        func focused(waits: Bool, restore: Bool = true) throws -> Bool {
            if let web { return try receiver(web, in: app, waits: waits, restore: restore) != nil }
            let hasKeyboard = { holders.contains { AX.one($0, kAXFocusedAttribute) as? Bool == true } }
            return try waits ? wait(0.3, until: hasKeyboard) : hasKeyboard()
        }
        let canTap = web == nil && AX.isTappable(field)
        if try focused(waits: false, restore: false) {
            if canTap, Self.count(field) == 0 { _ = try tap(field) }
            return web
        }
        try input.go()
        if canTap {
            if try tap(field), try focused(waits: true) { return web }
        } else {
            let asked = AX.set(field, kAXFocusedAttribute, kCFBooleanTrue) == .success
            if asked || web != nil, try focused(waits: asked) { return web }
        }
        try click(field, step, in: app)
        guard try focused(waits: true) else { throw gaveUp() }
        return web
    }

    /// Puts the cursor into a field that can be tapped, with one tap or with a click of the mouse, and leaves it where it was in the text. False when that didn't work, or when
    /// something else would get the click.
    private func tap(_ field: AXUIElement, withMouse app: pid_t? = nil) throws -> Bool {
        if app == nil, let tapped, CFEqual(tapped, field) { return true }
        let cursor = AX.cursor(in: field), holders = eyes.holders(of: field), hasKeyboard = { holders.contains { AX.one($0, kAXFocusedAttribute) as? Bool == true } }, claimsIt = hasKeyboard()
        tapped = field
        if let app {
            try ready(app)
            let frame = AX.frame(of: field), middle = CGPoint(x: frame.midX, y: frame.midY)
            guard frame.width > 1, frame.height > 1, try owns(field, middle), (try? input.click(middle, times: 1)) == true else { return false }
        } else {
            guard try pressed(field) else { return false }
        }
        // The app answers before it has carried this out. A field that has claimed the keyboard all along doesn't show when it really gets it.
        if claimsIt { try input.pause(0.15) } else { guard try wait(0.6, until: hasKeyboard) else { return false } }
        guard let cursor, AX.cursor(in: field) != cursor else { return true }
        return try mark(CFRange(location: cursor.lowerBound, length: cursor.count), in: field)
    }

    /// Whether this is in one of the Finder's columns.
    private static func isInColumn(_ element: AXUIElement) -> Bool {
        var inside = element
        for _ in 0..<6 {
            guard let around = AX.element(AX.one(inside, kAXParentAttribute)) else { return false }
            if AX.one(around, kAXRoleAttribute) as? String == "AXBrowser" { return true }
            inside = around
        }
        return false
    }

    private func double(_ element: AXUIElement, _ step: Step, in app: pid_t) throws {
        // What is selected in one column is open in the next, and opening a folder there does nothing else.
        if step.control?.holds == true, Self.isInColumn(element) { return try select(element, step, in: app) }
        // In Finder's lists it isn't the row that opens, but the cell inside it.
        for part in [element] + AX.elements(AX.one(element, kAXChildrenAttribute)).prefix(1) where AX.actions(part).contains("AXOpen") {
            try input.go()
            if AX.didWork(AX.act(part, "AXOpen")) { return }
        }
        try click(element, step, times: 2, in: app)
    }

    static func clickKey(for control: Control, times: Int, role: @autoclosure () -> String?) -> Keyboard.Combo? {
        guard control.isWeb, times == 1 else { return nil }
        switch control.kind {
        case .link: return Keyboard.combo(for: "return")
        case .button: guard let role = role(), role == "AXButton" || role == "AXMenuButton" else { return nil }
        case .option: guard role() == kAXRadioButtonRole else { return nil }
        case .checkbox, .tab, .menu: break
        default: return nil
        }
        return Keyboard.combo(for: "space")
    }

    /// `covers` is how many things that lie on top of it may be closed first, and `tries` how often it may aim again.
    private func click(_ element: AXUIElement, _ step: Step, times: Int = 1, in app: pid_t, covers: Int = 2, tries: Int = 3) throws {
        try ready(app)
        // That can take seconds, and a list uses its rows again for other things when it is sorted anew.
        guard step.control.map(eyes.isStill) ?? true else { throw Changed() }
        let isSeen = step.control?.isSeen ?? true, isLink = step.control?.kind == .link, isWeb = step.control?.isWeb ?? false
        var point: CGPoint?, middle: CGPoint?, last = CGRect.null
        // What has just been scrolled to is somewhere else a moment later, and a web page needs another moment to know what a click there would reach.
        _ = try wait(isSeen ? 0.1 : 1) {
            let frame = AX.frame(of: element)
            defer { last = frame }
            guard frame.width > 1, frame.height > 1, isSeen || frame == last else { return false }
            // The box only covers the part that can be seen, so prefer its middle while the control hasn't moved away from there.
            let seen = step.control.map { CGPoint(x: $0.box.middle.x, y: $0.box.middle.y) }, center = seen.flatMap { frame.contains($0) ? $0 : nil } ?? CGPoint(x: frame.midX, y: frame.midY)
            middle = center
            point = try (isLink ? places(on: element) + [center] : [center]).first { try owns(element, $0, isWeb: isWeb, isLoose: !isLink) }
            return point != nil
        }
        // Some pages only say what a link is in.
        if isLink, point == nil, let middle, try owns(element, middle, isWeb: isWeb) { point = middle }
        guard let point else {
            // Not everything that is hit there lies on top: some apps only name what the control is in.
            guard let middle, let top = try hit(at: middle, in: app, isWeb: isWeb), !isInside(top, element, levels: 12), !isInside(element, top, levels: 60) else { throw Changed() }
            guard isWeb, let control = step.control else { throw Trouble.covered }
            let mayClose = covers > 0 && !(inVain.map { CFEqual($0, element) } ?? false)
            if let opened = try uncover(element, at: middle, from: top, in: app, mayClose: mayClose) {
                guard opened else { throw Trouble.covered }
                return try click(element, step, times: times, in: app, covers: covers - 1, tries: tries)
            }
            guard let key = Self.clickKey(for: control, times: times, role: AX.one(element, kAXRoleAttribute) as? String) else { throw Trouble.covered }
            try ready(app)
            let target = WebTarget(element)
            try input.go()
            guard AX.set(element, kAXFocusedAttribute, kCFBooleanTrue) == .success, try receiver(target, in: app, for: .click, waits: true) != nil else { throw Trouble.covered }
            try ready(app)
            guard eyes.isStill(control) else { throw Changed() }
            guard try receiver(target, in: app, for: .click, restore: false) != nil else { throw Trouble.covered }
            return try input.press(key, to: app)
        }
        guard isWeb else { try input.click(point, times: times); return }
        // An ad that comes in at the top pushes the whole page down, and the click lands where the link was a moment ago. So this looks once more right before it presses.
        let window = title(of: app), hasMoved = { [last] in
            let now = AX.frame(of: element)
            return now.width > 1 && now != last && !now.contains(point)
        }
        if try input.click(point, times: times, while: { !hasMoved() }) {
            // Chrome says a little late where things are, so for a link that leads on it looks after that as well. A link that has taken the click has the keyboard too, and then
            // the page has moved because of it: pressed again, "Add to cart" would put a second one in there.
            guard step.control?.leadsOn ?? false, times == 1, try wait(0.1, until: hasMoved), title(of: app) == window else { return }
            guard try !wait(0.06, until: { AX.one(element, kAXFocusedAttribute) as? Bool == true }) else { return }
        }
        guard tries > 0 else { throw Changed() }
        try click(element, step, times: times, in: app, covers: covers, tries: tries - 1)
    }

    private func title(of app: pid_t) -> String? { AX.element(AX.one(AXUIElementCreateApplication(app), kAXFocusedWindowAttribute)).flatMap { AX.one($0, kAXTitleAttribute) as? String } }

    /// Nil means the obstruction is outside the page. A false answer must never lead to a key through a box on the page.
    private func uncover(_ element: AXUIElement, at point: CGPoint, from top: AXUIElement, in app: pid_t, mayClose: Bool) throws -> Bool? {
        /// Only as far as the outermost page. A missing parent doesn't prove something is outside it.
        func line(from element: AXUIElement) -> [AXUIElement]? {
            var out = [element], page = 0
            while out.count < 80 {
                let pair = AX.many(out[out.count - 1], [kAXRoleAttribute, kAXParentAttribute]).values
                guard let role = pair.first as? String else { return nil }
                if role == kAXWindowRole || role == kAXApplicationRole { return Array(out.prefix(page)) }
                if role == "AXWebArea" { page = out.count }
                guard let parent = AX.element(pair.last) else { return nil }
                out.append(parent)
            }
            return nil
        }
        /// In an ad, a cross can also be a link to the shop.
        func staysHere(_ link: Node) -> Bool {
            guard let there = link.address else { return true }
            let page = eyes.latest?.address ?? ""
            return !page.isEmpty && !Clues.isPage(there, besides: page)
        }
        typealias Way = (element: AXUIElement, name: String)
        /// The buttons in a part of the page that only close it, the best ones first, and what shows that somebody uses it: a password, a field with something in it, or room for a whole
        /// text, as in a chat or a mail. Nil when there is more in it than in any ad.
        func look(into part: AXUIElement) -> (ways: [Way], used: [AXUIElement])? {
            var next = [part][...], left = 600, buttons: [Way] = [], used: [AXUIElement] = [], texts: [String] = [], isChosen = false
            while let one = next.popFirst() {
                left -= 1
                guard left > 0 else { return nil }
                guard let node = Node(one) else { continue }
                if node.isPassword || node.role == kAXTextAreaRole || node.isField && AX.line(AX.one(one, kAXValueAttribute)) != nil { used.append(one) }
                if [kAXRadioButtonRole, kAXCheckBoxRole].contains(node.role), AX.number(AX.one(one, kAXValueAttribute)) == 1 { isChosen = true }
                if node.role == kAXStaticTextRole, let words = AX.line(AX.one(one, kAXValueAttribute)) { texts.append(words) }
                if node.role == "AXButton" || node.role == "AXLink" && staysHere(node), node.enabled, let name = node.name { buttons.append((one, name)) }
                next += node.children
            }
            // What they have chosen is gone as well. Only a notice about cookies comes with something chosen, and there a "no" is always fine.
            let isOnlyInTheWay = !isChosen && !Safety.agreesByClosing(texts)
            return (Safety.asksBack(texts) ? [] : buttons.filter { Safety.turnsDown($0.name, in: texts) } + (isOnlyInTheWay ? buttons.filter { Safety.uncovers($0.name) } : []), used)
        }
        /// Its middle, when that is what a click there would reach. Something with the same name can also be further down, under the same ad.
        func place(of one: AXUIElement) throws -> CGPoint? {
            let box = AX.frame(of: one), middle = CGPoint(x: box.midX, y: box.midY)
            return try box.width > 1 && box.height > 1 && owns(one, middle, isWeb: true) ? middle : nil
        }
        let owner = AX.pid(top)
        guard owner > 0 else { return false }
        guard owner == app || owner == AX.pid(element) else { return nil }
        guard let over = line(from: top) else { return false }
        guard !over.isEmpty else { return nil }
        guard let around = line(from: element), !around.isEmpty else { return false }
        guard let shared = over.firstIndex(where: { one in around.contains { CFEqual($0, one) } }) else { return nil }
        guard owner == app, shared > 0, mayClose else { return false }
        // The shade over the rest of the page is often next to the box, and not around it.
        let cover = over[shared - 1], area = AX.frame(of: cover), all = AX.elements(AX.one(over[shared], kAXChildrenAttribute)), i = all.firstIndex { CFEqual($0, cover) } ?? 0
        let beside = all.isEmpty ? [] : all[max(0, i - 2)...min(all.count - 1, i + 2)].filter { one in !CFEqual(one, cover) && !around.contains { CFEqual($0, one) } }
        guard let own = look(into: cover), own.used.isEmpty else { return false }
        // Only what lies on the shade belongs to it. The rest is a bar at the edge of the page, for example, or what is below.
        let others = beside.compactMap(look), isOnIt = { (one: AXUIElement) in try place(of: one).map(area.contains) ?? false }
        guard try !others.flatMap(\.used).contains(where: isOnIt) else { return false }
        for (n, (close, name)) in (own.ways + others.flatMap(\.ways)).enumerated() {
            // Looking for it took a moment, and the person comes first.
            try ready(app)
            guard let middle = try place(of: close), n < own.ways.count || area.contains(middle) else { continue }
            // Chrome lets no program press what a page calls a button, so this takes the mouse as well.
            if try !pressed(close) { try input.click(middle, times: 1) }
            closed = name
            // Most of them fade out.
            guard try wait(1.5, until: { try hit(at: point, in: app, isWeb: true).map { !isInside($0, cover, levels: 60) } ?? false }) else {
                inVain = element
                return false
            }
            return true
        }
        return false
    }

    /// Places on the words of a link. The box around its lines also holds what is beside them, and a click there goes past the link. When it goes on in the next line, its
    /// beginning is at the end of the first one.
    private func places(on link: AXUIElement) -> [CGPoint] {
        var texts: [CGRect] = [], next = [link][...]
        for _ in 0..<40 {
            guard let one = next.popFirst() else { break }
            if AX.one(one, kAXRoleAttribute) as? String == kAXStaticTextRole { texts.append(AX.frame(of: one)) }
            next += AX.elements(AX.one(one, kAXChildrenAttribute)).prefix(8)
        }
        texts = texts.filter { $0.width > 1 && $0.height > 1 }.sorted { $0.width * $0.height > $1.width * $1.height }
        guard let most = texts.first else { return [] }
        let (x, y) = (min(6, most.width / 2), min(10, most.height / 2)), top = most.minY + y
        return [CGPoint(x: most.midX, y: top), CGPoint(x: most.minX + x, y: top), CGPoint(x: most.maxX - x, y: top), CGPoint(x: most.minX + x, y: most.maxY - y)]
            + texts.dropFirst().prefix(3).map { CGPoint(x: $0.midX, y: $0.minY + min(10, $0.height / 2)) }
    }

    /// Whether a click here would reach this control, and not something lying on top of it. Some apps only say what the control is in, and that counts when `isLoose`.
    private func owns(_ element: AXUIElement, _ point: CGPoint, isWeb: Bool = false, isLoose: Bool = true) throws -> Bool {
        guard let hit = try hit(at: point, in: AX.pid(element), isWeb: isWeb) else { return false }
        return isInside(hit, element, levels: 12) || isLoose && isInside(element, hit, levels: 3)
    }

    /// What a click here would reach.
    private func hit(at point: CGPoint, in app: pid_t, isWeb: Bool) throws -> AXUIElement? {
        func look() -> AXUIElement? {
            guard let hit = AX.hit(AXUIElementCreateSystemWide(), point.x, point.y) else { return nil }
            // Our own orb and pointer let clicks through to the app below. A window of ours, like Settings, doesn't.
            return AX.pid(hit) == getpid() && app != getpid() && AX.owner(ofWindowAt: point) != getpid() ? AX.hit(AXUIElementCreateApplication(app), point.x, point.y) : hit
        }
        // Chrome answers at once with a guess from its boxes, and only looks after that. What it has found comes with the next question about the same place.
        if isWeb {
            _ = look()
            try input.pause(0.03)
        }
        return look()
    }

    private func isInside(_ child: AXUIElement, _ parent: AXUIElement, levels: Int) -> Bool {
        var now: AXUIElement? = child
        for _ in 0...levels {
            guard let element = now else { return false }
            if CFEqual(element, parent) { return true }
            now = AX.element(AX.one(element, kAXParentAttribute))
        }
        return false
    }

    // MARK: setting a value

    private func set(_ element: AXUIElement, to value: String, _ step: Step, in app: pid_t) throws {
        switch step.control?.kind {
        case .checkbox:
            let said = value.lowercased()
            guard let wanted = ["on", "true", "yes"].contains(said) ? true : ["off", "false", "no"].contains(said) ? false : nil else { throw gaveUp() }
            let isOn = { AX.number(AX.one(element, kAXValueAttribute)).map { $0 == 1 } }
            if isOn() == wanted { return }
            try press(element, step, in: app)
            guard try wait(0.3, until: { isOn() ?? wanted == wanted }) else { throw gaveUp() }
        case .slider: try slide(element, to: value)
        case .menu: try choose(value, from: element, step, in: app)
        case .field:
            let web = try focus(element, step, in: app)
            try ready(app)
            let focused = try textField(of: app, or: element, web: web)
            // What's in the field is about to be replaced, so be sure it is this one.
            guard isSame(focused, element) else { throw gaveUp() }
            // In a document or a message the words go in at the cursor. Only a field for one line gets new contents.
            if step.control?.isText == true { return try write(value, in: app, element, step, web: web) }
            guard let delete = Keyboard.combo(for: "delete"), let enter = Keyboard.combo(for: "return") else { throw Trouble.unknownKey }
            try selectAll(focused, isInPlace: step.control?.isInPlace == true, in: app, web: web)
            // Emptied first, a password field can be checked by counting.
            if value.isEmpty || step.control?.isSecret == true { try press(delete, in: app, web: web) }
            if !value.isEmpty { try type(value, in: app, element, replaces: true, web: web) }
            if step.control?.needsReturn == true { try press(enter, in: app, web: web, hasTyped: !value.isEmpty) }
        default: try press(element, step, in: app)
        }
    }

    private func slide(_ slider: AXUIElement, to shown: String) throws {
        let scale = AX.scale(slider), near = (scale.high - scale.low) / 100
        guard let wanted = scale.value(shown) else { throw gaveUp() }
        try input.go()
        let now = { AX.number(AX.one(slider, kAXValueAttribute)) }
        let isThere = { now().map { abs($0 - wanted) <= near } ?? false }
        if AX.set(slider, kAXValueAttribute, wanted as CFNumber) == .success, try wait(0.2, until: isThere) { return }
        // Some sliders only move in steps. Stop at the step that is closest.
        for _ in 0..<100 {
            guard let before = now() else { throw gaveUp() }
            if isThere() { return }
            let isUp = before < wanted
            guard AX.act(slider, isUp ? kAXIncrementAction : kAXDecrementAction) == .success, try wait(0.2, until: { now() != before }), let after = now() else { throw gaveUp() }
            guard (after < wanted) != isUp else { continue }
            if abs(after - wanted) > abs(before - wanted) { _ = AX.act(slider, isUp ? kAXDecrementAction : kAXIncrementAction) }
            return
        }
        throw gaveUp()
    }

    private func choose(_ name: String, from popup: AXUIElement, _ step: Step, in app: pid_t) throws {
        let plain = { (text: String) in Speech.plain(text).joined(separator: " ") }
        let wanted = plain(name)
        guard !wanted.isEmpty else { throw Trouble.notFound }
        if AX.line(AX.one(popup, kAXValueAttribute)).map(plain) == wanted { return }
        try press(popup, step, in: app)
        var menu: AXUIElement?, items: [(AXUIElement, String, line: String)] = []
        _ = try wait(1) {
            let own = AX.elements(AX.one(popup, kAXChildrenAttribute)).filter { AX.one($0, kAXRoleAttribute) as? String == "AXMenu" }
            for open in eyes.openMenus.reversed() + own where AX.frame(of: open).height > 2 {
                items = AX.elements(AX.one(open, kAXChildrenAttribute)).compactMap { item in AX.line(AX.one(item, kAXTitleAttribute)).map { (item, plain($0), $0) } }
                if !items.isEmpty { menu = open; return true }
            }
            return false
        }
        guard let menu else { throw gaveUp() }
        // "Centimeters" may only be called "cm" there.
        let item = items.first { $0.1 == wanted } ?? items.first { Units.areSame($0.line, name) } ?? items.first { $0.1.hasPrefix(wanted) } ?? items.first { $0.1.contains(wanted) }
        guard let item, AX.one(item.0, kAXEnabledAttribute) as? Bool != false, try pressed(item.0) else {
            _ = AX.act(menu, kAXCancelAction)
            throw item == nil ? .notFound : gaveUp()
        }
        // The item blinks and the menu fades before the choice counts.
        _ = try wait(0.8) { AX.frame(of: menu).height <= 2 && !eyes.openMenus.contains { CFEqual($0, menu) } }
    }

    // MARK: typing

    private func press(_ key: Keyboard.Combo, in app: pid_t, web: WebTarget?, hasTyped: Bool = false) throws {
        if let web {
            guard input.reaches(app), try receiver(web, in: app, hasTyped: hasTyped) != nil else { throw gaveUp() }
        }
        try input.press(key)
    }

    /// Selects everything in a field, so that what comes next replaces it. Command-A only works in apps with an Edit menu, and a password field doesn't say
    /// what is selected. The keys that go to the end and back to the start work in every text field, but in a list they end the change of a name.
    private func selectAll(_ field: AXUIElement, isInPlace: Bool, in app: pid_t, web: WebTarget?) throws {
        guard let all = Keyboard.combo(for: "select all") else { throw Trouble.unknownKey }
        if Self.count(field) == 0 { return }
        try press(all, in: app, web: web)
        // A busy app needs a moment.
        if try wait(isInPlace ? 1 : 0.15, until: { Self.isAllSelected(in: field) ?? false }) { return }
        if isInPlace {
            guard let count = Self.count(field), try mark(CFRange(location: 0, length: count), in: field) else { throw gaveUp() }
            return
        }
        for keys in Keyboard.fromEndToStart { try press(keys, in: app, web: web) }
        guard try wait(0.15, until: { Self.isAllSelected(in: field) ?? true }) else { throw gaveUp() }
    }

    /// After the keys for it: a text says whether it has heard them, and one that hasn't can be told directly. Of a text in many parts only one would hear that.
    private func makeSureOfAll(in app: pid_t) throws {
        guard let text = try? textField(of: app), let count = Self.count(text), try !wait(0.3, until: { Self.isAllSelected(in: text) ?? true }) else { return }
        guard eyes.parts(of: text).count == 1, try mark(CFRange(location: 0, length: count), in: text) else { throw gaveUp() }
    }

    /// Nil when the field doesn't say, as some editors don't.
    private static func isAllSelected(in field: AXUIElement) -> Bool? {
        guard let count = count(field), let range = AX.range(AX.one(field, kAXSelectedTextRangeAttribute)) else { return nil }
        return range.length >= count
    }

    /// Selects certain words of a text. When they stand there more than once, it is those near that place, or else the ones that can be seen.
    private func select(_ words: String, near place: Int?, goes: Bool, in app: pid_t, _ wanted: AXUIElement?, web: WebTarget?) throws {
        let parts = eyes.parts(of: try textField(of: app, or: wanted, web: web))
        func range(_ place: Range<String.Index>, in text: String) -> NSRange { NSRange(Passage.selection(for: place, in: text, goes: goes), in: text) }
        if let place {
            let all = parts.map { AX.one($0, kAXValueAttribute) as? String ?? "" }, starts = Self.starts(of: all)
            let found = all.indices.flatMap { i in Passage.places(of: words, in: all[i]).map { (part: i, at: starts[i] + NSRange($0, in: all[i]).location, place: $0) } }
            guard let one = found.min(by: { abs($0.at - place) < abs($1.at - place) }), case let range = range(one.place, in: all[one.part]) else { throw Trouble.notFound }
            guard try mark(CFRange(location: range.location, length: range.length), in: parts[one.part]) else { throw gaveUp() }
            return
        }
        func find(_ part: AXUIElement, onlySeen: Bool) -> (AXUIElement, NSRange)? {
            guard let text = AX.one(part, kAXValueAttribute) as? String else { return nil }
            let seen = AX.letters(kAXVisibleCharacterRangeAttribute, of: part).flatMap { Range(NSRange($0), in: text) }
            return (onlySeen ? seen.flatMap { Passage.find(words, in: text[$0]) } : Passage.find(words, in: text)).map { (part, range($0, in: text)) }
        }
        guard let (field, range) = parts.firstAnswer({ find($0, onlySeen: true) }) ?? parts.firstAnswer({ find($0, onlySeen: false) }) else { throw Trouble.notFound }
        guard try mark(CFRange(location: range.location, length: range.length), in: field) else { throw gaveUp() }
    }

    /// Selects a part of a text without any keys, and says whether it is selected now.
    private func mark(_ range: CFRange, in field: AXUIElement) throws -> Bool {
        var new = range
        try input.go()
        guard let value = AXValueCreate(.cfRange, &new), AX.set(field, kAXSelectedTextRangeAttribute, value) == .success else { return false }
        return try wait(0.3) { AX.range(AX.one(field, kAXSelectedTextRangeAttribute)).map { $0.location == new.location && $0.length == new.length } ?? false }
    }

    /// Where each part begins in the whole text, in which every one of them has a line of its own.
    private static func starts(of parts: [String]) -> [Int] { parts.reduce(into: [0]) { $0.append($0.last! + $1.utf16.count + 1) } }

    private static func count(_ field: AXUIElement) -> Int? { AX.number(AX.one(field, kAXNumberOfCharactersAttribute)).flatMap { Int(exactly: $0) } }

    /// The text field that has the keyboard. `wanted` is the one that should have it by now.
    private func textField(of app: pid_t, or wanted: AXUIElement? = nil, web: WebTarget? = nil) throws -> AXUIElement {
        if let web {
            guard let field = try receiver(web, in: app), Node(field)?.isField == true else { throw Trouble.nowhereToType }
            return field
        }
        func named() -> AXUIElement? { eyes.focus(of: app, or: wanted).flatMap { Node($0)?.isField == true ? $0 : nil } }
        if let field = named() { return field }
        // When a box has just closed, some apps don't say where the keyboard is, although the cursor is still in the text. So the text gets it once more.
        guard let wanted, Node(wanted)?.isField == true else { throw Trouble.nowhereToType }
        let part = eyes.parts(of: wanted).first { AX.cursor(in: $0) != nil } ?? wanted
        try input.go()
        guard try AX.isTappable(part) ? tap(part) : AX.set(part, kAXFocusedAttribute, kCFBooleanTrue) == .success, try wait(0.3, until: { named() != nil }), let field = named() else { throw Trouble.nowhereToType }
        return field
    }

    /// Types into the field that is `wanted`, when there is one, and waits until the letters are there. They travel on their own, so until then "done"
    /// would only be a guess, and whoever took the keyboard next would get them instead. Call `ready` first: from the check of the field to the first
    /// letter nothing may be waited for.
    func type(_ text: String, in app: pid_t, _ wanted: AXUIElement? = nil, replaces: Bool = false, lineKey: Keyboard.Combo? = nil, web: WebTarget? = nil) throws {
        let focus = try textField(of: app, or: wanted, web: web)
        if let wanted, !isSame(focus, wanted) { throw Changed() }
        // In a text of many parts, the cursor can be in another one already before the app says that the keyboard is there too.
        let field = wanted.flatMap { eyes.parts(of: $0).count > 1 ? $0 : nil } ?? focus, place = AX.frame(of: field), shown = { AX.text(in: field) }
        // What is in a password field is never read. How many letters there are says enough.
        let isSecret = Node(field)?.isPassword == true, before = isSecret ? nil : shown(), counted = isSecret ? Self.count(field) : nil
        let selected = isSecret ? "" : AX.one(field, kAXSelectedTextAttribute) as? String ?? ""
        /// Nil when the field doesn't say what is in it.
        func arrival(of typed: String) -> Arrival? {
            guard let counted else { return before.flatMap { before in shown().map { Arrival(of: typed, before: before, now: $0, replaces: replaces, selected: selected) } } }
            let most = typed.utf16.count
            return Self.count(field).map { $0 == most || !replaces && $0 == counted + most ? .all : $0 > (replaces ? 0 : counted) ? .part : .nothing }
        }
        let pieces = Keyboard.pieces(of: text, takesLines: lineKey != nil)
        self.typed = nil
        defer { if pieces.count > 1, let before, let after = shown(), after != before { self.typed = (field, Typed(before: before, after: after, presses: pieces.count), web) } }
        var typed = ""
        let canTap = web == nil && AX.isTappable(field), cursor = canTap ? AX.cursor(in: field) : nil
        // Some editors draw their text themselves and always say that they are empty. A field for one line never does, and in apps made for iPhones an empty one has no value.
        let saysNothing = before?.isEmpty == true && AX.one(field, kAXRoleAttribute) as? String == "AXTextArea" && AX.one(field, kAXValueAttribute) is String
        /// What says nothing now won't say anything later, so that isn't worth a long wait. Letters arrive in order, so with a corrected word in between, the last
        /// ones say as much as all of them.
        @discardableResult func waitForLetters(_ seconds: Double) throws -> Bool {
            let start = ContinuousClock.now
            var last: Arrival?
            return try wait(seconds) {
                let now = arrival(of: typed)
                defer { last = now }
                return now == nil || now == .all || now == .most && last == .most || now == .nothing && saysNothing && .now - start > .milliseconds(300)
            }
        }
        func send(_ piece: String) throws {
            // The keyboard may have moved to another field or app since the last piece. Some web pages swap a field for a new one in the same place.
            guard input.reaches(app) else { throw Changed() }
            // With suggestions below a field, some say that one of those has the keyboard. The letters still go into the field, and that can be seen.
            if let web {
                if try receiver(web, in: app, place: typed.isEmpty ? nil : place) == nil {
                    guard !typed.isEmpty, try wait(0.3, until: { arrival(of: typed) == .all }), try receiver(web, in: app, place: place, hasTyped: true) != nil else { throw Changed() }
                }
            } else {
                guard let now = eyes.focus(of: app, or: field), let node = Node(now) else { throw Changed() }
                if node.isField {
                    guard isSame(now, field) || !typed.isEmpty && Self.replacesField(node.frame, at: place) else { throw Changed() }
                } else {
                    guard try Self.acceptsLetters(node.role, inside: isInside(now, field, levels: 3),
                                                  suggestion: !typed.isEmpty && wait(0.3, until: { arrival(of: typed) == .all })) else { throw Changed() }
                }
            }
            if piece == "\n", let lineKey { try input.press(lineKey) } else { try input.type(piece) }
        }
        do {
            for piece in pieces {
                try send(piece)
                typed += piece
                let isFirst = typed == piece
                // Whatever a field does about being typed into, it does now. Some open a list, some hand the keyboard on, and the rest would land there.
                if typed.count < text.count || isFirst && canTap { try waitForLetters(isFirst ? 1 : 0.3) }
                // Only letters that arrive prove that a field has the keyboard. When none do, a person would click into it now.
                if isFirst, canTap, !isSecret, !saysNothing, arrival(of: typed) == .nothing {
                    let isIn = try tap(field, withMouse: app)
                    // In a busy app they can still be on their way. The click comes behind them, so by now they would be there.
                    if try !waitForLetters(0.15), arrival(of: typed) == .nothing {
                        guard isIn else { throw gaveUp() }
                        try send(piece)
                        try waitForLetters(1)
                    }
                }
                // A busy app can also carry out a tap this late, and the next letters still belong behind the last ones.
                if let end = cursor.map({ $0.lowerBound + typed.utf16.count }), typed.count < text.count, arrival(of: typed) == .all, let now = AX.cursor(in: field), now.lowerBound != end {
                    guard try mark(CFRange(location: end, length: 0), in: field) else { throw gaveUp() }
                }
            }
        } catch {
            guard !typed.isEmpty, !input.isCancelled else { throw error }
            // Letters have been sent, so this isn't tried again. Part of it can be there already, and starting over would write that twice.
            throw arrival(of: typed) == .nothing ? gaveUp() : Trouble.halfTyped
        }
        // Apps that don't say what they hold get a moment, and the benefit of the doubt.
        guard arrival(of: typed) != nil else { return try input.pause(0.15) }
        try waitForLetters(1 + Double(typed.count) / 500)
        switch arrival(of: typed) {
        case .all, .most, nil: return
        case .part: throw Trouble.halfTyped
        case .nothing: guard saysNothing else { throw gaveUp() }
        }
    }

    /// Presses Undo until all of the words are gone. When the field holds something else by now, the last step is somebody else's, and one press is what Undo means.
    private func takeBack(_ words: Typed, from field: AXUIElement, with undo: Keyboard.Combo, in app: pid_t, web: WebTarget?) throws {
        let shown = { AX.text(in: field) }
        func isHere() -> Bool {
            guard input.reaches(app) else { return false }
            if let web { return (try? receiver(web, in: app, restore: false)) != nil }
            return eyes.focus(of: app, or: field).map { isSame($0, field) } ?? false
        }
        let isOurs = isHere() && shown() == words.after
        typed = nil
        try input.press(undo)
        guard isOurs else { return }
        var now = words.after, count = 1
        // From here on something is done already, so nothing may be tried again from the start.
        while true {
            let last = now
            guard try wait(0.5, until: { (shown() ?? last) != last }), let new = shown(), words.isLeft(in: new, after: count), isHere() else { return }
            now = new
            try input.press(undo)
            count += 1
        }
    }

    /// Writes words where they belong: puts the cursor there, and sees to the space or the new line between them and the rest of the text.
    private func write(_ words: String, in app: pid_t, _ wanted: AXUIElement?, _ step: Step, web: WebTarget?) throws {
        let field = try textField(of: app, or: wanted, web: web), lineKey = step.lineKey.flatMap(Keyboard.combo)
        if let wanted, !isSame(field, wanted) { throw Changed() }
        if eyes.parts(of: field).count > 1, let page = AX.element(AX.one(field, kAXParentAttribute)) { return try write(words, in: app, on: page, field, step) }
        // One Undo takes back all that was typed in one go, and without this that would be their own last words as well. Writing nothing, where nothing is
        // selected, ends that. Nothing else does in AppKit, not even moving the cursor.
        if AX.cursor(in: field)?.isEmpty == true, AX.canSet(field, kAXSelectedTextAttribute) == true {
            try input.go()
            _ = AX.set(field, kAXSelectedTextAttribute, "" as CFString)
        }
        let text = AX.text(in: field)
        if let text, step.place.isMissing(in: text) { throw Trouble.notFound }
        guard Node(field)?.isPassword == false, let text, let now = AX.cursor(in: field) else {
            // Nobody can tell now where "instead of Monday" is, and that is hardly at the cursor.
            guard step.place.spot == .cursor else { throw gaveUp() }
            return try type(words, in: app, field, lineKey: lineKey, web: web)
        }
        guard let fit = Fit(words, in: text, selected: now, place: step.place, takesLines: lineKey != nil) else { return try type(words, in: app, field, lineKey: lineKey, web: web) }
        if fit.at != now, try !mark(CFRange(location: fit.at.lowerBound, length: fit.at.count), in: field) {
            // They never said where, so where the cursor is will do.
            if step.place.spot == .cursor, !step.place.isLine { return try type(words, in: app, field, lineKey: lineKey, web: web) }
            throw gaveUp()
        }
        try type(fit.text, in: app, field, lineKey: lineKey, web: web)
        // What they say next goes on right behind these words.
        if fit.rest > 0, let now = AX.cursor(in: field), now.isEmpty, now.lowerBound >= fit.rest { _ = try mark(CFRange(location: now.lowerBound - fit.rest, length: 0), in: field) }
    }

    /// The paragraphs of a word processor that hands over every one of them as a text of its own. It only does that for those in sight, and a new line is
    /// a new one, so they are asked for again after everything that is done there.
    private struct Paragraphs: Equatable {
        let all: [AXUIElement], texts: [String]
        /// Where the cursor is, or what is selected, in each of them that has a part of it.
        let chosen: [Int: Range<Int>]
        /// The one with the cursor. Nil when something is selected in several.
        var cursor: (part: Int, place: Range<Int>)? { chosen.count == 1 ? chosen.first.map { ($0.key, $0.value) } : nil }

        init(on page: AXUIElement) {
            all = AX.elements(AX.one(page, kAXChildrenAttribute)).filter { AX.one($0, kAXRoleAttribute) as? String == kAXTextAreaRole }
            texts = all.map { AX.one($0, kAXValueAttribute) as? String ?? "" }
            chosen = all.enumerated().reduce(into: [:]) { $0[$1.offset] = AX.cursor(in: $1.element) }
        }

        static func == (a: Self, b: Self) -> Bool { a.texts == b.texts && a.chosen == b.chosen }
    }

    /// The same for a text with a part for every paragraph. The app is handed the words in one go: with keys, every word would be a step of its own for its
    /// Undo, and Return might take a word that the app suggests instead of starting a new line.
    private func write(_ words: String, in app: pid_t, on page: AXUIElement, _ field: AXUIElement, _ step: Step) throws {
        var now = Paragraphs(on: page), place = step.place
        // In a document that has just been opened, a new line goes below all of it, and what can be seen isn't all.
        if place.isLine, place.spot == .cursor, let cursor = now.cursor, cursor == (0, 0..<0), now.texts[0].contains(where: { !$0.isWhitespace }) { place.spot = .end }
        if [.start, .end].contains(place.spot) { now = try go(to: place.spot, on: page, in: app) }
        let text = now.texts.joined(separator: "\n"), starts = Self.starts(of: now.texts)
        if place.isMissing(in: text) { throw Trouble.notFound }
        // It has been scrolled out of sight since this was decided.
        if place.isElsewhere(than: text) { throw Changed() }
        // Over several paragraphs, only the keyboard replaces all that is selected, and it finds a cursor that is out of sight.
        if now.cursor == nil, place == .cursor { return try type(words, in: app, field) }
        guard now.cursor != nil || place.spot != .cursor else { throw gaveUp() }
        let selected = now.cursor.map { (starts[$0.part] + $0.place.lowerBound)..<(starts[$0.part] + $0.place.upperBound) }
        let fit = Fit(words, in: text, selected: selected ?? 0..<0, place: place, takesLines: true), at = fit?.at ?? selected ?? 0..<0, all = fit?.text ?? words
        guard let goal = now.all.indices.last(where: { starts[$0] <= at.lowerBound }), at.upperBound < starts[goal + 1] else { throw gaveUp() }
        if at != selected, try !mark(CFRange(location: at.lowerBound - starts[goal], length: at.count), in: now.all[goal]) { throw gaveUp() }
        guard try put(all, into: now.all[goal], on: page) else { return try type(all, in: app, now.all[goal]) }
        // What they say next goes on right behind these words.
        if let rest = fit?.rest, rest > 0, case let new = Paragraphs(on: page), let cursor = new.cursor, cursor.place.isEmpty {
            let isLine = all.last?.isNewline == true, part = cursor.part - (isLine ? 1 : 0), end = isLine ? new.texts[max(0, part)].utf16.count : cursor.place.lowerBound - rest
            if part >= 0, end >= 0 { _ = try mark(CFRange(location: end, length: 0), in: new.all[part]) }
        }
    }

    /// Hands an app words for the place where the cursor is, or for what is selected. False when it doesn't take any this way.
    private func put(_ words: String, into part: AXUIElement, on page: AXUIElement) throws -> Bool {
        guard AX.canSet(part, kAXSelectedTextAttribute) == true else { return false }
        let before = Paragraphs(on: page).texts.joined(separator: "\n"), selected = AX.one(part, kAXSelectedTextAttribute) as? String ?? ""
        try input.go()
        // For a word processor, this sign ends a paragraph. The other one only ends the line.
        let answer = AX.set(part, kAXSelectedTextAttribute, words.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: "\r") as CFString)
        if [.attributeUnsupported, .notImplemented, .illegalArgument, .failure].contains(answer) { return false }
        // Whatever it answers, writing them again could have them there twice.
        guard try wait(1, until: { [.all, .most].contains(Arrival(of: words, before: before, now: Paragraphs(on: page).texts.joined(separator: "\n"), selected: selected)) }) else { throw gaveUp() }
        return true
    }

    /// Goes to the start or the end of a text of which only the part in sight is known, with the keys that word processors have for that.
    private func go(to end: Place.Spot, on page: AXUIElement, in app: pid_t) throws -> Paragraphs {
        let before = Paragraphs(on: page)
        try ready(app)
        try input.press(end == .start ? Keyboard.toStart : Keyboard.toEnd)
        let start = ContinuousClock.now
        var now = before
        // It may have been there already, and then nothing changes.
        let isThere = try wait(2) {
            let last = now
            now = Paragraphs(on: page)
            return now == last && now.cursor?.part == (end == .start ? 0 : now.all.count - 1) && (now != before || .now - start > .milliseconds(300))
        }
        guard isThere else { throw gaveUp() }
        return now
    }

    // MARK: scrolling and windows

    private func scroll(_ way: Action.Way, in app: pid_t) throws {
        var area = eyes.scrollArea
        if area.map({ AX.pid($0.element) != app }) ?? true {
            area = AX.window(of: AXUIElementCreateApplication(app)).map { ($0, AX.frame(of: $0), false) }
        }
        guard let area else { throw gaveUp() }
        switch way {
        case .up, .down:
            try ready(app)
            try input.scroll(at: CGPoint(x: area.frame.midX, y: area.frame.midY), by: area.frame.height * (way == .up ? 0.8 : -0.8))
        case .top, .bottom:
            let end = way == .top ? 0.0 : 1.0
            if let bar = AX.element(AX.one(area.element, kAXVerticalScrollBarAttribute)), AX.set(bar, kAXValueAttribute, end as CFNumber) == .success,
               try wait(0.3, until: { AX.number(AX.one(bar, kAXValueAttribute)).map { abs($0 - end) < 0.01 } ?? false }) { return }
            guard let combo = Keyboard.combo(for: way == .top ? "home" : "end") else { throw Trouble.unknownKey }
            try ready(app)
            if area.isWeb, try receiver(WebTarget(area.element), in: app, for: .page) == nil { throw Trouble.covered }
            try input.press(combo)
        }
    }

    private func window(_ move: Action.Move, _ step: Step, in app: pid_t) throws {
        guard let window = AX.window(of: AXUIElementCreateApplication(app)) else { throw gaveUp() }
        if step.windowID != 0 { guard let meant = eyes.element(step.windowID), CFEqual(meant, window) else { throw Changed() } }
        try input.go()
        if move == .close {
            guard let button = AX.element(AX.one(window, kAXCloseButtonAttribute)), try pressed(button) else { throw gaveUp() }
            return
        }
        let frame = AX.frame(of: window)
        guard var half = DispatchQueue.main.sync(execute: { Self.room(around: frame) }) else { throw gaveUp() }
        half.size.width = (half.width / 2).rounded(.down)
        if move == .right { half.origin.x += half.width }
        guard let place = AXValueCreate(.cgPoint, &half.origin), let size = AXValueCreate(.cgSize, &half.size) else { throw gaveUp() }
        try input.go()
        // Placed twice, because a window that is too wide for its new place gets pushed back the first time.
        _ = AX.set(window, kAXPositionAttribute, place)
        let sized = AX.set(window, kAXSizeAttribute, size)
        guard AX.set(window, kAXPositionAttribute, place) == .success, sized == .success else { throw gaveUp() }
    }

    /// The usable part of the screen a window is on, counted from the top left like everything in accessibility.
    @MainActor private static func room(around frame: CGRect) -> CGRect? {
        guard let first = NSScreen.screens.first else { return nil }
        let flip = { (r: CGRect) in CGRect(x: r.minX, y: first.frame.height - r.maxY, width: r.width, height: r.height) }
        let shared = { (screen: NSScreen) in let r = flip(screen.frame).intersection(frame); return r.isNull ? 0 : r.width * r.height }
        return NSScreen.screens.max { shared($0) < shared($1) }.map { flip($0.visibleFrame) }
    }

    // MARK: opening apps

    private func app(called name: String) throws -> URL {
        let apps = Self.appFiles()
        guard let url = apps[name] ?? apps.first(where: { $0.key.lowercased() == name.lowercased() })?.value else { throw Trouble.notFound }
        return url
    }

    func open(_ url: URL) throws {
        let settings = NSWorkspace.OpenConfiguration()
        settings.activates = true
        try input.go()
        NSWorkspace.shared.openApplication(at: url, configuration: settings)
        let id = Bundle(url: url)?.bundleIdentifier, start = ContinuousClock.now
        // One that isn't running yet can take a while, and it says so until it is ready.
        let isStarting = { id.map { NSRunningApplication.runningApplications(withBundleIdentifier: $0).contains { !$0.isFinishedLaunching } } ?? false }
        while !(NSWorkspace.shared.frontmostApplication.map { $0.bundleIdentifier == id && id != nil || $0.bundleURL == url } ?? false) {
            let time = ContinuousClock.now - start
            guard time < .seconds(3) || time < .seconds(20) && isStarting() else { throw gaveUp() }
            try input.pause(0.02)
        }
    }

    public static func installedApps() -> [String] { appFiles().keys.sorted() }

    private static func appFiles() -> [String: URL] {
        var found = ["Finder": URL(filePath: "/System/Library/CoreServices/Finder.app")]
        let list = { (folder: URL) in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [] }
        // Safari lives in a place of its own, and only looks as if it were in Applications.
        for folder in [URL.applicationDirectory, URL(filePath: "/System/Applications"), URL(filePath: "/System/Cryptexes/App/System/Applications"), FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")] {
            let top = list(folder)
            let inside = top.filter { $0.pathExtension.isEmpty && $0.hasDirectoryPath }.flatMap(list)
            for app in top + inside where app.pathExtension == "app" && found[app.deletingPathExtension().lastPathComponent] == nil { found[app.deletingPathExtension().lastPathComponent] = app }
        }
        return found
    }
}
