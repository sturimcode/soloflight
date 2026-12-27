import SwiftUI

/// What the pill under the orb shows.
@MainActor @Observable final class BarModel {
    enum Mode: Equatable { case label, field }

    var mode = Mode.label
    var isOpen = false
    /// All of what they said is done. Then the stop button is a check mark for a moment, so none of their words move.
    var isDone = false
    /// Goes up whenever something has worked.
    var pulses = 0
    var microphone = OrbView.Goal.Microphone.off
    var isSmall: Bool { microphone == .waiting }
    var isMicrophoneOn: Bool { microphone == .listening }
    var showsPill: Bool { mode == .field || !line.text.isEmpty || line.detail != nil }
    var isOut: Bool { isOpen && showsPill }

    func orbScale(calm: Bool) -> CGFloat {
        if !isOpen && !calm { return 0.35 }
        return isSmall ? 0.55 : 1
    }

    func takesClick(at point: CGPoint) -> Bool {
        guard isOpen else { return false }
        return showsPill && pillFrame.contains(point) || hypot(point.x - orbFrame.midX, point.y - orbFrame.midY) < Look.orbRadius * orbScale(calm: false) + 2
    }

    func stop() { if isOut { actions.stop() } }

    /// The words on the pill, or in the field while nothing has been typed. Quiet ones only say what is going on.
    var line = Line() { didSet { fit() } }
    var share: Double? { didSet { if (oldValue == nil) != (share == nil) { fit() } } }
    private(set) var width: CGFloat = 0
    var lift: CGFloat = 0
    /// The space on either side of the orb. If it was dropped at the edge, let the pill grow into the screen.
    var room = CGRect.infinite
    var shift: CGFloat {
        guard line.detail != nil else { return 0 }
        let half = (mode == .field ? Look.fieldWidth : width + 15 + 9 + 22 + 7) / 2
        return min(max(0, room.minX + half), room.maxX - half)
    }
    var isEmpty = true { didSet { if !isEmpty { mark(false, atOnce: true) } } }

    /// `atOnce` is for when something else comes up. The check mark must not stand next to words it isn't meant for.
    func mark(_ done: Bool, atOnce: Bool = false) {
        guard isDone != done else { return }
        withAnimation(atOnce || Look.isCalm ? Look.calm : Look.morph) { isDone = done }
    }

    /// They go up when the field should be emptied, and when it should take the keyboard.
    var clears = 0
    var focuses = 0

    /// Where things ended up, counted from the top left of the panel.
    @ObservationIgnored var orbFrame = CGRect.zero
    @ObservationIgnored var pillFrame = CGRect.zero
    @ObservationIgnored var actions: Stage.Actions
    @ObservationIgnored var focused: (Int, NSTextView) -> Void = { _, _ in }
    @ObservationIgnored var entered: () -> Void = {}
    @ObservationIgnored var drag: (NSEvent) -> Void = { _ in }

    struct Line: Equatable {
        enum Kind { case waiting, words, news }
        var kind = Kind.waiting, text = ""
        var symbol: String?
        /// Fades in and out while the app isn't ready yet.
        var breathes = false
        var detail: String?

        @MainActor var width: CGFloat { Field.width(of: text) + (symbol == nil ? 0 : 20) }
        @MainActor var smallWidth: CGFloat { ceil(((detail ?? "") as NSString).size(withAttributes: [.font: Field.small]).width) + 2 }
    }

    init(_ actions: Stage.Actions) { self.actions = actions }

    /// The bar stays put when a shorter name takes the place of a longer one.
    private func fit() {
        guard line.detail != nil else { width = 0; return }
        width = max(width, min(Look.widest, max(line.width, line.smallWidth + (share == nil ? 0 : Look.track + Look.gap))))
    }
}

