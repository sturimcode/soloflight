import Core
import Eyes
import Stage
import Supply
import SwiftUI

/// Where somebody is in the first window, and what they have done there.
@MainActor @Observable final class Setup {
    /// The pages, in their order. Most people will talk and type, so they do both once. Typing comes first, because it works right away, and by the time they are back from System Settings the speech model
    /// is usually here.
    ///
    /// People pass three of them once, and whoever quits in between goes on where they were. The rest only depends on what is still missing, also much later, when somebody takes a permission back.
    enum Step {
        case hello, type, allow, talk, microphone, wait, ready

        /// How many pages people pass once: the first one, and the two to try it on.
        static let once = 3

        init(passed: Int, isAllowed: Bool, isDeaf: Bool, isReady: Bool) {
            self = passed < 1 ? .hello : passed < 2 ? .type : !isAllowed ? .allow : passed < Step.once ? .talk : isDeaf ? .microphone : isReady ? .ready : .wait
        }

        /// Whoever wants to talk and was never asked about the microphone doesn't get any further either. That is so on a new Mac.
        @MainActor init(passed: Int, isFinished: Bool, isTyping: Bool, _ readiness: Readiness) {
            self.init(passed: passed, isAllowed: readiness.canPress, isDeaf: !isTyping && readiness.microphone != .authorized, isReady: isFinished ? readiness.canStart(typing: isTyping) : readiness.isReady(typing: isTyping))
        }
    }

    let choices: Choices, readiness: Readiness, supply: Supply
    private(set) var passed: Int { didSet { UserDefaults.standard.set(passed, forKey: "setup") } }
    /// They have been through it once.
    private(set) var isFinished: Bool
    /// The keys on the last page light up while somebody presses them.
    var isPressed = false
    /// After a restart the keys do nothing until the app is open again. So for new people that is switched on, on the page that shows them the keys, and there they can also leave it out.
    var opensAtLogin: Bool {
        get { wish ?? (!isFinished || choices.opensAtLogin) }
        set { wish = newValue }
    }
    private var wish: Bool?
    /// The page at the last look. The models get ready in between two of them, so one look alone doesn't see it.
    @ObservationIgnored private var lastStep = Step.ready

    init(_ choices: Choices, _ readiness: Readiness, _ supply: Supply) {
        let isFinished = UserDefaults.standard.bool(forKey: "hasPracticed")
        (self.choices, self.readiness, self.supply, self.isFinished) = (choices, readiness, supply, isFinished)
        passed = isFinished ? Step.once : UserDefaults.standard.integer(forKey: "setup")
    }

    var step: Step { Step(passed: passed, isFinished: isFinished, isTyping: choices.onlyTypes, readiness) }

    /// Whether the last thing that was missing has come since this was asked before.
    func isNewlyReady() -> Bool {
        defer { lastStep = step }
        return step == .ready && lastStep != .ready
    }

    /// The download begins with the first button, so most of it is over by the time anybody needs it.
    func begin() {
        supply.fetch()
        passed = 1
    }

    func hasTyped() { passed = 2 }

    /// Or they have skipped that. Without the microphone both shortcuts open the field until they ask to talk from the orb or the menu.
    func hasTalked() {
        choices.onlyTypes = readiness.microphone != .authorized
        passed = Step.once
    }

    /// Whoever says no to it doesn't want to talk now, so that is the end of that page.
    func askForMicrophone() {
        Task {
            await readiness.askForMicrophone()
            if step == .talk, readiness.microphone != .authorized { hasTalked() }
        }
    }

    func back() { passed = step == .allow ? 1 : max(0, passed - 1) }
    func startOver() { passed = 0 }

    /// The window is closed. Whoever was on the last page is through, and whoever only wanted to see it all again still is.
    func isClosed() {
        if step == .ready {
            choices.opensAtLogin = opensAtLogin
            (isFinished, wish) = (true, nil)
        }
        guard isFinished else { return }
        UserDefaults.standard.set(true, forKey: "hasPracticed")
        passed = Step.once
        lastStep = step  // They have just put the window away, so it doesn't come back for the page this leads to.
    }
}

struct SetupView: View {
    let setup: Setup, practice: Practice
    /// A page has come up.
    let turned: (Setup.Step) -> Void
    let again: () -> Void, allow: () -> Void, close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var isCalm
    private var choices: Choices { setup.choices }
    private var readiness: Readiness { setup.readiness }
    private var icon: NSImage { NSApp.applicationIconImage }
    private var back: () -> Void { { setup.back() } }

    var body: some View {
        ZStack { page.id(setup.step).transition(.opacity) }
            .animation(isCalm ? nil : .easeInOut(duration: 0.25), value: setup.step)
            .onChange(of: setup.step, initial: true) { turned(setup.step) }
            .onChange(of: setup.step) { AccessibilityNotification.ScreenChanged().post() }  // Some pages turn by themselves, and somebody who only listens wouldn't know.
    }

    @ViewBuilder private var page: some View {
        switch setup.step {
        case .hello: HelloPage(line: line ?? once, press: { setup.begin() })
        case .type: TryPage(practice: practice, text: lamp(isToType: true), line: line, next: { setup.hasTyped() }, again: again, back: back)
        case .allow: AllowPage(page: Permission.Page(), state: readiness.isPartial ? .partly : readiness.isStuck ? .stuck : readiness.isWaiting ? .waits : .asks, icon: icon, line: line, open: allow, back: setup.isFinished ? nil : back)
        case .talk where readiness.isDeaf: MicrophonePage(icon: icon, line: line, open: { Permission.open("Privacy_Microphone") }, type: { setup.hasTalked() }, back: back)
        case .talk:
            TryPage(practice: practice, says: practice.isListening ? "Now say" : "Next, say", text: lamp(isToType: false), line: line, ask: readiness.microphone == .notDetermined ? { setup.askForMicrophone() } : nil,
                    next: { setup.hasTalked() }, again: again, back: back)
        case .microphone:
            let isAsked = readiness.isDeaf
            MicrophonePage(isAsked: isAsked, icon: icon, line: line, open: { if isAsked { Permission.open("Privacy_Microphone") } else { Task { await readiness.askForMicrophone() } } }, type: { choices.onlyTypes = true })
        case .wait:
            let wait = Words.wait(for: setup.supply.state, speech: choices.onlyTypes ? .ready : readiness.speech, picking: readiness.picking, trouble: readiness.trouble)
            WaitPage(share: Words.share(setup.supply.state), title: wait.title, text: wait.text, button: wait.button, press: { setup.supply.fetch(); readiness.tryAgain() },
                     type: !choices.onlyTypes && readiness.speech == .broken ? { choices.onlyTypes = true } : nil, back: setup.isFinished ? nil : back)
        case .ready: ReadyPage(talk: choices.talk, isTyping: choices.onlyTypes, isPressed: setup.isPressed, opensAtLogin: Bindable(setup).opensAtLogin, close: close)
        }
    }

    /// What it says before anybody has begun.
    private var once: DownloadLine? { setup.supply.state == .missing ? DownloadLine(text: Words.once(setup.supply.left, memory: Int(ProcessInfo.processInfo.physicalMemory >> 30))) : nil }

    private var line: DownloadLine? {
        Words.line(setup.supply.state).map { line in DownloadLine(share: line.share, text: line.text, retry: line.canRetry ? { setup.supply.fetch() } : nil) }
    }

    private func lamp(isToType: Bool) -> String { Words.lamp(practice, isToType: isToType, microphone: readiness.microphone, speech: readiness.speech, in: setup.supply.secondsLeft(for: .speech)) }
}
