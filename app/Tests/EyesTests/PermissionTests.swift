import Foundation
import Testing
@testable import Eyes

@Suite struct PermissionTests {
    /// The page was renamed in 27.0 and again in 27.3.
    @Test(arguments: [(26, 0, Permission.Page.accessibility), (26, 5, .accessibility), (27, 0, .deviceControl), (27, 2, .deviceControl), (27, 3, .override), (27, 4, .override), (28, 0, .override)])
    func knowsWhatThePageIsCalled(major: Int, minor: Int, page: Permission.Page) {
        #expect(Permission.Page(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)) == page)
    }

    /// One that every macOS has comes back as its text, and one that doesn't exist does no harm.
    @Test func findsWhatMacOSCallsThings() {
        #expect(Permission.constant("kAXTrustedCheckOptionPrompt") == "AXTrustedCheckOptionPrompt")
        #expect(Permission.constant("kAXTrustedCheckOptionThatNobodyHas") == nil)
    }

    /// Before 27.3 there is only all or nothing. Since then the app has to be able to ask about all apps.
    @Test func knowsWhetherPermissionCanBePartial() {
        if Permission.Page() == .override {
            #expect(Permission.constant("kAXTrustedCheckOptionTargetBundleIdentifier") != nil)
            #expect(Permission.constant("kAXTrustedCheckTargetAllApplications") != nil)
        } else {
            #expect(!Permission.isPartial)
        }
    }
}
