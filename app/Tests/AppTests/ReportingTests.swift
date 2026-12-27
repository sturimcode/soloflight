import Core
import SwiftUI
import Testing
@testable import App

/// Which request the window is about, and what happens to what they have written.
@MainActor @Suite struct ReportingTests {
    private func request(_ id: Int) -> Report.Request { Report.Request(id: id, app: "Mail", words: "\(.said("reply to number \(id)"))", entries: [Report.Entry(at: 0, line: "heard \(.name("Lunch with Nora", .row))")]) }

    @Test func whoeverTriesItOnceMoreSeesTheNewOne() {
        let reporting = Reporting()
        reporting.show([])
        #expect(reporting.chosen == nil && reporting.report.said == "" && !reporting.report.mac.isEmpty)
        reporting.show([request(1)])
        #expect(reporting.chosen == 1 && reporting.report.said == "reply to number 1" && reporting.report.lines.contains("Row A (3 words)"))
        reporting.show([request(2), request(1)])
        #expect(reporting.chosen == 2 && reporting.report.said == "reply to number 2")
        // They look at the older one, and only go somewhere else for a moment.
        reporting.chosen = 1
        reporting.show([request(2), request(1)])
        #expect(reporting.chosen == 1 && reporting.report.said == "reply to number 1" && reporting.note.isEmpty)
    }

    /// Whoever writes about one may go and talk to the app in between, and even do so into this window.
    @Test func whatTheyWriteAboutStays() {
        let reporting = Reporting()
        reporting.show([request(2), request(1)])
        reporting.chosen = 1
        reporting.report.expected = "It should have replied"
        reporting.show([request(3), request(2), request(1)])
        #expect(reporting.chosen == 1 && reporting.requests.map(\.id) == [3, 2, 1] && reporting.report.said == "reply to number 1")
        // They pick another one after all. What should have happened is still theirs.
        reporting.chosen = 3
        #expect(reporting.report.said == "reply to number 3" && reporting.report.expected == "It should have replied" && reporting.note.isEmpty)
        // The app only remembers five.
        reporting.show((4...8).reversed().map(request))
        #expect(reporting.chosen == 8 && reporting.report.said == "reply to number 8" && reporting.report.expected == "It should have replied")
    }

    /// They have taken something out by hand, and now it is in there again. They have to know.
    @Test func fillingItInAgainIsSaid() {
        let reporting = Reporting()
        reporting.show([request(1)])
        reporting.keepsNames = true
        #expect(reporting.report.lines.contains("Lunch with Nora") && reporting.note.isEmpty)
        reporting.keepsNames = false
        #expect(!reporting.report.lines.contains("Nora") && reporting.note.isEmpty)
        reporting.report.said = "reply"
        reporting.keepsNames = true
        #expect(reporting.report.said == "reply to number 1" && reporting.note.contains("is gone"))
        reporting.keepsNames = false
        #expect(reporting.note.isEmpty)
    }

    /// macOS keeps pictures of windows that it may open again, on the disk. This one shows what they said.
    @Test func noPictureOfItIsKept() {
        for isPlain in [true, false] { #expect(!Conductor.window("Report a Problem", isPlain: isPlain, NSHostingController(rootView: Text("reply to Theo"))).isRestorable) }
    }
}
