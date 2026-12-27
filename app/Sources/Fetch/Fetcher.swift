import CryptoKit
import Foundation
import Supply

/// Brings the files that are missing, one after the other.
///
/// It may end at any moment, because somebody pauses or because they pull the plug. What is on the disk is all the next one needs to go on. And what arrives goes
/// straight to the disk and into the hash, so nothing piles up in memory.
final class Fetcher: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// This much stays free on the disk.
    static let spare: Int64 = 1_000_000_000

    private let manifest: Manifest, shelf: Shelf, settings: URLSessionConfiguration
    private let tell: @Sendable (Supply.State) -> Void
    private let sleep: @Sendable (Double) async throws -> Void, free: @Sendable (URL) -> Int64

    // There is one request at a time. While it runs, only the queue of the session uses these, and in between only `run`.
    private var part: Part!, size: Int64 = 0, others: Int64 = 0
    private var failure: Failure?, asked: Int64 = 0, isOver = false, caller: CheckedContinuation<Failure?, Never>?
    private var pace = Pace(), told = 0.0, new: Int64 = 0
    private var awake: (any NSObjectProtocol)?
    /// All files share it, and so its connections.
    private var session: URLSession?

    init(_ manifest: Manifest, _ shelf: Shelf, settings: URLSessionConfiguration = .quiet, sleep: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
         free: @escaping @Sendable (URL) -> Int64 = Fetcher.free, tell: @escaping @Sendable (Supply.State) -> Void) {
        (self.manifest, self.shelf, self.settings, self.sleep, self.free, self.tell) = (manifest, shelf, settings, sleep, free, tell)
    }

    /// Goes on until everything is there, something is wrong, or its task is cancelled.
    func run() async {
        do {
            try await fetch()
            tell(.complete)
        } catch let problem as Supply.Problem { tell(.failed(problem, done: shelf.come(of: manifest.files), of: manifest.size)) } catch {}
        stayAwake(false)
    }

    private func fetch() async throws {
        // Two of them would write into the same file. The second one waits here until the first is done or has been stopped.
        let folder = open(shelf.home.path, O_RDONLY)
        defer { close(folder) }
        while flock(folder, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK { try await sleep(0.2) }

        let left = manifest.size - shelf.come(of: manifest.files), free = free(shelf.home)
        if left > 0, free < left + Self.spare { throw Supply.Problem.noSpace(needed: left + Self.spare, free: free) }
        defer { hangUp() }
        for file in manifest.files where !isThere(file) { try await fetch(file) }
    }

    /// The next request opens a new connection.
    private func hangUp() {
        session?.invalidateAndCancel()
        session = nil
    }

    /// Somebody may have put it there by hand, also while this was waiting for the internet.
    private func isThere(_ file: Manifest.File) -> Bool {
        if shelf.look(for: file) == .unchecked { try? shelf.check(file) }
        return shelf.look(for: file) == .whole
    }

    private func fetch(_ file: Manifest.File) async throws {
        part = try onDisk { try Part(shelf.part(of: file)) }
        (size, others) = (file.size, shelf.come(of: manifest.files.filter { $0.path != file.path }))
        var route = Route(file)
        while true {
            try Task.checkCancellation()
            guard let failure = await ask(route.addresses[0], patience: route.patience) ?? (part.hash.text == file.sha256 ? nil : .wrong) else {
                return try onDisk {
                    try part.close()
                    try shelf.put(file)
                }
            }
            if failure == .wrong { try onDisk { try part.clear() } }
            // With HTTP/2 a session sends every request into the same connection, for minutes also when that one is dead.
            if case .cut = failure { hangUp() }
            switch route.next(after: failure) {
            case .ask(let seconds):
                if seconds > 1 { tell(.fetching(done: done, of: manifest.size, secondsLeft: nil)) }
                if seconds > 0 { try await sleep(Double(seconds)) }
            case .offline(let seconds):
                pace = Pace()
                stayAwake(false)
                tell(.waiting(done: done, of: manifest.size))
                try await sleep(Double(seconds))
                if isThere(file) { return }
            case .giveUp(let problem): throw problem
            }
        }
    }

    private var done: Int64 { others + part.count }

    // MARK: One request

    /// Asks for what is missing of the file. Nil once every byte is there.
    private func ask(_ address: URL, patience: Double) async -> Failure? {
        (failure, asked, isOver, new) = (nil, part.count, false, 0)
        if asked >= size { return asked == size ? nil : .wrong }
        var request = URLRequest(url: address, timeoutInterval: patience)
        if asked > 0 {
            request.setValue("bytes=\(asked)-", forHTTPHeaderField: "Range")
            request.setValue(part.tag, forHTTPHeaderField: "If-Range")
        }
        pace.pause()
        let session = session ?? URLSession(configuration: settings, delegate: self, delegateQueue: nil)
        self.session = session
        let task = session.dataTask(with: request)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { caller in
                task.resume()
                // On the queue of the session, because the end can come at any moment, even before this.
                session.delegateQueue.addOperation { [self] in
                    self.caller = caller
                    answer()
                }
            }
        } onCancel: { task.cancel() }
    }

    /// Once the request is over and somebody waits for that, whichever comes first.
    private func answer() {
        guard isOver, let caller else { return }
        self.caller = nil
        caller.resume(returning: failure)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let response = response as? HTTPURLResponse
        switch Answer(response?.statusCode ?? 0, have: asked, of: size, header: { response?.value(forHTTPHeaderField: $0) }) {
        case .bytes(let start):
            if start == 0 {
                // A server that has said no to its own tag once may well do it every time, and then nothing would ever be continued. The hash decides in the end anyway.
                let tag = asked > 0 ? nil : response?.value(forHTTPHeaderField: "ETag")
                do { try part.clear(tag: tag) } catch { failure = .stuck(problem(error)) }
            }
            stayAwake(true)
        case .later(let status, let after): failure = .later(status, after: after)
        case .never(let status): failure = .never(status)
        case .wrong: failure = .wrong
        }
        completionHandler(failure == nil ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            guard part.count + Int64(data.count) <= size else { return stop(dataTask, .wrong) }
            try part.add(data)
        } catch { return stop(dataTask, .stuck(problem(error))) }
        new += Int64(data.count)
        let now = ProcessInfo.processInfo.systemUptime
        guard now - told > 0.25 else { return }
        pace.add(new, at: now)
        (told, new) = (now, 0)
        tell(.fetching(done: done, of: manifest.size, secondsLeft: pace.secondsLeft(for: manifest.size - done)))
    }

    private func stop(_ task: URLSessionDataTask, _ why: Failure) {
        failure = why
        task.cancel()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let gotSome = part.count > asked
        // A server that ends in good order and still hasn't sent everything has another file there.
        if failure == nil, part.count < size { failure = error == nil && !(asked > 0 && gotSome) ? .wrong : .cut(gotSome: gotSome) }
        isOver = true
        answer()
    }

    // MARK: The Mac

    /// A Mac that falls asleep doesn't fetch anything. But without internet there is no reason to keep it awake.
    private func stayAwake(_ yes: Bool) {
        if yes == (awake != nil) { return }
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = yes ? ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Getting the models") : nil
    }

    private func onDisk<Result>(_ work: () throws -> Result) throws(Supply.Problem) -> Result {
        do { return try work() } catch { throw problem(error) }
    }

    private func problem(_ error: any Error) -> Supply.Problem {
        guard (error as? CocoaError)?.code == .fileWriteOutOfSpace else { return .cannotWrite }
        // It is full, no matter how much macOS thinks it could still clear away.
        return .noSpace(needed: manifest.size - shelf.come(of: manifest.files) + Self.spare, free: 0)
    }

    /// With what macOS would make room for. Not every disk knows about that.
    static func free(_ folder: URL) -> Int64 {
        // A URL remembers what it was asked before, so this takes a new one.
        let values = try? URL(filePath: folder.path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        return max(values?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values?.volumeAvailableCapacity ?? 0))
    }
}

