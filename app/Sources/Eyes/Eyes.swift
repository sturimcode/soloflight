import AppKit
import ApplicationServices
import Core

/// Reads the controls of the window in front, and reads again when something changes.
public final class Eyes: @unchecked Sendable {
    /// What a text field is called when it has the keyboard but no name of its own.
    package static let namelessField = "Text field", namelessPassword = "Password", namelessText = "Document"
    /// The field in which the name of something in a list is changed.
    package static let nameInList = "Name"
    private static let signals = [kAXFocusedWindowChangedNotification, kAXFocusedUIElementChangedNotification, kAXWindowCreatedNotification, kAXSheetCreatedNotification,
                                  kAXUIElementDestroyedNotification, kAXLayoutChangedNotification, "AXLoadComplete", kAXMenuOpenedNotification, kAXMenuClosedNotification,
                                  kAXValueChangedNotification, kAXSelectedRowsChangedNotification, kAXSelectedChildrenChangedNotification, kAXTitleChangedNotification]

    private let loop = Loop()

    // Shared with other threads, behind the lock.
    private let lock = NSLock()
    private var one: pid_t?
    private var elements: [Int: AXUIElement] = [:]
    private var area: (AXUIElement, CGRect, Bool)?
    private var menus: [AXUIElement] = []
    private var isLoading = false, isStarting = false, newest: Screen?
    /// The number of the command that stops what the app in front is waiting for. It can only be used while there is something to wait for.
    private var stop: Int?
    /// The texts in the window, each with the elements it is made of, and what had the keyboard at the last reading.
    private var texts: [[AXUIElement]] = [], focused: AXUIElement?

    // Everything below is only touched on the loop's thread.
    private struct Seen { let id: Int; var reading: Int }
    private struct Followed {
        let pid: pid_t, element: AXUIElement, running: NSRunningApplication?, isShell: Bool, since = ContinuousClock.now
        var observer: AXObserver?, link: Unmanaged<Link>?, signals = Eyes.signals
        var app: String { running?.name ?? "" }
        var bundle: String { running?.bundleIdentifier ?? "" }
        /// It was opened a moment ago, so its window may still be on its way.
        var isYoung: Bool { running?.launchDate.map { -$0.timeIntervalSinceNow < 20 } ?? false }
    }
    private final class Link { weak var eyes: Eyes?; init(_ eyes: Eyes) { self.eyes = eyes } }
    private var followed: Followed?
    /// An app in front that hasn't answered a single question yet, and since when that is so.
    private var silent: (pid: pid_t, since: ContinuousClock.Instant)?
    private var ids: [Key: Seen] = [:]
    private var lastID = 0, readings = 0
    private var last: Screen? { didSet { lock.withLock { newest = last } } }
    private var changed: (@Sendable (Screen) -> Void)?
    private var token: NSObjectProtocol?
    private var isDue = false, isStopped = false, took = 0.0, watches = 0
    private var switchedOn: [pid_t: AXUIElement] = [:]
    /// The commands of an app and its Undo. An entry is another element as soon as something comes in above it, so a command keeps its number by its name.
    private struct Bar { let began = ContinuousClock.now; var commands: [Control] = [], ids: [String: Int] = [:], items: [Int: AXUIElement] = [:], undo: AXUIElement?, stop: Int? }
    private var bars: [pid_t: Bar] = [:], barBeingRead: pid_t?
    /// How many times menus have been read, how long the last time took, and whether something has changed since that began.
    private var barReadings = 0, barTook = 0.0, isBarOld = false, barCalls = 0
    /// When something in the window was last different, and how long it can take an app to bring its menus up to date.
    private var windowChanged = ContinuousClock.now
    private static let menusTake = 0.9
    /// What is scrolled out of sight, and the window it was found in.
    private struct Far { var window: Screen, controls: [Control], keys: [Key] }
    private var far: Far?, isLookingFar = false, calls = 0
    /// Since when there is another window, or something else in it.
    private var windowSince = ContinuousClock.now
    /// Where the back buttons lead.
    private var trail = Trail()
    /// Whether the page in front is all there.
    private var loading = Loading()
    private let start = ContinuousClock.now
    private let farLoop = Loop("Eyes.far")

