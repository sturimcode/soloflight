import AppKit
import Core
import Eyes
import Hands
import Session
import Stage
import Supply
import SwiftUI

/// Connects the shortcuts, the menu bar and the windows with the session.
@MainActor final class Conductor: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let choices = Choices(), practice = Practice(), keys = Keys(), supply = Supply(home: Manifest.home), guide = Guide(), versions = Versions()
    private lazy var readiness = Readiness { [choices] in if choices.onlyTypes { choices.onlyTypes = false } }
    private lazy var setup = Setup(choices, readiness, supply)
    private var reporting = Reporting()
    private let eyes = Eyes()
    private lazy var hands = Hands(eyes: eyes)
    private var session: Session!, stage: Stage!
    private var item: NSStatusItem!
    private var windows: [String: NSWindow] = [:]

    /// What the person is doing right now. Nothing while the app is closed.
    private var way: Session.Way?
    private var heldSince: ContinuousClock.Instant?
    private var firstKeys: KeyTap?
    /// They let go of the shortcut, so it closes by itself once everything is done.
    private var isLettingGo = false
    private var isAsking = false
    /// Stops go in order. An earlier session ending by itself says nothing about the last one we stopped.
    struct Endings {
        private var last: Int?
        var isWaiting: Bool { last != nil }
        mutating func stop(_ number: Int) { last = number }
        mutating func ended(_ number: Int) { if last == number { last = nil } }
    }
    private var endings = Endings()
    /// Counts what has been started. One that ends by itself can do so in the very moment the next one starts.
    private var number = 0
    /// The lamp of the first window is on the screen. What they say is only for that window then, and it needs no permission and no large model.
    private var isTrying = false
    /// They want to talk, and type only because the speech model isn't ready yet.
    private var isOnlyTyping = false, hasTyped = false
    private var looking: Task<Void, Never>?, checking: Task<Void, Never>?

    /// Everything the session is told goes through one line, so a stop can't overtake a start.
    private let orders = AsyncStream<@Sendable (Session) async -> Void>.makeStream()
    private func tell(_ order: @escaping @Sendable (Session) async -> Void) { orders.continuation.yield(order) }

    static func follow(_ orders: AsyncStream<@Sendable (Session) async -> Void>, with session: Session) {
        Task.detached(priority: .userInitiated) { for await order in orders { await order(session) } }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // macOS gives a shortcut to every app that wants it, so a second copy from another folder would do everything once more. The one opened last stays.
        for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "") where other != .current { other.terminate() }
        stage = Stage(Stage.Actions(stop: { [weak self] in self?.stop() }, toggleMicrophone: { [weak self] in self?.switchWay() }, typed: { [weak self] in self?.typed($0) },
                                    entered: { [weak self] in self?.tell { await $0.enter() } }, answered: { [weak self] choice, question in self?.tell { await $0.answer(choice, to: question) } },
                                    answerGone: { [weak self] in self?.letGoOfEsc() }, lookUp: { [weak self] in self?.lookUp($0) }, find: { [eyes] in await eyes.find($0) }))
        let (news, send) = AsyncStream<Session.News>.makeStream()
        session = Session(speech: Models.speech, model: Models.picking, saved: Models.saved, eyes: eyes, hands: Careful(hands: hands, keys: keys), log: choices.keepsLog ? Choices.log : nil,
                          apps: { Hands.installedApps() }, asksBeforeWeb: { Choices.beforeWeb() }, stepAside: { [weak self] in await self?.stage.stepAside(for: $0) }) { send.yield($0) }
        Task { for await item in news { take(item) } }
        Self.follow(orders.stream, with: session)

        keys.pressed = { [weak self] in self?.pressed($0) }
        keys.released = { [weak self] in self?.released($0) }
        for (name, combo) in [(Keys.Name.talk, choices.talk), (.type, choices.type)] { keys.set(name, combo) }
        makeMenus()
        watchForTheEnd()

        Task(priority: .background) {
            guard way == nil else { return }
            // Only the first question to the audio system takes time. Don't open a device.
            Task.detached(priority: .background) { Readiness.prepareSound() }
        }

        Task {
            // Files that somebody has put there by hand are compared first. That takes a few seconds, once.
            while case .checking = supply.state { try? await Task.sleep(for: .milliseconds(100)) }
            look()
            if setup.isFinished, readiness.canStart(typing: choices.onlyTypes) { return }
            // Whoever quit in the middle of the download has already said that they want it.
            if setup.passed > 0, supply.state != .missing || !setup.isFinished { supply.fetch() }
            showSetup()
        }
        Task {
            while true {
                await lookForVersion()
                try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(300))
            }
        }
    }

    // MARK: What is still missing

    /// Nobody tells us when a switch in System Settings is flipped or a file has arrived. So as long as somebody may be waiting for that, this asks twice a second.
    private func keepLooking() {
        looking = looking ?? Task {
            while !setup.isFinished || windows[appName] != nil || setup.step == .wait {
                look(await .now())
                try? await Task.sleep(for: .milliseconds(500))
            }
            looking = nil
        }
    }

    private func look(_ now: Readiness.Allowed = .init()) {
        let couldPress = readiness.canPress
        readiness.look(at: supply, now)
        load()
        // They are still in System Settings, and nothing but opening our app again is sure to bring it to the front.
        if readiness.canPress, !couldPress, windows[appName] != nil { NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init()) }
        // Whoever has put the window away was told that it comes back. But not in the middle of what they are doing.
        if way == nil, setup.isNewlyReady(), windows[appName]?.isVisible != true { showSetup() }
        // Also when it stopped by itself while they were waiting for this. But never while they are in another app, where nobody expects a microphone to go on.
        if isTrying, isOnlyTyping, !hasTyped, readiness.canHear, !practice.isDone, NSApp.isActive { start(.talking) }
    }

    private var checkedApps = false

    /// Loads what has arrived. The speech model takes a moment the very first time, when macOS prepares it for this Mac's chip. The large one has to read its instructions once, and again
    /// when an update brings new ones, and that shouldn't happen while somebody waits for their request. Apart from that it is only loaded when it is needed, because it takes a lot of memory.
    private func load() {
        if readiness.speech == .here {
            readiness.speech = .loading
            Task {
                readiness.speech = await session.wake(all: false) ? .ready : .broken
                load()
            }
        }
        guard readiness.picking == .here else { return }
        // Setup waits for the model itself. On later starts only a missing list needs work, and the ears go first.
        if setup.isFinished {
            guard readiness.speech == .ready, !checkedApps else { return }
            checkedApps = true
            Task { await session.preparePicker() }
            return
        }
        readiness.picking = .loading
        Task {
            readiness.trouble = await session.wakePicker()
            readiness.picking = readiness.trouble == nil ? .ready : .broken
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        stop()
        // Puts back what was switched on in other apps, and lets go of the model in the right order.
        tell { session in
            await session.rest()
            await MainActor.run { NSApp.reply(toApplicationShouldTerminate: true) }
        }
        // The very first time a model reads its instructions for a while, and nothing can interrupt that. By now everything in other apps is as it was, and the rest macOS clears up by itself.
        Task {
            try? await Task.sleep(for: .seconds(3))
            UserDefaults.standard.synchronize()
            _exit(0)
        }
        return .terminateLater
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showSetup() }
        return true
    }

    // MARK: Shortcuts

    private func pressed(_ key: Keys.Name) {
        switch key {
        case .stop, .stopHolding: closeAll()
        case .type: way == .typing ? stop() : start(.typing)
        case .talk:
            if way == .talking, !isLettingGo { return stop() }
            heldSince = .now
            if isLettingGo, isAsking {
                // Holding the keys again is how someone who talks that way answers a question.
                isLettingGo = false
                tell { [number, pressed = keys.pressedAt] in await $0.listenAgain(number, pressed: pressed) }
                stage.microphone(isOn: false, since: keys.pressedAt)
            } else { start(.talking, shortcut: true, pressed: keys.pressedAt) }
            if heldSince != nil { tell { await $0.hold(true) } }
        }
    }

    private func released(_ key: Keys.Name) {
        guard key == .talk, let since = heldSince else { return }
        heldSince = nil
        // A quick press keeps it listening. Longer than that means: only while I hold it. Three keys that are still new take a moment, and in half a second
        // nobody has said anything yet.
        guard way == .talking, ContinuousClock.now - since > .milliseconds(500) else { return tell { await $0.hold(false) } }
        firstKeys?.end()
        isLettingGo = true
        tell { await $0.finish() }
    }

    /// `mode` is what it looks like, when that is something else than what they do.
    private func start(_ wanted: Session.Way, as mode: Stage.Mode? = nil, shortcut: Bool = false, pressed: ContinuousClock.Instant? = nil) {
        if wanted == .typing, mode == nil { firstKeys?.end() } else { stopWatching() }
        if let question = windows[Self.questionTitle] {
            // That wants an answer first. As long as it is open this app is the one in front, so whatever they say would be about its buttons. A page to practice on must not say that it listens.
            (heldSince, practice.isOver) = (nil, !practice.isDone)
            return bring(question)
        }
        // The talking lesson starts by itself, before anyone has learned the shortcut.
        if wanted == .talking, shortcut || isTrying && setup.step == .talk, readiness.canPress {
            let held = shortcut ? CGEventFlags(rawValue: UInt64(choices.talk.flags)) : []
            firstKeys = KeyTap(keys, shortcuts: [choices.talk, choices.type], held: held) { [weak self] tap in
                guard let self, firstKeys === tap else { return }
                if way == .talking { switchWay() } else { stage.giveKeys() }
            }
        }
        let wish = shortcut && readiness.shortcutTypes(onlyTypes: choices.onlyTypes, isTrying: isTrying) ? .typing : wanted
        if shortcut, wish == .typing, way == .typing { return stop() }
        // Asking macOS what it allows takes a moment, and until the field is open, whoever types at once writes into the app in front. So if everything was fine the last time, it opens first and asks then.
        let asksLater = !isTrying && readiness.canStart(typing: wish == .typing)
        if !asksLater, !(isTrying && wish == .talking && readiness.canHear) { readiness.look(at: supply) }
        // What kept a model from starting when the app was opened, like too little memory, may be over by now. If not, the pill says so.
        if setup.isFinished { readiness.tryAgain() }
        // Nobody has asked them yet, so they chose typing before, or this Mac is new.
        if wish == .talking, readiness.microphone == .notDetermined, isTrying || readiness.canStart(typing: true) {
            heldSince = nil
            stopWatching()
            return askForMicrophone(pressed: pressed)
        }
        let new = isTrying && !readiness.canHear ? .typing : wish
        guard isTrying || readiness.canStart(typing: new == .typing) else {
            heldSince = nil
            stopWatching()
            if new == .talking { choices.onlyTypes = false }  // They want to talk after all, so the window says what is missing for that.
            return showSetup()
        }
        (way, isLettingGo, isAsking, isOnlyTyping, hasTyped) = (new, false, false, new != wish, false)
        if new == .typing { heldSince = nil }
        let next = new == .typing ? firstKeys?.typing() : nil
        number += 1
        tell { [number, isTrying, eyes, firstKeys, allowed = readiness.microphone == .authorized] in
            eyes.only = isTrying ? getpid() : nil
            await $0.start(new, as: number, alone: isTrying, previouslyAllowed: allowed, pressed: pressed) { firstKeys?.heard($0) }
        }
        takeEsc()
        stage.open(mode ?? (new == .talking ? .talking : .typing), waitingSince: new == .talking ? pressed ?? .now : nil, firstKeys: next)
        if asksLater { lookAgain() }
        drawIcon()
        if isTrying || windows[Self.practiceTitle] != nil { (practice.isOpen, practice.isTyping, practice.isListening, practice.isOver, practice.isQuiet) = (true, new == .typing, false, false, false) }
        if setup.step == .ready, let window = windows[appName] {
            // That was the last page. The keys on it light up, and then it is out of the way.
            setup.isPressed = true
            Task { [number] in
                try? await Task.sleep(for: .milliseconds(350))
                window.close()
                // With our last window gone, macOS puts another app in front, and the keyboard goes with it. Whoever has just called up the text field would write into that app.
                for _ in 0..<10 where number == self.number && way == .typing {
                    try? await Task.sleep(for: .milliseconds(50))
                    stage.keepKeyboard()
                }
            }
        }
    }

    private func stopWatching() {
        firstKeys?.cancel()
        firstKeys = nil
    }

    /// Somebody may have taken a permission away since the last time.
    private func lookAgain() {
        Task { [number] in
            readiness.look(at: supply, await .now())
            guard number == self.number, let way, !readiness.canStart(typing: way == .typing) else { return }
            stop()
            showSetup()
        }
    }

    /// Somebody who only typed until now wants to talk.
    private func askForMicrophone(pressed: ContinuousClock.Instant?) {
        if setup.step == .talk { return setup.askForMicrophone() }  // That page goes on by itself.
        Task {
            await readiness.askForMicrophone()
            guard readiness.microphone == .authorized else { return }  // They have just said no, so nothing happens.
            choices.onlyTypes = false
            start(.talking, pressed: pressed)
        }
    }

    private func typed(_ text: String) {
        hasTyped = true
        tell { await $0.type(text) }
    }

    /// They want what the window didn't say looked up. Nobody has to talk or type for that, so the orb comes alone, and it goes again once that is done.
    private func lookUp(_ words: String) {
        let isTyping = way == .typing
        if !isTyping { start(.typing, as: .talking) }
        guard way != nil else { return }
        tell { await $0.lookUp(words, andLeaves: !isTyping) }
    }

    private func stop() {
        isOnlyTyping = false  // They don't want it now, or the screen is locked. So it doesn't begin again by itself, also when it has stopped before.
        guard way != nil else { return }
        stage.waits(nil)
        hands.cancel()
        endings.stop(number)
        close()
        tell { await $0.stop() }
        // The microphone of a headset can take a second to open, and it can't be closed before that. They still see right away that it has stopped.
        Task { [number] in
            try? await Task.sleep(for: .milliseconds(100))
            if number == self.number, way == nil, endings.isWaiting { stage.microphone(isOn: false, ending: true) }
        }
    }

    private func close() {
        stopWatching()
        (way, heldSince, isLettingGo, isAsking) = (nil, nil, false, false)
        (practice.isOpen, practice.isListening, practice.isOver) = (false, false, !practice.isDone)
        if !endings.isWaiting { stage.close() }
        letGoOfEsc()
        drawIcon()
    }

    /// Esc closes an answer as well. The stop button and the shortcuts only end what is going on.
    private func closeAll() {
        stage.answerIsOver()
        stop()
    }

    /// Whoever talks while holding the shortcut presses Esc together with its other keys. Option, Command and Esc stay what they are on every Mac.
    private func takeEsc() {
        keys.set(.stop, .escape)
        let held = choices.talk.modifiers
        keys.set(.stopHolding, held.isEmpty || held == [.option, .command] ? nil : Keys.Combo(code: Keys.Combo.escape.code, flags: held.rawValue))
    }

    /// Other apps need Esc too, so it is only ours for as long as there is something to close.
    private func letGoOfEsc() {
        guard way == nil, !stage.hasAnswer else { return }
        keys.set(.stop, nil)
        keys.set(.stopHolding, nil)
    }

    /// Clicking the orb turns the microphone off and shows the text field instead, or the other way round.
    private func switchWay() {
        if let way { start(way == .talking ? .typing : .talking) }
    }

    // MARK: News

    private func take(_ news: Session.News) {
        if endings.isWaiting {
            if case .ended(let ended) = news {
                endings.ended(ended)
                if !endings.isWaiting, way == nil { stage.close() }
            }
            return
        }
        guard way != nil else { return }
        switch news {
        case .loading(let speech, let picking): stage.loading(speech: speech, picking: picking)
        case .waits(let reason, let seconds): stage.waits(reason, seconds: seconds)
        case .note(let note): stage.note(note)
        case .working(let isWorking): stage.working(isWorking)
        case .listening(let isListening):
            stage.microphone(isOn: isListening, ending: !isListening && isLettingGo)
            practice.isListening = isListening
            if isListening { waitForWords() }
        case .noSound(let name):
            if way == .talking, !isLettingGo { stage.noSound(from: name) }
        case .level(let level): stage.level(level)
        case .heard(let words, let sentence):
            stage.heard(words)
            practice.hear(sentence)
        case .point(let control): stage.point(at: control)
        case .allDone: stage.allDone()
        case .did(let step, let outcome):
            stage.stepBack(after: step)
            guard outcome == .done else { return }  // Trouble follows, or it is about to try again.
            // They have said yes to the question about that, and it says that there won't be another one.
            if case .go(.web) = step.action, !step.isPressed, Choices.beforeWeb() == .once { choices.asksBeforeWeb = false }
            stage.did(step)
            if isTrying || windows[Self.practiceTitle] != nil { lookAtLamp() }
        case .question(let question):
            firstKeys?.end()
            isAsking = true
            stage.ask(question, holdsKeys: isLettingGo, asksAlways: Choices.beforeWeb() == .always)
        case .questionGone:
            isAsking = false
            stage.askingIsOver()
        case .trouble(let trouble, let control, let site): stage.trouble(trouble, at: control, on: site)
        case .theirTurn(let isTheirs): stage.theirTurn(isTheirs)
        case .doing(let step):
            firstKeys?.end()
            stage.doing(step)
        case .answer(let text, let title, let isWhole, let lookUp, let source): stage.answer(text, about: title, isWhole: isWhole, lookUp: lookUp, from: source)
        case .ended(let ended): if ended == number { close() }
        }
    }

    /// Nobody should leave a microphone on by closing the lid or locking the screen.
    private func watchForTheEnd() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.firstKeys?.activated(app.processIdentifier) }
        }
        let stop: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.closeAll() } }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main, using: stop)
        }
        // At once, because otherwise macOS may keep this back until our app is in front.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenIsLocked), name: Notification.Name("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
    }

    @objc private func screenIsLocked() { closeAll() }

    // MARK: Practice

    private static let practiceTitle = "Practice"

    /// A page of the first window has come up, or the window is gone.
    private func turned(to step: Setup.Step?) {
        if isTrying {
            isTrying = false
            stop()
        }
        if step != .allow { guide.hide() }
        guard step == .type || step == .talk else { return }
        isTrying = true
        practice.begin(step == .type ? Practice.toType : Practice.toSay)
        practice.isTyping = step == .type
        // It listens by itself as soon as it can, so nobody has to learn a shortcut before they have seen what it is for.
        if step == .type { start(.typing) } else { (isOnlyTyping, hasTyped) = (true, false) }
    }

    private func tryAgain() { start((isTrying ? setup.step == .type : choices.onlyTypes) ? .typing : .talking) }

    private func lookAtLamp() {
        Task { [number] in
            try? await Task.sleep(for: .milliseconds(200))  // Our own controls need a moment to change.
            guard number == self.number else { return }
            practice.look()
            // That was all there is to do on this page, so it stops listening once they have seen it.
            guard isTrying, practice.isDone else { return }
            try? await Task.sleep(for: .seconds(1.8))
            if isTrying, number == self.number { stop() }
        }
    }

    /// Without a single word in ten seconds something may be wrong with the microphone.
    private func waitForWords() {
        Task { [number] in
            try? await Task.sleep(for: .seconds(10))
            if number == self.number, way == .talking, !practice.isHeard, !practice.isDone { practice.isQuiet = true }
        }
    }

    @objc private func showPractice() {
        guard setup.isFinished, readiness.canStart(typing: choices.onlyTypes) else { return showSetup() }
        practice.begin(0)
        show(Self.practiceTitle, isPlain: true) { [self] in
            PracticeView(practice: practice, again: { [weak self] in self?.tryAgain() }, next: { [weak self] in self?.goOn() }, close: { [weak self] in self?.windows[Self.practiceTitle]?.performClose(nil) })
        }
        windows[appName]?.close()  // Only now, or without any window the app would go to the background in between.
        tryAgain()
    }

    private func goOn() {
        practice.begin(practice.number + 1)
        if way == nil { tryAgain() }
    }

    // MARK: New versions

    /// Every hour. It does nothing as long as they haven't said yes, or when it knows the answer from today. They are asked for that yes once, and not while they are doing something.
    private func lookForVersion() async {
        let old = versions.newer, isFree = setup.isFinished && readiness.canStart(typing: choices.onlyTypes) && way == nil && windows.isEmpty
        if isFree { versions.setupIsOver() }  // Whoever has set it up with an older version is asked a day later, too.
        await versions.lookIfDue { isFree ? await self.ask(Words.mayLook, comesByItself: true) : nil }
        if versions.newer != old { makeMenus() }
    }

    /// They want to know it now, whatever they have said about every day. What is going on ends here.
    @objc private func checkForUpdates() {
        if let question = windows[Self.questionTitle] { return bring(question) }
        stop()
        checking = checking ?? Task {
            let words = Words.answer(await versions.look(), own: versions.own)
            makeMenus()
            if await ask(words), words.buttons.count > 1 { getNewVersion() }
            checking = nil
        }
    }

    @objc private func getNewVersion() { NSWorkspace.shared.open(Versions.page) }

    private static let questionTitle = "Question"

    /// True for the first button. A question that nobody has asked for leaves the keyboard where it is, because somebody who is writing in another app would answer it with their next Return.
    private func ask(_ words: (title: String, text: String, buttons: [String]), comesByItself: Bool = false) async -> Bool {
        while way != nil || windows[Self.questionTitle] != nil { try? await Task.sleep(for: .milliseconds(200)) }  // Finding out took a while, and by now they are doing something else.
        let question = Question(words, comesByItself: comesByItself)
        windows[Self.questionTitle] = question.window
        bring(question.window, andKeyboard: !comesByItself)
        let answer = await question.answered()
        windows[Self.questionTitle] = nil
        if windows.isEmpty { NSApp.setActivationPolicy(.accessory) }
        return answer
    }

    // MARK: Windows

    @objc private func showSetup() {
        show(appName, isPlain: true) { [self] in
            SetupView(setup: setup, practice: practice, turned: { [weak self] in self?.turned(to: $0) }, again: { [weak self] in self?.tryAgain() }, allow: { [weak self] in self?.allow() },
                      close: { [weak self] in self?.windows[appName]?.performClose(nil) })
        }
        keepLooking()
    }

    /// From the first page on, also for somebody who has been through it.
    @objc private func setUpAgain() {
        setup.startOver()
        showSetup()
        windows[Self.practiceTitle]?.close()  // Both have the same lamp.
    }

    private func allow() {
        readiness.allowPressing()
        guide.show(Permission.Page())
    }

    @objc private func showPreferences() {
        show("Settings", isPlain: false) { [self] in
            PreferencesView(choices: choices, versions: versions, keys: keys, change: { [weak self] in self?.change($0, to: $1) }, log: { [weak self] in self?.keepLog() }, look: { [weak self] in
                self?.makeMenus()
                Task { await self?.lookForVersion() }
            })
        }
    }

    private static let reportTitle = "Report a Problem"

    /// Whatever is going on ends here, so that it is among the last requests as well.
    @objc private func showReport() {
        stop()
        tell { [weak self] session in await self?.report(on: session.recent) }
    }

    private func report(on recent: [Report.Request]) {
        reporting.show(recent)
        show(Self.reportTitle, isPlain: false) { ReportView(reporting: reporting) }
    }

    /// They may have gone back to try it once more.
    func windowDidBecomeKey(_ notification: Notification) {
        if notification.object as? NSWindow === windows[Self.reportTitle] { tell { [weak self] session in await self?.reporting.show(session.recent) } }
    }

    private func show(_ title: String, isPlain: Bool, _ view: () -> some View) {
        bring(windows[title] ?? {
            let host = NSHostingController(rootView: Measured(content: view()) { [weak self] in self?.fit(title, to: $0) })
            host.sizingOptions = []
            let window = Self.window(title, isPlain: isPlain, host)
            window.delegate = self
            window.setContentSize(host.sizeThatFits(in: .zero))
            window.center()
            windows[title] = window
            return window
        }())
    }

    static func window(_ title: String, isPlain: Bool, _ content: NSViewController) -> NSWindow {
        let window = NSWindow(contentViewController: content)
        window.styleMask = isPlain ? [.titled, .closable, .miniaturizable, .fullSizeContentView] : [.titled, .closable]
        window.title = title
        if isPlain { (window.titlebarAppearsTransparent, window.titleVisibility, window.isMovableByWindowBackground) = (true, .hidden, true) }
        window.collectionBehavior = .moveToActiveSpace  // It opens where the person is, not where it was last.
        window.isReleasedWhenClosed = false
        window.isRestorable = false  // Or macOS keeps a picture of it on the disk to open it again with, and a report shows what they said.
        return window
    }

    private func bring(_ window: NSWindow, andKeyboard: Bool = true) {
        NSApp.setActivationPolicy(.regular)  // So it can be found again with Command-Tab.
        guard andKeyboard else { return window.orderFrontRegardless() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if !NSApp.isActive { window.orderFrontRegardless() }  // macOS may keep another app active. The window should be seen either way.
    }

    /// A window is as large as what is in it. When that changes, it grows or shrinks around its middle.
    private func fit(_ title: String, to size: CGSize) {
        guard let window = windows[title], window.isVisible, size.width > 0 else { return }
        var frame = window.frameRect(forContentRect: CGRect(origin: .zero, size: size))
        guard abs(frame.width - window.frame.width) > 0.5 || abs(frame.height - window.frame.height) > 0.5 else { return }
        frame.origin = CGPoint(x: (window.frame.midX - frame.width / 2).rounded(), y: (window.frame.midY - frame.height / 2).rounded())
        if let screen = window.screen?.visibleFrame { frame.origin.y = max(screen.minY, min(frame.origin.y, screen.maxY - frame.height)) }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return window.setFrame(frame, display: true) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === windows[appName] {
            turned(to: nil)
            setup.isClosed()
            setup.isPressed = false
            if setup.isFinished { versions.setupIsOver() }
            makeMenus()
        } else if window === windows[Self.practiceTitle], way != nil { stop() }
        if window === windows[Self.reportTitle] { reporting = Reporting() }
        windows = windows.filter { $0.value !== window }
        if windows.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    /// Says what is wrong with a new shortcut, if anything is.
    private func change(_ name: Keys.Name, to combo: Keys.Combo) -> String? {
        let old = name == .talk ? choices.talk : choices.type
        if combo == (name == .talk ? choices.type : choices.talk) { return "That one is taken by the other shortcut." }
        if combo.belongsToSystem { return "macOS uses that one for something else." }
        guard keys.set(name, combo) else {
            keys.set(name, old)
            return "Another app uses that one."
        }
        if name == .talk { choices.talk = combo } else { choices.type = combo }
        makeMenus()
        return nil
    }

    private func keepLog() {
        let log = choices.keepsLog ? Choices.log : nil
        tell { await $0.write(to: log) }
    }

    // MARK: Menus

    private func makeMenus() {
        func item(_ title: String, _ action: Selector, _ combo: Keys.Combo? = nil, key: String = "") -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: combo?.menuKey ?? key)
            if let combo { item.keyEquivalentModifierMask = combo.modifiers }
            return item
        }
        func mine(_ item: NSMenuItem) -> NSMenuItem { item.target = self; return item }
        if self.item == nil {
            self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        }
        drawIcon()
        let new = versions.newer.map { [mine(item("Get \(appName) \($0)\u{2026}", #selector(getNewVersion))), .separator()] } ?? []
        let menu = NSMenu(), again = mine(item("Set Up Again\u{2026}", #selector(setUpAgain)))
        // With Option held down.
        (again.isAlternate, again.keyEquivalentModifierMask) = (true, .option)
        let practice = setup.isFinished ? [mine(item("Practice\u{2026}", #selector(showPractice))), again] : [mine(item("Go On with the Setup\u{2026}", #selector(showSetup)))]
        menu.items = new + [mine(item("Talk", #selector(talk), choices.talk)), mine(item("Type", #selector(type), choices.type)), .separator()] + practice
            + [mine(item("Settings\u{2026}", #selector(showPreferences), key: ",")), mine(item("Report a Problem\u{2026}", #selector(showReport))), .separator(),
               mine(item("About \(appName)", #selector(about))), mine(item("Check for Updates\u{2026}", #selector(checkForUpdates))), item("Quit", #selector(NSApplication.terminate), key: "q")]
        self.item.menu = menu

        // Without these, Copy, Paste and Close don't work in our own windows.
        let app = NSMenu(), edit = NSMenu(title: "Edit"), window = NSMenu(title: "Window")
        app.items = [mine(item("About \(appName)", #selector(about))), mine(item("Check for Updates\u{2026}", #selector(checkForUpdates))), .separator(), mine(item("Settings\u{2026}", #selector(showPreferences), key: ",")), .separator(),
                     item("Hide \(appName)", #selector(NSApplication.hide), key: "h"), item("Quit \(appName)", #selector(NSApplication.terminate), key: "q")]
        edit.items = [item("Undo", Selector(("undo:")), key: "z"), item("Redo", Selector(("redo:")), key: "Z"), .separator(), item("Cut", #selector(NSText.cut), key: "x"),
                      item("Copy", #selector(NSText.copy(_:)), key: "c"), item("Paste", #selector(NSText.paste), key: "v"), item("Select All", #selector(NSText.selectAll), key: "a")]
        window.items = [item("Minimize", #selector(NSWindow.performMiniaturize), key: "m"), item("Close", #selector(NSWindow.performClose), key: "w")]
        let bar = NSMenu()
        for menu in [app, edit, window] {
            let holder = NSMenuItem()
            holder.submenu = menu
            bar.addItem(holder)
        }
        NSApp.mainMenu = bar
    }

    @objc private func talk() { if way == .talking { stop() } else { start(.talking) } }
    @objc private func type() { if way == .typing { stop() } else { start(.typing) } }

    @objc private func about() {
        NSApp.activate()
        let credits = Bundle.main.url(forResource: "Credits", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        NSApp.orderFrontStandardAboutPanel(options: credits.map { [.credits: Words.credits($0)] } ?? [:])
    }

    private func drawIcon() {
        item.button?.image = Self.icon(isOn: way != nil, hasDot: versions.newer != nil)
        item.button?.setAccessibilityLabel(versions.newer.map { "\(appName) \($0) is out" } ?? appName)
    }

    /// A drop in a circle. Filled in while the app is in use, and with a dot when there is a newer version.
    static func icon(isOn: Bool, hasDot: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { box in
            let circle = NSBezierPath(ovalIn: box.insetBy(dx: 1.75, dy: 1.75)), drop = NSBezierPath()
            drop.move(to: NSPoint(x: 9, y: 13.4))
            drop.curve(to: NSPoint(x: 12, y: 7.7), controlPoint1: NSPoint(x: 9.9, y: 11.4), controlPoint2: NSPoint(x: 12, y: 9.7))
            drop.curve(to: NSPoint(x: 6, y: 7.7), controlPoint1: NSPoint(x: 12, y: 3.7), controlPoint2: NSPoint(x: 6, y: 3.7))
            drop.curve(to: NSPoint(x: 9, y: 13.4), controlPoint1: NSPoint(x: 6, y: 9.7), controlPoint2: NSPoint(x: 8.1, y: 11.4))
            NSColor.black.set()
            if isOn {
                circle.append(drop)
                circle.windingRule = .evenOdd
                circle.fill()
            } else {
                circle.lineWidth = 1.5
                circle.stroke()
                drop.fill()
            }
            guard hasDot else { return true }
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: NSRect(x: 10.4, y: 10.4, width: 7.6, height: 7.6)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(ovalIn: NSRect(x: 11.7, y: 11.7, width: 5, height: 5)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// Tells how large its content wants to be, now and whenever that changes.
private struct Measured<Content: View>: View {
    let content: Content
    let changed: (CGSize) -> Void

    var body: some View {
        content.fixedSize().onGeometryChange(for: CGSize.self, of: \.size, action: changed).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Esc stops the app. When someone asks the app to press Esc, that shortcut has to step aside for a moment, or the app would only stop itself.
private struct Careful: Acting {
    let hands: Hands
    let keys: Keys
    var gaveUpAt: Int? { hands.gaveUpAt }
    var closed: String? { hands.closed }
    var presses: Int { hands.presses - keys.ours.withLock(\.self) }

    func begin() -> Int { hands.begin() }
    func waitForKeys(run: Int) async { await hands.waitForKeys(run: run) }

    func perform(_ step: Step, run: Int) async -> Outcome {
        guard step.action == .key("escape") else { return await hands.perform(step, run: run) }
        await MainActor.run { keys.pause(.stop) }
        let outcome = await hands.perform(step, run: run)
        try? await Task.sleep(for: .milliseconds(100))  // The key arrives a moment after it was sent.
        await MainActor.run { keys.resume(.stop) }
        return outcome
    }

    func cancel() { hands.cancel() }
}
