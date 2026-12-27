/// Tells whether the page in a window is still on its way.
///
/// A browser takes the old page away before it has anything of the new one. With a slow connection that takes seconds, and until then there is nothing in the window but
/// its own buttons. "Search for sea shanties" would then end up in the search for open tabs. Once there is something, the page says itself whether it is complete.
public struct Loading: Sendable {
    /// Something in the window that isn't part of the page.
    private struct Own: Hashable { var kind: Control.Kind, name: String }
    private enum State { case there, empty, incomplete }
    /// The page that was last in this window, and what stood beside it.
    private var window = 0, page = "", own: Set<Own> = []
    private var state = State.there, since = 0.0

    /// What shows first is mostly all that can be used. The pictures take longer, and some pages never say that they are complete.
    static let most = 3.0
    /// For so long a window can stay empty with a slow connection.
    static let mostEmpty = 10.0

    public init() {}

    /// Looks at one more reading. `isIncomplete` is what the page says about itself. `time` is in seconds, counted from anywhere.
    public mutating func follow(_ screen: Screen, isIncomplete: Bool, at time: Double) {
        // A box lies on top of the page, and behind it everything is still where it was.
        guard screen.windowID != 0, !screen.isCovered else { return }
        if screen.windowID != window { (window, page, own, state) = (screen.windowID, "", [], .there) }
        let new = Self.page(on: screen), own = Set(screen.controls.lazy.filter { !$0.isWeb && $0.part == .content }.map { Own(kind: $0.kind, name: $0.name) })
        // When the app has put something of its own where the page was, nothing is missing.
        let next = new != nil ? isIncomplete ? State.incomplete : .there : !page.isEmpty && own.isSubset(of: self.own) ? .empty : .there
        // The next page gets as much time as the one before.
        if next != state || new != nil && new != page { since = time }
        if next != .empty { (page, self.own) = (new ?? "", own) }
        state = next
    }

    /// Whether more of it may come in a moment.
    public func isOn(at time: Double) -> Bool {
        switch state {
        case .there: false
        case .empty: time - since < Self.mostEmpty
        case .incomplete: time - since < Self.most
        }
    }

    /// Whether what a step has led to is there. A page has its address before anything stands on it, and before that there may be no page at all.
    public static func isThere(_ screen: Screen, for wait: Wait) -> Bool {
        let isPage = screen.address.hasPrefix("http") || screen.isLoading
        return screen.windowID != 0 && (isPage ? screen.controls.contains(where: \.isWeb) : !wait.forAPage)
    }

    /// Whether nothing but the page from before is there. Until a slow site answers, the old page stays where it is.
    public static func isSamePage(_ screen: Screen, as before: Screen) -> Bool { page(on: screen).map { $0 == page(on: before) } ?? false }

    /// Its address, up to the place in it. A mail and a frame with nothing in it have none that leads anywhere.
    private static func page(on screen: Screen) -> String? {
        let address = String(screen.address.prefix { $0 != "#" })
        return address.hasPrefix("http") || address.contains("://") && screen.controls.contains { Aside.isAddressBar($0, on: screen) } ? address : nil
    }
}
