import AppKit
import SwiftUI

/// The text field in the pill. A plain AppKit field that keeps its own text and only tells what was typed.
/// Return empties it right there. SwiftUI's would do that a moment later, and lose the first letter of whatever a fast typist writes next.
struct Field: NSViewRepresentable {
    static let font = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let small = NSFont.systemFont(ofSize: 11, weight: .medium)
    static func width(of text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2 }

    /// Goes up when the field should be emptied.
    let clears: Int
    /// Goes up when the field should take the keyboard.
    let focuses: Int
    let focused: (Int, NSTextView) -> Void
    let typed: (String) -> Void
    let entered: () -> Void

    @MainActor final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: Field
        var clears = 0, focuses = 0
        private var isWaiting = false

        init(_ field: Field) { self.field = field }

        func focus(_ view: NSTextField) {
            isWaiting = true
            DispatchQueue.main.async { [self] in takeKeyboard(view) }
        }

        /// SwiftUI may put a new view into its window only after this was asked for, and on macOS 27.3 it often does. Then it is still wanted once the view is there.
        private func takeKeyboard(_ view: NSTextField) {
            guard isWaiting, let window = view.window else { return }
            // A field that has the keyboard already would only select its text.
            if view.currentEditor() == nil { window.makeFirstResponder(view) }
            guard let editor = view.currentEditor() as? NSTextView else { return }
            isWaiting = false
            editor.insertionPointColor = NSColor(cgColor: Look.palette.color(\.rich))
            field.focused(focuses, editor)
        }

        func arrived(_ view: NSTextField) { if isWaiting { DispatchQueue.main.async { [self] in takeKeyboard(view) } } }

        func controlTextDidChange(_ notification: Notification) { if let view = notification.object as? NSTextField { field.typed(view.stringValue) } }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            // Half a word in Japanese or Chinese needs its Return for itself.
            guard !textView.hasMarkedText() else { return false }
            (control as? NSTextField)?.stringValue = ""
            field.entered()
            return true
        }
    }

    private final class Input: NSTextField {
        var arrived: ((NSTextField) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { arrived?(self) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let view = Input(), memory = context.coordinator
        view.arrived = { [weak memory] in memory?.arrived($0) }
        (view.isBordered, view.drawsBackground, view.focusRingType, view.font) = (false, false, .none, Self.font)
        view.cell?.usesSingleLineMode = true
        view.cell?.isScrollable = true
        view.delegate = context.coordinator
        view.setAccessibilityLabel("What to do")
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: NSTextField, context: Context) {
        let memory = context.coordinator
        memory.field = self
        if memory.clears != clears {
            memory.clears = clears
            view.stringValue = ""
        }
        guard memory.focuses != focuses else { return }
        memory.focuses = focuses
        memory.focus(view)
    }
}
