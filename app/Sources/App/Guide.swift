import AppKit
import Eyes
import Stage
import SwiftUI

/// Keeps a card at the lower edge of System Settings for as long as somebody has to allow the app there.
@MainActor final class Guide {
    static let settings = "com.apple.systempreferences"
    private var panel: NSPanel?
    private var following: Task<Void, Never>?

    func show(_ page: Permission.Page) {
        hide()
        let host = NSHostingController(rootView: GuideCard(page: page, icon: NSApp.applicationIconImage, isLive: true))
        host.sizingOptions = []
        let size = host.sizeThatFits(in: CGSize(width: 800, height: 400)), panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow, panel.hidesOnDeactivate, panel.canHide, panel.isReleasedWhenClosed) = (false, .clear, true, false, false, false)
        (panel.level, panel.collectionBehavior, panel.contentViewController, panel.animationBehavior) = (.floating, [.canJoinAllSpaces, .fullScreenAuxiliary], host, .utilityWindow)
        panel.setContentSize(size)
        panel.setAccessibilityLabel("How to allow \(appName)")
        self.panel = panel
        // It moves with the window. Nothing tells us where that goes, so this asks, more often while there is something to follow.
        following = Task {
            while !Task.isCancelled {
                follow()
                try? await Task.sleep(for: .milliseconds(panel.isVisible ? 25 : 200))
            }
        }
    }

    func hide() {
        following?.cancel()
        panel?.close()
        (panel, following) = (nil, nil)
    }

    private func follow() {
        guard let panel, let window = Self.window(), let screen = (NSScreen.screens.max { area($0, window) < area($1, window) })?.visibleFrame else { panel?.orderOut(nil); return }
        let place = Self.place(for: panel.frame.size, at: window, on: screen)
        if panel.frame.origin != place { panel.setFrameOrigin(place) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func area(_ screen: NSScreen, _ window: CGRect) -> CGFloat { let both = screen.frame.intersection(window); return both.isNull ? 0 : both.width * both.height }

    /// Where System Settings is. Nil while it isn't open, and while the person is busy in another app.
    private static func window() -> CGRect? {
        let front = NSWorkspace.shared.frontmostApplication
        // What macOS asks in between, like for a password, comes from programs without a window of their own.
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: settings).first, front == app || front?.activationPolicy != .regular,
              let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]], let main = NSScreen.screens.first else { return nil }
        let boxes = all.compactMap { $0[kCGWindowOwnerPID] as? pid_t == app.processIdentifier && $0[kCGWindowLayer] as? Int == 0 ? $0[kCGWindowBounds].flatMap { CGRect(dictionaryRepresentation: $0 as! CFDictionary) } : nil }
        // The questions it asks are windows too, but smaller ones.
        guard let box = boxes.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }
        return CGRect(x: box.minX, y: main.frame.maxY - box.maxY, width: box.width, height: box.height)
    }

    /// Below the list and outside of the window, so that it can't cover the very thing it is about. Only when there is no room for that, it lies on the window's lower edge.
    static func place(for card: CGSize, at window: CGRect, on screen: CGRect) -> CGPoint {
        let sidebar = min(215, window.width / 3), x = window.minX + sidebar + (window.width - sidebar - card.width) / 2, below = window.minY - 10 - card.height
        return CGPoint(x: max(screen.minX + 8, min(x, screen.maxX - card.width - 8)).rounded(), y: (below >= screen.minY + 4 ? below : max(screen.minY + 8, window.minY + 14)).rounded())
    }
}

/// It says what to press, so nobody has to remember that from our own window.
struct GuideCard: View {
    let page: Permission.Page, icon: NSImage
    /// The icon can be dragged into the list. Not in a picture.
    var isLive = false

    var body: some View {
        Group { if page == .override { steps } else { one } }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 20))
            .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.10), lineWidth: 1) }
            .fixedSize()
    }

    @ViewBuilder private var picture: some View {
        if isLive, page != .override { Draggable(image: icon).frame(width: 52, height: 52) } else { Image(nsImage: icon).resizable().frame(width: 52, height: 52) }
    }

    private var one: some View {
        HStack(spacing: 14) {
            picture
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Tint.rich)
                    Text("Turn on \(appName) in this list").font(.system(size: 15, weight: .semibold))
                }
                Text("Not there yet? Drag the icon up into it.").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }

    /// Since macOS 27.3 there is no switch. The blue button on the way is the wrong one, because an app that is only allowed for some apps can't do much.
    private static let lines: [LocalizedStringKey] = [
        "Press **+** below the list, then **Soloflight**",
        "Press **Override System Protections**, not the blue button",
        "Press **OK** next to all five warnings, then **Allow**",
    ]

    private var steps: some View {
        HStack(alignment: .top, spacing: 14) {
            picture
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(Self.lines.enumerated()), id: \.offset) { number, line in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text("\(number + 1)").font(.system(size: 11.5, weight: .bold)).foregroundStyle(.white).frame(width: 19, height: 19).background(Tint.button[0], in: .circle)
                        Text(line).font(.system(size: 13.5))
                    }
                }
            }
            .padding(.top, 2)
        }
    }
}

/// The app itself, to drag into the list. It hands over where the app is, the way Finder does.
private struct Draggable: NSViewRepresentable {
    let image: NSImage

    final class Handle: NSImageView, NSDraggingSource {
        private var start: NSEvent?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { start = event }
        override func mouseUp(with event: NSEvent) { start = nil }
        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            self.start = nil
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: start, source: self)
        }
        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { [.copy, .link, .generic] }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }

    func makeNSView(context: Context) -> Handle {
        let view = Handle()
        (view.image, view.imageScaling) = (image, .scaleProportionallyUpOrDown)
        for way in [NSLayoutConstraint.Orientation.horizontal, .vertical] { view.setContentCompressionResistancePriority(.defaultLow, for: way); view.setContentHuggingPriority(.defaultLow, for: way) }
        view.setAccessibilityLabel("\(appName), to drag into the list")
        return view
    }
    func updateNSView(_ view: Handle, context: Context) {}
}
