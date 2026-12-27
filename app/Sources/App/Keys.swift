import AppKit
import Carbon.HIToolbox
import Synchronization

/// Shortcuts that work in every app. macOS tells us about these keys only. Whatever else anyone types passes through here just in the first moments of listening, see `KeyTap`.
@MainActor final class Keys {
    enum Name: UInt32 { case talk = 1, type, stop, stopHolding }

    struct Combo: Codable, Equatable {
        var code: UInt32
        /// NSEvent.ModifierFlags, only the four that can be part of a shortcut.
        var flags: UInt

        static let escape = Combo(code: UInt32(kVK_Escape), flags: 0)
        /// What talks and what types until the person picks something else. The first pair is macOS's own on Macs with several keyboard languages, and VoiceOver's while that is on.
        @MainActor static var usual: (talk: Combo, type: Combo) {
            func space(_ flags: NSEvent.ModifierFlags) -> Combo { Combo(code: UInt32(kVK_Space), flags: flags.rawValue) }
            let first = (talk: space([.control, .option]), type: space([.control, .option, .shift]))
            let isTaken = first.talk.belongsToSystem || first.type.belongsToSystem || NSWorkspace.shared.isVoiceOverEnabled
            return isTaken ? (space([.control, .shift]), space([.control, .shift, .command])) : first
        }

        var modifiers: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: flags) }

        fileprivate var carbon: UInt32 {
            [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)].reduce(0) { modifiers.contains($1.0) ? $0 | UInt32($1.1) : $0 }
        }

        private var held: [(symbol: String, name: String)] {
            [(NSEvent.ModifierFlags.control, "\u{2303}", "control"), (.option, "\u{2325}", "option"), (.shift, "\u{21E7}", "shift"), (.command, "\u{2318}", "command")].filter { modifiers.contains($0.0) }.map { ($0.1, $0.2) }
        }

        /// The way menus write it.
        var symbols: String { held.map(\.symbol).joined() + name }

        /// The way it is printed on the keys, one for each key.
        var caps: [String] { held.map { "\($0.symbol) \($0.name)" } + [name.count > 1 ? name.lowercased() : name] }

        var name: String {
            let named = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Escape: "Esc", kVK_Delete: "Delete", kVK_LeftArrow: "\u{2190}", kVK_RightArrow: "\u{2192}",
                         kVK_UpArrow: "\u{2191}", kVK_DownArrow: "\u{2193}", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
                         kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19"]
            if let name = named[Int(code)] { return name }
            guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(), let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
            let layout = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
            return layout.withUnsafeBytes { bytes in
                var dead: UInt32 = 0, count = 0, out = [UniChar](repeating: 0, count: 4)
                UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &count, &out)
                return String(decoding: out.prefix(count), as: UTF16.self).uppercased()
            }
        }

        /// What menu items need to show it.
        var menuKey: String {
            switch Int(code) {
            case kVK_Space: " "
            case kVK_Return: "\r"
            case kVK_Tab: "\t"
            default: name.count == 1 ? name.lowercased() : ""
            }
        }

        /// True when macOS itself uses these keys for something, such as switching between languages. macOS wins, and we would never hear about it.
        var belongsToSystem: Bool {
            var list: Unmanaged<CFArray>?
            guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
            return keys.contains { key in
                key[kHISymbolicHotKeyEnabled as String] as? Bool == true && (key[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value == code
                    && (key[kHISymbolicHotKeyModifiers as String] as? NSNumber).map { $0.uint32Value & UInt32(controlKey | optionKey | shiftKey | cmdKey) } == carbon
            }
        }
    }

    var pressed: (Name) -> Void = { _ in }
    var released: (Name) -> Void = { _ in }
    private(set) var pressedAt = ContinuousClock.now

    nonisolated static func press(at time: EventTime, current: EventTime = GetCurrentEventTime(), now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant {
        now - .seconds(max(0, current - time))
    }

    /// How often they have pressed a key or a button of the mouse that was for this app: a shortcut, a letter in its field, a click on its bar.
    nonisolated let ours = Mutex(0)
    private var active: [Name: EventHotKeyRef] = [:]
    private var wanted: [Name: Combo] = [:]

    init() {
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard let me, let name = Name(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed), address = UInt(bitPattern: me)
            let time = GetEventTime(event)
            // Shortcuts always arrive on the main thread.
            MainActor.assumeIsolated {
                let keys = Unmanaged<Keys>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue()
                if isDown {
                    keys.pressedAt = Keys.press(at: time)
                    keys.count(.keyDown)
                }
                isDown ? keys.pressed(name) : keys.released(name)
            }
            return noErr
        }, kinds.count, kinds, Unmanaged.passUnretained(self).toOpaque(), nil)
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            if let type = event.cgEvent?.type, event.type != .keyDown || !event.isARepeat { self?.count(type) }
            return event
        }
    }

    /// What another program has pressed is no press of theirs, and `Input.presses` doesn't have it either.
    private func count(_ type: CGEventType) {
        if CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: type) < 0.5 { ours.withLock { $0 += 1 } }
    }

    /// False when another app already has this shortcut.
    @discardableResult func set(_ name: Name, _ combo: Combo?) -> Bool {
        if let old = active.removeValue(forKey: name) { UnregisterEventHotKey(old) }
        wanted[name] = combo
        guard let combo else { return true }
        var ref: EventHotKeyRef?
        let result = RegisterEventHotKey(combo.code, combo.carbon, EventHotKeyID(signature: 0x4C43_5521, id: name.rawValue), GetApplicationEventTarget(), 0, &ref)
        active[name] = ref
        return result == noErr
    }

    /// For a moment, so that the app can press such a key itself, or the person can choose a new shortcut.
    func pause(_ name: Name) { if let old = active.removeValue(forKey: name) { UnregisterEventHotKey(old) } }
    func resume(_ name: Name) { if active[name] == nil, let combo = wanted[name] { set(name, combo) } }
}
