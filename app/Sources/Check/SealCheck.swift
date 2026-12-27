import AppKit
import Darwin
import dnssd
import Foundation
import Metal
import Network
import Session

/// Tries every way out we know of. They all lead to a helper program on this Mac, so nothing leaves it even if one of them works.
func checkSeal() async throws {
    let helper = Process(), asked = Pipe(), told = Pipe()
    (helper.executableURL, helper.arguments, helper.standardInput, helper.standardOutput) = (Bundle.main.executableURL, ["listen"], asked, told)
    try helper.run()
    var lines = told.fileHandleForReading.bytes.lines.makeAsyncIterator()
    guard let number = try await lines.next(), let port = UInt16(number) else {
        print("the helper didn't start")
        exit(1)
    }

    func reach(_ kind: Int32) -> Bool {
        let socket = Darwin.socket(AF_INET, kind, 0)
        defer { Darwin.close(socket) }
        var to = sockaddr_in(sin_len: UInt8(MemoryLayout<sockaddr_in>.size), sin_family: sa_family_t(AF_INET), sin_port: port.bigEndian, sin_addr: in_addr(s_addr: inet_addr("127.0.0.1")), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
        return withUnsafePointer(to: &to) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 && send(socket, "hello", 5, 0) == 5 } }
    }
    func page(_ name: String) -> URL { URL(string: "http://127.0.0.1:\(port)/\(name)")! }

    guard reach(SOCK_STREAM), reach(SOCK_DGRAM) else {
        print("the helper can't be reached, so this check can't tell anything")
        exit(1)
    }
    guard Seal.close() else {
        print("macOS didn't block the internet")
        exit(1)
    }

    var out: [String] = []
    if reach(SOCK_STREAM) { out.append("a plain connection") }
    if reach(SOCK_DGRAM) { out.append("a single packet") }
    if await (try? URLSession.shared.data(from: page("web"))) != nil { out.append("a web request") }

    let line = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
    line.start(queue: .global())

    let curl = Process()
    (curl.executableURL, curl.arguments, curl.standardOutput, curl.standardError) = (URL(filePath: "/usr/bin/curl"), ["-s", "-m", "2", page("child").absoluteString], nil, nil)
    try curl.run()
    curl.waitUntilExit()
    if curl.terminationStatus == 0 { out.append("another program") }

    // macOS would carry on with this one even after the app has quit.
    let later = URLSession(configuration: .background(withIdentifier: "check.seal.\(UUID().uuidString)"))
    later.downloadTask(with: page("later")).resume()

    // Looking up a website goes through a service of macOS. Asking for its version is enough to know whether it can be reached.
    var version: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
    if DNSServiceGetProperty(kDNSServiceProperty_DaemonVersion, &version, &size) == kDNSServiceErr_NoError { out.append("looking up a website") }

    // A text in HTML is put together by a service of macOS as well, and that gets the pictures in it.
    let picture = Data("Hello <img src=\"\(page("picture").absoluteString)\">".utf8)
    if await MainActor.run(body: { NSAttributedString(html: picture, documentAttributes: nil) != nil }) { out.append("a text with a picture") }

    try await Task.sleep(for: .seconds(6))
    if case .ready = line.state { out.append("Apple's network library") }
    later.invalidateAndCancel()

    try asked.fileHandleForWriting.write(contentsOf: Data("\n".utf8))
    let visits = try await lines.next().flatMap { Int($0) } ?? -1
    helper.terminate()
    // One connection and one packet came from before the block.
    print(out.isEmpty && visits == 2 ? "nothing got out: eight ways tried, and the helper saw only the two visits from before the block" : "NOT SEALED: \(out.joined(separator: ", ")), \(visits) visits instead of 2")
    print("still there: graphics \(MTLCreateSystemDefaultDevice() != nil ? "yes" : "NO")")
    exit(out.isEmpty && visits == 2 ? 0 : 1)
}

/// The helper. Prints its port, counts who comes by, and prints the count when asked.
func countVisits() -> Never {
    let stream = socket(AF_INET, SOCK_STREAM, 0), packets = socket(AF_INET, SOCK_DGRAM, 0)
    var at = sockaddr_in(sin_len: UInt8(MemoryLayout<sockaddr_in>.size), sin_family: sa_family_t(AF_INET), sin_port: 0, sin_addr: in_addr(s_addr: inet_addr("127.0.0.1")), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
    var size = socklen_t(MemoryLayout<sockaddr_in>.size)
    withUnsafeMutablePointer(to: &at) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { at in
        bind(stream, at, size)
        getsockname(stream, at, &size)
        bind(packets, at, size)
    } }
    listen(stream, 16)
    print(UInt16(bigEndian: at.sin_port))
    var visits = 0, buffer = [UInt8](repeating: 0, count: 2048)
    var watched = [pollfd(fd: stream, events: Int16(POLLIN), revents: 0), pollfd(fd: packets, events: Int16(POLLIN), revents: 0), pollfd(fd: 0, events: Int16(POLLIN), revents: 0)]
    while poll(&watched, 3, 60_000) > 0 {
        if watched[0].revents != 0 { visits += 1; close(accept(stream, nil, nil)) }
        if watched[1].revents != 0 { visits += 1; recv(packets, &buffer, buffer.count, 0) }
        if watched[2].revents != 0 { print(visits); exit(0) }
    }
    exit(1)
}
