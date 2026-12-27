import AppKit
import Core
import SwiftUI

/// Everything the person sees while the app is in use: the orb, the pill under it and the drop of light that points.
@MainActor public final class Stage {
    public enum Mode: Sendable { case talking, typing }

    public struct Actions {
        /// `answered` is which of the things the app asked about they chose, or nil for none of them. `answerGone` comes when the card with an answer leaves, whatever the reason.
        /// `lookUp` comes right after that when they have pressed the button on it, with the words to look up on the web. `find` says where the line is right now that an answer
        /// comes from, and nil when it can't be seen any more.
        public let stop: () -> Void
        public let toggleMicrophone: () -> Void
        public let typed: (String) -> Void
        public let entered: () -> Void
        public let answered: (Int?, Question) -> Void
        public let answerGone: () -> Void
        public let lookUp: (String) -> Void
        public let find: @Sendable (Spot) async -> Spot?
        public init(stop: @escaping () -> Void, toggleMicrophone: @escaping () -> Void, typed: @escaping (String) -> Void, entered: @escaping () -> Void, answered: @escaping (Int?, Question) -> Void,
                    answerGone: @escaping () -> Void = {}, lookUp: @escaping (String) -> Void = { _ in }, find: @escaping @Sendable (Spot) async -> Spot? = { _ in nil }) {
            (self.stop, self.toggleMicrophone, self.typed, self.entered, self.answered, self.answerGone, self.lookUp, self.find) = (stop, toggleMicrophone, typed, entered, answered, answerGone, lookUp, find)
        }
    }

    /// Takes the keyboard for the text field without bringing our app to the front, so the app behind stays the one we work in.
    private final class Panel: NSPanel {
        var takesKeyboard = false
        var firstKeys: (() -> [CGEvent])?
        private var isGivingKeys = false
        weak var editor: NSTextView?
        /// When the person last pressed a key in here.
        private(set) var typed = ContinuousClock.now - .seconds(60)
        override var canBecomeKey: Bool { takesKeyboard }
        override var canBecomeMain: Bool { false }

        /// The window and the editor can get the keyboard in either order. Only then can the input method take even the first accent.
        override func becomeKey() {
            super.becomeKey()
            giveKeys()
        }

        func giveKeys() {
            guard !isGivingKeys, let firstKeys, isKeyWindow, let editor, firstResponder === editor else { return }
            isGivingKeys = true
            defer { isGivingKeys = false }
            while case let events = firstKeys(), !events.isEmpty {
                for event in events { if let key = NSEvent(cgEvent: event) { sendEvent(key) } }
            }
        }

        /// What the app types for someone must never become a request to the app, whatever went wrong.
        override func sendEvent(_ event: NSEvent) {
            if [.keyDown, .keyUp].contains(event.type), event.cgEvent?.getIntegerValueField(.eventSourceUserData) == ourMark { return }
            if event.type == .keyDown { typed = .now }
            super.sendEvent(event)
        }
    }

    /// Takes a click right away, because our panel never comes to the front first.
    private final class Host: NSHostingView<BarView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private let panel: Panel
    let model: BarModel
    let orb = OrbView(frame: CGRect(x: 0, y: 0, width: Look.orbRoom, height: Look.orbRoom))
    private let pointer = Pointer()
    private let bubble: Bubble
    private let answer = Answer()
    private var mouse: Task<Void, Never>?
    private var message: Task<Void, Never>?
    private var late: Task<Void, Never>?
    private var microphoneIsLate = false
    private var silence: String?
    private var expectsSound = true
    private var returning: Task<Void, Never>?
    private var waiting: Task<Void, Never>?
    /// What was at the height of menus before a step, and what a step has left open there.
    private var (menus, hanging) = (Set<Int>(), Set<Int>())
    /// Every time it opens has a number.
    private var openings = 0
    private var mode = Mode.talking
    private var loading = Loading(), isTheirTurn = false, isWorking = false
    private var wait = Waiting()
    private var tick: Task<Void, Never>?
    /// How many things the open question is about. 0 when there is none.
    private var choices = 0
    /// While the app presses something, nothing of ours may be in the way.
    private var isAside = false { didSet { answer.isAside = isAside } }
    /// While the drop is out pointing at something, and while that is the line an answer comes from.
    private var isPointing = false, isAtAnswer = false
    private var isMoved = false
    /// What the person said or typed, for as long as the app is working on it.
    private var words = ""
    /// Their words can be done before the request ends, or stay on screen a little longer.
    private var finished = false
    private var markTimer: Task<Void, Never>?