struct BarView: View {
    let model: BarModel
    let orb: OrbView
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        VStack(spacing: -Look.overlap) {
            OrbHolder(orb: orb)
                .frame(width: Look.orbRoom, height: Look.orbRoom)
                .overlay { Handle(click: { model.actions.toggleMicrophone() }, drag: { model.drag($0) }).frame(width: Look.orbRadius * 2, height: Look.orbRadius * 2) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.orbFrame = $0 }
                .scaleEffect(model.orbScale(calm: isCalm))
                .zIndex(1)
                .accessibilityElement()
                .accessibilityLabel("Microphone")
                .accessibilityValue(model.isMicrophoneOn ? "On" : "Off")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.actions.toggleMicrophone() }
            Pill(model: model)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.pillFrame = $0 }
                .offset(x: model.shift, y: model.isOut || isCalm ? 0 : -26)
                .scaleEffect(model.isOut || isCalm ? 1 : 0.6, anchor: .top)
                .opacity(model.showsPill ? 1 : 0)
                .allowsHitTesting(model.isOut)
                .accessibilityHidden(!model.isOut)
        }
        // Behind the pill, so it never covers a word.
        .background(alignment: .top) { if !isCalm { Ring(pulses: model.pulses).frame(width: Look.orbRoom, height: Look.orbRoom) } }
        .opacity(model.isOpen ? 1 : 0)
        .padding(.top, Look.aboveOrb - model.lift)
        .frame(width: Look.panel.width, height: Look.panel.height, alignment: .top)
    }
}

/// Something has worked. A ring of the orb's own light moves outward, because that is noticed without looking at it.
struct Ring: View {
    struct Wave { var size: CGFloat = 1, light = 0.0 }
    let pulses: Int

    var body: some View {
        Self.light.keyframeAnimator(initialValue: Wave(), trigger: pulses) { ring, wave in ring.scaleEffect(wave.size).opacity(wave.light) } keyframes: { _ in
            KeyframeTrack(\.size) {
                MoveKeyframe(1)
                CubicKeyframe(Look.ringSize, duration: Look.ringTime)
            }
            KeyframeTrack(\.light) {
                MoveKeyframe(1)
                CubicKeyframe(0, duration: Look.ringTime)
            }
        }
    }

    static var light: some View {
        let clear = Tint.rich.opacity(0)
        return Circle()
            .fill(RadialGradient(stops: [.init(color: clear, location: 0.5), .init(color: Tint.rich, location: 0.86), .init(color: clear, location: 1)], center: .center, startRadius: 0, endRadius: Look.orbRadius))
            .frame(width: Look.orbRadius * 2, height: Look.orbRadius * 2)
    }
}

struct Pill: View {
    let model: BarModel
    private let shape = RoundedRectangle(cornerRadius: Look.pillHeight / 2, style: .circular)

    var body: some View { face.glassEffect(.regular, in: shape) }

