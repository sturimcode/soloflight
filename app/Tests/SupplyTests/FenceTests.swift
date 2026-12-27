import Foundation
@testable import Fetch
import Testing

@Suite struct FenceTests {
    /// macOS lets this program use whatever the app is allowed to, so only these rules keep it away from other apps and from what is said. They can't be tried out here:
    /// the tests run in a sandbox of their own, and macOS takes no second one.
    @Test(arguments: ["(local-name \"com.apple.axserver\")", "\"com.apple.windowserver\"", "\"com.apple.tccd\"", "\"com.apple.audio.\"", "\"com.apple.pasteboard\"", " device-microphone", " appleevent-send", " hid-control",
                      " file-write*", " user-preference*", " process-exec*", " lsopen"])
    func itIsKeptAwayFrom(_ what: String) {
        #expect(Fence.rules(URL(filePath: "/nowhere")).split(separator: "\n").contains { $0.hasPrefix("(deny ") && $0.contains(what) })
    }
}
