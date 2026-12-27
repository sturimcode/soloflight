import AppKit
import Carbon.HIToolbox
import Core

/// Turns the names of keys into key codes, through the keyboard layout in use.
package enum Keyboard {
    package struct Combo: Sendable, Equatable { package var code: CGKeyCode; package var flags: CGEventFlags }

    private static let plain: [String: Int] = [
        "return": kVK_Return, "escape": kVK_Escape, "tab": kVK_Tab, "space": kVK_Space, "delete": kVK_Delete, "delete ahead": kVK_ForwardDelete, "up": kVK_UpArrow, "down": kVK_DownArrow, "left": kVK_LeftArrow,
        "right": kVK_RightArrow, "home": kVK_Home, "end": kVK_End, "page up": kVK_PageUp, "page down": kVK_PageDown]
    package static let shortcuts: [String: (Character, CGEventFlags)] = [
        "copy": ("c", []), "paste": ("v", []), "cut": ("x", []), "undo": ("z", []), "redo": ("z", .maskShift), "save": ("s", []), "select all": ("a", []), "find": ("f", []),
        "back": ("[", []), "forward": ("]", []), "reload": ("r", []), "new tab": ("t", []), "close tab": ("w", []), "new window": ("n", []), "address": ("l", []), "zoom in": ("+", []), "zoom out": ("-", [])]
    /// Where the letters are on an American keyboard, for layouts that don't have them.
    private static let american: [Character: Int] = [
        "c": kVK_ANSI_C, "v": kVK_ANSI_V, "x": kVK_ANSI_X, "z": kVK_ANSI_Z, "s": kVK_ANSI_S, "a": kVK_ANSI_A, "f": kVK_ANSI_F, "[": kVK_ANSI_LeftBracket,
        "]": kVK_ANSI_RightBracket, "r": kVK_ANSI_R, "t": kVK_ANSI_T, "w": kVK_ANSI_W, "n": kVK_ANSI_N, "l": kVK_ANSI_L, "+": kVK_ANSI_Equal, "-": kVK_ANSI_Minus]

    /// The start and the end of a whole document, in word processors.
    static let toStart = Combo(code: CGKeyCode(kVK_Home), flags: .maskCommand), toEnd = Combo(code: CGKeyCode(kVK_End), flags: .maskCommand)
    /// Marks everything in a text field.
    static let fromEndToStart = [Combo(code: CGKeyCode(kVK_DownArrow), flags: .maskCommand), Combo(code: CGKeyCode(kVK_UpArrow), flags: [.maskCommand, .maskShift])]

    package static func combo(for key: String) -> Combo? {
        if let code = plain[key] { return Combo(code: CGKeyCode(code), flags: []) }
        if key == "new line" { return Combo(code: CGKeyCode(kVK_Return), flags: .maskAlternate) }
        guard let (letter, extra) = shortcuts[key] else { return nil }
        // The keyboard layout may only be asked for on the main thread.
        let layout = Thread.isMainThread ? layoutData() : DispatchQueue.main.sync { layoutData() }
        if let (code, flags) = layout.flatMap({ find(letter, in: $0) }) { return Combo(code: code, flags: flags.union(extra).union(.maskCommand)) }
        return american[letter].map { Combo(code: CGKeyCode($0), flags: extra.union(.maskCommand)) }
    }

    private static func layoutData() -> Data? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(), let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        return Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
    }

    /// Some layouts move their letters while command is held, so try it that way first.
    package static func find(_ letter: Character, in layout: Data) -> (CGKeyCode, CGEventFlags)? {
        let tries: [(Int, CGEventFlags)] = [(cmdKey, []), (0, []), (shiftKey, .maskShift), (optionKey, .maskAlternate)]
        return layout.withUnsafeBytes { bytes in
            guard let keys = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            for (held, flags) in tries {
                for code in 0..<UInt16(51) where code != 10 {  // Letters and signs, without the number pad and the extra key on ISO keyboards.
                    var dead: UInt32 = 0, count = 0, out = [UniChar](repeating: 0, count: 4)
                    let state = UCKeyTranslate(keys, code, UInt16(kUCKeyActionDown), UInt32(held >> 8), UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &count, &out)
                    if state == noErr, count > 0, String(decoding: out.prefix(count), as: UTF16.self) == String(letter) { return (code, flags) }
                }
            }
            return nil
        }
    }

    /// Cuts text into pieces that fit in one key event. A line break is a piece of its own, or becomes a space where it might send.
    package static func pieces(of text: String, most: Int = 20, takesLines: Bool = false) -> [String] {
        var pieces: [String] = [], piece = ""
        for letter in text {
            if takesLines, letter.isNewline {
                pieces += piece.isEmpty ? ["\n"] : [piece, "\n"]
                piece = ""
                continue
            }
            let next = letter.isWhitespace ? " " : letter
            guard next.unicodeScalars.contains(where: { $0.properties.generalCategory != .control }) else { continue }
            if piece.utf16.count + next.utf16.count > most, !piece.isEmpty { pieces.append(piece); piece = "" }
            piece.append(next)
        }
        return piece.isEmpty ? pieces : pieces + [piece]
    }
}
