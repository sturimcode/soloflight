import AppKit
import Session

@main enum App {
    @MainActor static func main() {
        // Before anything else, so there is never a moment in which this program could reach the internet.
        guard Seal.close() else {
            quit("\(appName) can\u{2019}t start", "Before anything else it has macOS cut off its own internet access, and this time that didn\u{2019}t work. Restart your Mac and open it again.")
        }
        guard !isStillPacked(Bundle.main.bundleURL) else {
            // Nobody can put a new version in the place of one that is running.
            for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "") where other != .current { other.terminate() }
            quit("Put \(appName) into Applications first", "Drag it into your Applications folder, and open it from there. If there\u{2019}s an older version, replace it.")
        }
        let app = NSApplication.shared, conductor = Conductor()
        app.delegate = conductor
        withExtendedLifetime(conductor) { app.run() }
    }

    /// Whether an app was opened right where it was downloaded. It would be gone again as soon as somebody closes the disk image or cleans up there.
    /// From both places macOS runs it on a volume that can't be written to.
    nonisolated static func isStillPacked(_ app: URL) -> Bool {
        var volume = statfs()
        return app.path.contains("/AppTranslocation/") || statfs(app.path, &volume) == 0 && volume.f_flags & UInt32(MNT_RDONLY) != 0
    }

    @MainActor private static func quit(_ title: String, _ text: String) -> Never {
        let alert = NSAlert()
        (alert.messageText, alert.informativeText) = (title, text)
        alert.addButton(withTitle: "Quit")
        NSApplication.shared.activate()
        alert.runModal()
        exit(1)
    }
}
