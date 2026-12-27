import Core
import Foundation
import Picker

/// How long the rest of a request may take on this Mac. Only the build and three numbers go to disk.
struct Timing {
    static let build: String? = {
        var size = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }()

    private let settings: UserDefaults?, build: String?, first: Bool
    let afterUpdate: Bool, speechTime: Double
    private var speech: ContinuousClock.Instant?
    private(set) var speed: Double
    private var measured = false

    init(settings: UserDefaults? = nil, build: String? = Self.build) {
        let previous = settings?.object(forKey: "speechBuild") as? String
        first = build != nil && previous != build
        // The very first run is explained in setup.
        afterUpdate = first && previous?.isEmpty == false
        (self.settings, self.build) = (settings, build)
        let last = settings?.object(forKey: first ? "firstSpeechSeconds" : "speechSeconds") as? Double ?? 0
        speechTime = (0.05...600).contains(last) ? last : first ? 40 : 2
        let rate = settings?.object(forKey: "tokensPerSecond") as? Double ?? 0
        speed = Self.rates.contains(rate) ? rate : 240
    }

    mutating func speechBegan(at now: ContinuousClock.Instant = .now) {
        if speech == nil { speech = now }
    }

    mutating func speechFailed() { speech = nil }

    mutating func speechReady(at now: ContinuousClock.Instant = .now) {
        guard let speech, let build else { return }
        self.speech = nil
        let seconds = (now - speech) / .seconds(1)
        if (0.05...600).contains(seconds) { settings?.set(seconds, forKey: first ? "firstSpeechSeconds" : "speechSeconds") }
        settings?.set(build, forKey: "speechBuild")
    }

    func speechLeft(at now: ContinuousClock.Instant) -> Double { max(0, speechTime - elapsed(speech, at: now)) }

    // MARK: The action model

    private static let rates = 5.0...20_000
    private var load: ContinuousClock.Instant?, fraction = 0.0, beganReading = false
    private var windows: ContinuousClock.Instant?
    private var reading: Picker.Reading?, left = 0
    private var deciding: ContinuousClock.Instant?, thought = 0.0, decisions: [Double] = []

    private func elapsed(_ start: ContinuousClock.Instant?, at now: ContinuousClock.Instant) -> Double {
        start.map { max(0, (now - $0) / .seconds(1)) } ?? 0
    }

    /// The picker can read ahead while somebody speaks, and even while it waits for other windows.
    mutating func progress(_ news: Picker.Progress, at now: ContinuousClock.Instant) {
        if let start = deciding {
            if windows == nil && left == 0 { thought += elapsed(start, at: now) }
            deciding = now
        }
        switch news {
        case .load(let share):
            if load == nil { load = now }
            fraction = max(fraction, min(1, share))
        case .windows(let waiting): windows = waiting ? now : nil
        case .deciding(let starts):
            if !starts, deciding != nil, (0.02...60).contains(thought) {
                decisions = Array(decisions.suffix(4)) + [thought]
            }
            (deciding, thought, reading, left) = (starts ? now : nil, 0, nil, 0)
        case .reading(let part, let remaining, let tokens, let seconds):
            beganReading = true
            (reading, left) = (remaining > 0 ? part : nil, remaining)
            // A few last tokens mostly measure the cost of getting started.
            let rate = Double(tokens) / seconds
            if tokens >= 64, Self.rates.contains(rate) {
                speed = measured ? speed * 0.8 + rate * 0.2 : rate
                measured = true
            }
            if remaining == 0, measured { settings?.set(speed, forKey: "tokensPerSecond") }
        case .idle:
            beganReading = false
            (load, fraction, windows, reading, left, deciding, thought) = (nil, 0, nil, nil, 0, nil, 0)
        }
    }

    var part: WaitingFor? {
        if windows != nil { return .windows }
        switch reading {
        case .instructions: return .instructions
        case .apps: return .action
        case .window(let app) where !app.isEmpty: return .reading(app)
        default: return nil
        }
    }

    func seconds(at now: ContinuousClock.Instant, fresh: Bool = false) -> Double {
        let duration = decisions.isEmpty ? 1 : decisions.reduce(0, +) / Double(decisions.count)
        let spent = thought + (left == 0 && windows == nil ? elapsed(deciding, at: now) : 0)
        let choosing = max(0, duration - spent)
        let looking = windows == nil ? 0 : max(0, 1 - elapsed(windows, at: now))
        let time = elapsed(load, at: now)
        // Before the first callback there is no rate yet. The lesson gets an exact count once the vocabulary is in memory.
        let loading = load == nil || reading != nil ? 0 : fraction > 0 ? time * (1 - fraction) / fraction : max(0, 2 - time)
        let tokens = fresh && !beganReading ? Lesson.text.utf8.count / 4 : left
        return loading + max(looking, Double(tokens) / speed) + choosing
    }
}
