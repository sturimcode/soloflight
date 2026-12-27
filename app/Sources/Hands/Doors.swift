import AppKit
import ApplicationServices
import Core
import Eyes

/// Going to where something is when it isn't in front: another window or tab, a search in their files, or a website.
extension Hands {
    func go(through door: Door, from front: pid_t) throws {
        switch door {
        case .window(let wanted): try go(to: wanted)
        case .files(let words):
            guard NSWorkspace.shared.showSearchResults(forQueryString: words) else { throw gaveUp() }
            guard try wait(3, until: { NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" }) else { throw gaveUp() }
        case .web(let words): try look(up: words, from: front)
        }
    }

    private func go(to wanted: Open) throws {
        // "(3) Inbox" may be "(4) Inbox" by now. And a browser puts its own name behind the title of the page.
        let places = Eyes.places(in: wanted.app).filter { !$0.open.title.isEmpty }, known = places.filter { wanted.title.hasPrefix($0.open.title) }
        let there = places.first { $0.open.title == wanted.title } ?? places.first { Names.areSame($0.open.title, wanted.title) } ?? known.max { $0.open.title.count < $1.open.title.count }
        guard let place = there, let app = place.app else { throw Changed() }
        if let tab = place.tab, try !pressed(tab) { throw gaveUp() }
        try input.go()
        if AX.one(place.window, kAXMinimizedAttribute) as? Bool == true { _ = AX.set(place.window, kAXMinimizedAttribute, kCFBooleanFalse) }
        _ = AX.act(place.window, kAXRaiseAction)
        try bring(app)
    }

    /// Brings a running app to the front with the windows it has.
    func bring(_ app: NSRunningApplication) throws {
        let isFront = { NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier }
        if isFront() { return }
        _ = AX.set(AXUIElementCreateApplication(app.processIdentifier), kAXFrontmostAttribute, kCFBooleanTrue)
        if try !wait(0.5, until: isFront), let url = app.bundleURL { try open(url) }
    }

    /// Types their words into the address bar and presses Return, in a tab of its own, the way they would do it. So it is their browser that goes there, with the
    /// search they have chosen, and it knows the sites they have been to.
    private func look(up words: String, from front: pid_t) throws {
        guard let tab = Keyboard.combo(for: "new tab"), let bar = Keyboard.combo(for: "address"), let enter = Keyboard.combo(for: "return") else { throw Trouble.unknownKey }
        let (app, isNew) = try browser(from: front), isReady = { self.address(in: app).map { (AX.one($0, kAXValueAttribute) as? String ?? "").isEmpty } ?? false }
        // One that has just started mostly shows an empty tab already, once it is ready. And somebody may have opened a new tab for this.
        if try isNew ? !wait(3, until: isReady) : !isReady() {
            try ready(app)
            try input.press(tab)
        }
        if try !wait(1, until: isReady) {
            // The page of the new tab has taken the keyboard, or the bar shows an address.
            try ready(app)
            try input.press(bar)
            guard try wait(0.5, until: { self.address(in: app) != nil }) else { throw gaveUp() }
        }
        guard let field = address(in: app) else { throw gaveUp() }
        try ready(app)
        try type(words, in: app, field, replaces: true)
        try keepOnly(words, in: field, of: app)
        // Once the browser goes there, the page has the keyboard. A list that opens below the bar can swallow the first Return.
        let hasLeft = { self.address(in: app) == nil }, focus = { AX.focused(in: AXUIElementCreateApplication(app)) }, typed = focus()
        for time in 0..<3 {
            try ready(app)
            // Somebody may have clicked into a page while this waited for them, and Return can send or accept something there.
            if let now = focus(), !(typed.map { CFEqual($0, now) } ?? false), AX.isInPage(now) {
                if time > 0 { return }
                throw Changed()
            }
            try input.press(enter)
            if try wait(0.7, until: hasLeft) { return }
        }
    }

    /// Browsers go on with what is typed. When that is the address of a site they have been to, it is just what the name of a site is for. But with more words
    /// it would be another question.
    private func keepOnly(_ words: String, in field: AXUIElement, of app: pid_t) throws {
        guard let key = Keyboard.combo(for: "delete ahead") else { return }
        let hasMore = { () -> Bool in
            let all = AX.one(field, kAXValueAttribute) as? String ?? "", added = AX.one(field, kAXSelectedTextAttribute) as? String ?? ""
            return !added.isEmpty && all.count > words.count && !Self.isAddress(all)
        }
        for _ in 0..<3 {
            guard try wait(0.1, until: hasMore) else { return }
            try ready(app)
            try input.press(key)
            _ = try wait(0.3, until: { !hasMore() })
        }
    }
    static func isAddress(_ text: String) -> Bool { !text.contains(" ") && text.contains(".") }

    /// The browser they are in, or else the one that opens their links, brought to the front. `isNew` when it had to be started.
    private func browser(from front: pid_t) throws -> (app: pid_t, isNew: Bool) {
        let link = URL(string: "https://example.com")!, name = { (url: URL) in Bundle(url: url)?.bundleIdentifier }, all = Set(NSWorkspace.shared.urlsForApplications(toOpen: link).compactMap(name))
        let isBrowser = { (app: NSRunningApplication) in app.bundleIdentifier.map(all.contains) ?? false }
        if NSRunningApplication(processIdentifier: front).map(isBrowser) ?? false { return (front, false) }
        if let apps = Eyes.onlyApps {
            guard let app = NSWorkspace.shared.runningApplications.first(where: { apps.contains($0.processIdentifier) && isBrowser($0) }) else { throw Trouble.notFound }
            try bring(app)
            return (app.processIdentifier, false)
        }
        guard let url = NSWorkspace.shared.urlForApplication(toOpen: link), let id = name(url) else { throw Trouble.notFound }
        let isNew = NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        try open(url)
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == id else { throw Changed() }
        return (app.processIdentifier, isNew)
    }

    /// The field for addresses, when it has the keyboard. The big field in the middle of an empty tab belongs to the page.
    private func address(in app: pid_t) -> AXUIElement? {
        guard let field = AX.focused(in: AXUIElementCreateApplication(app)), Node(field)?.isField == true else { return nil }
        return AX.isInPage(field) ? nil : field
    }
}
