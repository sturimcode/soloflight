import CryptoKit
import Foundation
import Synchronization
@testable import Supply

/// A server that exists only in here, so no test needs a network. Every test starts its own.
final class Server: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status = 200, headers: [String: String] = [:], body = Data()
        /// The connection breaks off after the body.
        var isCut = false
        /// Nothing more comes, and nobody hangs up.
        var hangs = false
        var redirect: URL?
    }

    /// Gets the request and how many came before it.
    typealias Rule = @Sendable (URLRequest, Int) -> Reply
    private static let all = Mutex<[String: (rule: Rule, seen: [URLRequest], tasks: [Int])]>([:])

    static func start(_ rule: @escaping Rule) -> String {
        let name = "\(UUID().uuidString.lowercased()).test"
        all.withLock { $0[name] = (rule, [], []) }
        return name
    }

    static func seen(_ name: String) -> [URLRequest] { all.withLock { $0[name]?.seen ?? [] } }
    /// Every session counts its tasks from 1.
    static func tasks(_ name: String) -> [Int] { all.withLock { $0[name]?.tasks ?? [] } }

    static var settings: URLSessionConfiguration {
        let new = URLSessionConfiguration.ephemeral
        new.protocolClasses = [Server.self]
        return new
    }

    /// The way a good server answers: it can start in the middle, as long as the file is still the one that the other half is from.
    static func answer(_ request: URLRequest, _ file: Data, tag: String = "\"1\"", cutAfter: Int? = nil) -> Reply {
        var reply = Reply(headers: ["ETag": tag])
        let wish = request.value(forHTTPHeaderField: "If-Range")
        if let range = request.value(forHTTPHeaderField: "Range"), let start = Int(range.dropFirst(6).dropLast()), wish == nil || wish == tag {
            (reply.status, reply.body) = (206, file.dropFirst(start))
            reply.headers["Content-Range"] = "bytes \(start)-\(file.count - 1)/\(file.count)"
        } else { reply.body = file }
        reply.headers["Content-Length"] = "\(reply.body.count)"
        if let cutAfter, cutAfter < reply.body.count { (reply.body, reply.isCut) = (reply.body.prefix(cutAfter), true) }
        return reply
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        let found = Self.all.withLock { all -> (Rule, Int)? in
            guard let server = all[host] else { return nil }
            all[host]?.seen.append(request)
            all[host]?.tasks.append(task?.taskIdentifier ?? 0)
            return (server.rule, server.seen.count)
        }
        guard let (rule, count) = found else { client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost)); return }
        let reply = rule(request, count), response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        if let to = reply.redirect {
            var next = request
            next.url = to
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        var rest = reply.body[...]
        while !rest.isEmpty {
            client?.urlProtocol(self, didLoad: Data(rest.prefix(1000)))
            rest = rest.dropFirst(1000)
        }
        if reply.hangs { return }
        // What hasn't been handed over by then would be thrown away. On a busy Mac that can take a while.
        let latest = Date.now + 20
        while reply.isCut, let task, task.countOfBytesReceived < reply.body.count, Date.now < latest { Thread.sleep(forTimeInterval: 0.001) }
        if reply.isCut { client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)) } else { client?.urlProtocolDidFinishLoading(self) }
    }
}

/// A folder of its own for every test, and made-up files.
final class Room: Sendable {
    let home = FileManager.default.temporaryDirectory.appending(path: "supply-\(UUID().uuidString)")
    var shelf: Shelf { Shelf(home) }

    init() { try! FileManager.default.createDirectory(at: home, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: home) }

    static func bytes(_ count: Int, seed: UInt8 = 7) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 251) &+ seed }) }

    static func file(_ path: String, _ data: Data, _ model: Manifest.Model = .speech, at hosts: String...) -> Manifest.File {
        Manifest.File(model: model, path: path, size: Int64(data.count), sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(), addresses: hosts.map { URL(string: "https://\($0)/\(path)")! })
    }

    /// Puts something there by hand.
    func put(_ data: Data, _ path: String) throws {
        let place = home.appending(path: path)
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: place)
    }

    func read(_ path: String) -> Data? { try? Data(contentsOf: home.appending(path: path)) }
    func has(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home.appending(path: path).path) }
}
