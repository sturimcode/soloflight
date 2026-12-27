import Foundation
import Observation
import XPC

/// Gets the models onto this Mac. The app itself can't go online, so a small second program does it: Sources/Fetch.
///
/// That one only runs while it is needed. It stops when everything is there, when somebody pauses, and when the app is gone, however that happened.
@MainActor @Observable public final class Supply {
    /// `refused` is what the server said, or 0 when the second program doesn't start. `damaged` names the file.
    public enum Problem: Error, Codable, Equatable, Sendable { case noSpace(needed: Int64, free: Int64), damaged(String), refused(Int), cannotWrite }

    public enum State: Codable, Equatable, Sendable {
        /// Everything is there.
        case complete
        /// Nothing is running, and nobody has begun yet.
        case missing
        case fetching(done: Int64, of: Int64, secondsLeft: Double?)
        /// There is no internet right now. It goes on by itself.
        case waiting(done: Int64, of: Int64)
        /// Files that were put there by hand are compared with what they should be.
        case checking(done: Int64, of: Int64)
        /// Somebody paused, or the app was closed in the middle of it.
        case paused(done: Int64, of: Int64)
        case failed(Problem, done: Int64, of: Int64)
    }

    /// All the app can ever say to the second program: begin, or find out which version is the newest. The folder is only there to be compared, because that program knows its own and can't write to any other.
    package enum Order: Codable, Sendable { case begin(home: String), newest }

    public private(set) var state = State.missing
    private var whole: Set<String> = []
    private var done: Int64 = 0

    private let manifest: Manifest, shelf: Shelf
    @ObservationIgnored private var session: XPCSession?
    /// Goes up with every session, so that nothing from an old one counts.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var losses = 0
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var isChecking = false

    /// What is still to come, in bytes.
    public var left: Int64 { manifest.size - done }

    /// How long until all of one model is there. They come one after the other, in the order of the list. Nil while nobody knows how fast it goes.
    public func secondsLeft(for model: Manifest.Model) -> Double? {
        guard case .fetching(let done, let all, let seconds?) = state, all > done, let last = manifest.files.lastIndex(where: { $0.model == model }) else { return nil }
        return seconds * Double(max(0, manifest.files[...last].reduce(0) { $0 + $1.size } - done)) / Double(all - done)
    }

    /// Whether everything that belongs to one model is there, and right. The app can already work with that one while the other is still on its way.
    public func has(_ model: Manifest.Model) -> Bool { manifest.files.allSatisfy { $0.model != model || whole.contains($0.path) } }

    public init(home: URL, manifest: Manifest = .now) {
        (self.manifest, shelf) = (manifest, Shelf(home))
        look()
        // Somebody may also copy the files into the folder by hand.
        Task { [weak self] in
            while let state = self?.state, state != .complete {
                try? await Task.sleep(for: .seconds(2))
                self?.look()
            }
        }
    }

    /// Begins, or goes on after a pause or a failure.
    public func fetch() {
        guard state != .complete else { return }
        (isWanted, losses) = (true, 0)
        if session == nil, !isChecking { connect() }
    }

    public func pause() {
        guard isWanted else { return }
        isWanted = false
        hangUp()
        if !isChecking { state = .paused(done: done, of: manifest.size) }
    }

    // MARK: The folder

    private func look() {
        let finds = manifest.files.map { ($0, shelf.look(for: $0)) }, new = Set(finds.filter { $0.1 == .whole }.map(\.0.path))
        if new != whole { whole = new }
        guard session == nil, !isChecking else { return }
        let come = shelf.come(of: manifest.files), unchecked = finds.filter { $0.1 == .unchecked }.map(\.0)
        if come != done { done = come }
        if whole.count == manifest.files.count {
            isWanted = false
            return show(.complete)
        }
        if !unchecked.isEmpty { return check(unchecked) }
        if isWanted { return connect() }
        switch state {
        case .failed: break
        case .paused: show(.paused(done: done, of: manifest.size))
        default: show(manifest.files.contains { FileManager.default.fileExists(atPath: shelf.part(of: $0).path) } ? .paused(done: done, of: manifest.size) : .missing)
        }
    }

    private func show(_ new: State) { if new != state { state = new } }

    private func check(_ files: [Manifest.File]) {
        let all = files.reduce(0) { $0 + $1.size }
        (isChecking, state) = (true, .checking(done: 0, of: all))
        Task.detached(priority: .utility) { [shelf] in
            var read: Int64 = 0, told: Int64 = 0
            for file in files {
                try? shelf.check(file) {
                    read += $0
                    guard read - told > all / 100 else { return }
                    told = read
                    Task { @MainActor [read] in if self.isChecking { self.state = .checking(done: read, of: all) } }
                }
            }
            await self.checked()
        }
    }

    private func checked() {
        (isChecking, state) = (false, .missing)
        look()
    }

    // MARK: The second program

    private func connect() {
        state = .fetching(done: done, of: manifest.size, secondsLeft: nil)
        let turn = turn
        do {
            // This object has to stay for as long as the session is open, so the session holds on to it.
            let new = try XPCSession(xpcService: (Bundle.main.bundleIdentifier ?? "") + ".fetch", targetQueue: .main, incomingMessageHandler: { (news: State) -> (any Encodable)? in
                MainActor.assumeIsolated { self.take(news, turn) }
                return nil
            }, cancellationHandler: { _ in MainActor.assumeIsolated { self.lost(turn) } })
            session = new
            try new.send(Order.begin(home: shelf.home.path))
        } catch { lost(turn) }
    }

    private func take(_ news: State, _ turn: Int) {
        guard turn == self.turn else { return }
        switch news {
        case .fetching(let now, _, _), .waiting(let now, _):
            if now > done { losses = 0 }
            (done, state) = (now, news)
        case .failed(_, let now, _):
            (done, state, isWanted) = (now, news, false)
            hangUp()
        default:
            isWanted = false
            hangUp()
        }
        look()
    }

    /// It has crashed, or it never started. What has come so far is on the disk, so with the next look another one goes on from there.
    private func lost(_ turn: Int) {
        guard turn == self.turn else { return }
        hangUp()
        losses += 1
        if losses == 5 { (state, isWanted) = (.failed(.refused(0), done: done, of: manifest.size), false) }
    }

    private func hangUp() {
        session?.cancel(reason: "over")
        session = nil
        turn += 1
    }
}
