import AppKit
import ApplicationServices

/// macOS only lets an app read and press in others once the person has allowed it in System Settings.
public enum Permission {
    /// Where they do that. The page has had three names within a year, and since 27.3 it takes more than a switch.
    public enum Page: Sendable, Equatable {
        case accessibility, deviceControl, override

        public init(_ version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
            self = version.majorVersion < 27 ? .accessibility : version.majorVersion == 27 && version.minorVersion < 3 ? .deviceControl : .override
        }

        /// What macOS calls it.
        public var name: String {
            switch self {
            case .accessibility: "Accessibility"
            case .deviceControl: "Device Control and Data Access"
            case .override: "System & App Protection Override"
            }
        }
    }

    /// Since 27.3 people can also allow single apps, and then the plain question says yes as soon as there is one of them. So this asks about all.
    static var isGiven: Bool {
        guard AXIsProcessTrusted() else { return false }
        guard let about = constant("kAXTrustedCheckOptionTargetBundleIdentifier"), let all = constant("kAXTrustedCheckTargetAllApplications") else { return true }
        return AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": false, about: all] as CFDictionary)
    }

    /// Whether they picked single apps, which isn't enough.
    public static var isPartial: Bool { AXIsProcessTrusted() && !isGiven }

    /// macOS lists an app once it has reached for another one. Until then there is nothing to switch on.
    public static func reach() {
        guard let other = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }) else { return }
        var found: CFTypeRef?
        AXUIElementCopyAttributeValue(AXUIElementCreateApplication(other.processIdentifier), kAXWindowsAttribute as CFString, &found)
    }

    /// A page of System Settings under Privacy & Security. The old way of naming it only gets as far as the front page on 27.3.
    public static func open(_ page: String) {
        for place in ["com.apple.settings.PrivacySecurity.extension", "com.apple.preference.security"] {
            if let url = URL(string: "x-apple.systempreferences:\(place)?\(page)"), NSWorkspace.shared.open(url) { return }
        }
    }

    /// A text that newer systems have and older ones don't, looked up by name, so the same app runs on both.
    static func constant(_ name: String) -> String? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)?.load(as: CFString?.self) as String?
    }
}

extension Eyes {
    public static var allowed: Bool { Permission.isGiven }
}
