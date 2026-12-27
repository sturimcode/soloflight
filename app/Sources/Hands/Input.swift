import AppKit
import Core

/// Whom our mouse and keyboard reach.
package enum Reach: Sendable, Equatable {
    /// Whatever is in front, like those of the person.
    case front
    /// Only this app gets our keys, wherever it is, and nobody else notices. The mouse does nothing. For tests on a window of our own.
    case keys(pid_t)
    /// Nobody, whatever else goes wrong.
    case nobody
}

/// Sends real mouse and keyboard events. Everything here gives way to the person, and stops at once when told to.
final class Input: @unchecked Sendable {
    private let lock = NSLock()
    /// Every use of the app has a number. `allowed` is the one that may do something now, and `run` the one the step in progress belongs to.
    private var runs = 0, allowed: Int?, run = 0
    private let reach: Reach
    /// Gets the events instead of the Mac, in tests.
    private let instead: (@Sendable (CGEvent, Reach) -> Void)?
    /// Without the permission macOS throws away what is sent, and may put up a box about it.
    private var isAllowed = true
    /// When we last sent something, so our own events don't look like the person's.
    private var sent = ContinuousClock.now - .seconds(60)

    /// Keeps keys the person is holding, such as the shortcut that opened the app, out of our events.
    private let source = CGEventSource(stateID: .privateState)

    init(_ reach: Reach, instead: (@Sendable (CGEvent, Reach) -> Void)? = nil) { (self.reach, self.instead) = (reach, instead) }

    func begin() -> Int {
        lock.withLock {
            runs += 1
            allowed = runs
            return runs
        }
    }

    func enter(_ run: Int) { lock.withLock { self.run = run } }
    func maySend(_ isAllowed: Bool) { lock.withLock { self.isAllowed = isAllowed } }
    func cancel() { lock.withLock { allowed = nil } }
    var isCancelled: Bool { lock.withLock { allowed != run } }

    /// Asked right before anything that can't be stopped once it has begun.
    func go() throws { if isCancelled { throw Trouble.didNotWork } }

    func pause(_ seconds: Double) throws {
        try go()
        Thread.sleep(forTimeInterval: seconds)
        try go()
    }

    /// How often the person has pressed a key or a button of the mouse so far. macOS keeps count of what comes from the hardware on its own, without what programs send
    /// and without the repeats of a key that is held down.
    static var presses: Int { [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown].reduce(0) { $0 + Int(CGEventSource.counterForEventType(.hidSystemState, eventType: $1)) } }

    /// Whether keys sent now would reach this app.
    func reaches(_ app: pid_t) -> Bool { reach == .keys(app) || NSWorkspace.shared.frontmostApplication?.processIdentifier == app }

