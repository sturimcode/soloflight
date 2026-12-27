import AppKit
import Carbon.HIToolbox

/// Lets people simply start typing after the shortcut. It sees the keys from then until the first word, a click, another app in front or ten seconds are over, keeps none of them,
/// and holds back only what belongs into our field. The panel can't just take the keyboard instead: even for a moment that closes menus in the other app.
final class KeyTap: @unchecked Sendable {
    private let lock = NSLock()
    private var first: FirstKeys
    private var loop: CFRunLoop?
    private let keys: Keys
    private let open: @MainActor @Sendable (KeyTap) -> Void
    private var tap: CFMachPort?

    init?(_ keys: Keys, shortcuts: [Keys.Combo], held: CGEventFlags, open: @escaping @MainActor @Sendable (KeyTap) -> Void) {
        guard !IsSecureEventInputEnabled() else { return nil }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        (self.keys, self.open, first) = (keys, open, FirstKeys(shortcuts: shortcuts, held: held, front: front))
        let kinds: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        // Only here has the window server decided which app gets each key.
        tap = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: kinds.reduce(0) { $0 | 1 << $1.rawValue }, callback: { _, type, event, me in
            let tap = Unmanaged<KeyTap>.fromOpaque(me!).takeUnretainedValue()
            return tap.takes(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard tap != nil else { return nil }
        let thread = Thread { [self] in run() }
        thread.name = "First keys"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// A slow window must never hold up the keyboard. This thread keeps the callback's owner alive until the tap is gone.
    private func run() {
        guard let tap else { return }
        defer { CFMachPortInvalidate(tap) }
        let here = CFRunLoopGetCurrent()
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return }
        CFRunLoopAddSource(here, source, .defaultMode)
        lock.withLock { loop = here }
        while case let left = lock.withLock({ first.left() }), left > .zero {
            if CFRunLoopRunInMode(.defaultMode, left / .seconds(1), true) == .finished { break }
        }
        lock.withLock { loop = nil }
        // Whoever types fast has the next key on its way through here already, and it would be gone together with the tap.
        // So first no new ones come in, and then those still go where they were going.
        CGEvent.tapEnable(tap: tap, enable: false)
        let calm = ContinuousClock.now + .milliseconds(100)
        while case let left = calm - .now, left > .zero {
            if CFRunLoopRunInMode(.defaultMode, left / .seconds(1), true) == .finished { break }
        }
    }

    private func takes(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let action = lock.withLock { first.take(event, as: type) }
        if action == .resume {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard action != .pass else { return false }
        // Going straight to the field bypasses the count in the app's own event monitor.
        if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { keys.ours.withLock { $0 += 1 } }
        if action == .open {
            DispatchQueue.main.async { [self] in
                if lock.withLock({ first.isOpening }) { open(self) }
            }
        }
        return true
    }

    /// Wake the thread for an earlier deadline even when nobody presses another key.
    private func change<T>(wakes: Bool = false, _ work: (inout FirstKeys) -> T) -> T {
        let (value, wake) = lock.withLock { (work(&first), wakes || first.isOver ? loop : nil) }
        if let wake {
            CFRunLoopPerformBlock(wake, CFRunLoopMode.defaultMode.rawValue) { CFRunLoopStop(CFRunLoopGetCurrent()) }
            CFRunLoopWakeUp(wake)
        }
        return value
    }

    func heard(_ words: String) { change { $0.heard(words) } }
    func activated(_ pid: pid_t) { change { $0.activated(pid) } }
    func end() { change { $0.end() } }
    /// From this moment on no key comes through here any more.
    func cancel() {
        change { $0.stop() }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
    }

    /// A shortcut that goes straight to typing needs the same protection while its field opens.
    func typing() -> (() -> [CGEvent])? {
        guard change(wakes: true, { $0.open(); return $0.isOpening }) else { return nil }
        return { [self] in change { $0.next() } }
    }
}
