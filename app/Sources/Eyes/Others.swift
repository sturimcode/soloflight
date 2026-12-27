import AppKit
import ApplicationServices
import Core
import CoreServices
import Synchronization

/// The other windows on the screen, and the tabs in them.
extension Eyes {
    /// For trying it out on a Mac that somebody uses: only these running apps count, and the browser among them is the one to go to the web with.
    package static let onlyApps: Set<pid_t>? = ProcessInfo.processInfo.environment["SOLOFLIGHT_APPS"].map { Set($0.split(separator: ",").compactMap { pid_t($0) }) }

    package struct Place { package let open: Open, window: AXUIElement, tab: AXUIElement?; package var app: NSRunningApplication? }

    /// Everything that is open besides what they are looking at. It is never written down.
    public func others() -> Open.List {
        let front = latest, list = Self.search()
        var seen = Set<Open>()
        let open = list.found.map(\.open).filter { place in !(front.map(place.isInFront) ?? false) && seen.insert(place).inserted }
        return (open, list.isPartial)
    }

    package static func windows() -> [(open: Open, isTab: Bool)] { search().found }

    /// Only names come back from the other threads. The windows themselves stay on the thread that asked for them.
    private static func search() -> (found: [(open: Open, isTab: Bool)], isPartial: Bool) {
        if let replay = AX.replay {
            // A recording answers only on the thread reading it.
            return (places(in: replay.element(0), called: replay.recording.app).map { ($0.open, $0.tab != nil) }, false)
        }
        let end = DispatchTime.now() + .seconds(1), running = apps
        return together(running.count, until: end) { i, offer in
            let app = running[i]
            places(in: AXUIElementCreateApplication(app.processIdentifier), called: app.name) { start, found in
                offer(start, found.map { ($0.open, $0.tab != nil) })
            }
        }
    }

