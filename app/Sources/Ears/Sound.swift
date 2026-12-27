import Foundation

/// The sound of the current request, and when somebody was last heard in it. Times are in seconds since the microphone opened.
struct Sound {
    static let rate = 16000.0
    private static let block = 160  // 10 ms

    private(set) var samples: [Float] = []
    private var first = 0, checked = 0
    /// The end of the last bit of voice.
    private(set) var voice: Double?
    /// A second sound may already have begun by the time the first one has been heard.
    private(set) var stopped = 0.0
    /// The last time the voice was about as loud as before.
    private(set) var near: Double?
    /// When they began again after a pause.
    private(set) var began = 0.0
    /// How loud it is right now, 0 to 1.
    private(set) var level: Float = 0
    private var room: [Float] = []
    private var floor: Float?
    private var strength: Float = 0, strongest: Float = 0
    /// Which of the last blocks were loud, the newest in the lowest bit.
    private var loud: UInt32 = 0

    /// Counting can go on from an earlier moment, for an answer to a question from before.
    init(from time: Double = 0) { (first, checked) = (Int(time * Self.rate), Int(time * Self.rate)) }

    var start: Double { Double(first) / Self.rate }
    var now: Double { Double(first + samples.count) / Self.rate }

    mutating func add(_ new: [Float]) {
        samples += new
        while checked + Self.block <= first + samples.count {
            let from = max(0, checked - first)
            look(at: samples[from..<min(samples.count, from + Self.block)])
            checked += Self.block
        }
    }

    private mutating func look(at block: ArraySlice<Float>) {
        var peak: Float = 0, power: Float = 0
        for sample in block { peak = max(peak, abs(sample)); power += sample * sample }
        let volume = max(0, min(1, (10 * log10(power / Float(block.count) + 1e-9) + 48) / 36))
        level = max(volume, level * 0.88)

        // Even a loud fan is there between syllables. Average over a few blocks, since even a steady hiss has peaks and dips.
        strength = room.isEmpty ? power : strength * 0.75 + power * 0.25
        room.append(strength)
        if room.count > 50 { room.removeFirst() }
        if room.count == 50, let low = room.min() {
            // A drawn out vowel can fill half a second on its own. Let the floor fall at once, but take longer to raise it.
            floor = min(low, (floor ?? low) * 0.995 + low * 0.005)
        }
        loud = loud << 1 | (peak > 0.009 && power > (floor ?? 0) * 3 ? 1 : 0)
        // A quieter voice in the room still gets heard. Only when the words stop changing can we tell that it isn't theirs.
        strongest *= 0.997
        // Someone who is talking stays loud for a while. A key or a cup on the table doesn't.
        let end = Double(checked + Self.block) / Self.rate, isTalking = voice.map { end < $0 + 0.3 } ?? false
        if !isTalking, let voice { stopped = voice }
        if loud & 1 == 1, (loud & 0xFFF).nonzeroBitCount >= (isTalking ? 2 : 4) {
            voice = end
            strongest = max(strongest, strength)
            if strength * 16 >= strongest {
                if let near, end - near >= 0.3 { began = end }
                near = end
            }
        }
    }

    /// As much of this stretch as is still there.
    func part(endingAt end: Double, seconds: Double) -> [Float] {
        let count = min(samples.count, max(0, Int(end * Self.rate) - first))
        return Array(samples.prefix(count).suffix(Int(seconds * Self.rate)))
    }

    /// Drops everything before a moment.
    mutating func drop(before time: Double) {
        let count = min(samples.count, max(0, Int(time * Self.rate) - first))
        samples.removeFirst(count)
        first += count
    }
}
