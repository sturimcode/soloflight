import Dispatch
import Foundation

/// Tests run on threads with half a megabyte for the stack. Without the optimizer the brain needs about five times what it needs in the app, and that is too close to it.
func withRoom<T>(_ work: @escaping () -> T) -> T {
    nonisolated(unsafe) let work = work
    nonisolated(unsafe) var out: T?
    let done = DispatchSemaphore(value: 0), thread = Thread {
        out = work()
        done.signal()
    }
    thread.stackSize = 8 << 20
    thread.start()
    done.wait()
    return out!
}
