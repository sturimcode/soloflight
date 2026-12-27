import AppKit
import Core
import SwiftUI

/// A small card right beside the control it is about, because that is where the person is looking.
@MainActor final class Bubble {
    /// With one choice the card has a yes and a no. Several stand below each other, each with its number. `asked` is what it is about.
    struct Question: Equatable { var text = "", hint = "", choices: [String] = [], asked: Core.Question? = nil }
    enum Content: Equatable { case note(String), question(Question) }

    @MainActor @Observable final class Model {
        var content = Content.note("")
        var isOpen = false
        /// The side of the control it is on. It grows from there. Without one it lies on top of the control.
        var side: Edge?
        /// Since when what it says can be read.
        var since = ContinuousClock.now

        /// The question a click on the card answers. The card comes up where someone is looking, so also where they may be about to click. Nobody can have
        /// read it sooner than this.
        func question(at moment: ContinuousClock.Instant = .now) -> Core.Question? {
            guard isOpen, case .question(let shown) = content, moment - since > .milliseconds(300) else { return nil }
            return shown.asked
        }
    }

    private let panel: CardPanel, model = Model()
    /// Where the card is, counted from the bottom left of the screen.
    private var box = CGRect.zero
    private var turn = 0

    /// Nil means none of them.
    init(answer: @escaping (Int?, Core.Question) -> Void) {
        panel = CardPanel(BubbleView(model: model) { [model] choice in if let asked = model.question() { answer(choice, asked) } }, level: Look.barLevel)
    }

    var isNote: Bool { if model.isOpen, case .note = model.content { true } else { false } }

    /// True when a click at this point is meant for one of the buttons.
    func takesClick(at point: CGPoint) -> Bool {
        if model.isOpen, case .question = model.content { box.contains(point) } else { false }
    }

    func acceptClicks(_ accepts: Bool) { panel.acceptClicks(accepts) }

    /// `target` and `taken` count from the bottom left. `wait` is how long the drop still needs to get there.
    func show(_ content: Content, beside target: CGRect, avoiding taken: CGRect, after wait: Double = 0) {
        turn += 1
        let turn = turn
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: target.midX, y: target.midY)) }) ?? NSScreen.main else { return }
        let size = NSHostingController(rootView: CardView(content: content) { _ in }).sizeThatFits(in: CGSize(width: 400, height: 600))
        let place = Self.place(size, beside: target, in: screen.visibleFrame.insetBy(dx: 8, dy: 8), avoiding: taken)
        if model.isOpen, box != place.box { (model.isOpen, box) = (false, .zero); panel.orderOut(nil) }
        Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard turn == self.turn else { return }
            if model.content != content || !model.isOpen { model.since = .now }
            (model.content, model.side, box) = (content, place.side, place.box)
            panel.setFrame(box.insetBy(dx: -CardPanel.room, dy: -CardPanel.room), display: true)
            panel.orderFrontRegardless()
            // One turn later, so the first frame is drawn small and it grows from there.
            DispatchQueue.main.async { [self] in if turn == self.turn { withAnimation(Look.isCalm ? Look.calm : Look.morph) { model.isOpen = true } } }
        }
    }

    func hide() {
        turn += 1
        let turn = turn
        acceptClicks(false)
        guard model.isOpen else { return panel.orderOut(nil) }
        withAnimation(Look.calm) { model.isOpen = false }
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            if turn == self.turn { panel.orderOut(nil) }
        }
    }

    /// Below what it is about, or else above it, to its right or to its left. With `others` around, it goes where it hides the least of them. On something as large as
    /// the screen it lies on top.
    nonisolated static func place(_ size: CGSize, beside target: CGRect, in room: CGRect, avoiding taken: CGRect, others: [CGRect] = [], gap: CGFloat = 13) -> (box: CGRect, side: Edge?) {
        func along(_ middle: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { max(low, min(middle - length / 2, high - length)) }
        let x = along(target.midX, size.width, room.minX, room.maxX), y = along(target.midY, size.height, room.minY, room.maxY)
        func box(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size) }
        func hides(_ box: CGRect) -> CGFloat { others.map(box.intersection).filter { !$0.isNull }.reduce(0) { $0 + $1.width * $1.height } }
        let places: [(CGRect, Edge)] = [(box(x, target.minY - gap - size.height), .bottom), (box(x, target.maxY + gap), .top), (box(target.maxX + gap, y), .trailing), (box(target.minX - gap - size.width, y), .leading)]
        return places.filter { room.contains($0.0) && !$0.0.intersects(taken) }.min { hides($0.0) < hides($1.0) } ?? (box(x, y), nil)
    }
}

