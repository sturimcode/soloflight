import AppKit
import QuartzCore

/// The drop of light outside the orb. It flies to the control the app has in mind and opens into a ring around it.
///
/// It draws over everything and never gets in the way: clicks go straight through. The app doesn't wait for it either.
@MainActor final class Pointer {
    var palette = Look.palette { didSet { paint() } }
    /// Called when the drop leaves the orb and when it is back.
    var isAway: (Bool) -> Void = { _ in }

    private let window: NSPanel
    // The ring: a glow, a line in the colors of the orb, and a fill that lights up. Its layers count from the corner of the ring.
    private let ring = CALayer(), flash = CAShapeLayer(), glow = CAShapeLayer(), rim = CAGradientLayer(), line = CAShapeLayer()
    private let flyer = CALayer(), drop = CALayer(), trail = CAShapeLayer()
    private static let room: CGFloat = 24
    private var box: CGRect?
    private var trip = 0
    /// When the ring is open, counted by the clock that layers use.
    private var opensAt = 0.0
    private var isRefused = false

    init() {
        window = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = Look.pointerLevel
        window.collectionBehavior = Look.everywhere
        (window.isOpaque, window.backgroundColor, window.hasShadow, window.ignoresMouseEvents, window.hidesOnDeactivate, window.canHide, window.isReleasedWhenClosed) = (false, .clear, false, true, false, false, false)
        let view = NSView()
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        window.contentView = view
        (line.lineWidth, line.fillColor, line.strokeColor) = (3, nil, .white)
        (glow.lineWidth, glow.fillColor, glow.shadowOffset, glow.shadowRadius, glow.shadowOpacity) = (3, nil, .zero, 7, 1)
        (trail.lineWidth, trail.fillColor, trail.lineCap, trail.shadowOffset, trail.shadowRadius, trail.shadowOpacity) = (3, nil, .round, .zero, 5, 0.8)
        (rim.mask, rim.startPoint, rim.endPoint) = (line, CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0))
        for layer in [ring, rim] { layer.anchorPoint = .zero }
        for layer in [flash, glow, rim] { ring.addSublayer(layer) }
        for layer in [ring, trail, flyer] { view.layer?.addSublayer(layer); layer.opacity = 0 }
        flyer.addSublayer(drop)
        paint()
    }

    private func paint() {
        rim.colors = [palette.color(\.warm), palette.color(\.rich), palette.color(\.warm)]
        (glow.strokeColor, glow.shadowColor) = (palette.color(\.rich, 0.35), palette.color(\.rich))
        (trail.strokeColor, trail.shadowColor) = (palette.color(\.warm, 0.55), palette.color(\.rich))
        flash.fillColor = palette.color(\.warm, 0.06)
        let image = Self.drawDrop(palette)
        drop.contents = image
        drop.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
        // The round end goes first and the tip trails behind.
        drop.setAffineTransform(CGAffineTransform(rotationAngle: .pi / 2))
    }

    // MARK: Pointing

    /// Points at a box on screen, counted from the top left. `orb` is the middle of the orb, counted from the bottom left.
    /// Says how long it takes until the ring is open.
    @discardableResult func point(at target: CGRect?, from orb: CGPoint) -> Double {
        guard let target, target.width > 0, target.height > 0 else { goHome(to: orb); return 0 }
        if isRefused {
            isRefused = false
            paint()
        }
        let new = Look.flip(target).insetBy(dx: -4, dy: -4)
        guard new != box else { return max(0, opensAt - CACurrentMediaTime()) }
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: new.midX, y: new.midY)) } ?? NSScreen.main
        guard let screen else { return 0 }
        trip += 1
        if window.frame != screen.frame { window.setFrame(screen.frame, display: false) }
        window.orderFrontRegardless()

        let there = new.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY), old = box.map { $0.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }
        box = new
        if let old {
            // Already out: the ring slides over.
            show(there, from: old, after: 0, for: 0.15)
            opensAt = CACurrentMediaTime() + 0.1
        } else {
            isAway(true)
            let start = CGPoint(x: orb.x - screen.frame.minX, y: orb.y - screen.frame.minY), middle = CGPoint(x: there.midX, y: there.midY)
            let time = Look.isCalm || !screen.frame.contains(orb) ? 0 : fly(from: start, to: middle)
            show(there, from: CGRect(x: middle.x - 7, y: middle.y - 7, width: 14, height: 14), after: time * 0.8, for: 0.18)
            opensAt = CACurrentMediaTime() + time * 0.8 + 0.1
        }
        return opensAt - CACurrentMediaTime()
    }

    /// Shakes its head and turns gray, because this can't be pressed.
    func refuse(after wait: Double) {
        let trip = trip
        Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard trip == self.trip, box != nil else { return }
            isRefused = true
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.2)
            rim.colors = [0.62, 0.45, 0.62].map { CGColor(gray: $0, alpha: 1) }
            (glow.strokeColor, glow.shadowColor) = (CGColor(gray: 0.45, alpha: 0.3), CGColor(gray: 0.35, alpha: 1))
            flash.fillColor = CGColor(gray: 0.5, alpha: 0.08)
            CATransaction.commit()
            guard !Look.isCalm else { return }
            let shake = CAKeyframeAnimation(keyPath: "position.x")
            (shake.values, shake.duration, shake.isAdditive) = ([0, -5, 5, -3, 3, 0], 0.34, true)
            ring.add(shake, forKey: "shake")
        }
    }

    private func goHome(to orb: CGPoint) {
        guard let old = box else { return }
        box = nil
        trip += 1
        let trip = trip, origin = window.frame.origin
        fade(ring, to: 0, for: 0.12)
        let time = Look.isCalm || !window.frame.contains(orb) ? 0.12 : fly(from: CGPoint(x: old.midX - origin.x, y: old.midY - origin.y), to: CGPoint(x: orb.x - origin.x, y: orb.y - origin.y))
        Task {
            try? await Task.sleep(for: .seconds(time * 0.85))
            guard trip == self.trip else { return }
            isAway(false)
            try? await Task.sleep(for: .seconds(0.3))
            guard trip == self.trip else { return }
            window.orderOut(nil)
        }
    }

    /// Lights up for a press. A second ring spreads from the first, the way a drop spreads on water.
    func press(at target: CGRect?) {
        guard let target, target.width > 0 else { return }
        let origin = window.frame.origin, there = Look.flip(target).insetBy(dx: -4, dy: -4).offsetBy(dx: -origin.x, dy: -origin.y)
        let glow = CABasicAnimation(keyPath: "fillColor")
        (glow.fromValue, glow.duration, glow.timingFunction) = (palette.color(\.warm, 0.36), 0.45, CAMediaTimingFunction(name: .easeOut))
        flash.add(glow, forKey: "press")
        guard !Look.isCalm, let root = window.contentView?.layer else { return }
        let wave = CAShapeLayer()
        (wave.fillColor, wave.strokeColor, wave.lineWidth, wave.opacity) = (nil, palette.color(\.warm), 2.5, 0)
        wave.path = Self.path(there.insetBy(dx: -18, dy: -18))
        root.addSublayer(wave)
        let grow = CABasicAnimation(keyPath: "path"), vanish = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        (grow.fromValue, grow.toValue, vanish.fromValue, vanish.toValue) = (Self.path(there), wave.path, 0.9, 0)
        (both.animations, both.duration, both.timingFunction) = ([grow, vanish], 0.45, CAMediaTimingFunction(name: .easeOut))
        CATransaction.begin()
        CATransaction.setCompletionBlock { wave.removeFromSuperlayer() }
        wave.add(both, forKey: "wave")
        CATransaction.commit()
    }

    func hide() {
        (box, trip) = (nil, trip + 1)
        for layer in [ring, trail, flyer] { layer.removeAllAnimations(); layer.opacity = 0 }
        window.orderOut(nil)
        isAway(false)
    }

    // MARK: Moving

    private static func path(_ box: CGRect) -> CGPath {
        let radius = max(1, min(11, min(box.width, box.height) / 2 - 0.5))
        return CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private func show(_ there: CGRect, from here: CGRect, after wait: Double, for time: Double) {
        let room = Self.room, now = ring.opacity > 0 ? ring.presentation() : nil
        func inside(_ box: CGRect) -> CGPath { Self.path(CGRect(x: room, y: room, width: box.width, height: box.height)) }
        func whole(_ box: CGRect) -> CGRect { CGRect(x: 0, y: 0, width: box.width + 2 * room, height: box.height + 2 * room) }
        let path = inside(there), old = now == nil ? inside(here) : flash.presentation()?.path ?? inside(here)

        func move(_ layer: CALayer, _ key: String, _ from: Any?) {
            let move = CABasicAnimation(keyPath: key)
            (move.fromValue, move.duration, move.beginTime, move.fillMode) = (from, time, CACurrentMediaTime() + wait, .backwards)
            move.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            layer.add(move, forKey: key)
        }
        let oldPlace = now?.position ?? CGPoint(x: here.minX - room, y: here.minY - room), oldSize = now.flatMap { _ in rim.presentation()?.bounds } ?? whole(here)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.position = CGPoint(x: there.minX - room, y: there.minY - room)
        rim.bounds = whole(there)
        for layer in [flash, glow, line] { layer.path = path }
        CATransaction.commit()
        move(ring, "position", oldPlace)
        move(rim, "bounds", oldSize)
        for layer in [flash, glow, line] { move(layer, "path", old) }
        fade(ring, to: 1, for: 0.06, after: wait)
    }

    private func fade(_ layer: CALayer, to opacity: Float, for time: Double, after wait: Double = 0) {
        let fade = CABasicAnimation(keyPath: "opacity")
        (fade.fromValue, fade.duration, fade.beginTime, fade.fillMode) = (layer.presentation()?.opacity ?? layer.opacity, time, CACurrentMediaTime() + wait, .backwards)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = opacity
        CATransaction.commit()
        layer.add(fade, forKey: "opacity")
    }

    /// Sends the drop along a slight curve. Returns how long it takes, which is never long.
    private func fly(from start: CGPoint, to end: CGPoint) -> Double {
        let dx = end.x - start.x, dy = end.y - start.y, distance = hypot(dx, dy)
        let time = 0.10 + min(0.12, distance / 9000)
        let bend = min(70, distance * 0.12) * (dx < 0 ? 1 : -1), path = CGMutablePath()
        path.move(to: start)
        path.addQuadCurve(to: end, control: CGPoint(x: (start.x + end.x) / 2 - dy / max(1, distance) * bend, y: (start.y + end.y) / 2 + dx / max(1, distance) * bend))
        let ease = CAMediaTimingFunction(controlPoints: 0.45, 0.05, 0.35, 1)
        let move = CAKeyframeAnimation(keyPath: "position")
        (move.path, move.rotationMode, move.calculationMode, move.timingFunction) = (path, .rotateAuto, .paced, ease)
        let stretch = CAKeyframeAnimation(keyPath: "transform.scale.x"), show = CAKeyframeAnimation(keyPath: "opacity")
        (stretch.values, stretch.keyTimes) = ([0.8, 1.5, 0.7], [0, 0.45, 1])
        (show.values, show.keyTimes) = ([0, 1, 1, 0], [0, 0.12, 0.82, 1])
        let all = CAAnimationGroup()
        (all.animations, all.duration) = ([move, stretch, show], time)
        flyer.add(all, forKey: "fly")

        // A thin tail along the same way, so the eye can follow.
        let head = CABasicAnimation(keyPath: "strokeEnd"), tail = CAKeyframeAnimation(keyPath: "strokeStart"), shown = CAKeyframeAnimation(keyPath: "opacity"), line = CAAnimationGroup()
        (head.fromValue, head.toValue, head.duration, head.fillMode, head.timingFunction) = (0, 1, time, .forwards, ease)
        (tail.values, tail.keyTimes, tail.timingFunctions) = ([0, 0, 1], [0, 0.25, 1], [ease, ease])
        (shown.values, shown.keyTimes) = ([0, 0.9, 0.9, 0], [0, 0.1, 0.7, 1])
        (line.animations, line.duration) = ([head, tail, shown], time * 1.35)
        trail.path = path
        trail.add(line, forKey: "fly")
        return time
    }

    /// The drop as a picture: white with a warm end, and light around it.
    static func drawDrop(_ palette: Palette) -> CGImage? {
        let side: CGFloat = 44, scale: CGFloat = 3
        guard let context = CGContext(data: nil, width: Int(side * scale), height: Int(side * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        let path = dropPath(center: CGPoint(x: side / 2, y: side / 2 - 3), body: 6.4, tip: 1.4, height: 11.5)
        context.setShadow(offset: .zero, blur: 9 * scale, color: palette.color(\.rich, 0.95))
        context.addPath(path)
        context.setFillColor(palette.color(\.light))
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.addPath(path)
        context.clip()
        if let gradient = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 1, alpha: 1), palette.color(\.light)] as CFArray, locations: [0.35, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: side / 2 + 6), end: CGPoint(x: 0, y: side / 2 - 10), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        return context.makeImage()
    }

    /// A round body with a small round tip above it, joined by straight sides.
    nonisolated static func dropPath(center: CGPoint, body: CGFloat, tip: CGFloat, height: CGFloat) -> CGPath {
        let lean = asin((body - tip) / height), path = CGMutablePath()
        path.addArc(center: center, radius: body, startAngle: .pi - lean, endAngle: lean, clockwise: false)
        path.addArc(center: CGPoint(x: center.x, y: center.y + height), radius: tip, startAngle: lean, endAngle: .pi - lean, clockwise: false)
        path.closeSubpath()
        return path
    }
}
