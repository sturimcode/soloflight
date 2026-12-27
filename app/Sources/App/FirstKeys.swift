import Carbon.HIToolbox
import Core
import CoreGraphics
import IOKit.hidsystem

/// A first letter opens the field. A first spoken word leaves the keyboard where it is.
struct FirstKeys {
    enum Action { case pass, open, keep, resume }
    private enum Phase { case waiting, opening, typing, giving, over }
    private var phase = Phase.waiting
    private var down = Set<Int>()
    private var pending: [CGEvent] = []
    private let shortcuts: [Keys.Combo]
    private var held: CGEventFlags
    private let front: pid_t?
    private let limit: ContinuousClock.Instant
    private var until: ContinuousClock.Instant

    init(at now: ContinuousClock.Instant = .now, shortcuts: [Keys.Combo] = [], held: CGEventFlags = [], front: pid_t? = nil) {
        limit = now + .seconds(10)
        until = limit
        (self.shortcuts, self.held, self.front) = (shortcuts, held, front)
    }

    var isOver: Bool { phase == .over && down.isEmpty }
    var isOpening: Bool { phase == .opening || !pending.isEmpty }
    mutating func heard(_ words: String) { if phase == .waiting, !words.isEmpty { end() } }

    /// The notice about the app already in front can arrive after the shortcut.
    mutating func activated(_ pid: pid_t) { if pid != front { cancel() } }
    mutating func end() { if phase != .opening { phase = .over } }

    /// A window that never gets the keyboard can't keep taking keys.
    mutating func open(at now: ContinuousClock.Instant = .now) {
        guard phase == .waiting else { return }
        phase = .opening
        until = now + .seconds(2)
    }

    mutating func left(at now: ContinuousClock.Instant = .now) -> Duration {
        let last = min(until, limit)
        if now >= last {
            // Only a field that never opened has nowhere to put the letters we already took.
            if phase == .opening, now >= until { pending = [] }
            (phase, down) = (.over, [])
        }
        return isOver ? .zero : last - now
    }

    mutating func take(_ event: CGEvent, as kind: CGEventType? = nil, at now: ContinuousClock.Instant = .now) -> Action {
        guard left(at: now) > .zero else { return .pass }
        let type = kind ?? event.type
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { return .resume }
        guard event.getIntegerValueField(.eventSourceUnixProcessID) == 0, event.getIntegerValueField(.eventSourceUserData) != ourMark else { return .pass }
        // A finger still on the shortcut can be slower than the first few letters. Once it lifts, the next press is theirs.
        held.formIntersection(event.flags)
        let flags = event.flags.subtracting(fromShortcut)
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .flagsChanged:
            if !flags.isDisjoint(with: [.maskCommand, .maskControl]) { end() }
            return .pass
        case .keyUp:
            guard down.remove(code) != nil else { return .pass }
            if phase == .over { return .keep }
        case .keyDown:
            let repeats = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if phase == .over { return repeats && down.contains(code) ? .keep : .pass }
            if repeats && !down.contains(code) { return .pass }
            let pressed = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
            if !flags.isDisjoint(with: [.maskCommand, .maskControl]) || shortcuts.contains(where: { $0.code == code && $0.flags == pressed.rawValue }) {
                end()
                return .pass
            }
            if code == kVK_Escape { return .pass }
            if phase == .waiting, !Self.writes(code) { return .pass }
            down.insert(code)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: end(); return .pass
        default: return .pass
        }
        if !held.isEmpty { event.flags = flags }
        // The field can be ready before the window server sends it the keys.
        if phase == .typing, event.getIntegerValueField(.eventTargetUnixProcessID) == Int64(getpid()) {
            stop()
            return .pass
        }
        pending.append(event)
        if phase == .opening || phase == .giving { return .keep }
        if phase == .waiting { open(at: now) } else { phase = .giving }
        return .open
    }

    /// The keyboard also tells the field which side each key is on.
    private var fromShortcut: CGEventFlags {
        var bits = held.rawValue
        if held.contains(.maskControl) { bits |= UInt64(NX_DEVICELCTLKEYMASK | NX_DEVICERCTLKEYMASK) }
        if held.contains(.maskAlternate) { bits |= UInt64(NX_DEVICELALTKEYMASK | NX_DEVICERALTKEYMASK) }
        if held.contains(.maskCommand) { bits |= UInt64(NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK) }
        if held.contains(.maskShift) { bits |= UInt64(NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK) }
        return CGEventFlags(rawValue: bits)
    }

    /// A dead key has no letter yet. Go by the places that write, including the extra keys on other keyboards.
    private static func writes(_ code: Int) -> Bool {
        switch code {
        case kVK_Return, kVK_Tab, kVK_Space: false
        case kVK_ANSI_A...kVK_ANSI_Grave, kVK_JIS_Yen...kVK_JIS_KeypadComma, kVK_ANSI_Keypad0...kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
             kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadMultiply, kVK_ANSI_KeypadPlus, kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadMinus, kVK_ANSI_KeypadEquals: true
        default: false
        }
    }

    /// While the field deals with one batch even keys meant for us have to wait their turn.
    mutating func next() -> [CGEvent] {
        if phase == .opening || phase == .giving { phase = pending.isEmpty ? .typing : .giving }
        let batch = pending
        pending = []
        return batch
    }

    /// While the orb is still there, keep the other app from getting the rest of a key we took.
    mutating func cancel() { (phase, pending) = (.over, []) }

    /// Once the session ends, even waiting for a release would keep the tap alive.
    mutating func stop() {
        down = []
        cancel()
    }
}
