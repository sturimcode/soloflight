import Foundation

/// One background thread with a run loop. Every reading happens here, so a frozen app can only hold up this thread.
final class Loop: @unchecked Sendable {
    let loop: CFRunLoop
    /// Pages can have many levels, and every level needs room on the stack. Threads only get half a megabyte by themselves.
    private static let room = 8 << 20

    init(_ name: String = "Eyes") {
        final class Slot: @unchecked Sendable { var loop: CFRunLoop? }
        let slot = Slot(), ready = DispatchSemaphore(value: 0)
        let thread = Thread {
            // A run loop with nothing to wait for would end at once.
            RunLoop.current.add(NSMachPort(), forMode: .default)
            slot.loop = CFRunLoopGetCurrent()
            ready.signal()
            CFRunLoopRun()
        }
        (thread.name, thread.stackSize) = (name, Self.room)
        thread.qualityOfService = .userInitiated
        thread.start()
        ready.wait()
        loop = slot.loop ?? CFRunLoopGetMain()
    }

    deinit { CFRunLoopStop(loop) }

    private final class Task<T>: @unchecked Sendable {
        var work: (() -> T)?, out: T?
        init(_ work: @escaping () -> T) { self.work = work }
    }

    /// Does this on a thread of its own with the same room, and waits for it.
    static func once<T>(_ work: () -> T) -> T {
        withoutActuallyEscaping(work) { work in
            let task = Task(work), ready = DispatchSemaphore(value: 0), thread = Thread {
                task.out = task.work?()
                task.work = nil
                ready.signal()
            }
            thread.stackSize = room
            thread.start()
            ready.wait()
            return task.out!
        }
    }

    func run(_ work: @escaping @Sendable () -> Void) {
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(loop)
    }

    func run(after seconds: Double, _ work: @escaping @Sendable () -> Void) {
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + seconds, 0, 0, 0) { _ in work() }
        CFRunLoopAddTimer(loop, timer, .defaultMode)
        CFRunLoopWakeUp(loop)
    }
}
