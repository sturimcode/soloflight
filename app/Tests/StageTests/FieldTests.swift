import AppKit
import SwiftUI
import Testing
@testable import Stage

@MainActor struct FieldTests {
    /// SwiftUI may put a new view into its window only after the field has asked for the keyboard. Every letter was lost then.
    @Test func theFieldGetsTheKeyboardWhenItsWindowComesLater() async throws {
        var got: [Int] = []
        func field(_ focuses: Int) -> Field { Field(clears: 0, focuses: focuses, focused: { number, _ in got.append(number) }, typed: { _ in }, entered: {}) }
        let host = NSHostingView(rootView: field(1))
        host.frame = CGRect(x: 0, y: 0, width: 200, height: 30)
        host.layoutSubtreeIfNeeded()
        let view = try #require(Self.field(in: host))
        try await Task.sleep(for: .milliseconds(30))
        #expect(got.isEmpty)

        // It never comes on the screen.
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        for _ in 0..<100 where got.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(got == [1])
        #expect(view.currentEditor() != nil && window.firstResponder === view.currentEditor())

        // Moving to another window later isn't a new wish.
        window.makeFirstResponder(nil)
        host.removeFromSuperview()
        window.contentView = host
        try await Task.sleep(for: .milliseconds(30))
        #expect(got == [1] && view.currentEditor() == nil)

        host.rootView = field(2)
        for _ in 0..<100 where got.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(got == [1, 2])
    }

    private static func field(in view: NSView) -> NSTextField? { view as? NSTextField ?? view.subviews.lazy.compactMap(field).first }
}