    public init(_ actions: Actions) {
        // Without this, macOS takes our text field for a sign-in form and drops its AutoFill panel over it.
        UserDefaults.standard.register(defaults: ["NSAutoFillHeuristicsEnabled": false])
        model = BarModel(actions)
        bubble = Bubble(answer: actions.answered)
        panel = Panel(contentRect: CGRect(origin: .zero, size: Look.panel), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = Look.barLevel
        panel.collectionBehavior = Look.everywhere
        // It stays when our app is hidden, which macOS also does by itself when our last real window closes. The microphone may still be on.
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow, panel.hidesOnDeactivate, panel.canHide, panel.isReleasedWhenClosed, panel.ignoresMouseEvents) = (false, .clear, false, false, false, false, true)
        panel.becomesKeyOnlyIfNeeded = false
        (orb.goal.palette, pointer.palette) = (Look.palette, Look.palette)
        model.drag = { [weak self] event in self?.drag(event) }
        model.focused = { [weak self] focus, editor in
            guard let self, focus == model.focuses else { return }
            panel.editor = editor
            panel.giveKeys()
        }
        model.entered = { [weak self] in self?.enter() }
        pointer.isAway = { [weak self] isAway in
            self?.isPointing = isAway
            self?.tellOrb()
        }
        answer.isGone = { [weak self] in
            self?.tellOrb()
            actions.answerGone()
        }
        (answer.lookUp, answer.find) = (actions.lookUp, actions.find)
        answer.isHere = { [weak self] in
            self?.tellOrb()
            self?.rest()
        }
        answer.point = { [weak self] in self?.mark($0) ?? 0 }
        let host = Host(rootView: BarView(model: model, orb: orb))
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: Look.panel)
        panel.contentView = host
        orb.isRunning = false
    }

    public private(set) var isOpen = false

    // MARK: Opening and closing

    public func open(_ mode: Mode, waitingSince: ContinuousClock.Instant? = .now, firstKeys: (() -> [CGEvent])? = nil) {
        clearMark()
        waits(nil)
        self.mode = mode
        expectsSound = mode == .talking && waitingSince != nil
        (panel.editor, panel.firstKeys) = (nil, firstKeys)
        working(false)
        openings += 1
        message?.cancel()
        waiting?.cancel()
        (message, waiting, words, choices, isAside, hanging, isTheirTurn) = (nil, nil, "", 0, false, [], false)
        emptyField()
        bubble.hide()
        answer.close(for: .end)
        morph { model.mode = mode == .typing ? .field : .label }
        microphone(isOn: false, since: waitingSince ?? .now)
        if !isOpen {
            isOpen = true
            place()
            if hasAnswer, answer.box.intersects(ours) { answer.close(for: .hand) }  // It lies where the orb comes up.
            panel.orderFrontRegardless()
            orb.isRunning = true
            watchMouse()
            // One turn later, so the first frame is drawn small and it grows from there.
            DispatchQueue.main.async { [self] in morph { model.isOpen = isOpen } }
        }
        if mode == .typing { takeKeyboard() } else { panel.takesKeyboard = false; giveKeyboardBack() }
    }

    public func close() {
        clearMark()
        guard isOpen else { return }
        waits(nil)
        panel.firstKeys = nil
        (isOpen, isAside) = (false, false)
        late?.cancel()
        keepPlace()
        message?.cancel()
        returning?.cancel()
        waiting?.cancel()
        if !isAtAnswer { pointer.hide() }
        bubble.hide()
        answer.close(for: .end)
        morph { model.isOpen = false }
        orb.goal.awake = 0
        mouse?.cancel()
        panel.ignoresMouseEvents = true
        panel.takesKeyboard = false
        giveKeyboardBack()
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            guard !isOpen else { return }
            panel.orderOut(nil)
            orb.isRunning = false
        }
    }

    private func takeKeyboard() {
        panel.takesKeyboard = true
        if !panel.isKeyWindow { panel.makeKeyAndOrderFront(nil) }
        model.focuses += 1
    }

    /// For when it has gone to another app and nobody wanted that.
    public func keepKeyboard() { if isOpen, mode == .typing, !isAside, !panel.isKeyWindow { takeKeyboard() } }

    /// The field is already open, but another key was still on its way to the other app.
    package func giveKeys() { panel.giveKeys() }

    private func giveKeyboardBack() {
        guard panel.isKeyWindow else { return }
        // A window that leaves the screen loses the keyboard, and the app in front gets it back.
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// Called right before the app does something. Clicks must not land on our own windows, and letters go to whoever has the keyboard.
    public func stepAside(for step: Step) async {
        let isNeeded = step.needsKeyboard || step.opensMenu, opening = openings, end = ContinuousClock.now + .seconds(10)
        // Somebody who types the next request already would write into the other app from here on. So it waits until their hands are still.
        while isNeeded, panel.isKeyWindow, panel.typed + .milliseconds(300) > .now, .now < end { try? await Task.sleep(for: .milliseconds(20)) }
        guard isOpen, opening == openings else { return }
        waiting?.cancel()
        waiting = nil
        answer.close(for: .step)
        isAside = true
        panel.ignoresMouseEvents = true
        bubble.acceptClicks(false)
        guard mode == .typing else { return }
        menus = Self.menus().subtracting(hanging)
        guard isNeeded, panel.isKeyWindow else { return }
        giveKeyboardBack()
        for _ in 0..<60 {
            guard ownsKeyboard else { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Whether keys would come to us, as the Mac sees it. It takes a moment until the app in front has them again.
    private var ownsKeyboard: Bool {
        var app: CFTypeRef?, owner = pid_t()
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute as CFString, &app) == .success, let app else { return false }
        AXUIElementGetPid(app as! AXUIElement, &owner)
        return owner == getpid()
    }

    /// The windows of other apps at the height where menus open.
    private static func menus() -> Set<Int> {
        let height = Int(CGWindowLevelForKey(.popUpMenuWindow)), all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return Set(all.filter { $0[kCGWindowLayer] as? Int == height && $0[kCGWindowOwnerPID] as? pid_t != getpid() }.compactMap { $0[kCGWindowNumber] as? Int })
    }

    /// Called right after, however it went. Taking the keyboard closes a menu, and the next step may choose something in there. So it stays with the app for as
    /// long as one is open, and until it is clear that none is coming up. That takes a moment, but not when the person is typing again already.
    public func stepBack(after step: Step) {
        isAside = false
        guard isOpen, mode == .typing else { return }
        guard step.opensMenu || !hanging.isEmpty else { return takeKeyboard() }
        waiting = Task {
            let end = ContinuousClock.now + .milliseconds(300)
            while true {
                hanging = Self.menus().subtracting(menus)
                let isTyping = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < 0.05
                guard !hanging.isEmpty || .now < end && !isTyping else { return hearLetters() }
                try? await Task.sleep(for: .milliseconds(hanging.isEmpty ? 20 : 100))
                if Task.isCancelled { return }
            }
        }
    }

    /// The person types next. A menu that is still open would get their letters, and Return would choose something in there. So it closes now.
    private func hearLetters() {
        guard isOpen, mode == .typing, !isAside, waiting != nil else { return }
        waiting?.cancel()
        (waiting, hanging) = (nil, [])
        takeKeyboard()
    }

    private func emptyField() { (model.isEmpty, model.clears) = (true, model.clears + 1) }

    /// Return was pressed and the field is empty again. What was typed stays readable until it is done.
    private func enter() {
        model.isEmpty = true
        model.actions.entered()
        rest()
    }

    // MARK: What is going on

    public func loading(speech: Bool, picking: Bool) {
        loading = Loading(speech: speech, picking: picking)
        tellOrb()
        rest()
    }

    public func waits(_ reason: WaitingFor?, seconds: Double? = nil) {
        let immediate = model.isSmall && reason == .speech(afterUpdate: true)
        changeWait { $0.update(reason, seconds: seconds, at: .now, immediate: immediate) }
    }

    public func note(_ note: Trouble) {
        let text = Wording.trouble(note)
        panel.announce(text)
        changeWait { $0.showNote(text, words: words, at: .now) }
    }

    /// Until there is something to see, wake only when a line is due. A new estimate needn't move the bar between ticks.
    private func changeWait(_ change: (inout Waiting) -> Void) {
        let previous = wait
        change(&wait)
        guard previous.shown != wait.shown || previous.note != wait.note || previous.next != wait.next || previous.moves != wait.moves else { return }
        tick?.cancel()
        showWait(after: previous)
        guard wait.next != nil || wait.moves else { return }
        tick = Task {
            let interval = Duration.milliseconds(Look.isCalm ? 350 : 33)
            while !Task.isCancelled {
                let next = wait.moves ? min(wait.next ?? .now + interval, .now + interval) : wait.next
                guard let next else { return }
                do { try await Task.sleep(until: next, clock: .continuous) } catch { return }
                let previous = wait
                wait.advance(to: .now)
                showWait(after: previous)
            }
        }
    }

    private func showWait(after previous: Waiting) {
        if wait.shown == .answer, let share = wait.share, answer.isBusy {
            if answer.isHeld { answer.come(beside: ours) }
            if answer.model.text.isEmpty { answer.model.share = share }
        } else if answer.model.share != nil { answer.model.share = nil }
        if model.line.detail != nil, let share = wait.share { model.share = share }
        guard previous.shown != wait.shown || previous.note != wait.note else { return }
        if wait.note != nil || wait.shown != nil && !finished {
            clearMark()
            message?.cancel()
            message = nil
        }
        rest()
    }

    public func working(_ isWorking: Bool) { self.isWorking = isWorking; tellOrb() }

    /// Its colors turn faster while the app can't say anything yet. The drop is out while it points at something, and while it reads.
    private func tellOrb() { (orb.goal.isWorking, orb.goal.isHome) = (loading.isBusy || isWorking || answer.isBusy, !model.isSmall && !isPointing && !answer.isBusy) }

    public func microphone(isOn: Bool, ending: Bool = false, since: ContinuousClock.Instant = .now) {
        late?.cancel()
        silence = nil
        let small = expectsSound && (!ending || model.isSmall)
        morph { model.microphone = isOn ? .listening : small ? .waiting : .off }
        orb.goal.microphone = model.microphone
        orb.goal.awake = isOn ? 1 : 0
        orb.goal.level = 0
        tellOrb()
        let due = since + .seconds(1)
        microphoneIsLate = model.isSmall && !ending && .now >= due
        rest()
        guard model.isSmall, !ending, !microphoneIsLate else { return }
        late = Task { [weak self] in
            do { try await Task.sleep(until: due, clock: .continuous) } catch { return }
            guard !Task.isCancelled, let self else { return }
            microphoneIsLate = true
            rest()
        }
    }

    public func noSound(from name: String?) {
        guard model.isSmall, silence == nil else { return }
        clearMark()
        let text = if let name, !name.isEmpty { "No sound from \(name)" } else { "No sound from your microphone" }
        silence = text
        rest()
        panel.announce(text)
    }

    public func level(_ level: Float) {
        guard model.isMicrophoneOn else { return }
        orb.goal.level = level
        orb.goal.awake = max(0.4, min(1, max(orb.goal.awake * 0.995, 0.4 + level * 1.4)))
    }

    /// The words the app is working on. None when the request is over.
    public func heard(_ words: String) {
        let starts = self.words.isEmpty && !words.isEmpty
        if finished, !words.isEmpty, starts || Speech.plain(words) != Speech.plain(self.words) { clearMark() }
        self.words = words
        if wait.note != nil {
            if starts { waits(nil) } else { changeWait { $0.heard(words) } }
        }
        if words.isEmpty {
            answer.close(for: .end)
            hearLetters()
        } else {
            message?.cancel()
            message = nil
            // They went on to something else, so what was said about the last thing gets out of the way.
            if bubble.isNote { comeHome(after: 0) }
        }
        if message == nil { rest() }
    }

    /// They have to sign in first. It says so for as long as that takes, because until then nothing comes of what they say.
    public func theirTurn(_ isTheirs: Bool) {
        if isTheirs { clearMark() }
        isTheirTurn = isTheirs
        rest()
    }

    public func point(at control: Control?) {
        guard let control, let box = place(of: control) else { return comeHome(after: 0) }
        if bubble.isNote { bubble.hide() }
        answer.close(for: .step)
        send(to: box)
    }

    /// Says how long the drop takes until its ring is open there.
    @discardableResult private func send(to box: CGRect) -> Double {
        returning?.cancel()
        if isAtAnswer {
            answer.close(for: .step)
            answer.letGo()  // When it is part of the same request, the card stays without its ring.
        }
        return pointer.point(at: box, from: orbMiddle)
    }

    public func doing(_ step: Step) {
        if wait.note != nil { waits(nil) }
        if finished {
            clearMark()
            rest()
        }
    }

    public func did(_ step: Step) {
        guard step.action != .answer else { return }
        if let box = step.control.flatMap(place) { pointer.press(at: box) }
        model.pulses += 1
        orb.goal.pulses += 1
        comeHome(after: 0.35)  // If there is a second step, the drop flies there directly.
    }

    public func allDone() {
        guard !finished, !words.isEmpty, model.isEmpty, message == nil, silence == nil, wait.note == nil, choices == 0, !isTheirTurn else { return }
        finished = true
        show(BarModel.Line(kind: .words, text: words))
        model.mark(true)
        markTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            markTimer = nil
            model.mark(false)
            rest()
        }
    }

    private func clearMark() {
        markTimer?.cancel()
        markTimer = nil
        finished = false
        model.mark(false, atOnce: true)
    }

    /// Says what went wrong right beside the control, or in the pill when it isn't about anything on screen. `site` is where they are.
    public func trouble(_ trouble: Trouble, at control: Control? = nil, on site: String? = nil) {
        clearMark()
        waits(nil)
        let box = control.flatMap(place), text = Wording.trouble(trouble, at: box == nil ? nil : control, on: site, isTyping: mode == .typing), time = Wording.time(for: text)
        // The next thing they type is for that page, and a password has no place in our field.
        if trouble == .signIn { giveKeyboardBack() }
        panel.announce(box == nil ? text : "\(Page.plain(control?.name ?? "")): \(text)")
        answer.close(for: .end)
        guard let box else {
            comeHome(after: 0)
            return say(text, symbol: "exclamationmark.circle", for: time)
        }
        let flight = send(to: box)
        // Only what can't be used shakes its head. When they may mean something, there is nothing wrong with it.
        if ![.notFound, .notUnderstood, .doneAlready, .tooManySteps, .cannotGoOn].contains(trouble) { pointer.refuse(after: flight) }
        bubble.show(.note(text), beside: Look.flip(box), avoiding: taken, after: flight)
        comeHome(after: flight + time)
        rest()
    }

    /// Asks right beside the control, or above the orb when the question isn't about anything on screen. Whoever holds the keys to talk isn't heard after
    /// letting go, so they have to hold them again. With `asksAlways` there will be another one before the next search on the web.
    public func ask(_ question: Question, holdsKeys: Bool = false, asksAlways: Bool = false) {
        clearMark()
        waits(nil)
        returning?.cancel()
        hearLetters()
        answer.close(for: .step)
        var card = Wording.question(question, isTyping: mode == .typing, holdsKeys: holdsKeys, asksAlways: asksAlways)
        card.asked = question
        choices = card.choices.count
        let list = card.choices.count > 1 ? card.choices.enumerated().map { " \($0 + 1): \($1)." }.joined() : ""
        panel.announce("\(card.text) \(card.hint)\(list)")
        if let box = question.control.flatMap(place) {
            let flight = send(to: box)
            bubble.show(.question(card), beside: Look.flip(box), avoiding: taken, after: flight)
        } else {
            bubble.show(.question(card), beside: taken, avoiding: .zero)
        }
        rest()
    }

    public func askingIsOver() {
        choices = 0
        bubble.hide()
        comeHome(after: 0.35)
        rest()
    }

    // MARK: Answers

    /// An answer about the window with this title, as far as it is written. It begins with an empty text, for as long as the window is being read. Then it comes again and
    /// again while it gets longer, and a last time when it is whole. From then on it stays, also when the orb goes. `lookUp` is what to look up on the web when the window
    /// doesn't say it, and the whole answer gets a button for that. `source` counts for the first one and for the whole one.
    public func answer(_ text: String, about title: String, isWhole: Bool, lookUp: String? = nil, from source: Source = .all) {
        guard isOpen else { return }
        clearMark()
        answer.write(text, about: title, isWhole: isWhole, lookUp: lookUp, from: source, beside: ours)
        tellOrb()
        rest()
        guard answer.isHeld, text.isEmpty else { return }
        Task {
            try? await Task.sleep(for: Answer.late)
            rest()
        }
    }

    /// Around the line that an answer comes from, the ring stays for as long as the card. The orb has its drop back before that, because they may be talking to it again.
    private func mark(_ line: CGRect?) -> Double {
        isAtAnswer = line != nil
        guard let line else { return pointer.point(at: nil, from: Self.nowhere) }
        returning?.cancel()
        let flight = pointer.point(at: line, from: orbMiddle)
        Task {
            try? await Task.sleep(for: .seconds(flight + 0.2))
            guard isAtAnswer else { return }
            isPointing = false
            tellOrb()
        }
        return flight
    }

    /// Takes it away, whole or not. For Esc, and for when the screen is locked.
    public func answerIsOver() { answer.close(for: .hand) }

    /// Whether there is an answer on the screen, or one on its way.
    public var hasAnswer: Bool { answer.isOpen }

    // MARK: Pointing and saying

    /// Where a control is, if it can be seen. Commands in a closed menu can't, and neither can what is scrolled out of sight.
    private func place(of control: Control) -> CGRect? {
        let box = CGRect(control.box)
        return control.isSeen && box.width > 0 && box.height > 0 && NSScreen.screens.contains { $0.frame.intersects(Look.flip(box)) } ? box : nil
    }

    /// The drop goes back into the orb after this long, unless it is sent somewhere else before.
    private func comeHome(after seconds: Double) {
        returning?.cancel()
        returning = Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            // The card and the drop beside it stay for as long as the question is open.
            guard !Task.isCancelled, choices == 0 else { return }
            bubble.hide()
            if !isAtAnswer { pointer.point(at: nil, from: orbMiddle) }
        }
    }

    private func say(_ text: String, symbol: String, for seconds: Double) {
        guard !text.isEmpty else { return }
        message?.cancel()
        show(BarModel.Line(kind: .news, text: text, symbol: symbol))
        message = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            message = nil
            // When nobody is heard any more it is about to close, so what it said last can stay.
            if mode == .typing || model.isMicrophoneOn || !words.isEmpty { rest() }
        }
    }

    /// What the pill says when there is no news.
    private func rest() {
        guard message == nil, !model.isDone else { return }
        if let note = wait.note { return show(note) }
        if isTheirTurn, model.isEmpty { return show(BarModel.Line(text: Wording.theirTurn, breathes: true)) }
        if answer.isLate, model.isEmpty { return show(BarModel.Line(text: Wording.reading, breathes: true)) }
        if let silence { return show(BarModel.Line(text: silence)) }
        let line = finished ? "" : words
        show(loading.line(mode, microphone: model.isMicrophoneOn, words: model.isEmpty ? line : nil, choices: choices, isHeld: answer.isHeld, wait: finished ? nil : wait.shown, late: microphoneIsLate))
    }

    struct Loading {
        var speech = false, picking = false
        var isBusy: Bool { speech || picking }

        func line(_ mode: Mode, microphone: Bool, words: String? = "", choices: Int = 0, isHeld: Bool = false, wait: WaitingFor? = nil, late: Bool = false) -> BarModel.Line {
            if let wait, let words, let detail = Wording.detail(wait) {
                if case .speech(let updated) = wait {
                    if speech, mode == .talking, words.isEmpty, microphone || updated { return BarModel.Line(text: Wording.speech, detail: detail) }
                } else if mode == .typing {
                    return BarModel.Line(text: "Type what to do", detail: detail)
                } else if !words.isEmpty {
                    return BarModel.Line(kind: .words, text: words, detail: detail)
                }
            }
            if let words, !words.isEmpty { return BarModel.Line(kind: .words, text: words, symbol: isBusy ? "hourglass" : nil, breathes: isBusy || mode == .typing || isHeld) }
            if mode == .typing { return BarModel.Line(text: choices == 0 ? "Type what to do" : choices == 1 ? "Type yes or no" : "Type its name") }
            if microphone { return BarModel.Line(text: "Listening") }
            return late ? BarModel.Line(text: "Turning on the microphone", breathes: true) : BarModel.Line()
        }
    }

    private func show(_ line: BarModel.Line) {
        guard line != model.line else { return }
        if line.detail != model.line.detail || line.text.isEmpty != model.line.text.isEmpty {
            morph {
                model.line = line
                model.share = line.detail == nil ? nil : wait.share
                keepInView()
            }
            return
        }
        withAnimation(Look.isCalm ? nil : Look.words) { model.line = line }
    }

    /// Everything that changes in here changes shape together.
    private func morph(_ change: () -> Void) { withAnimation(Look.isCalm ? Look.calm : Look.morph, change) }

    // MARK: Place

    private static let placeKey = "place"

    /// The bottom middle of the screen in use, or where the person last dropped it.
    private func place() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let room = screen.visibleFrame
        var x = room.midX, y = room.minY + Look.aboveBottom
        if let saved = UserDefaults.standard.array(forKey: Self.placeKey) as? [Double], saved.count == 2 { (x, y) = (screen.frame.minX + saved[0] * screen.frame.width, screen.frame.minY + saved[1] * screen.frame.height) }
        x = min(max(x, screen.frame.minX + 60), screen.frame.maxX - 60)
        y = min(max(y, screen.frame.minY), screen.frame.maxY - 140)
        panel.setFrameOrigin(CGPoint(x: x - Look.panel.width / 2, y: y - Look.belowPill))
    }

    private func drag(_ event: NSEvent) {
        isMoved = true
        panel.performDrag(with: event)
    }

    private func keepInView() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        // The orb can be dropped so low that even the first line would be outside the screen.
        let bottom = screen.frame.minY - Look.belowPill
        if panel.frame.minY < bottom { panel.setFrameOrigin(CGPoint(x: panel.frame.minX, y: bottom)) }
        let room = screen.frame.offsetBy(dx: -panel.frame.midX, dy: 0)
        if room != model.room { model.room = room }
        let lift = model.line.detail == nil ? 0 : Look.lift(bottom: panel.frame.minY, in: screen.frame)
        if lift != model.lift { model.lift = lift }
    }

    /// Only once it closes, because macOS doesn't say when they let go of it.
    private func keepPlace() {
        guard isMoved, let screen = panel.screen ?? NSScreen.main else { return }
        isMoved = false
        let x = (panel.frame.midX - screen.frame.minX) / screen.frame.width, y = (panel.frame.minY + Look.belowPill - screen.frame.minY) / screen.frame.height
        UserDefaults.standard.set([x, y], forKey: Self.placeKey)
    }

    /// The orb and the pill, which nothing else may cover.
    private var ours: CGRect {
        let frame = model.pillFrame.union(model.orbFrame.insetBy(dx: Look.orbRoom / 2 - Look.orbRadius, dy: Look.orbRoom / 2 - Look.orbRadius))
        return CGRect(x: panel.frame.minX + frame.minX, y: panel.frame.maxY - frame.maxY, width: frame.width, height: frame.height).insetBy(dx: -8, dy: -8)
    }

    /// With the answer, unless they have moved that somewhere else. What the app says or asks goes beside both.
    private var taken: CGRect { hasAnswer && answer.box.intersects(ours.insetBy(dx: -20, dy: -20)) ? ours.union(answer.box) : ours }

    private var orbMiddle: CGPoint { isOpen ? CGPoint(x: panel.frame.minX + model.orbFrame.midX, y: panel.frame.maxY - model.orbFrame.midY) : Self.nowhere }
    /// Without an orb there is no flight, and the ring only comes and goes.
    private static let nowhere = CGPoint(x: CGFloat.infinity, y: .infinity)

    /// The panel is larger than what can be seen. Clicks next to the orb belong to whatever is behind it. This asks for the mouse all the time, because macOS
    /// doesn't tell us where it goes while one of our own windows is in front.
    private func watchMouse() {
        mouse = Task {
            while !Task.isCancelled {
                if NSEvent.pressedMouseButtons == 0 { lookAtMouse() }  // What somebody is dragging goes on to where they drop it.
                try? await Task.sleep(for: .milliseconds(20))
            }
        }
    }

    private func lookAtMouse() {
        if isMoved { keepInView() }
        let mouse = NSEvent.mouseLocation, point = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
        let takes = model.takesClick(at: point) && !isAside
        if panel.ignoresMouseEvents == takes { panel.ignoresMouseEvents = !takes }
        bubble.acceptClicks(!isAside && bubble.takesClick(at: mouse))
    }
}

extension CGRect {
    init(_ box: Box) { self.init(x: box.x, y: box.y, width: box.width, height: box.height) }
}
