import Foundation
import Supply
import Synchronization
import XPC

/// Waits for the app and does one of the two things it can be told.
func serve(_ manifest: Manifest, in home: URL, asking address: URL = Newest.address) -> Never {
    let start = ContinuousClock.now
    guard let listener = try? XPCListener(service: Bundle.main.bundleIdentifier ?? "", incomingSessionHandler: { request in
        request.accept { Caller(app: $0, manifest: manifest, home: home, address: address, stay: start + .seconds(10)) }
    }) else { exit(1) }
    withExtendedLifetime(listener) { dispatchMain() }
}

/// When the app hangs up, because somebody paused or quit it, this stops at once.
private final class Caller: XPCPeerHandler {
    private static let count = Mutex(0)
    private let app: XPCSession, manifest: Manifest, home: URL, address: URL, stay: ContinuousClock.Instant
    private let work = Mutex<Task<Void, Never>?>(nil)

    init(app: XPCSession, manifest: Manifest, home: URL, address: URL, stay: ContinuousClock.Instant) {
        (self.app, self.manifest, self.home, self.address, self.stay) = (app, manifest, home, address, stay)
        Self.count.withLock { $0 += 1 }
    }

    func handleIncomingRequest(_ order: Supply.Order) -> (any Encodable)? {
        xpc_transaction_begin()  // Without it macOS may think there is nothing to do here.
        let new = Task<Void, Never> { [self] in
            switch order {
            case .begin(home.path): await Fetcher(manifest, Shelf(home), tell: tell).run()
            case .begin: tell(.failed(.cannotWrite, done: 0, of: manifest.size))
            case .newest: try? app.send(await Newest.ask(address).text)
            }
        }
        work.withLock { $0 = new }
        return nil
    }

    /// The program ends too, but not in its first ten seconds. macOS would make the next one wait for the rest of them, and people who pause often go on a moment later.
    func handleCancellation(error: XPCRichError) {
        work.withLock { $0?.cancel() }
        Task { [stay] in
            try? await Task.sleep(until: stay)
            if Self.count.withLock({ $0 -= 1; return $0 == 0 }) { _exit(0) }
        }
    }

    private func tell(_ state: Supply.State) { try? app.send(state) }
}
