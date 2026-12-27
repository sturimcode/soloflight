import Core
import Dispatch
import Synchronization

/// Only a question that needs the other windows waits for them.
final class Windows: Sendable {
    let request: Int
    let began = ContinuousClock.now
    private let found = Mutex<Open.List>(([], true))
    private let group = DispatchGroup()
    // The eyes give the apps a second between them. Allow for the list coming back from their thread too.
    private let end = DispatchTime.now() + .milliseconds(1100)

    init(_ request: Int, _ read: @escaping @Sendable () -> Open.List) {
        self.request = request
        DispatchQueue.global(qos: .userInteractive).async(group: group) { [self] in
            let open = read()
            found.withLock { $0 = open }
        }
    }

    func open() -> Open.List {
        _ = group.wait(timeout: end)
        return found.withLock(\.self)
    }
}