    /// What a file or a folder of theirs with these words in its name is called. The Mac keeps a list of all names, so this takes a moment at most. Of a few, the one
    /// with the shortest name says the least besides these words. Nil means that it can't say.
    public func files(named words: String) -> [String]? {
        let name = String(words.map { $0.isLetter || $0.isNumber || $0 == " " ? $0 : "*" })
        guard let query = MDQueryCreate(nil, "kMDItemDisplayName == \"\(name)*\"cdw" as CFString, nil, nil) else { return nil }
        MDQuerySetSearchScope(query, [kMDQueryScopeHome] as CFArray, 0)
        MDQuerySetMaxCount(query, 20)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return nil }
        let names = (0..<MDQueryGetResultCount(query)).compactMap { MDQueryGetResultAtIndex(query, $0) }.map { MDItemCopyAttribute(unsafeBitCast($0, to: MDItem.self), kMDItemDisplayName) as? String ?? words }
        return names.min { ($0.count, $0) < ($1.count, $1) }.map { [$0] } ?? []
    }

    /// Whether a word is in the dictionary of their language, or in the English one. What isn't is somebody's name, or that of a site.
    public func isWord(_ word: String) -> Bool { Self.isInDictionary(word) }

    package static func isInDictionary(_ word: String) -> Bool {
        dictionary.withLock { known in
            if let known = known[word] { return known }
            let start = ContinuousClock.now, checker = NSSpellChecker.shared, all = checker.availableLanguages
            // For some languages the Mac has no dictionary. Then nobody can tell.
            let own = Locale.preferredLanguages.first.map { code in all.first { $0 == code.replacing("-", with: "_") } ?? all.first { $0 == code.prefix(2) } } ?? nil
            let isKnown = own == nil || Set([own, "en"].compactMap(\.self)).contains { language in
                [word.lowercased(), language.hasPrefix("en") ? nil : word].compactMap(\.self).contains {
                    checker.checkSpelling(of: $0, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
                }
            }
            // The program behind it ends when nobody has asked for a while, and it doesn't always come back in time. Then every word is said to be right.
            if .now - start < .milliseconds(300) { known[word] = isKnown }
            return isKnown
        }
    }

    /// Starts that program, so that it is there by the time somebody says a name.
    static func wakeDictionary() { DispatchQueue.global(qos: .utility).async { _ = NSSpellChecker.shared.checkSpelling(of: "harbor", startingAt: 0) } }
    private static let dictionary = Mutex<[String: Bool]>([:])

    /// One slow app mustn't keep the others from answering. Keep the order of the apps, however they answered.
    static func together<T: Sendable>(_ count: Int, until end: DispatchTime, _ read: @escaping @Sendable (Int, (Int, [T]) -> Void) -> Void) -> (found: [T], isPartial: Bool) {
        let replies = Mutex([Int: [T]]()), group = DispatchGroup(), search = AX.Search(until: end)
        for i in 0..<count {
            DispatchQueue.global(qos: .userInitiated).async(group: group) {
                guard .now() < end else { return }
                AX.$search.withValue(search) {
                    read(i) { start, found in
                        replies.withLock { if .now() < end { $0[i, default: []].replaceSubrange(start..., with: found) } }
                    }
                }
            }
        }
        let late = group.wait(timeout: end) == .timedOut || .now() >= end
        return (replies.withLock { answers in (0..<count).flatMap { answers[$0] ?? [] } }, late || search.missed.withLock(\.self))
    }

    private static var apps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && onlyApps?.contains($0.processIdentifier) ?? true }
    }

    /// The hands only need to ask the app they are going to, and use its elements on their own thread.
    package static func places(in named: String) -> [Place] {
        apps.filter { named == $0.name }.flatMap { app -> [Place] in
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.15)
            return places(in: element, called: app.name).map { Place(open: $0.open, window: $0.window, tab: $0.tab, app: app) }
        }
    }

    @discardableResult static func places(in app: AXUIElement, called name: String, _ offer: (Int, [Place]) -> Void = { _, _ in }) -> [Place] {
        var found: [Place] = []
        func add(_ places: [Place], from start: Int) {
            found.replaceSubrange(start..., with: places)
            offer(start, places)
        }
        for window in AX.elements(AX.one(app, kAXWindowsAttribute)).prefix(40) {
            if let search = AX.search, .now() >= search.end { break }
            let known = AX.many(window, [kAXRoleAttribute, kAXTitleAttribute]).values
            guard known.count == 2, known[0] as? String == kAXWindowRole else { continue }
            // Looking for tabs can take the rest of the time.
            let start = found.count
            if let title = AX.line(known[1]) { add([Place(open: Open(app: name, title: title), window: window, tab: nil)], from: start) }
            // The window has the same name as the tab in front, so one tab says nothing new.
            var first: Place?
            tabs(in: window) { tab in
                guard let title = tab.name else { return }
                let place = Place(open: Open(app: name, title: title), window: window, tab: tab.element)
                if found.count > start + 1 { add([place], from: found.count) }
                else if let first { add([first, place], from: start) }
                else { first = place }
            }
        }
        return found
    }

    /// They are never far inside, and never in a page. Some web pages have tabs of their own.
    private static func tabs(in window: AXUIElement, _ add: (Node) -> Void) {
        var next = [window], seen = 0
        while !next.isEmpty, seen < 80 {
            var inside: [AXUIElement] = []
            for element in next.prefix(80 - seen) {
                seen += 1
                guard let node = Node(element) else { continue }
                if node.role == "AXTabGroup" {
                    var found = false
                    for child in node.children {
                        guard let tab = Node(child), tab.kind(in: node.role) == .tab else { continue }
                        found = true
                        add(tab)
                    }
                    if found { return }
                }
                if !["AXWebArea", "AXTable", "AXOutline", "AXList", "AXTextArea", "AXBrowser"].contains(node.role) { inside += node.children }
            }
            next = inside
        }
    }

    /// What is open in a recorded app.
    static func others(in replay: Replay) -> [Open] {
        Loop.once {
            AX.replay = replay
            defer { AX.replay = nil }
            return windows().map(\.open)
        }
    }
}

package extension NSRunningApplication {
    /// The name of its file, like in the list of what is installed. "Visual Studio Code" calls itself "Code", and then nobody would know that it is the same app.
    var name: String { Self.name(of: bundleURL, own: localizedName ?? "") }

    static func name(of file: URL?, own: String) -> String {
        guard let file, file.pathExtension == "app" else { return own }
        // An app made for the iPhone sits in a wrapper, and that has the name.
        let folder = file.deletingLastPathComponent()
        let app = folder.lastPathComponent == "Wrapper" ? folder.deletingLastPathComponent() : file
        return app.deletingPathExtension().lastPathComponent
    }
}
