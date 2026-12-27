import Core

/// One wait may go through several parts. Only the first has to wait a second and a half, and a part that comes and goes in a flash is never shown.
struct Waiting {
    private var reason: WaitingFor?, began: ContinuousClock.Instant?, bar: Bar?
    private var deferred = false
    private(set) var shown: WaitingFor?, next: ContinuousClock.Instant?, share: Double?
    private(set) var note: BarModel.Line?

    /// Keep both lines together because the request can be forgotten sooner than the note can be read.
    mutating func showNote(_ text: String, words: String, at now: ContinuousClock.Instant) {
        self = Waiting()
        note = BarModel.Line(kind: .words, text: words, detail: text)
        next = now + .seconds(max(Gate.noteFor, Wording.time(for: text)))
    }

    mutating func heard(_ words: String) {
        guard let note, !words.isEmpty else { return }
        guard Speech.plain(words) == Speech.plain(note.text) else { self = Waiting(); return }
        self.note?.text = words
    }

    mutating func update(_ new: WaitingFor?, seconds: Double? = nil, at now: ContinuousClock.Instant, immediate: Bool = false) {
        guard let new else { self = Waiting(); return }
        guard note == nil else { return }
        let start = began ?? now
        began = start
        let reached = max(share ?? 0, bar?.value(at: now) ?? 0)
        if let seconds, seconds.isFinite {
            bar = Bar(start: now, from: reached, seconds: max(0, seconds))
        } else {
            // An unknown wait gets no bar of its own. One they have seen already stays where it was.
            if share != nil { share = reached }
            bar = nil
        }
        if immediate {
            (reason, shown, next) = (new, new, nil)
        } else if new != reason || shown == nil && next == nil {
            reason = new
            deferred = false
            next = new == shown ? nil : max(start + .milliseconds(1500), now + .milliseconds(800))
        }
        advance(to: now)
    }

    mutating func advance(to now: ContinuousClock.Instant) {
        if let next, now >= next {
            if note != nil { self = Waiting(); return }
            self.next = nil
            // Another short estimate mustn't put the same line off again.
            if shown == nil, !deferred, let bar, case let left = bar.seconds - bar.elapsed(at: now), left > 0, left < 1 {
                deferred = true
                self.next = now + .seconds(left)
                return
            }
            shown = reason
        }
        if shown != nil, let bar { share = max(share ?? 0, bar.value(at: now)) }
    }

    var moves: Bool { shown != nil && bar != nil }

    /// A new estimate can only change the speed from here on. Leave the last part for overruns, slowing down without ever arriving.
    private struct Bar {
        let start: ContinuousClock.Instant, from: Double, seconds: Double

        func elapsed(at now: ContinuousClock.Instant) -> Double { max(0, (now - start) / .seconds(1)) }

        func value(at now: ContinuousClock.Instant) -> Double {
            let t = elapsed(at: now) / max(0.5, seconds)
            let part = t <= 0.85 ? t : 1 - 0.15 / (1 + (t - 0.85) / 0.15)
            return min(1.0.nextDown, from + (1 - from) * part)
        }
    }
}
