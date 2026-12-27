import Session
import Stage
import SwiftUI

struct PreferencesView: View {
    @Bindable var choices: Choices
    @Bindable var versions: Versions
    let keys: Keys
    /// Puts a new shortcut to work. Says what is wrong with it, if anything is.
    let change: (Keys.Name, Keys.Combo) -> String?
    let log: () -> Void, look: () -> Void
    private static let logs = [Choices.log, Choices.log.olderLog]
    @State private var hasLog = Self.logs.contains { FileManager.default.fileExists(atPath: $0.path) }

    var body: some View {
        AtMost(height: (NSScreen.main?.visibleFrame.height ?? 800) - 50) {  // With the title bar it would be taller than a small screen.
            form.formStyle(.grouped).frame(width: 480)
        }
    }

    private var form: some View {
        Form {
            Section("Shortcuts") {
                ShortcutRow(name: "Talk", text: "Press it and talk, or just start typing. Hold it down and it listens until you let go.", combo: choices.talk, keys: keys) { change(.talk, $0) }
                ShortcutRow(name: "Type", text: "Opens the text field right away, with the microphone off.", combo: choices.type, keys: keys) { change(.type, $0) }
                LabeledContent("Stop everything") { Text("Esc").foregroundStyle(.secondary) }
                Toggle(isOn: $choices.opensAtLogin) {
                    Text("Open \(appName) when I log in")
                    Text("The shortcuts only work while it\u{2019}s open.")
                }
                .tint(Tint.rich)
            }
            Section("Privacy") {
                LabeledContent {
                    Label("Blocked", systemImage: "lock.fill").foregroundStyle(Tint.rich)
                } label: {
                    Text("Internet")
                    Text("macOS blocks every connection from the moment \(appName) opens. Only a small separate program can go online, to download the models and, if you want, to look for new versions.")
                }
                Toggle(isOn: $versions.isWanted) {
                    Text("Look for new versions once a day")
                    Text("Asks soloflight.dev for the number of the newest version. Nothing else is sent.")
                }
                .tint(Tint.rich)
                .onChange(of: versions.isWanted, look)
                Toggle(isOn: $choices.asksBeforeWeb) {
                    Text("Ask before a web search")
                    Text("\(appName) looks things up by typing them into your own browser, and your browser is online.")
                }
                .tint(Tint.rich)
                Toggle(isOn: $choices.keepsLog) {
                    Text("Keep a log")
                    Text("Writes down what you said, what happened, and names from your screen, like buttons, files or people. That helps to find out why something went wrong. The file stays on this Mac. What you say is left out while a password field is on screen.")
                }
                .tint(Tint.rich)
                .onChange(of: choices.keepsLog) {
                    log()
                    hasLog = hasLog || choices.keepsLog
                }
                if hasLog {
                    HStack {
                        Spacer()
                        Button("Show Log") { NSWorkspace.shared.activateFileViewerSelecting(Self.logs.filter { FileManager.default.fileExists(atPath: $0.path) }) }
                        // While it is switched on it goes on in a new file.
                        Button("Move Log to Trash") {
                            for file in Self.logs { try? FileManager.default.trashItem(at: file, resultingItemURL: nil) }
                            hasLog = false
                        }
                    }
                }
            }
            Section("Models") {
                LabeledContent("Turns speech into words", value: "Parakeet v3")
                LabeledContent("Picks what to press", value: "Qwen3.5 4B")
            }
        }
    }
}

/// As high as what is in it, up to a limit. Then a form scrolls.
struct AtMost: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: size.width, height: min(size.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
}

/// Click it, then press the new keys.
private struct ShortcutRow: View {
    let name: String, text: String, combo: Keys.Combo
    let keys: Keys
    let change: (Keys.Combo) -> String?
    @State private var monitor: Any?
    @State private var problem: String?

    var body: some View {
        LabeledContent {
            Button(monitor == nil ? combo.symbols : "Press the new keys") { monitor == nil ? listen() : stop() }
                .buttonBorderShape(.capsule)
                .accessibilityLabel("\(name) shortcut")
                .accessibilityValue(combo.symbols)
        } label: {
            Text(name)
            Text(problem ?? text).foregroundStyle(problem == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
        }
        .onDisappear(perform: stop)
        // Both shortcuts are off until the new keys are pressed, and in another app nobody would know why.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stop() }
    }

    private func listen() {
        problem = nil
        for name in [Keys.Name.talk, .type] { keys.pause(name) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.control, .option, .shift, .command]), isFunction = (event.specialKey?.unicodeScalar.value).map { (0xF704...0xF726).contains($0) } ?? false
            if event.keyCode == 53, flags.isEmpty { stop(); return nil }
            guard !flags.subtracting(.shift).isEmpty || isFunction else {
                problem = "Add Control, Option or Command, or typing would set it off."
                return nil
            }
            stop()
            problem = change(Keys.Combo(code: UInt32(event.keyCode), flags: flags.rawValue))
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        for name in [Keys.Name.talk, .type] { keys.resume(name) }
    }
}
