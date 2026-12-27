import AppKit
import Core
import Stage
import SwiftUI
import SystemConfiguration

/// What is in the window for reporting a problem. The app can't send anything, so all it does is to fill in a form: in the person's own browser, on the clipboard or in a file.
@MainActor @Observable final class Reporting {
    private(set) var requests: [Report.Request] = []
    var chosen: Int? { didSet { if chosen != oldValue { fill() } } }
    var keepsNames = false { didSet { if keepsNames != oldValue { fill() } } }
    /// Whether all of it is shown.
    var isOpen = false
    /// This is what is sent, and nothing else is.
    var report = Report(versions: Reporting.versions, mac: Reporting.mac)
    /// The way the app has filled it in.
    @ObservationIgnored private lazy var filled = report
    @ObservationIgnored private var isSaving = false
    /// What has become of it.
    private(set) var note = ""

    /// Called whenever the window comes to the front. A new request is most likely the one they mean, except when they have already begun to write about another one.
    func show(_ recent: [Report.Request]) {
        guard recent.first?.id != requests.first?.id else { return }
        requests = recent
        if report == filled || !recent.contains(where: { $0.id == chosen }) { chosen = recent.first?.id }
    }

    private func fill() {
        let expected = report.expected
        filled.expected = expected
        let hasChanged = report != filled
        filled = requests.first { $0.id == chosen }.map { Report(about: $0, keepsNames: keepsNames, besides: Self.names, versions: Self.versions, mac: Self.mac) } ?? Report(versions: Self.versions, mac: Self.mac)
        report = filled
        report.expected = expected
        note = ""
        // They may have taken something out that is in there again.
        if hasChanged { say("The app has filled in the report again, so what you had changed in it is gone.") }
    }

    func goOn() {
        let (address, rest) = report.link()
        guard open(address) else { return say("Your browser didn\u{2019}t open. You can copy the report instead.") }
        if let rest { put(rest) }
        say(rest == nil ? "Your browser has the report now. Read it through once more, then post it there."
            : "Your browser has the report now, but it was too long for a link. The rest is on your clipboard. Paste it into the last box on that page.")
    }

    func openForms() { if !open(Report.forms) { say("Your browser didn\u{2019}t open. You can find the forms at \(Report.home).") } }

    func copy() {
        put(report.text)
        say("The report is on your clipboard.")
    }

    /// Not with `runModal`, which holds up the whole app, as it did with questions. Nobody could quit it, and when they have said "save" out loud, nothing else would be heard until they click.
    func save() {
        guard !isSaving else { return }
        isSaving = true
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(appName) report.txt"
        panel.begin { [self] answer in
            isSaving = false
            guard answer == .OK, let file = panel.url else { return }
            do {
                try report.text.write(to: file, atomically: true, encoding: .utf8)
                say("The report is saved.")
            } catch { say("It couldn\u{2019}t be saved there.") }
        }
    }

    private func open(_ address: String) -> Bool { URL(string: address).map(NSWorkspace.shared.open) ?? false }

    /// Only for this Mac. Otherwise it would turn up on their phone as well.
    private func put(_ text: String) {
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(text, forType: .string)
    }

    func say(_ text: String) {
        note = text
        AccessibilityNotification.Announcement(text).post()
    }

    // MARK: this Mac

    /// What they and their Mac are called. That is only there to be taken out.
    private static let names = [NSUserName(), NSFullUserName()] + [SCDynamicStoreCopyComputerName(nil, nil), SCDynamicStoreCopyLocalHostName(nil)].compactMap { $0 as String? }

    private static let versions = {
        let info = Bundle.main.infoDictionary ?? [:], system = ProcessInfo.processInfo.operatingSystemVersion
        return "\(appName) \(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?")), macOS \(system.majorVersion).\(system.minorVersion)" + (system.patchVersion > 0 ? ".\(system.patchVersion)" : "")
    }()

    private static let mac = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var chip = [UInt8](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &chip, &size, nil, 0)
        return "\(String(decoding: chip.prefix { $0 != 0 }, as: UTF8.self)), \(ProcessInfo.processInfo.physicalMemory >> 30) GB"
    }()
}

