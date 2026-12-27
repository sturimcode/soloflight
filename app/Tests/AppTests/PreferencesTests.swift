import Core
import SwiftUI
import Testing
@testable import App

@MainActor @Suite struct PreferencesTests {
    @Test func settingsAreOnlyAsHighAsTheScreen() {
        func height(_ limit: CGFloat) -> CGFloat {
            NSHostingController(rootView: AtMost(height: limit) { Form { ForEach(0..<9) { Text("Row \($0)") } }.formStyle(.grouped).frame(width: 480) }).sizeThatFits(in: .zero).height
        }
        let whole = height(5000)
        #expect(whole < 5000 && height(whole) == whole && height(200) == 200)
    }

    /// The colors have to be those of the window, or nobody can read it at night.
    @Test func theCreditsHaveTheirLinks() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Bundle/Credits.md"), written = try String(contentsOf: file, encoding: .utf8), text = Words.credits(written)
        var links: [URL] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { all, _, _ in
            if let link = all[.link] as? URL { links.append(link) }
            #expect(all[.foregroundColor] as? NSColor == .labelColor && all[.font] as? NSFont == .systemFont(ofSize: 11))
        }
        #expect(!links.isEmpty && links.count == written.components(separatedBy: "](").count - 1 && links.allSatisfy { $0.scheme == "https" } && !text.string.contains("](") && text.string.contains("\n\n"))
    }

    /// Until somebody has said something about it, it asks once. Whoever switches the question on in Settings wants it every time.
    @Test func theSwitchForSearchesOnTheWebStaysOn() throws {
        let kept = try #require(UserDefaults(suiteName: "nobody"))  // Nothing is written to the disk here.
        #expect(Choices.beforeWeb(kept) == .once)
        for (usesBrowser, asks) in [(true, Brain.Asking.never), (false, .always)] {
            kept.register(defaults: [Choices.usesBrowser: usesBrowser])
            #expect(Choices.beforeWeb(kept) == asks)
        }
        kept.register(defaults: [:])
    }
}