    public init(pid: pid_t? = nil) {
        one = pid
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)  // The most we wait for an answer, from any app.
    }

    /// The one app to read, or nil to follow whatever is in front. Every app may read its own windows, also before macOS has allowed anything else. Only changed while nobody is watching.
    public var only: pid_t? {
        get { lock.withLock { one } }
        set { lock.withLock { one = newValue } }
    }

    // MARK: asking

    public func watch(_ changed: @escaping @Sendable (Screen) -> Void) {
        loop.run { [weak self] in
            guard let self else { return }
            self.changed = changed
            isStopped = false
            windowSince = .now
            watches += 1
            if only == nil, token == nil {
                token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { [weak self] _ in
                    guard let self else { return }
                    loop.run { [weak self] in self?.readSoon(after: 0.02) }
                }
            }
            Self.wakeDictionary()
            let version = last?.version
            let screen = read()
            if screen.version == version || version == nil { changed(screen) }  // A newer version has been delivered by the reading itself.
            lookFarSoon()
            tick(watches)
        }
    }

    /// The next request can't begin before this returns, and a reading that is on its way can take two seconds. So only wait for the end when the program ends too.
    public func stop(waits: Bool = true) {
        let done = DispatchSemaphore(value: 0)
        loop.run { [self] in
            changed = nil
            isStopped = true
            watches += 1
            if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
            token = nil
            (barReadings, barBeingRead) = (barReadings + 1, nil)  // Nobody needs the rest of the menus any more.
            unfollow()
            for app in switchedOn.values { _ = AX.set(app, "AXManualAccessibility", kCFBooleanFalse) }
            (switchedOn, far, trail, loading) = ([:], nil, Trail(), Loading())
            done.signal()
        }
        // Long enough to put settings back, but a frozen app can't hold us up.
        if waits { _ = done.wait(timeout: .now() + 2) }
    }

    public func look() async -> Screen {
        await withCheckedContinuation { answer in loop.run { [self] in answer.resume(returning: read()) } }
    }

    /// The last reading, without looking again. Safe to call from any thread.
    public var latest: Screen? { lock.withLock { newest } }

    /// Looks until a step has shown what it did: something is different from `before`, and then nothing more changes for a moment.
    /// Many steps show nothing at all. So it says after a moment how things look, and the next step can be thought about in the time that is left.
    public func settle(_ wait: Wait, since before: Screen, meanwhile: @Sendable (Screen) -> Void = { _ in }) async -> Screen {
        let began = ContinuousClock.now
        var start = began, now = await look(), calm = start, hasChanged = Self.differs(before, now, onlyNew: wait.forSomethingNew), hasTold = false, end = wait.seconds + 1.5
        while ContinuousClock.now - start < .seconds(end) {
            guard (try? await Task.sleep(for: .milliseconds(60))) != nil else { return now }
            let next = await look(), time = ContinuousClock.now
            // An app that is still starting has nothing to show, so its time only begins when it is ready.
            if time - began < .seconds(20), lock.withLock({ isStarting }) { start = time }
            if Self.differs(now, next, onlyNew: true) { calm = time }
            hasChanged = hasChanged || Self.differs(before, next, onlyNew: wait.forSomethingNew)
            now = next
            // A page that is still loading often stops for a moment before it goes on, and a new app may have no window yet.
            let isThere = Loading.isThere(now, for: wait), isEarly = !isThere || lock.withLock { isLoading }
            guard time - calm >= .milliseconds(isEarly ? 300 : 50) else { continue }
            if hasChanged && isThere || time - start > .seconds(wait.seconds) {
                // Until a slow site answers, the old page or an empty tab stays where it is. Whatever changes there isn't what the step has led to.
                let isOld = !isThere || !wait.forAPage && Loading.isSamePage(now, as: before)
                guard isOld, time - start < .seconds(wait.atMost), let stop = lock.withLock({ stop }), canUse(stop) == true else { break }
                // Nobody knows what the browser is waiting for when the old page wasn't complete yet. Then what has come may well be all.
                if hasChanged, isThere, before.commands.contains(where: { $0.id == stop && $0.isEnabled }) { break }
                end = (time - start) / .seconds(1) + 1.5
            }
            if !hasTold, time - start > .milliseconds(200) {
                hasTold = true
                meanwhile(now)
            }
        }
        return await withCommands(now)
    }

    /// There is only a "Close Tab" once there are two, so the menus are read again after every step. That mostly takes less than a tenth of a second. A slow app
    /// gets the rest of the time it needs when nobody waits any more.
    private func withCommands(_ screen: Screen) async -> Screen {
        await withCheckedContinuation { answer in
            loop.run { [self] in
                if let pid = followed?.pid { readCommands(of: pid, within: .milliseconds(200), anew: true) }
                answer.resume(returning: last ?? screen)
            }
        }
    }

    /// Whether something is different. With `onlyNew` it only counts when something has come, gone or changed its name.
    private static func differs(_ a: Screen, _ b: Screen, onlyNew: Bool) -> Bool {
        if a.windowID != b.windowID || a.bundle != b.bundle || a.window != b.window || a.dialog != b.dialog { return true }
        // What the app's Undo is for now is no sign, because that can come a second late, when it is about the step before.
        return onlyNew ? a.version != b.version : !a.showsTheSame(as: b)
    }

    /// Whether a command can be used at this very moment. Nil when the app doesn't say. Safe to call from any thread.
    public func canUse(_ id: Int) -> Bool? { element(id).flatMap { AX.one($0, kAXEnabledAttribute) as? Bool } }

    /// One reading with everything that is scrolled out of sight, with numbers of its own.
    package func lookFurther() -> Screen {
        guard let pid = only ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return Screen(version: 0) }
        return Self.lookFurther(at: AXUIElementCreateApplication(pid)).screen
    }

    private struct Further: @unchecked Sendable { var screen = Screen(version: 0), keys: [Int: Key] = [:], isStuck = false }

    private static func lookFurther(at app: AXUIElement) -> Further {
        var found = Further(), numbers: [Key: Int] = [:]
        let number = { (element: AXUIElement) in
            let key = Key(element: element), new = numbers[key] ?? numbers.count + 1
            numbers[key] = new
            return new
        }
        found.isStuck = look(at: app, further: true, into: &found.screen, window: number, control: number).stuck || AX.isSilent(app)
        for (key, number) in numbers { found.keys[number] = key }
        return found
    }

    public func element(_ id: Int) -> AXUIElement? { lock.withLock { elements[id] } }

    /// Whether something still is what it was when it was read. Asks the app, so don't call it on the main thread.
    public func isStill(_ control: Control) -> Bool {
        guard let element = element(control.id), let node = Node(element) else { return false }
        return Names.areSame(node.name ?? (control.own == nil ? node.words : nil) ?? "", control.own ?? control.name)
    }

    /// Hands calls this when a command isn't called what it was a moment ago.
    package func rereadCommands() {
        loop.run { [self] in if let pid = followed?.pid { readCommands(of: pid, anew: true) } }
    }

    /// The elements the same text is made of. Mostly it is just this one.
    package func parts(of text: AXUIElement) -> [AXUIElement] { lock.withLock { texts.first { $0.contains { CFEqual($0, text) } } } ?? [text] }

    /// What can have the keyboard when it is in this field. A box for a font or a size can have the text that is typed into inside it.
    package func holders(of field: AXUIElement) -> [AXUIElement] { parts(of: field) + AX.elements(AX.one(field, kAXChildrenAttribute)).prefix(3) }

    /// What has the keyboard at this moment. `field` is the one that should have it, for apps that don't answer.
    package func focus(of app: pid_t, or field: AXUIElement? = nil) -> AXUIElement? {
        if let answer = AX.focused(in: AXUIElementCreateApplication(app)) { return answer }
        let known = [field, lock.withLock { focused }].compactMap(\.self)
        return known.flatMap(holders).first { AX.one($0, kAXFocusedAttribute) as? Bool == true }
    }

    package var scrollArea: (element: AXUIElement, frame: CGRect, isWeb: Bool)? { lock.withLock { area } }
    package var openMenus: [AXUIElement] { lock.withLock { menus } }

    // MARK: reading

    private func read() -> Screen {
        let began = ContinuousClock.now
        guard let pid = only ?? NSWorkspace.shared.frontmostApplication?.processIdentifier else { return keep(Screen(version: 0)) }
        // A frozen app costs a second for every question, so ask one and leave it at that. The last good reading still stands.
        guard AX.answers(AXUIElementCreateApplication(pid)) else {
            took = 0.25  // How long it says nothing has nothing to do with how long a reading takes, and somebody waits for it to go on.
            let app = NSRunningApplication(processIdentifier: pid), bundle = app?.bundleIdentifier ?? ""
            if let last, last.bundle == bundle, followed?.pid == pid { return keep(last) }
            if silent?.pid != pid { silent = (pid, .now) }
            lock.withLock { isStarting = app?.isFinishedLaunching == false }
            return keep(Screen(version: 0, app: app?.name ?? "", bundle: bundle))
        }
        silent = nil
        // Somebody may still ask for one last look after everything was put back.
        if followed?.pid != pid, !isStopped { follow(pid) }
        guard let app = followed else { return keep(Screen(version: 0)) }
        readings += 1
        var screen = Screen(version: 0, app: app.app, bundle: app.bundle, commands: bars[pid]?.commands ?? [])
        screen.isShell = app.isShell
        let reader = Self.look(at: app.element, menus: openMenus, further: false, into: &screen, window: { [self] in id(for: $0, forGood: true) }) { [self] in id(for: $0) }
        // An app can freeze between two questions. Half a reading would look as if most controls had gone.
        let isStuck = reader.stuck || AX.isSilent(app.element)
        took = isStuck ? 0.25 : (ContinuousClock.now - began) / .seconds(1)
        if isStuck, let last, last.bundle == app.bundle { return keep(last) }
        lock.withLock {
            (area, isLoading, texts, focused) = (reader.scroll.map { ($0.element, $0.frame, $0.isWeb) }, reader.isLoading, reader.texts.map(\.parts), reader.focus)
            isStarting = app.isYoung && app.running?.isFinishedLaunching == false
            stop = bars[pid]?.stop
        }
        if let undo = bars[pid]?.undo, case let values = AX.many(undo, [kAXTitleAttribute, kAXEnabledAttribute]).values, values.count == 2, values[1] as? Bool == true { screen.undo = AX.line(values[0]) }
        addFar(to: &screen)
        if !isStuck { forget() }
        let time = (ContinuousClock.now - start) / .seconds(1)
        if !reader.isLoading { trail.follow(screen, at: time) }
        trail.mark(&screen)
        loading.follow(screen, isIncomplete: reader.isIncomplete, at: time)
        return keep(screen)
    }

    /// Reads the window in front, and the one behind it. The same for a running app and for a recording.
    private static func look(at app: AXUIElement, menus: [AXUIElement] = [], further: Bool, into screen: inout Screen, window number: (AXUIElement) -> Int, control: @escaping (AXUIElement) -> Int) -> Reader {
        var reader = Node.$known.withValue(Node.Known()) { lookOnce(at: app, menus: menus, further: further, into: &screen, window: number, control: control) }
        // A page in Safari can freeze while the app goes on. Two questions take all the time there is, and then nothing more is asked.
        reader.stuck = reader.stuck || AX.isAnySilent
        return reader
    }

    private static func lookOnce(at app: AXUIElement, menus: [AXUIElement], further: Bool, into screen: inout Screen, window number: (AXUIElement) -> Int, control: @escaping (AXUIElement) -> Int) -> Reader {
        let focus = AX.focused(in: app)
        var reader = Reader(focus: focus, further: further, number: control)
        for menu in menus { reader.read(menu: menu) }
        let front = AX.window(of: app)
        if let front {
            (screen.windowID, screen.window) = (number(front), AX.line(AX.one(front, kAXTitleAttribute)) ?? "")
            reader.read(window: front)
        }
        (screen.controls, screen.dialog, screen.mainButton, screen.texts, screen.address) = (reader.controls, reader.dialog, reader.mainButton, reader.shown.finalize(), reader.address)
        // A sheet or a dialog can keep the window behind it out of reach. That one still says what somebody may be talking about.
        // Everything else in front leaves the window usable, like a small panel or the question of a web page about notifications.
        guard !reader.stuck else { return reader }
        if let front, let main = AX.element(AX.one(app, kAXMainWindowAttribute)), !CFEqual(front, main) {
            var other = Reader(focus: nil, isFront: false, further: further, number: control)
            other.read(window: main)
            reader.stuck = other.stuck
            let known = Set(screen.controls.map(\.id)), rest = other.controls.filter { !known.contains($0.id) }
            let blocks = AX.one(front, kAXRoleAttribute) as? String == "AXSheet" || AX.one(front, kAXModalAttribute) as? Bool == true
            if blocks { screen.behind = rest } else {
                screen.controls += rest
                (screen.dialog, screen.window) = (screen.dialog.isEmpty ? screen.window : screen.dialog, AX.line(AX.one(main, kAXTitleAttribute)) ?? "")
            }
        }
        // Finder keeps the field for a new name apart from its windows. What has the keyboard must be on the list, wherever it is.
        reader.findKeyboard()
        guard let focus = reader.focus else { return reader }
        let isIn = { (text: Reader.Text) in text.parts.contains { CFEqual($0, focus) } }
        if !reader.texts.contains(where: isIn), case let id = control(focus), !(screen.controls + screen.behind).contains(where: { $0.id == id }), let field = reader.field(focus, over: &screen.controls) { screen.controls.append(field) }
        let text = reader.texts.first(where: isIn), id = text?.id ?? control(focus)
        screen.isFocusElsewhere = !screen.controls.contains { $0.id == id }
        if let owner = screen.controls.first(where: { $0.id == id }) {
            screen.focus = id
            let parts = owner.isText ? text?.parts ?? [focus] : [focus]
            func all(_ attribute: String) -> [String] { parts.compactMap { AX.one($0, attribute) as? String } }
            if !owner.isSecret, case let selected = all(kAXSelectedTextAttribute), !selected.isEmpty { screen.selected = selected.filter { !$0.isEmpty }.joined(separator: "\n") }
            if owner.isText, case let texts = all(kAXValueAttribute), !texts.isEmpty {
                screen.text = texts.joined(separator: "\n")
                screen.isTextPartial = parts.count > 1
                if texts.count == parts.count { screen.cursor = Reader.cursor(in: texts, parts.map(AX.cursor)) }
            }
        }
        return reader
    }

    /// Remembers the reading, gives it its version, and tells the watcher when it differs from the one before.
    private func keep(_ screen: Screen) -> Screen {
        var screen = screen
        screen.isLoading = screen.windowID != 0 && loading.isOn(at: (.now - start) / .seconds(1))
        guard var before = last else {
            screen.version = 1
            screen.isPartial = isPartial(screen)
            windowChanged = .now
            last = screen
            lookFarSoon()
            return screen
        }
        if screen.windowID != before.windowID || screen.bundle != before.bundle { windowSince = .now }
        screen.isPartial = isPartial(screen)
        // Only what can be seen counts for the version. The rest is found a little later, when nothing has really changed.
        let old = before.controls.filter(\.isSeen), new = screen.controls.filter(\.isSeen), known = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let isNew = screen.windowID != before.windowID || screen.bundle != before.bundle || new.count != old.count || !new.allSatisfy { control in known[control.id].map(control.isSame) ?? false }
        screen.version = before.version + (isNew ? 1 : 0)
        let needsCommands = isNew || screen.dialog != before.dialog || screen.selection.map(\.id) != before.selection.map(\.id)
        if needsCommands { windowChanged = .now }
        screen.hasFreshCommands = followed.flatMap { bars[$0.pid] }.map { $0.began - windowChanged > .seconds(Self.menusTake) } ?? false
        last = screen
        if isNew { lookFarSoon() }
        if needsCommands { readCommandsSoon() }
        before.texts = screen.texts  // Nobody has to hear about those alone.
        if before != screen { changed?(screen) }
        return screen
    }

    /// Whether more may turn up in a moment. Never for long, because some apps have no window or no menus, and some just don't answer.
    private func isPartial(_ screen: Screen) -> Bool {
        guard changed != nil else { return false }
        if screen.isLoading { return true }
        let now = ContinuousClock.now
        // An app that has never answered isn't an empty one.
        if let silent { return now - silent.since < .seconds(10) }
        guard let app = followed else { return false }
        let time = now - app.since
        if screen.windowID == 0, app.isYoung, time < .seconds(10) { return true }
        if bars[app.pid] == nil, time < .seconds(barBeingRead == app.pid ? 10 : 2) { return true }
        return screen.windowID != 0 && far == nil && now - windowSince < .seconds(3)
    }

    private func id(for element: AXUIElement, forGood: Bool = false) -> Int {
        let key = Key(element: element), reading = forGood ? .max : readings
        if let seen = ids[key] {
            ids[key]?.reading = max(seen.reading, reading)
            return seen.id
        }
        lastID += 1
        ids[key] = Seen(id: lastID, reading: reading)
        lock.withLock { elements[lastID] = element }
        return lastID
    }

    private func forget() {
        let old = ids.filter { $0.value.reading < readings - 10 }
        guard !old.isEmpty else { return }
        for key in old.keys { ids[key] = nil }
        lock.withLock { for seen in old.values { elements[seen.id] = nil } }
    }

    // MARK: following an app

    private func follow(_ pid: pid_t) {
        unfollow()
        let element = AXUIElementCreateApplication(pid)
        let running = NSRunningApplication(processIdentifier: pid)
        var new = Followed(pid: pid, element: element, running: running, isShell: running?.bundleURL.map(Self.isShell) ?? false)
        // Apps built with Electron stay silent until this is on. Others refuse it. If it is on already, somebody else needs it.
        if switchedOn[pid] == nil, AX.one(element, "AXManualAccessibility") as? Bool != true, AX.set(element, "AXManualAccessibility", kCFBooleanTrue) == .success {
            switchedOn[pid] = element
        }
        var observer: AXObserver?
        let heard: AXObserverCallback = { _, element, signal, link in
            guard let link else { return }
            Unmanaged<Link>.fromOpaque(link).takeUnretainedValue().eyes?.hear(signal as String, element)
        }
        if AXObserverCreate(pid, heard, &observer) == .success, let observer {
            let link = Unmanaged.passRetained(Link(self))
            CFRunLoopAddSource(loop.loop, AXObserverGetRunLoopSource(observer), .defaultMode)
            (new.observer, new.link) = (observer, link)
        }
        followed = new
        listen()
        // Without its menus an app has little to offer, so they get a moment before anything else. Those from the last time will do until they have been read again.
        readCommands(of: pid, within: bars[pid] == nil ? .milliseconds(400) : .zero)
        // A page that was asleep shows up a little later, and not every app says so.
        for wait in [0.3, 0.7] { loop.run(after: wait) { [weak self] in self?.readSoon(after: 0) } }
    }

    /// Asks the app to say when something changes. What it is too busy for now is asked for again at the next tick.
    private func listen() {
        guard let app = followed, let observer = app.observer, let link = app.link else { return }
        followed?.signals.removeAll { AX.listen(app.element, for: $0, observer, link.toOpaque()) != .cannotComplete }
    }

    /// Whether an app runs what is written in it. Those that do tell macOS that it can start programs in them.
    package static func isShell(_ app: URL) -> Bool {
        let kinds = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        return kinds.contains { $0["CFBundleTypeRole"] as? String == "Shell" }
    }

    private func unfollow() {
        if let observer = followed?.observer { CFRunLoopRemoveSource(loop.loop, AXObserverGetRunLoopSource(observer), .defaultMode) }
        followed?.link?.release()
        followed = nil
        lock.withLock { menus = [] }
    }

    private func hear(_ signal: String, _ element: AXUIElement) {
        if signal == kAXMenuOpenedNotification { lock.withLock { menus.append(element) } }
        if signal == kAXMenuClosedNotification { lock.withLock { menus.removeAll { CFEqual($0, element) } } }
        readSoon()
    }

    /// Apps send changes in bursts, so wait for the end of one. A slow window gets a longer rest.
    private func readSoon(after wait: Double = 0.08) {
        guard changed != nil, !isDue else { return }
        isDue = true
        loop.run(after: max(wait, took)) { [weak self] in
            self?.isDue = false
            if self?.changed != nil { _ = self?.read() }
        }
    }

    /// Some apps never say that anything changed, so look about once a second anyway.
    private func tick(_ watch: Int) {
        loop.run(after: max(1, took * 8)) { [weak self] in
            guard let self, watch == watches, changed != nil else { return }
            readSoon(after: 0)
            listen()
            if let pid = followed?.pid, barBeingRead != pid, isBarOld || bars[pid] == nil { readCommands(of: pid) }  // An app that is still starting has no menu bar yet.
            if far == nil { lookFarSoon() }
            tick(watch)
        }
    }

    // MARK: the menu bar

    /// Slow, so after the first moment it reads one menu at a time and lets other work go first. `anew` is for a step that may have changed what has been read
    /// already.
    private func readCommands(of pid: pid_t, within moment: Duration = .zero, anew: Bool = false) {
        guard anew || barBeingRead != pid else { return isBarOld = true }
        guard let app = followed, app.pid == pid, let bar = AX.element(AX.one(app.element, kAXMenuBarAttribute)),
              case let menus = AX.elements(AX.one(bar, kAXChildrenAttribute)), !menus.isEmpty else { return isBarOld = true }
        (barBeingRead, barReadings, isBarOld) = (pid, barReadings + 1, false)
        next(Rest(number: barReadings, menus: menus.dropFirst(), bar: Bar()), pid, until: .now + moment)  // The first one is the Apple menu.
    }

    /// What the menus offer goes by the window and by what is selected in it. The app has to work for every reading, so that waits for a quiet moment.
    /// Some apps are late with it, so they are read once more when all of them should be done.
    private func readCommandsSoon() {
        barCalls += 1
        let wait = max(0.4, barTook * 8)
        for time in [wait, max(Self.menusTake + 0.1, wait * 2)] {
            loop.run(after: time) { [weak self, barCalls] in
                if let self, barCalls == self.barCalls, changed != nil, let pid = followed?.pid { readCommands(of: pid) }
            }
        }
    }

    /// Office programs have nearly a thousand of them, and what comes last in their menus is as useful as what comes first.
    private static let mostCommands = 1500

    private struct Rest: @unchecked Sendable { let number: Int; var menus: ArraySlice<AXUIElement>, bar: Bar, took = Duration.zero }

    private func next(_ rest: Rest, _ pid: pid_t, until end: ContinuousClock.Instant) {
        guard rest.number == barReadings else { return }
        var rest = rest
        let began = ContinuousClock.now
        repeat {
            guard let menu = rest.menus.popFirst(), rest.bar.commands.count < Self.mostCommands else {
                barTook = (rest.took + (.now - began)) / .seconds(1)
                return keep(rest.bar, of: pid)
            }
            Self.read(menu, into: &rest.bar, path: AX.line(AX.one(menu, kAXTitleAttribute)) ?? "") { name, item in
                if let id = bars[pid]?.ids[name] { return id }
                lastID += 1
                return lastID
            }
            // Half of the menus would look as if the other commands had gone. The next tick tries again.
            if AX.isSilent(menu) { return (barBeingRead, isBarOld) = (nil, true) }
        } while ContinuousClock.now < end
        rest.took += .now - began
        loop.run { [weak self, rest] in self?.next(rest, pid, until: .now) }
    }

    private func keep(_ bar: Bar, of pid: pid_t) {
        lock.withLock {
            for (name, id) in bars[pid]?.ids ?? [:] where bar.ids[name] == nil { elements[id] = nil }
            for (id, item) in bar.items { elements[id] = item }
        }
        (bars[pid], barBeingRead) = (bar, nil)
        if var screen = last, followed?.pid == pid, screen.commands != bar.commands || screen.isPartial || !screen.hasFreshCommands {
            screen.commands = bar.commands
            _ = keep(screen)
        }
        if isBarOld {
            isBarOld = false
            readCommandsSoon()
        }
    }

    /// What browsers call the entries for the pages that somebody has been to and for the tabs that are open. The first ones are nobody's business, and the tabs show in the
    /// window as well. Both are other ones with every page, and then all of the menus would have to be read again.
    private static let pages = ["HistoryMenuItem:", "HistoryEntry:", "activateTab:"]

    private static func read(_ owner: AXUIElement, into bar: inout Bar, depth: Int = 0, path: String, number: (String, AXUIElement) -> Int) {
        guard depth < 4, let menu = AX.elements(AX.one(owner, kAXChildrenAttribute)).first else { return }
        var seen: Set<String> = []  // The second of two equal names only shows while a key is held down.
        // Bookmarks and fonts can go on for hundreds of entries. The first ones do.
        for item in AX.elements(AX.one(menu, kAXChildrenAttribute)).prefix(60) where bar.commands.count < mostCommands && seen.count < 40 {
            let a = AX.many(item, [kAXTitleAttribute, kAXChildrenAttribute, kAXEnabledAttribute, kAXMenuItemMarkCharAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXIdentifierAttribute]).values
            guard let name = AX.line(a.first), name != "Services" else { continue }
            if let kind = a[6] as? String, pages.contains(where: kind.contains) { continue }
            guard seen.insert(name).inserted else { continue }
            if !AX.elements(a[1]).isEmpty { read(item, into: &bar, depth: depth + 1, path: path + " > " + name, number: number); continue }
            // It is the same command whatever is selected, unless there is another one of that name.
            let names = [Names.general(name), Names.general(name, marked: true), name].map { path + " > " + $0 }
            let key = names.first { bar.ids[$0] == nil } ?? names[2] + " > \(bar.ids.count)", id = number(key, item)
            (bar.ids[key], bar.items[id]) = (id, item)
            var command = Control(id: id, kind: .command, name: name, value: AX.line(a[3]) == nil ? "" : "on", part: .menuBar)
            (command.isEnabled, command.under) = (a[2] as? Bool ?? true, path)
            bar.commands.append(command)
            // Command-Z, whatever the entry is called in this language.
            if bar.undo == nil, AX.line(a[4])?.uppercased() == "Z", AX.number(a[5]) == 0 { bar.undo = item }
            // Command-Period
            if bar.stop == nil, AX.line(a[4]) == ".", AX.number(a[5]) == 0 { bar.stop = id }
        }
    }

    // MARK: out of sight

    /// Everything scrolled out of sight takes a while to read, so that happens on a thread of its own, once nothing has changed for a moment.
    private func lookFarSoon() {
        guard changed != nil else { return }
        calls += 1
        loop.run(after: 0.4) { [weak self, calls] in if let self, calls == self.calls { lookFar() } }
    }

    private func lookFar() {
        guard !isLookingFar, far == nil, let screen = last, screen.windowID != 0, let app = followed, app.bundle == screen.bundle else { return }
        isLookingFar = true
        farLoop.run { [weak self, app = Key(element: app.element)] in
            let found = Self.lookFurther(at: app.element)
            self?.loop.run { [weak self] in self?.takeFar(found) }
        }
    }

    private func takeFar(_ found: Further) {
        isLookingFar = false
        // If it was another window, or the app didn't answer, the next tick tries again.
        guard changed != nil, let screen = last, !found.isStuck, let window = found.keys[found.screen.windowID], ids[window]?.id == screen.windowID else { return }
        var new = Far(window: screen, controls: [], keys: [])
        for control in found.screen.controls where !control.isSeen {
            guard let key = found.keys[control.id] else { continue }
            var copy = Control(id: id(for: key.element), like: control)
            copy.row = -control.row
            if control.list != 0, let list = found.keys[control.list] {
                copy.list = id(for: list.element)
                if !new.keys.contains(list) { new.keys.append(list) }
            }
            new.controls.append(copy)
            new.keys.append(key)
        }
        far = new
        _ = read()
    }

    /// Adds what is out of sight to a new reading, as long as it is still the same window. After a longer way of scrolling it has to be looked for again.
    private func addFar(to screen: inout Screen) {
        guard let far else { return }
        guard Page.isSameWindow(far.window, screen) else {
            (self.far, windowSince) = (nil, .now)
            return lookFarSoon()
        }
        for key in far.keys { ids[key]?.reading = readings }
        let seen = Set(screen.controls.map(\.id))
        screen.controls += far.controls.filter { !seen.contains($0.id) }
    }

    // MARK: recordings

    /// Reads a recording the way it reads a running app. The numbers are the places in the recording.
    package static func read(_ replay: Replay) -> Screen { Loop.once { readHere(replay) } }

    private static func readHere(_ replay: Replay) -> Screen {
        AX.replay = replay
        defer { AX.replay = nil }
        let app = replay.element(0), number = { (element: AXUIElement) in replay.number(of: element) ?? -1 }
        var screen = Screen(version: 1, app: replay.recording.app, bundle: replay.recording.bundle)
        screen.hasFreshCommands = true
        _ = look(at: app, further: true, into: &screen, window: number, control: number)
        var bar = Bar()
        for menu in AX.elements(AX.element(AX.one(app, kAXMenuBarAttribute)).flatMap { AX.one($0, kAXChildrenAttribute) }).dropFirst() { read(menu, into: &bar, path: AX.line(AX.one(menu, kAXTitleAttribute)) ?? "") { number($1) } }
        screen.commands = bar.commands
        return screen
    }
}
