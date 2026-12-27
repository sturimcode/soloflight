struct FirstSound {
    let chosen: UInt32
    let began: ContinuousClock.Instant
    private(set) var winner: UInt32?
    private var other: UInt32?
    private var checked = false, warned = false

    init(chosen: UInt32, began: ContinuousClock.Instant) {
        self.chosen = chosen
        self.began = began
    }

    mutating func take(_ piece: [Float], from device: UInt32) -> [Float]? {
        guard !piece.isEmpty else { return nil }
        if let winner { return device == winner ? piece : nil }
        guard device == chosen || device == other, piece.contains(where: { $0 != 0 && $0.isFinite }) else { return nil }
        winner = device
        return piece
    }

    mutating func fallback(at now: ContinuousClock.Instant, _ builtIn: () -> UInt32?) -> UInt32? {
        guard winner == nil, !checked, now >= began + .milliseconds(500) else { return nil }
        checked = true
        guard let device = builtIn(), device != chosen else { return nil }
        other = device
        return device
    }

    mutating func warn(at now: ContinuousClock.Instant) -> Bool {
        guard winner == nil, !warned, now >= began + .milliseconds(2500) else { return false }
        warned = true
        return true
    }
}
