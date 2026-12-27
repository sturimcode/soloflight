import Stage
import SwiftUI

/// What the app does, in ten seconds: somebody says something, the drop flies there, and it happens. It goes round and round, because the last request puts everything back.
struct Film: View {
    /// A moment to stop at. For pictures, and for people who want less motion.
    var at: Double?
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var isCalm

    private struct Request { var words: String, spot: LampPanel.Spot, isOn: Bool, light: Practice.Light }
    private static let requests = [
        Request(words: "Turn on the lamp", spot: .lamp, isOn: true, light: .amber),
        Request(words: "Make it green", spot: .color(.green), isOn: true, light: .green),
        Request(words: "Turn it off", spot: .lamp, isOn: false, light: .green),
    ]
    static let each = 3.4

    var body: some View {
        Group {
            if let at { scene(at) } else if isCalm { scene(2.1) } else {
                // The clock may be set back while it plays.
                TimelineView(.animation) { scene(abs($0.date.timeIntervalSince(start)).truncatingRemainder(dividingBy: Self.each * Double(Self.requests.count))) }
            }
        }
        .accessibilityHidden(true)
    }

    private func scene(_ time: Double) -> some View {
        let number = min(Self.requests.count - 1, Int(time / Self.each)), now = time - Double(number) * Self.each, request = Self.requests[number]
        let before = Self.requests[(number + Self.requests.count - 1) % Self.requests.count], isDone = now > 1.72
        func share(_ from: Double, _ to: Double) -> Double { min(1, max(0, (now - from) / (to - from))) }
        func soft(_ share: Double) -> Double { share * share * (3 - 2 * share) }
        let words = request.words.split(separator: " "), said = words.prefix(Int((share(0.25, 1.05) * Double(words.count)).rounded(.up))).joined(separator: " ")
        let out = share(1.22, 1.55), home = share(2.45, 2.80), ring = share(1.50, 1.66) * (1 - share(2.40, 2.55)), turn = soft(share(1.72, 2.02)), flip = soft(share(1.72, 1.88))
        let glow = (RoomView.glow(before.isOn), RoomView.glow(request.isOn)), color = before.isOn ? before.light.color.mix(with: request.light.color, by: turn) : request.light.color
        return RoomView(glow: glow.0 + (glow.1 - glow.0) * turn, color: color)
            .overlay(alignment: .trailing) {
                LampPanel(isOn: .constant(request.isOn), light: .constant(isDone ? request.light : before.light), brightness: .constant(60), parts: [.lamp, .color],
                          drawn: (before.isOn ? 1 : 0) + ((request.isOn ? 1 : 0) - (before.isOn ? 1 : 0)) * flip)
                    .allowsHitTesting(false)
                    .padding(.trailing, 52)
                    .offset(y: -44)
            }
            .overlay(alignment: .bottom) { MiniBar(words: said, isAway: out > 0 && home < 1).padding(.bottom, 20) }
            .overlayPreferenceValue(LampPanel.Spots.self) { spots in
                GeometryReader { room in
                    if let spot = spots[request.spot] {
                        let box = room[spot].insetBy(dx: -4, dy: -4), orb = CGPoint(x: room.size.width / 2, y: room.size.height - 20 - MiniBar.orbAbove)
                        if ring > 0 { Ring(cornerRadius: box.height / 2).frame(width: box.width, height: box.height).scaleEffect(0.7 + 0.3 * ring).opacity(ring).position(x: box.midX, y: box.midY) }
                        if out > 0, out < 1 { Flight(from: orb, to: CGPoint(x: box.midX, y: box.midY), at: out) }
                        if home > 0, home < 1 { Flight(from: CGPoint(x: box.midX, y: box.midY), to: orb, at: home) }
                    }
                }
            }
    }
}

