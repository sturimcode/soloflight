import CSandbox
import Foundation

/// What this program may do. macOS enforces it for good, so no mistake in here and nothing a server sends can get at the files of the person, the microphone or other apps.
enum Fence {
    static func close(around home: URL) -> Bool {
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return sandbox_init(rules(home), 0, nil) == 0
    }

    static func rules(_ home: URL) -> String {
        """
        (version 1)
        (allow default)
        ; Of everything that belongs to the person it sees only itself and the folder with the models, and it can't write anywhere else.
        (deny file-read* (subpath "/Users") (subpath "/Volumes") (subpath "/private/tmp") (subpath "/private/var/folders") (subpath \(quoted(.homeDirectory))))
        (deny file-write* user-preference*)
        (allow file-read* (subpath \(quoted(Bundle.main.bundleURL))))
        (allow file-read* file-write* (subpath \(quoted(home))))
        ; It would share the permissions of the app, so it can't get at what those are for: the microphone, and the windows of other apps.
        (deny device-microphone device-camera appleevent-send hid-control)
        (deny mach-lookup (global-name-prefix "com.apple.tccd") (global-name-prefix "com.apple.audio.") (global-name-prefix "com.apple.windowserver") (global-name-prefix "com.apple.pasteboard") (local-name "com.apple.axserver"))
        ; It can't start other programs, and it can't leave a download to macOS that would go on without it.
        (deny process-exec* process-fork lsopen job-creation)
        (deny mach-lookup (global-name "com.apple.nsurlsessiond"))
        """
    }

    /// macOS compares real paths, without links in them.
    private static func quoted(_ url: URL) -> String {
        let real = realpath(url.path, nil), path = real.map { String(cString: $0) } ?? url.path
        free(real)
        return "\"\(path.replacing("\\", with: "\\\\").replacing("\"", with: "\\\""))\""
    }
}
