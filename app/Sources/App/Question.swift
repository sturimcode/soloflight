import AppKit

/// A question in a window that looks like the ones of macOS. The usual way to show those, `runModal`, holds up the whole app. Until somebody clicks nobody could quit it, and a Mac that is being shut down
/// would stop there.
@MainActor final class Question: NSObject {
    private let alert = NSAlert()
    private var answer: CheckedContinuation<Bool, Never>?
    var window: NSWindow { alert.window }
    var buttons: [NSButton] { alert.buttons }

    /// Return is the first button, but not when it comes by itself. It may lie there for hours, and then whoever presses the shortcut and types at once has it in front of them instead of the field.
    init(_ words: (title: String, text: String, buttons: [String]), comesByItself: Bool = false) {
        super.init()
        (alert.messageText, alert.informativeText) = (words.title, words.text)
        for title in words.buttons { alert.addButton(withTitle: title) }
        if comesByItself { alert.buttons.first?.keyEquivalent = "" }
        alert.buttons.dropFirst().last?.keyEquivalent = "\u{1b}"
        alert.layout()
        for button in alert.buttons { (button.target, button.action) = (self, #selector(press)) }
        (window.hidesOnDeactivate, window.collectionBehavior) = (false, .moveToActiveSpace)
        window.center()
    }

    /// True for the first button.
    func answered() async -> Bool { await withCheckedContinuation { answer = $0 } }

    @objc private func press(_ button: NSButton) {
        window.orderOut(nil)
        answer?.resume(returning: button === buttons.first)
        answer = nil
    }
}
