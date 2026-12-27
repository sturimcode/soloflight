import AppKit
import Dispatch
import Synchronization
import Testing
@testable import Eyes

/// Only one recording can answer at a time.
extension ReaderTests {
    @Suite struct OthersTests {
        @Test func anAppGoesByTheNameOfItsFile() {
            for (file, own, name) in [("/Applications/Marsh Studio Code.app", "Code", "Marsh Studio Code"), ("/Applications/marsh.us.app", "Marsh", "marsh.us"),
                                      ("/Applications/Lantern.app/Wrapper/LanternPhone.app", "Lantern", "Lantern"), ("/usr/local/bin/lantern", "lantern", "lantern")] {
                #expect(NSRunningApplication.name(of: URL(filePath: file), own: own) == name)
            }
            #expect(NSRunningApplication.name(of: nil, own: "Lantern") == "Lantern")
            for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == "com.apple.finder" { #expect(app.name == "Finder") }
        }

        /// The first app needs the second to answer first. Only the first window of the third app answers in time, and nobody waits for the rest.
        @Test func allAppsShareOneWait() {
            // Other tests can keep all threads busy for seconds. Then there is more time for the same.
            for milliseconds in [400, 3000, 20000] {
                let second = DispatchSemaphore(value: 0), last = DispatchSemaphore(value: 0), isOver = Mutex(false)
                let open = Eyes.together(3, until: .now() + .milliseconds(milliseconds)) { i, offer in
                    if i == 0, second.wait(timeout: .now() + .seconds(30)) == .timedOut { return }
                    if i == 1 { second.signal() }
                    offer(0, [i])
                    if i == 2 {
                        _ = last.wait(timeout: .now() + .seconds(60))
                        isOver.withLock { $0 = true }
                        offer(1, [3])
                    }
                }
                let waited = isOver.withLock(\.self)
                last.signal()
                #expect(!waited)
                if open.found != [0, 1, 2], milliseconds < 20000 { continue }
                #expect(open.found == [0, 1, 2] && open.isPartial)
                return
            }
        }

        /// The title came back in time. The tabs in that window, or the windows after it, take too long.
        @Test(arguments: [true, false]) func aSlowAppKeepsTheTitlesItGaveInTime(tabs: Bool) {
            let app = Recording.Element(values: ["AXWindows": .list(tabs ? [.element(1)] : [.element(1), .element(2)])], actions: [])
            let window = Recording.Element(values: ["AXRole": .text("AXWindow"), "AXTitle": .text("Trail Guide"), "AXChildren": .list(tabs ? [.element(2)] : [])], actions: [])
            let offered = titles([app, window, window], frozenFrom: 2)
            #expect(offered.found == ["Trail Guide"] && offered.isPartial)
        }

        @Test func aSlowTabDoesNotHideTheOthers() {
            let app = Recording.Element(values: ["AXWindows": .list([.element(1)])], actions: [])
            let window = Recording.Element(values: ["AXRole": .text("AXWindow"), "AXTitle": .text("Trail Guide"), "AXChildren": .list([.element(2)])], actions: [])
            let group = Recording.Element(values: ["AXRole": .text("AXTabGroup"), "AXChildren": .list([.element(3), .element(4), .element(5)])], actions: [])
            func tab(_ title: String) -> Recording.Element { .init(values: ["AXRole": .text("AXRadioButton"), "AXTitle": .text(title)], actions: []) }
            let offered = titles([app, window, group, tab("Trail Guide"), tab("Map"), tab("Late")], frozenFrom: 5)
            #expect(offered.found == ["Trail Guide", "Map"] && offered.isPartial)
        }

        private func titles(_ elements: [Recording.Element], frozenFrom first: Int) -> (found: [String], isPartial: Bool) {
            let replay = Replay(Recording(app: "A", bundle: "", elements: elements))
            replay.page.withLock { $0 = first }
            replay.left.withLock { $0 = 0 }
            return Eyes.together(1, until: .distantFuture) { _, offer in
                AX.replay = replay
                defer { AX.replay = nil }
                Eyes.places(in: replay.element(0), called: "A") { start, found in
                    // Only what it had already given back before the first unanswered question counts.
                    if replay.left.withLock(\.self) == 0 { offer(start, found.map(\.open.title)) }
                }
            }
        }
    }
}