private struct BubbleView: View {
    let model: Bubble.Model
    let answer: (Int?) -> Void
    @Environment(\.accessibilityReduceMotion) private var isCalm

    private var anchor: UnitPoint {
        switch model.side {
        case .bottom: .top
        case .top: .bottom
        case .trailing: .leading
        case .leading: .trailing
        case nil: .center
        }
    }

    var body: some View {
        CardView(content: model.content, answer: answer)
            .scaleEffect(model.isOpen || isCalm ? 1 : 0.7, anchor: anchor)
            .opacity(model.isOpen ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CardView: View {
    let content: Bubble.Content
    let answer: (Int?) -> Void

    var body: some View {
        Group {
            switch content {
            case .note(let text):
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "exclamationmark.circle").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Text(text).font(Font(Field.font)).fixedSize(horizontal: false, vertical: true).frame(width: min(Field.width(of: text), 230), alignment: .leading)
                }
                .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 13))
                .accessibilityElement(children: .combine)
            case .question(let question):
                VStack(alignment: .leading, spacing: 3) {
                    Text(question.text).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(question.hint).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if question.choices.count == 1 {
                        HStack(spacing: 8) {
                            Button("No") { answer(nil) }.buttonStyle(CardButton(style: .quiet))
                            Button(question.choices[0]) { answer(0) }.buttonStyle(CardButton(style: .bright))
                        }
                        .padding(.top, 10)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(Array(question.choices.enumerated()), id: \.offset) { n, choice in
                                Button { answer(n) } label: {
                                    HStack(spacing: 8) {
                                        Text("\(n + 1)").foregroundStyle(.secondary).monospacedDigit()
                                        Text(choice).truncationMode(.middle)
                                        Spacer(minLength: 0)
                                    }
                                }
                                .buttonStyle(CardButton(style: .quiet))
                                .accessibilityLabel(choice)
                            }
                            Button("None of these") { answer(nil) }.buttonStyle(CardButton(style: .bare))
                        }
                        .padding(.top, 10)
                    }
                }
                .padding(EdgeInsets(top: 14, leading: 16, bottom: question.choices.count == 1 ? 14 : 8, trailing: 16))
                .frame(width: Look.cardWidth)
            }
        }
        .modifier(Card(radius: content.isQuestion ? 20 : 16))
    }
}

private extension Bubble.Content {
    var isQuestion: Bool { if case .question = self { true } else { false } }
}

/// Buttons that look awake even though our panel never comes to the front.
struct CardButton: ButtonStyle {
    enum Style { case bright, quiet, bare }
    let style: Style
    /// The card with an answer can be larger than usual, and it knows where the pointer is.
    var height: CGFloat?, scale: CGFloat = 1, isOver = false
    @Environment(\.colorSchemeContrast) private var contrast

    /// How wide it is when it only has room for these words.
    static func width(of words: String, scale: CGFloat) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13 * scale, weight: .semibold)]).width) + 2 + 24 * scale
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13 * scale, weight: style == .bare ? .medium : .semibold))
            .foregroundStyle(style == .bright ? .white : style == .bare ? .secondary : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 12 * scale)
            .frame(maxWidth: .infinity)
            .frame(height: (height ?? (style == .bare ? 28 : 32)) * scale)
            .background {
                switch style {
                case .bright: LinearGradient(colors: Look.palette.button, startPoint: .topLeading, endPoint: .bottomTrailing)
                case .quiet: Color.primary.opacity(isOver ? 0.16 : 0.09)
                case .bare: Color.clear
                }
            }
            .clipShape(.capsule)
            .overlay { if style == .quiet, contrast == .increased { Capsule().strokeBorder(Color.primary.opacity(0.6)) } }
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(Look.calm, value: isOver)
    }
}
