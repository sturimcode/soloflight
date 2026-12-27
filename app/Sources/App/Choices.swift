import Core
import Foundation
import ServiceManagement
import Supply

/// The app's name, wherever the person sees it.
let appName = "Soloflight"

/// What the person can change. Kept in the app's own settings file on this Mac.
@MainActor @Observable final class Choices {
    var talk: Keys.Combo { didSet { keep(talk, "talk") } }
    var type: Keys.Combo { didSet { keep(type, "type") } }
    /// Off unless someone turns it on, because the log holds what they said.
    var keepsLog: Bool { didSet { UserDefaults.standard.set(keepsLog, forKey: "keepsLog") } }

    /// Some people never want to talk to a computer.
    var onlyTypes: Bool { didSet { UserDefaults.standard.set(onlyTypes, forKey: "onlyTypes") } }

    /// Until they have said once that it may, and it has explained why it needs their browser. Whoever switches this on wants to be asked every time.
    var asksBeforeWeb: Bool { didSet { UserDefaults.standard.set(!asksBeforeWeb, forKey: Self.usesBrowser) } }
    nonisolated static let usesBrowser = "usesBrowser"
    nonisolated static func beforeWeb(_ kept: UserDefaults = .standard) -> Brain.Asking { kept.object(forKey: usesBrowser) == nil ? .once : kept.bool(forKey: usesBrowser) ? .never : .always }

    /// Without that, the shortcuts are dead after a restart, and nobody would know why. macOS remembers it, and lists it in System Settings under Login Items.
    var opensAtLogin = SMAppService.mainApp.status == .enabled {
        didSet {
            guard opensAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            try? opensAtLogin ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            opensAtLogin = SMAppService.mainApp.status == .enabled  // They may not allow it on a Mac that isn't theirs alone.
        }
    }

    static let log = URL.libraryDirectory.appending(path: "Logs/\(appName)/log.txt")

    init() {
        func kept(_ key: String) -> Keys.Combo? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Keys.Combo.self, from: $0) } }
        let own = (kept("talk"), kept("type")), usual = Keys.Combo.usual
        (talk, type, keepsLog, onlyTypes) = (own.0 ?? usual.talk, own.1 ?? usual.type, UserDefaults.standard.bool(forKey: "keepsLog"), UserDefaults.standard.bool(forKey: "onlyTypes"))
        asksBeforeWeb = !UserDefaults.standard.bool(forKey: Self.usesBrowser)
        // Whatever it was the first time is what it stays, or adding a keyboard language would change it one day.
        if own.0 == nil { keep(talk, "talk") }
        if own.1 == nil { keep(type, "type") }
    }

    private func keep(_ combo: Keys.Combo, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(combo), forKey: key) }
}

/// Where the two models are, once Supply has brought them.
enum Models {
    static let speech = place(of: .speech), picking = place(of: .picking)

    /// The folder of a model, or its file when it is a single one.
    private static func place(of model: Manifest.Model) -> URL {
        let paths = Manifest.now.files.filter { $0.model == model }.map(\.path)
        return Manifest.home.appending(path: paths.count == 1 ? paths[0] : String(paths[0].prefix { $0 != "/" }))
    }

    /// Where what the picking model has read of its instructions is kept. macOS may clear it, and then it is read again.
    static let saved = URL.cachesDirectory.appending(path: appName)
}