    var face: some View {
        content
            .clipShape(shape)
            // Mostly solid. Clear glass looks good until there is something colorful behind it, and then nobody can read the words.
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.84), in: shape)
    }

    @ViewBuilder private var content: some View {
        let height = Look.pillHeight + (model.line.detail == nil ? 0 : Look.extra)
        switch model.mode {
        case .label:
            HStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    words
                    detail
                }
                .frame(width: model.line.detail == nil ? nil : model.width, alignment: .leading)
                stop
            }
            .padding(.leading, 15)
            .padding(.trailing, 7)
            .frame(height: height)
            .transition(.opacity)
        case .field:
            HStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    Field(clears: model.clears, focuses: model.focuses, focused: model.focused, typed: { model.isEmpty = $0.isEmpty; model.actions.typed($0) }, entered: { model.entered() })
                        .overlay(alignment: .leading) { if model.isEmpty { words.padding(.leading, model.line.kind == .waiting ? 2 : 9).allowsHitTesting(false) } }
                    if model.isEmpty { detail.padding(.leading, 2) }
                }
                stop
            }
            .padding(.leading, 17)
            .padding(.trailing, 7)
            .frame(width: Look.fieldWidth, height: height)
            .transition(.opacity)
        }
    }

    private var words: some View {
        let line = model.line
        return LineView(line: line)
            .accessibilityElement()
            .accessibilityLabel([line.text, line.detail].compactMap { $0 }.joined(separator: ", "))
            .accessibilityValue(model.isDone ? "Done" : model.share.map(Wording.percent) ?? "")
    }

    @ViewBuilder private var detail: some View {
        if let text = model.line.detail {
            HStack(spacing: Look.gap) {
                Text(verbatim: text)
                    .font(Font(Field.small))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let share = model.share { WaitBar(share: share) }
            }
            .frame(maxWidth: Look.widest)
            .accessibilityHidden(true)
        }
    }

    private var stop: some View {
        Button { model.stop() } label: {
            ZStack {
                Image(systemName: "stop.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .opacity(model.isDone ? 0 : 1)
                Circle().fill(LinearGradient(colors: Tint.button, startPoint: .top, endPoint: .bottom))
                    .overlay { Image(systemName: "checkmark").font(.system(size: 10.5, weight: .heavy)).foregroundStyle(.white) }
                    .scaleEffect(model.isDone ? 1 : 0.5)
                    .opacity(model.isDone ? 1 : 0)
            }
            .frame(width: 22, height: 22)
            .background(Color.primary.opacity(0.11), in: .circle)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("Stop (Esc)")
        .accessibilityLabel("Stop")
    }
}

struct WaitBar: View {
    let share: Double

    var body: some View {
        Capsule().fill(.primary.opacity(0.12))
            .frame(width: Look.track, height: 3)
            .overlay(alignment: .leading) {
                // Even at the last pixel it must still look unfinished.
                Capsule().fill(Tint.rich).frame(width: (Look.track - 1) * share)
            }
            .transaction { $0.animation = nil }
    }
}

/// One line of words. It opens up as more are said, and long ones show their end.
private struct LineView: View {
    let line: BarModel.Line
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        let icon: CGFloat = line.symbol == nil ? 0 : 20
        let whole = line.width, width = min(whole, Look.widest), isLong = whole > width
        ZStack(alignment: isLong ? .trailing : .leading) {
            HStack(spacing: 0) {
                if let symbol = line.symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).frame(width: icon, alignment: .leading) }
                Text(line.text).font(Font(Field.font)).foregroundStyle(line.kind == .waiting ? .secondary : .primary).contentTransition(.identity)
            }
            .fixedSize()
            .phaseAnimator(line.breathes && !isCalm ? [1, 0.4] : [1]) { view, opacity in view.opacity(opacity) } animation: { _ in .easeInOut(duration: 0.8) }
            .id(line.kind)
            .transition(.opacity)
        }
        .frame(width: width, alignment: isLong ? .trailing : .leading)
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [isLong ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: 24)
                Color.black
            }
            .frame(height: Look.pillHeight)
        }
    }
}

private struct OrbHolder: NSViewRepresentable {
    let orb: OrbView
    func makeNSView(context: Context) -> OrbView { orb }
    func updateNSView(_ view: OrbView, context: Context) {}
}

/// Turns the microphone on and off when clicked, and moves everything when dragged.
private struct Handle: NSViewRepresentable {
    let click: () -> Void
    let drag: (NSEvent) -> Void

    final class Catcher: NSView {
        var click: () -> Void = {}
        var drag: (NSEvent) -> Void = { _ in }
        private var start: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
        override func mouseDragged(with event: NSEvent) {
            guard let from = start, hypot(event.locationInWindow.x - from.x, event.locationInWindow.y - from.y) > 3 else { return }
            start = nil
            drag(event)
        }
        override func mouseUp(with event: NSEvent) { if start != nil { click() }; start = nil }
    }

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { (view.click, view.drag) = (click, drag) }
}