struct ReportView: View {
    @Bindable var reporting: Reporting
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { place in
                Form {
                    if reporting.requests.isEmpty { nothing } else {
                        requests
                        Section("What should have happened?") {
                            TextField("What should have happened?", text: $reporting.report.expected, prompt: Text("In your own words"), axis: .vertical).lineLimit(2...6).labelsHidden().focused($isWriting)
                        }
                        Section {
                            DisclosureGroup(isExpanded: $reporting.isOpen) {} label: { fold }.id("everything")
                            if reporting.isOpen { everything }
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(height: reporting.isOpen && !reporting.requests.isEmpty ? min(520, (NSScreen.main?.visibleFrame.height ?? 800) - 240) : nil)  // With all of it the window would be taller than some screens.
                .fixedSize(horizontal: false, vertical: true)
                .onChange(of: reporting.isOpen) { if reporting.isOpen { Task { place.scrollTo("everything", anchor: .top) } } }
            }
            if !reporting.requests.isEmpty { sending }
        }
        .frame(width: 480)
        .onAppear { isWriting = true }
    }

    /// What comes along shows without a click as well, as far as it isn't about the request.
    private var fold: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Everything in the report")
            if !reporting.isOpen { Text("\(reporting.report.versions), \(reporting.report.mac) and \(reporting.report.lines.split(separator: "\n").count) technical lines").font(.callout).foregroundStyle(.secondary) }
        }
    }

    private var nothing: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing to report yet").font(.headline)
                Text("When it does the wrong thing, come back here. The app remembers the last five things you asked for until it quits.").foregroundStyle(.secondary)
            }
            LabeledContent {
                Button("Open GitHub") { reporting.openForms() }.buttonBorderShape(.capsule)
            } label: {
                Text("Did it crash, or is it something else?")
                Text("There are forms for that on GitHub. They open in your browser.")
            }
            note
        }
    }

    private var requests: some View {
        Section {
            Picker("Which one went wrong?", selection: $reporting.chosen) {
                ForEach(reporting.requests) { request in
                    HStack {
                        Text(request.title).lineLimit(1)
                        Text("\(request.app), \(Self.ago(request))").foregroundStyle(.secondary).fixedSize()
                    }.tag(Int?.some(request.id))
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
        } header: { Text("Which one went wrong?") } footer: {
            Text(reporting.requests.contains(where: \.isHidden) ? "While there was a password field on the screen, the app only counted your words." : "The app forgets these when it quits.")
        }
    }

    @ViewBuilder private var everything: some View {
        Toggle(isOn: $reporting.keepsNames) {
            Text("Leave names in")
            Text("Without them, windows, files and people are called something like \u{201C}Row A (3 words)\u{201D}. Names help to find the mistake, but everybody can read them.")
        }
        .tint(Tint.rich)
        box("What you said or typed", $reporting.report.said)
        box("What it did", $reporting.report.happened)
        LabeledContent("App and macOS", value: reporting.report.versions)
        LabeledContent("Your Mac", value: reporting.report.mac)
        VStack(alignment: .leading, spacing: 6) {
            Text("Technical lines")
            TextEditor(text: $reporting.report.lines)
                .font(.system(size: 11, design: .monospaced))
                .frame(height: 180)
                .onKeyPress(keys: [.tab, "\u{19}"]) { press in  // Nobody needs one in there, and without a mouse there would be no way out.
                    if press.modifiers.contains(.shift) { NSApp.keyWindow?.selectPreviousKeyView(nil) } else { NSApp.keyWindow?.selectNextKeyView(nil) }
                    return .handled
                }
                .accessibilityLabel("Technical lines")
            Text("You can change what\u{2019}s in these boxes. What you said is in the technical lines as well.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func box(_ name: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name)
            TextField(name, text: text, axis: .vertical).lineLimit(1...8).labelsHidden()
        }
    }

    private var sending: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The app itself has no internet access, so sending this is up to you. \u{201C}Continue on GitHub\u{201D} opens a page in your browser with everything filled in. GitHub has it from then on, it stays in your browser\u{2019}s history, and posting it makes it public.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Copy") { reporting.copy() }
                Button("Save\u{2026}") { reporting.save() }
                Spacer()
                Button("Continue on GitHub") { reporting.goOn() }.buttonStyle(.borderedProminent).tint(Tint.button[0]).keyboardShortcut(.return, modifiers: .command)
            }
            .buttonBorderShape(.capsule)
            note.fixedSize(horizontal: false, vertical: true)
        }
        .padding(EdgeInsets(top: reporting.isOpen ? 14 : 4, leading: 30, bottom: 20, trailing: 30))
        .overlay(alignment: .top) { if reporting.isOpen { Divider() } }
    }

    @ViewBuilder private var note: some View { if !reporting.note.isEmpty { Label(reporting.note, systemImage: "info.circle").foregroundStyle(Tint.rich) } }

    private static func ago(_ request: Report.Request) -> String {
        let minutes = Int((ContinuousClock.now - request.when) / .seconds(60))
        return minutes < 1 ? "just now" : minutes < 60 ? "\(minutes) min ago" : minutes < 1440 ? "\(minutes / 60) h ago" : "\(minutes / 1440) d ago"
    }
}
