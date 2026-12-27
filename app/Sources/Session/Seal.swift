import CSandbox

/// Takes the internet away from this program, for good and for every program it starts. macOS enforces it, so not even a mistake in our own code can connect to anything.
public enum Seal {
    /// The services of macOS that would go online on our behalf: one downloads and uploads in the background, one looks up websites, and one gets the pictures for a text in HTML.
    private static let rules = """
        (version 1)
        (allow default)
        (deny network*)
        (deny mach-lookup (global-name "com.apple.nsurlsessiond") (global-name "com.apple.dnssd.service") (global-name "com.apple.textkit.nsattributedstringagent"))
        """

    /// Has to come before anything else. Connections that are already open would stay open.
    public static func close() -> Bool { sandbox_init(rules, 0, nil) == 0 }
}
