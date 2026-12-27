import Foundation
import XPC

/// The number of a version: two or three whole numbers, like 1.10. Whatever a server sends, nothing else can get onto the screen.
public struct Version: Comparable, CustomStringConvertible, Sendable {
    private let parts: [Int]

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false), numbers = parts.compactMap { $0.utf8.allSatisfy { (48...57).contains($0) } ? Int($0) : nil }
        guard (2...3).contains(parts.count), numbers.count == parts.count else { return nil }
        self.parts = numbers.count == 3 ? numbers : numbers + [0]
    }

    /// The one of this app.
    public static let own = Version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")

    /// 1.1.0 is the same as 1.1.
    public var description: String { (parts[2] == 0 ? parts.dropLast() : parts).map(String.init).joined(separator: ".") }
    public static func < (one: Version, other: Version) -> Bool { one.parts.lexicographicallyPrecedes(other.parts) }

    /// What came of asking for the newest one.
    public enum Answer: Equatable, Sendable {
        case version(Version)
        /// The website was there but didn't say which one, or it couldn't be reached at all.
        case nothing, nobody

        /// The way it comes from the second program.
        init(_ text: String) { self = Version(text).map(Answer.version) ?? (text == Answer.nothing.text ? .nothing : .nobody) }
        public var text: String {
            switch self {
            case .version(let version): version.description
            case .nothing: "nothing"
            case .nobody: "nobody"
            }
        }
    }

    /// Has the second program ask for the newest one, right now.
    public static func newest() async -> Answer {
        let (answers, answer) = AsyncStream<String>.makeStream()
        guard let session = try? XPCSession(xpcService: (Bundle.main.bundleIdentifier ?? "") + ".fetch", incomingMessageHandler: { (text: String) -> (any Encodable)? in
            answer.yield(text)
            return nil
        }, cancellationHandler: { _ in answer.finish() }) else { return .nobody }
        defer { session.cancel(reason: "over") }
        guard (try? session.send(Supply.Order.newest)) != nil else { return .nobody }
        return await answers.first { _ in true }.map(Answer.init) ?? .nobody
    }
}