    /// Waits until the mouse and keyboard have been still for a quarter of a second, but no longer than three. A click in the middle of dragging something would
    /// drop it there, even when the hand is holding still.
    func waitForPerson() throws {
        guard reach == .front else { return try go() }
        let kinds: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .scrollWheel, .keyDown]
        let isDragging = { CGEventSource.buttonState(.hidSystemState, button: .left) }, end = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < end {
            let quiet = kinds.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 60
            let ours = (ContinuousClock.now - sent) / .seconds(1)
            // An event from the moment we sent one is ours.
            if !isDragging(), quiet >= 0.25 || abs(quiet - ours) < 0.03 { break }
            try pause(0.03)
        }
        guard !isDragging() else { throw Hands.Changed() }
        try go()
    }

    private static func isHeld(_ state: CGEventSourceStateID) -> Bool { !CGEventSource.flagsState(state).isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift]) }

    /// With Option down, Finder opens a folder in a window of its own, and the button that closes a window closes all of them. So every step waits until such keys
    /// are up. Those that were only sent, by us or by another program, can stay behind without anybody holding them, and are let go of here.
    func waitForKeys() throws {
        guard reach == .front else { return try go() }
        let end = ContinuousClock.now + .seconds(3)
        while Self.isHeld(.hidSystemState), ContinuousClock.now < end { try pause(0.01) }
        guard Self.isHeld(.combinedSessionState), lock.withLock({ isAllowed }) else { return try go() }
        try letGo()
        for _ in 0..<10 where Self.isHeld(.combinedSessionState) { try pause(0.01) }
    }

    /// Tells the Mac that nothing like Command is down any more.
    private func letGo() throws {
        guard reach == .front else { return }
        let event = CGEvent(source: source)
        event?.type = .flagsChanged
        try send(event)
    }

    private func send(_ event: CGEvent?, flags: CGEventFlags = [], to app: pid_t? = nil) throws {
        let destination = app.map(Reach.keys) ?? reach
        guard reach != .nobody, reach == .front || reach == destination else { throw Hands.Changed() }
        guard lock.withLock({ isAllowed }) else { throw Trouble.noAccessibility }
        guard let event else { throw Trouble.didNotWork }
        event.flags = flags
        event.setIntegerValueField(.eventSourceUserData, value: ourMark)
        if let instead { return instead(event, destination) }
        if case .keys(let app) = destination {
            guard event.type == .keyDown || event.type == .keyUp else { throw Hands.Changed() }
            event.postToPid(app)
        } else { event.post(tap: .cgSessionEventTap) }
        sent = .now
    }

    /// Sends something and waits until the Mac has handed on the last event of it. Other programs that listen in can hold events up, and what is late ends up
    /// with whoever has the keyboard by then: our own typing bar takes it back right after a step.
    private func handOn(_ last: CGEventType, _ sending: () throws -> Void) throws {
        let handedOn = { CGEventSource.counterForEventType(.combinedSessionState, eventType: last) }, before = handedOn()
        try sending()
        guard reach == .front, instead == nil else { return }
        let end = ContinuousClock.now + .seconds(0.3)
        while handedOn() == before, ContinuousClock.now < end { Thread.sleep(forTimeInterval: 0.001) }
    }

    /// False when nothing was pressed, because what it is for isn't there any more by the time the mouse has arrived.
    @discardableResult func click(_ point: CGPoint, times: Int, while isThere: () -> Bool = { true }) throws -> Bool {
        try go()
        let before = CGEvent(source: nil)?.location
        let mouse = { [source] (type: CGEventType, at: CGPoint) in CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: .left) }
        try send(mouse(.mouseMoved, point))
        defer { if let before { try? send(mouse(.mouseMoved, before)) } }
        Thread.sleep(forTimeInterval: 0.02)
        guard isThere() else { return false }
        for count in 1...max(1, times) {
            // The last moment to stop. What has been pressed down always comes up again.
            try go()
            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                let event = mouse(type, point)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
                try handOn(type) { try send(event) }
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        return true
    }

    func press(_ combo: Keyboard.Combo, to app: pid_t? = nil) throws {
        try go()
        func key(down: Bool) throws {
            try send(CGEvent(keyboardEventSource: source, virtualKey: combo.code, keyDown: down), flags: combo.flags, to: app)
        }
        try key(down: true)
        if app == nil {
            try handOn(.keyUp) { try key(down: false) }
            if !combo.flags.isEmpty { try letGo() }
        } else { try key(down: false) }
        try pause(0.02)
    }

    func type(_ piece: String) throws {
        try go()
        let letters = Array(piece.utf16)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown)
            event?.keyboardSetUnicodeString(stringLength: letters.count, unicodeString: letters)
            try send(event)
        }
        try pause(0.006)
    }

    /// Up is positive.
    func scroll(at point: CGPoint, by height: Double) throws {
        for _ in 0..<10 {
            let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: Int32((height / 10).rounded()), wheel2: 0, wheel3: 0)
            event?.location = point
            try send(event)
            try pause(0.02)
        }
    }
}
