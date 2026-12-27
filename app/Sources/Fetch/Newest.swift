import Foundation
import Supply

/// Asks our website for the number of the newest version. It is the same question for everybody, without a word about the person, their Mac or the version they have.
///
/// The answer isn't signed, and it doesn't have to be: the app only shows the number, and it opens an address that it knows itself. Whoever could change the file could change the website, too. That is over
/// as soon as the app gets an update by itself. Then the update has to be signed, and nothing may be opened before the app has checked that.
enum Newest {
    static let address = URL(string: "https://soloflight.dev/version.json")!
    private struct Page: Decodable { let version: String }

    /// It has ten seconds and one try.
    static func ask(_ address: URL = address, settings: URLSessionConfiguration = .quiet) async -> Version.Answer {
        settings.timeoutIntervalForResource = 10
        let session = URLSession(configuration: settings, delegate: Stubborn(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard let (bytes, response) = try? await session.bytes(from: address) else { return .nobody }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return .nothing }
        var page = Data()
        do {
            for try await byte in bytes {
                page.append(byte)
                guard page.count <= 1000 else { return .nothing }
            }
        } catch { return .nobody }
        return (try? JSONDecoder().decode(Page.self, from: page)).flatMap { Version($0.version) }.map(Version.Answer.version) ?? .nothing
    }
}

/// Never goes to another address, whoever sends it there.
private final class Stubborn: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
}
