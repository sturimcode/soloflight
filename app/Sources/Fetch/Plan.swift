import Foundation
import Supply

// What to do next, as plain rules that need no network.

/// What a server says when it is asked for the rest of a file.
enum Answer: Equatable {
    /// The bytes that follow belong to this place in the file.
    case bytes(from: Int64)
    /// Not now, and maybe how many seconds from now.
    case later(Int, after: Double?)
    case never(Int)
    /// It has something under this address, but not our file.
    case wrong

    init(_ status: Int, have: Int64, of size: Int64, header: (String) -> String?) {
        switch status {
        case 200: self = header("Content-Length").flatMap { Int64($0) } ?? size == size ? .bytes(from: 0) : .wrong
        case 206: self = header("Content-Range").map { $0.hasPrefix("bytes \(have)-") && $0.hasSuffix("/\(size)") } == true ? .bytes(from: have) : .wrong
        case 416: self = .wrong
        case 408, 425, 429, 500...599: self = .later(status, after: header("Retry-After").flatMap(Double.init))
        default: self = .never(status)
        }
    }
}

/// Why a try didn't bring the whole file.
enum Failure: Equatable {
    /// The connection broke off, and whether anything new had come by then.
    case cut(gotSome: Bool)
    case later(Int, after: Double?), never(Int), wrong
    /// Something on this Mac, so another try won't help.
    case stuck(Supply.Problem)
}

/// Decides where to ask next, and when. Every file has its own.
struct Route {
    enum Next: Equatable { case ask(after: Double), offline(Double), giveUp(Supply.Problem) }

    private let path: String
    private(set) var addresses: [URL]
    private var cuts = 0, delays = 0, copies = 1

    init(_ file: Manifest.File) { (path, addresses) = (file.path, file.addresses) }

    /// After so many seconds without a single byte the connection counts as dead. A new one costs next to nothing, but some servers do need their time before they begin.
    var patience: Double { cuts < 2 ? 10 : 30 }

    mutating func next(after failure: Failure) -> Next {
        switch failure {
        case .stuck(let problem): return .giveUp(problem)
        case .cut(let gotSome):
            cuts = gotSome ? 1 : cuts + 1
            if cuts % 4 == 0 { addresses.append(addresses.removeFirst()) }  // Maybe it is only this server that can't be reached.
            return cuts == 1 ? .ask(after: 1) : .offline(min(pow(2, Double(cuts - 1)), 15))
        case .later(let status, let after):
            // Eight times are eight minutes. Some servers count for five before they let somebody in again, and some say "in a second" all that time.
            delays += 1
            return delays > 8 ? leave(.refused(status)) : .ask(after: min(max(pow(2, Double(delays)), after ?? 0), 300))
        case .never(let status): return leave(.refused(status))
        case .wrong:
            // Once more, from somewhere else if there is another address.
            copies += 1
            addresses.append(addresses.removeFirst())
            return copies > 2 ? .giveUp(.damaged(path)) : .ask(after: 0)
        }
    }

    private mutating func leave(_ problem: Supply.Problem) -> Next {
        addresses.removeFirst()
        delays = 0
        return addresses.isEmpty ? .giveUp(problem) : .ask(after: 0)
    }
}

/// How long it will still take. A download is faster in one moment and slower in the next, and nobody wants to watch a number do that.
struct Pace {
    private var last: Double?, speed = 0.0, weight = 0.0

    /// The time between two files says nothing about the speed.
    mutating func pause() { last = nil }

    /// So many bytes have come since the last time.
    mutating func add(_ bytes: Int64, at now: Double) {
        defer { last = now }
        guard let last, now > last else { return }
        let old = exp((last - now) / 15)
        (speed, weight) = (speed * old + Double(bytes) / (now - last) * (1 - old), weight * old + 1 - old)
    }

    /// Nil until it has watched for five seconds.
    func secondsLeft(for bytes: Int64) -> Double? { weight > 0.28 && speed > 0 ? Double(bytes) * weight / speed : nil }
}
