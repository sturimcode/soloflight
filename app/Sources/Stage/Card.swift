import AppKit
import SwiftUI

/// Shows a card. It never takes the keyboard, and clicks go through it until it is told to accept them.
final class CardPanel: NSPanel {
    /// Room around the card for its shadow.
    static let room: CGFloat = 30
    /// Gets every event first, and says whether it has dealt with it.
    var takes: (NSEvent) -> Bool = { _ in false }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) { if !takes(event) { super.sendEvent(event) } }

    /// Takes a click right away, because our panel never comes to the front first.
    private final class Host<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    convenience init(_ card: some View, level: NSWindow.Level) {
        self.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (self.level, collectionBehavior) = (level, Look.everywhere)
        (isOpaque, backgroundColor, hasShadow, hidesOnDeactivate, canHide, isReleasedWhenClosed, ignoresMouseEvents) = (false, .clear, false, false, false, false, true)
        let host = Host(rootView: card)
        host.sizingOptions = []
        contentView = host
    }

    func acceptClicks(_ accepts: Bool) { if ignoresMouseEvents == accepts { ignoresMouseEvents = !accepts } }
}

/// What all cards look like.
struct Card: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            // Not glass. Glass takes on the color of what is behind it, and on a white page that leaves white on white.
            // In the dark it is a little lighter than most windows, because no shadow shows there.
            .background(scheme == .dark ? Color(white: 0.165) : Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.6 : 0.13), lineWidth: contrast == .increased ? 1 : 0.5) }
            .compositingGroup()
            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
            .shadow(color: .black.opacity(0.26), radius: 13, y: 6)
    }
}
