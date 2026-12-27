import Core
import Picker

/// The models work ahead of the person and of one another. What one of them is doing only matters when the request needs it next.
struct Waits {
    var timing: Timing
    var speech = false, picking = false, fresh = false
    var answering = false, wrote = false, warned = false
    private(set) var current: WaitingFor?

    init(keepsTimes: Bool) { timing = Timing(settings: keepsTimes ? .standard : nil) }

    mutating func end(_ tell: (Session.News) -> Void) {
        if current != nil { tell(.waits(nil, seconds: nil)) }
        (current, answering, wrote, warned) = (nil, false, false, false)
    }

    mutating func update(_ brain: Brain, estimate: Bool = false, tell: (Session.News) -> Void) {
        let next = reason(brain)
        guard next != current || estimate && next != nil else { return }
        let now = ContinuousClock.now
        let seconds: Double? = switch next {
        case nil, .app, .quiet: nil
        case .speech: timing.speechLeft(at: now)
        default: timing.seconds(at: now, fresh: fresh)
        }
        // A reading in the background says nothing about the time the microphone, another app or the person needs.
        if next == current {
            if seconds == nil { return }
            if case .speech = next { return }
        }
        current = next
        tell(.waits(next, seconds: seconds))
    }

    private func reason(_ brain: Brain) -> WaitingFor? {
        guard !warned, !brain.isAsking, !brain.isTheirTurn, !brain.isTyping else { return nil }
        if brain.isAtRest { return speech ? .speech(afterUpdate: timing.afterUpdate) : nil }
        guard !brain.sentence.isEmpty else { return nil }
        let screen = brain.screen
        if case .acting(let step) = brain.phase {
            if step.action != .answer { return opening(step.action, on: screen) }
            if wrote { return nil }
            if answering { return .answer }
            if brain.hasJustOpened, screen.isLoading, !screen.app.isEmpty { return .app(screen.app) }
            if !picking, !screen.app.isEmpty { return .reading(screen.app) }
        }
        if let action = brain.settlingAfter {
            guard brain.hasJustOpened else { return nil }
            return opening(action, on: screen, after: true)
        }
        if screen.isLoading, brain.hasJustOpened, !screen.app.isEmpty { return .app(screen.app) }
        if brain.needsQuiet { return .quiet }
        guard brain.needsPick else { return nil }
        if picking { return timing.part == .instructions ? .instructions : .action }
        if brain.isAlone { return nil }
        if let part = timing.part { return part }
        if screen.isPartial, !screen.app.isEmpty { return .reading(screen.app) }
        return .decision
    }

    private func opening(_ action: Action, on screen: Screen, after: Bool = false) -> WaitingFor? {
        switch action {
        case .open(let name): return .app(name)
        case .go(.window(let other)): return .app(other.app)
        case .go(.web) where screen.address.isEmpty && !screen.controls.contains(where: \.isWeb): return nil
        case .go(.files) where screen.app != "Finder": return nil
        case .go: break
        default: if !after { return nil }
        }
        return screen.app.isEmpty ? nil : .app(screen.app)
    }
}