/// The orb with the words below it, the way it sits at the bottom of the screen.
struct MiniBar: View {
    var words: String, isAway = false, isTyped = false
    static let radius: CGFloat = 26, height: CGFloat = 34, overlap: CGFloat = 4
    /// From the bottom of the pill to the middle of the orb.
    static let orbAbove = height - overlap + radius

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 9) {
                HStack(spacing: 1) {
                    Text(words.isEmpty ? "Listening" : words).foregroundStyle(.white.opacity(words.isEmpty ? 0.5 : 0.95)).contentTransition(.identity)
                    if isTyped { Rectangle().fill(Tint.warm).frame(width: 1.5, height: 16) }
                }
                Image(systemName: "stop.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.85)).frame(width: 20, height: 20).background(.white.opacity(0.14), in: .circle)
            }
            .font(.system(size: 13.5, weight: .medium))
            .fixedSize()
            .padding(.leading, 15)
            .padding(.trailing, 7)
            .frame(height: Self.height)
            .background(Color(white: 0.10).opacity(0.80), in: .capsule)
            .overlay { Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1) }
            OrbPicture(radius: Self.radius, awake: 0.9, isAway: isAway).frame(width: Self.radius * 3.5, height: Self.radius * 3.5).padding(.bottom, Self.orbAbove - Self.radius * 1.75)
        }
        .frame(height: Self.orbAbove + Self.radius * 1.75, alignment: .bottom)
    }
}

/// The orb. In a picture of a window it is a picture too, because what the graphics chip draws doesn't show up there.
struct OrbPicture: View {
    /// How far a film is, in seconds, while pictures are made. Nil in a real window.
    static var moment: Double?
    let radius: CGFloat
    var awake: Float = 0.75, isAway = false, isWorking = false

    var body: some View {
        if let moment = Self.moment {
            let side = Int(radius * 3.5 * 2)
            if let image = OrbPictures.make(OrbMood(awake: awake, work: isWorking ? 1 : 0, home: isAway ? 0 : 1), time: 3.2 + moment, palette: .meadow, side: side, radius: Float(radius * 2)) {
                Image(decorative: image, scale: 2).frame(width: radius * 3.5, height: radius * 3.5)
            }
        } else { LiveOrb(radius: radius, awake: awake, isWorking: isWorking, isHome: !isAway) }
    }
}

/// The ring the drop opens into around whatever it is about to press.
struct Ring: View {
    var cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .strokeBorder(LinearGradient(colors: [Tint.warm, Tint.rich, Tint.warm], startPoint: .bottomLeading, endPoint: .topTrailing), lineWidth: 3)
            .shadow(color: Tint.rich.opacity(0.9), radius: 7)
            .background(Tint.warm.opacity(0.08), in: .rect(cornerRadius: cornerRadius))
    }
}

/// The drop on its way, with its round end first and a trail behind it.
struct Flight: View {
    let from: CGPoint, to: CGPoint, at: Double

    private func place(_ share: Double) -> CGPoint {
        let t = share * share * (3 - 2 * share), lift = CGPoint(x: (from.x + to.x) / 2 - (to.y - from.y) * 0.18, y: (from.y + to.y) / 2 + (to.x - from.x) * 0.18)
        func on(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) -> CGFloat { (1 - t) * (1 - t) * a + 2 * (1 - t) * t * b + t * t * c }
        return CGPoint(x: on(from.x, lift.x, to.x), y: on(from.y, lift.y, to.y))
    }

    var body: some View {
        let now = place(at), before = place(max(0, at - 0.04)), trail = stride(from: max(0, at - 0.30), through: at, by: 0.02).map(place)
        ZStack {
            Path { path in path.addLines(trail) }.stroke(Tint.warm.opacity(0.55), style: StrokeStyle(lineWidth: 3, lineCap: .round)).shadow(color: Tint.rich.opacity(0.8), radius: 5)
            if let drop = OrbPictures.drop {
                Image(decorative: drop, scale: 3).rotationEffect(.radians(atan2(now.y - before.y, now.x - before.x) - .pi / 2)).position(now)
            }
        }
    }
}