extension URLSessionConfiguration {
    /// Keeps nothing, and says no more about the person than it has to: not which language they speak, nor which macOS they have.
    static var quiet: URLSessionConfiguration {
        let new = URLSessionConfiguration.ephemeral
        (new.urlCache, new.httpCookieStorage, new.urlCredentialStorage) = (nil, nil, nil)
        new.httpAdditionalHeaders = ["User-Agent": "Soloflight", "Accept-Language": "*", "Accept-Encoding": "identity"]
        return new
    }
}

/// A file as far as it has come, and the hash of what is in it.
private final class Part {
    private let file: FileHandle, path: String
    private(set) var hash = SHA256(), count: Int64 = 0
    /// What the server calls this version of the file.
    var tag: String? { Shelf.read("tag", on: path) }

    init(_ place: URL) throws {
        path = place.path
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: path) { try Data().write(to: place) }
        file = try FileHandle(forUpdating: place)
        var (hash, count) = (hash, count)
        try Shelf.read(file) {
            hash.update(data: $0)
            count += Int64($0.count)
        }
        (self.hash, self.count) = (hash, count)
    }

    func add(_ data: Data) throws {
        try file.write(contentsOf: data)
        hash.update(data: data)
        count += Int64(data.count)
    }

    func clear(tag: String? = nil) throws {
        try file.truncate(atOffset: 0)
        (hash, count) = (SHA256(), 0)
        // A weak tag, W/"...", may not be used to continue something.
        Shelf.write(tag.flatMap { $0.hasPrefix("\"") ? $0 : nil } ?? "", as: "tag", on: path)
    }

    /// Only once it is really on the disk may it be called whole.
    func close() throws {
        _ = fcntl(file.fileDescriptor, F_FULLFSYNC)
        try file.close()
    }
}
