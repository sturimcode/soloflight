import AppKit
import QuartzCore
import SwiftUI
import Synchronization

/// The orb inside one of our own windows.
public struct LiveOrb: NSViewRepresentable {
    private let radius: CGFloat, awake: Float, isWorking: Bool, isHome: Bool

    /// `isHome` is false while its drop is out.
    public init(radius: CGFloat, awake: Float = 0.4, isWorking: Bool = false, isHome: Bool = true) {
        (self.radius, self.awake, self.isWorking, self.isHome) = (radius, awake, isWorking, isHome)
    }

    public func makeNSView(context: Context) -> NSView {
        let orb = OrbView(frame: .zero)
        orb.goal.radius = radius
        orb.isRunning = true
        return orb
    }

    public func updateNSView(_ view: NSView, context: Context) {
        guard let orb = view as? OrbView else { return }
        (orb.goal.awake, orb.goal.isWorking, orb.goal.isHome) = (awake, isWorking, isHome)
    }

    public static func dismantleNSView(_ view: NSView, coordinator: ()) { (view as? OrbView)?.isRunning = false }

    /// The light around the orb needs room.
    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? { CGSize(width: radius * 3.5, height: radius * 3.5) }
}

/// The orb on screen. The rest of the app only says how things are, and the orb moves there by itself.
final class OrbView: NSView {
    struct Goal: Sendable {
        enum Microphone { case off, waiting, listening }
        var microphone = Microphone.off
        var palette = Look.palette
        /// 0 no color, 0.4 waiting, 1 hearing someone.
        var awake: Float = 0
        /// How loud the voice is.
        var level: Float = 0
        var isWorking = false
        /// False while the drop is out pressing something.
        var isHome = true
        var isCalm = false
        /// Goes up whenever something has worked.
        var pulses = 0
        var radius = Look.orbRadius
        /// Pixels per point.
        var scale: CGFloat = 2
    }

    var goal = Goal() { didSet { let goal = goal; shared.withLock { $0.goal = goal } } }

    private struct Shared: Sendable { var goal = Goal(), run = 0 }
    private let shared = Box(Mutex(Shared()))
    private let metal = CAMetalLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        metal.device = OrbRenderer.shared?.device
        metal.pixelFormat = OrbRenderer.format
        metal.isOpaque = false
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer = metal
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); fit() }
    override func viewDidChangeBackingProperties() { fit() }
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); fit() }

    private func fit() {
        goal.scale = window?.backingScaleFactor ?? 2
        metal.contentsScale = goal.scale
        metal.drawableSize = CGSize(width: bounds.width * goal.scale, height: bounds.height * goal.scale)
    }

    /// Drawing happens on a thread of its own. The model keeps the graphics chip busy while someone talks,
    /// and waiting for a free frame would hold up the whole app.
    var isRunning = false {
        didSet {
            guard isRunning != oldValue else { return }
            goal.isCalm = Look.isCalm
            let run = shared.withLock { $0.run += 1; return $0.run }
            guard isRunning, OrbRenderer.shared != nil else { return }
            let thread = Thread { [metal = Box(metal), shared] in
                let motion = Motion { shared.withLock { $0.run == run ? $0.goal : nil } }
                let link = CAMetalDisplayLink(metalLayer: metal.value)
                link.delegate = motion
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                link.add(to: .current, forMode: .default)
                while motion.isGoing { RunLoop.current.run(mode: .default, before: .distantFuture) }
                link.invalidate()
            }
            (thread.name, thread.qualityOfService) = ("orb", .userInteractive)
            thread.start()
        }
    }

    /// Lets the drawing thread share something that is safe to share, which the compiler can't tell.
    private final class Box<Value: ~Copyable>: @unchecked Sendable {
        let value: Value
        init(_ value: consuming Value) { self.value = value }
        func withLock<State, Result>(_ work: (inout sending State) -> sending Result) -> Result where Value == Mutex<State> { value.withLock(work) }
    }

    /// Moves the orb a little closer to the goal for every frame.
    private final class Motion: NSObject, CAMetalDisplayLinkDelegate {
        private(set) var isGoing = true
        private let goal: () -> Goal?
        private var now = OrbMood(awake: 0)
        private var wasListening = false, pulses: Int?, sincePulse = 1.0
        private var speed: Float = 0  // of the drop coming home
        private var last = 0.0, time = Double.random(in: 0...600), turn = Double.random(in: 0...600)

        init(goal: @escaping () -> Goal?) { self.goal = goal }

        func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
            guard let goal = goal() else { return isGoing = false }
            let step = last == 0 ? 1.0 / 60 : min(0.05, max(0, update.targetPresentationTimestamp - last)), calm = goal.isCalm
            last = update.targetPresentationTimestamp
            func approach(_ value: Float, _ goal: Float, _ rate: Double) -> Float { value + (goal - value) * Float(1 - exp(-step * rate)) }

            // Several level readings can arrive before the first frame.
            if goal.microphone == .waiting {
                (now.awake, now.home, speed) = (0, 0, 0)
            } else if goal.microphone == .listening, !wasListening {
                now.awake = 1
            } else {
                now.awake = approach(now.awake, goal.awake, 9)
            }
            wasListening = goal.microphone == .listening
            // Something has worked, so it lights up and swells once. What was before this view began is over.
            sincePulse = pulses ?? goal.pulses == goal.pulses ? sincePulse + step : 0
            pulses = goal.pulses
            if sincePulse < Look.swellTime { now.awake = 1 }
            let swell = calm || sincePulse >= Look.swellTime ? 0 : Look.swell * sin(.pi * sincePulse / Look.swellTime)
            now.level = approach(now.level, calm ? 0 : goal.level, goal.level > now.level ? 28 : 8)
            now.work = approach(now.work, goal.isWorking ? 1 : 0, 8)
            // The drop leaves at once and comes back with a small bounce.
            if goal.isHome, !calm {
                speed += ((1 - now.home) * 320 - speed * 20) * Float(step)
                now.home += speed * Float(step)
            } else {
                (now.home, speed) = (approach(now.home, goal.isHome ? 1 : 0, 26), 0)
            }
            now.drop.y = calm ? 0 : 0.022 * Float(sin(time * 1.4)) - 0.10 * now.level
            time += step * (calm ? 0.12 : 1)
            turn += step * (calm ? 0.05 : 0.42 + 2.6 * Double(now.work) + 0.9 * Double(now.level))
            OrbRenderer.shared?.draw(now, time: time, turn: turn, palette: goal.palette, radius: Float(goal.radius * goal.scale * (1 + swell)), into: update.drawable.texture, then: update.drawable)
        }
    }
}
