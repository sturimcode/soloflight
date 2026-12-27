import AppKit
import Core
import SwiftUI

/// The card with an answer about the window in front. It stands beside the line that the answer comes from, or else right above the orb, where their own words have
/// just come up, and it stays when the orb is gone.
@MainActor final class Answer {
    /// A line as it stands on the card. `start` is how many letters come before it, `top` how far down it is.
    struct Line: Equatable { var text = "", start = 0, length = 0, top: CGFloat = 0 }
    /// The card at its tallest, counted from the bottom left of the screen, and the side of the orb or of the line it is on. `orb` says how far along its edge that is.
    struct Place: Equatable {
        var box = CGRect(origin: .zero, size: Look.answer), side = Edge.top, orb: CGFloat = 0.5
        /// Where it grows from.
        var anchor: UnitPoint {
            switch side {
            case .top, .bottom: UnitPoint(x: orb, y: side == .top ? 1 : 0)
            case .leading, .trailing: UnitPoint(x: side == .leading ? 1 : 0, y: orb)
            }
        }
    }
    enum Part { case text, lookUp, copy, close }
    /// What can make the card go: they close it, it has been there long enough, the app does something, or the request is over, however that went.
    enum Reason { case hand, time, step, end }

    /// Everything about the card that has nothing to do with windows.
    @MainActor @Observable final class Model {
        private(set) var title = ""
        private(set) var text = ""
        private(set) var lines: [Line] = []
        private(set) var isReading = false
        var share: Double?
        private(set) var isWhole = false
        /// What to look up when the window doesn't say it. Only a whole answer has this, and a button for it.
        private(set) var lookUp: String?
        /// How far a long answer has been scrolled.
        private(set) var scrolled: CGFloat = 0
        var place = Place()
        /// How it is drawn. It is there before it can be seen, because it grows out of the orb.
        var isShown = false
        var size: CGFloat = 1
        var isCopied = false
        /// What the pointer is on.
        var over: Part?
        @ObservationIgnored var press: (Part) -> Void = { _ in }
        /// How much larger than usual they want to read.
        let scale: CGFloat

        @ObservationIgnored private(set) var isOpen = false
        /// Its request is over, so whatever the app does next is about something else.
        @ObservationIgnored private var isOld = false
        /// How long it has been lying there while they were busy with something else.
        @ObservationIgnored private var age = 0.0
        /// When the last of the text came in, and the button with it.
        @ObservationIgnored private var since = ContinuousClock.now

        /// An answer nobody can see yet, because it isn't clear where the card goes before it is whole.
        struct Held: Equatable { var title: String, text = "", isWhole = false, lookUp: String? = nil, isOld = false, since = ContinuousClock.now }
        @ObservationIgnored private(set) var held: Held?

        init(scale: CGFloat = 1) { self.scale = scale }

        // MARK: What is on it

        /// Takes what is written so far, and says whether anybody wants it. An empty text begins a new answer, because the window is still being read. Any other one without
        /// a card is the rest of an answer they have closed. A card that grows line by line moves all the time, so who wants less motion gets it `inOnePiece`.
        @discardableResult func write(_ new: String, about title: String, isWhole: Bool, lookUp: String? = nil, at place: Place, inOnePiece: Bool = false) -> Bool {
            if !new.isEmpty || isWhole { share = nil }
            if held != nil {
                (held!.title, held!.text, held!.isWhole, held!.lookUp) = (title, new, isWhole, lookUp)
                return true
            }
            if new.isEmpty, !isWhole {
                (self.place, isReading, scrolled, isCopied) = (place, true, 0, false)
                (isOpen, isOld, age) = (true, false, 0)
            } else if !isOpen || self.isWhole { return false }
            (self.title, text, self.isWhole) = (title, new.trimmingCharacters(in: .whitespacesAndNewlines), isWhole)
            (self.lookUp, since) = (isWhole && lookUp?.allSatisfy(\.isWhitespace) == false ? lookUp : nil, .now)
            let words = isWhole ? text : inOnePiece ? "" : Answer.settled(String(new.drop(while: \.isWhitespace)))
            guard !words.isEmpty else { return true }
            lines = Answer.lines(of: Answer.curly(words), width: self.place.box.width - 2 * Look.answerSide * scale, font: .systemFont(ofSize: Look.answerFont * scale), height: Look.answerLine * scale)
            isReading = false
            return true
        }

        /// Begins an answer that can't be seen until it `comes`.
        func hold(about title: String) { held = Held(title: title) }
        func comes(to place: Place, inOnePiece: Bool = false) {
            guard let now = held else { return }
            held = nil
            write("", about: now.title, isWhole: false, at: place)
            write(now.text, about: now.title, isWhole: now.isWhole, lookUp: now.lookUp, at: place, inOnePiece: inOnePiece)
            isOld = now.isOld
        }

        /// How many letters can be seen. The last few are still coming in until it is whole.
        var letters: Double { isReading ? 0 : Double(lines.last.map { $0.start + $0.length } ?? 0) + (isWhole ? Look.answerSoft : 0) }

        // MARK: How large it is

        /// With everything that is on it, and how much of that fits.
        fileprivate var whole: CGFloat { (Look.answerHead + Look.answerLine + Look.answerFoot + (lookUp == nil ? 0 : Look.answerGap + Look.answerButton)) * scale + (isReading ? 0 : lines.last?.top ?? 0) }
        var height: CGFloat { min(whole, place.box.height) }
        var box: CGRect { CGRect(x: place.box.minX, y: place.side == .top ? place.box.minY : place.box.maxY - height, width: place.box.width, height: height) }
        var hasMore: Bool { scrolled < whole - height - 1 }
        func scroll(by distance: CGFloat) { scrolled = max(0, min(whole - height, scrolled - distance)) }
        /// The button below the text. It stays there however far that is scrolled.
        var button: CGRect {
            CGRect(x: box.minX + Look.answerSide * scale, y: box.minY + Look.answerFoot * scale, width: CardButton.width(of: Wording.lookUp, scale: scale), height: Look.answerButton * scale)
        }
        /// What a press on it looks up. It comes up right where somebody may be about to click, and nobody can have read it sooner than this.
        func wanted(at moment: ContinuousClock.Instant = .now) -> String? { isOpen && moment - since > .milliseconds(400) ? lookUp : nil }

        /// macOS doesn't tell a panel like ours where the pointer is, so it has to be worked out. The buttons at the top reach into the corner, where they are easy to hit.
        func part(at point: CGPoint, now moment: ContinuousClock.Instant = .now) -> Part? {
            guard isOpen, box.contains(point) else { return nil }
            if wanted(at: moment) != nil, Capsule().path(in: button).contains(point) { return .lookUp }
            let x = (box.maxX - point.x) / scale, y = (box.maxY - point.y) / scale
            return y > Look.answerHead || x > Look.answerClose + Look.answerCopy ? .text : x < Look.answerClose ? .close : isWhole ? .copy : .text
        }

        // MARK: How it goes

        /// Says whether it goes. A half answer goes with its request, and a whole one stays. The next request takes that away, but only once it does something, because people
        /// look at one answer while they ask for the next.
        func close(for reason: Reason) -> Bool {
            if let now = held {
                if reason == .end { held!.isOld = true }
                guard reason == .hand || reason == .end && !now.isWhole else { return false }
                held = nil
                return true
            }
            if reason == .end { isOld = true }
            let goes = switch reason {
            case .hand, .time: true
            case .step: isOld
            case .end: !isWhole
            }
            guard isOpen, goes else { return false }
            isOpen = false
            return true
        }

        /// Whether it has been there long enough. Only time in which they are busy with something else counts in full. Who reads sits still, and so does who has
        /// gone to get a coffee.
        func ages(by seconds: Double, isBusy: Bool) -> Bool {
            guard isWhole else { return false }
            age += isBusy && over == nil ? seconds : seconds / 10
            return age > 30 + Double(text.count) / 10
        }
    }

    let model = Model(scale: max(1, NSFont.preferredFont(forTextStyle: .body).pointSize / 13))
    private let panel: CardPanel
    /// Called when it leaves, whatever the reason.
    var isGone: () -> Void = {}
    /// Called after that when they want something looked up.
    var lookUp: (String) -> Void = { _ in }
    /// Called when it comes up after it was held back.
    var isHere: () -> Void = {}
    /// Where the line is right now that an answer comes from. Nil when it can't be seen any more.
    var find: @Sendable (Spot) async -> Spot? = { _ in nil }
    /// Sends the drop there, counted from the top left, and says how long it takes until its ring is open. With nil the ring goes.
    var point: (CGRect?) -> Double = { _ in 0 }
    /// The line it stands beside.
    private var line: Spot?
    private var life: Task<Void, Never>?, watch: Task<Void, Never>?, limit: Task<Void, Never>?, awake: NSObjectProtocol?, turn = 0
    /// While the app presses something, nothing of ours may be in the way.
    var isAside = false { didSet { if isAside { panel.acceptClicks(false) } } }

    init() {
        // At the height of menus, so one that opens later lies on top of it.
        panel = CardPanel(AnswerView(model: model), level: .popUpMenu)
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.takes = { [weak self] in self?.takes($0) ?? false }
        model.press = { [weak self] in self?.press($0) }
    }

    var isOpen: Bool { model.isOpen || isHeld }
    var isBusy: Bool { model.isOpen && !model.isWhole || isHeld }
    var isHeld: Bool { model.held != nil }
    /// Whether nothing of it can be seen although it began a while ago.
    var isLate: Bool { model.held.map { .now - $0.since > Self.late } ?? false }
    static let late = Duration.seconds(1)
    var box: CGRect { model.isOpen ? model.box : .null }

    /// `orb` is what it stands beside and must not cover, counted from the bottom left. Where an answer comes from can only be told once it is whole. Nothing that can be read
    /// ever moves, so until then nobody sees any of it. But a long one doesn't keep them waiting: a second after its first words it comes up beside the orb and goes on there.
    /// Then only the ring goes to its line, once it is whole.
    func write(_ text: String, about title: String, isWhole: Bool, lookUp: String?, from source: Source, beside orb: CGRect) {
        if text.isEmpty, !isWhole {
            if source == .open || isHeld || line != nil { close(for: .hand) }  // This one comes up somewhere else.
            if source == .open {
                model.hold(about: title)
                return panel.announce(Wording.reading(title))
            }
        }
        guard let isFirst = model.held?.text.isEmpty else {
            put(text, about: title, isWhole: isWhole, lookUp: lookUp, beside: orb)
            if isWhole, case .spot(let spot) = source { mark(spot, avoiding: orb) }
            return
        }
        model.write(text, about: title, isWhole: isWhole, lookUp: lookUp, at: model.place)
        if isWhole, case .spot(let spot) = source {
            // An app that has just stopped answering doesn't keep them waiting either.
            come(beside: orb, after: 0.3)
            Task { [since = model.held?.since] in
                let line = await find(spot)
                if model.held?.since == since { come(beside: orb, at: line) }
            }
        } else if isWhole { come(beside: orb) } else if isFirst { come(beside: orb, after: 1) }
    }

    private func come(beside orb: CGRect, after seconds: Double) {
        limit?.cancel()
        limit = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { come(beside: orb) }
        }
    }

    /// Brings up what was held back, at the line it comes from or beside the orb.
    func come(beside orb: CGRect, at spot: Spot? = nil) {
        guard isHeld, let place = place(beside: orb) else { return }
        limit?.cancel()
        model.comes(to: place, inOnePiece: Look.isCalm)
        if model.isWhole, model.text.isEmpty { return close(for: .hand) }
        var flight = 0.0
        if let spot, let place = self.place(at: spot, avoiding: orb) {
            (line, model.place) = (spot, place)
            flight = point(CGRect(spot.box))
            follow(spot, isBeside: true)
        }
        show(after: flight)
        if model.isWhole { tell() }
        isHere()
    }

    private func mark(_ spot: Spot, avoiding orb: CGRect) {
        Task { [turn] in
            guard let now = await find(spot), turn == self.turn, model.isOpen, line == nil, case let box = Look.flip(CGRect(now.box)), !box.intersects(model.place.box), !box.intersects(orb) else { return }
            line = now
            _ = point(CGRect(now.box))
            follow(now, isBeside: false)
        }
    }

    private func put(_ text: String, about title: String, isWhole: Bool, lookUp: String?, beside orb: CGRect) {
        let last = model.isOpen ? model.place.box : nil
        guard let place = place(beside: orb), model.write(text, about: title, isWhole: isWhole, lookUp: lookUp, at: place, inOnePiece: Look.isCalm) else { return }
        if isWhole, model.text.isEmpty { return close(for: .hand) }
        if model.place.box != last { show() }  // It is new, or the orb has moved since the last one.
        if isWhole { tell() } else if text.isEmpty { panel.announce(Wording.reading(title)) }
    }

    private func tell() { panel.announce(model.lookUp == nil ? model.text : Wording.offering(after: model.text)) }

    /// By hand it goes at once. By itself it fades slowly, so that nothing twitches in the corner of an eye.
    func close(for reason: Reason) {
        guard model.close(for: reason) else { return }
        turn += 1
        let turn = turn, isSlow = reason == .time, time = isSlow ? 0.8 : 0.15
        life?.cancel()
        limit?.cancel()
        letGo()
        panel.acceptClicks(false)
        withAnimation(.easeOut(duration: time)) { (model.isShown, model.size, model.over) = (false, isSlow ? 1 : 0.96, nil) }
        Task {
            try? await Task.sleep(for: .seconds(time + 0.05))
            guard turn == self.turn else { return }
            panel.orderOut(nil)
            if let awake { ProcessInfo.processInfo.endActivity(awake) }
            awake = nil
        }
        isGone()
    }

    private func press(_ part: Part) {
        switch part {
        case .copy: copy()
        case .lookUp:
            guard let words = model.wanted() else { return }
            close(for: .hand)
            lookUp(words)
        case .text, .close: close(for: .hand)
        }
    }

    private func copy() {
        // Only for this Mac. Otherwise macOS offers it to their phone as well, and that goes over the network.
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(model.text, forType: .string)
        panel.announce(Wording.copied)
        model.isCopied = true
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            model.isCopied = false
        }
    }

    // MARK: Place

    /// Above the orb, or below it when there is room enough, because there it grows without moving a word. It keeps that side, however long the answer gets.
    nonisolated static func place(_ size: CGSize, beside orb: CGRect, in room: CGRect, gap: CGFloat = 13) -> Place {
        let above = room.maxY - orb.maxY - gap, below = orb.minY - gap - room.minY, isAbove = below < size.height && below < above
        let width = min(size.width, room.width), height = min(size.height, isAbove ? above : below).rounded(.down)
        let x = max(room.minX, min(orb.midX - width / 2, room.maxX - width)).rounded(), y = isAbove ? orb.maxY + gap : orb.minY - gap - height
        return Place(box: CGRect(x: x, y: y.rounded(), width: width, height: height), side: isAbove ? .top : .bottom, orb: max(0, min(1, (orb.midX - x) / width)))
    }

    private func place(beside orb: CGRect) -> Place? {
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: orb.midX, y: orb.midY)) } ?? NSScreen.main
        return screen.map { Self.place(CGSize(width: Look.answer.width * model.scale, height: Look.answer.height * model.scale), beside: orb, in: $0.visibleFrame.insetBy(dx: 8, dy: 8)) }
    }

    /// Beside the line it comes from, and where it hides the least of everything around it. Nil when there is no room for that.
    nonisolated static func place(_ size: CGSize, at line: CGRect, avoiding orb: CGRect, others: [CGRect], in room: CGRect) -> Place? {
        guard !line.intersects(orb), case let (box, side?) = Bubble.place(size, beside: line, in: room, avoiding: orb, others: others) else { return nil }
        let along = [.top, .bottom].contains(side) ? (line.midX - box.minX) / box.width : (box.maxY - line.midY) / box.height
        return Place(box: box, side: side, orb: max(0, min(1, along)))
    }

    private func place(at spot: Spot, avoiding orb: CGRect) -> Place? {
        let line = Look.flip(CGRect(spot.box)), size = CGSize(width: model.place.box.width, height: min(model.whole, Look.answer.height * model.scale).rounded(.up))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: line.midX, y: line.midY)) }) else { return nil }
        return Self.place(size, at: line, avoiding: orb, others: spot.others.map { Look.flip(CGRect($0)) }, in: screen.visibleFrame.insetBy(dx: 8, dy: 8))
    }

    /// `wait` is how long the drop still needs to get there.
    private func show(after wait: Double = 0) {
        turn += 1
        let turn = turn
        (model.isShown, model.size) = (false, 0.8)
        panel.setFrame(model.place.box.insetBy(dx: -CardPanel.room, dy: -CardPanel.room), display: true)
        panel.orderFrontRegardless()
        // One turn later, so the first frame is drawn small and it grows from there.
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in if turn == self.turn { withAnimation(Look.isCalm ? Look.calm : Look.morph) { (model.isShown, model.size) = (true, 1) } } }
        // The request may be over long before the card goes, and then macOS would slow us down so much that clicks on it end up behind it.
        awake = awake ?? ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Showing an answer")
        live()
    }

    // MARK: As long as it is there

    /// Finds out again and again whether a click is meant for it, because the panel is larger than the card, and whether it has been there long enough.
    private func live() {
        life?.cancel()
        life = Task {
            while !Task.isCancelled {
                let still = Self.still, tick = still < 2 ? 0.02 : 0.1
                if NSEvent.pressedMouseButtons == 0 { lookAtMouse() }
                if model.ages(by: tick, isBusy: still < 1) { return close(for: .time) }
                try? await Task.sleep(for: .seconds(tick))
            }
        }
    }

    /// It leaves with its line, when they scroll that away, or cover, change or close it. A page can also move its lines by itself while somebody is still reading the
    /// card. Then only the ring goes, and so it does when the card stands somewhere else anyway. While they do something, all of that is looked at more often.
    private func follow(_ line: Spot, isBeside: Bool) {
        watch = Task {
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                ticks += 1
                let isTheirs = Self.still < 1
                guard isTheirs || ticks % 10 == 0 else { continue }
                let now = await find(line)
                if !Task.isCancelled, now?.box.isClose(to: line.box) != true { return isTheirs && isBeside ? close(for: .hand) : letGo() }
            }
        }
    }

    /// How long nobody has touched anything, in seconds.
    private static var still: Double { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!) }

    /// From here on the card doesn't belong to its line any more, and stays like any other.
    func letGo() {
        watch?.cancel()
        if line != nil { _ = point(nil) }
        line = nil
    }

    private func lookAtMouse() {
        let corner = panel.frame.insetBy(dx: CardPanel.room, dy: CardPanel.room).origin
        if corner != model.place.box.origin {
            model.place.box.origin = corner
            letGo()  // They have moved it, so they want to keep it.
        }
        let over = isAside || !model.isShown ? nil : model.part(at: NSEvent.mouseLocation)
        if over != model.over { model.over = over }
        panel.acceptClicks(over != nil)
    }

    private func takes(_ event: NSEvent) -> Bool {
        switch event.type {
        case .scrollWheel: model.scroll(by: event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : Look.answerLine))
        // Whoever wants to see what is behind it can move it, like the orb.
        case .leftMouseDown where model.over == .text: panel.performDrag(with: event)
        default: return false
        }
        return true
    }

    // MARK: Words

    /// Always as many words in a line as fit. So what comes in later never moves what is there already, and SwiftUI would do that to keep a last word from standing
    /// alone. An empty line is only half as high.
    nonisolated static func lines(of text: String, width: CGFloat, font: NSFont, height: CGFloat) -> [Line] {
        var lines: [Line] = [], start = 0, top: CGFloat = 0
        for part in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let all = NSAttributedString(string: String(part), attributes: [.font: font]), setter = CTTypesetterCreateWithAttributedString(all)
            var at = 0
            if part.allSatisfy(\.isWhitespace) {
                if let last = lines.last { top = last.top + height * 1.5 }
                at = all.length
            }
            while at < all.length {
                let length = max(1, CTTypesetterSuggestLineBreak(setter, at, width))
                lines.append(Line(text: all.attributedSubstring(from: NSRange(location: at, length: length)).string, start: start + at, length: length, top: top))
                (at, top) = (at + length, top + height)
            }
            start += all.length + 1
        }
        return lines
    }

    /// While more is coming in, only what is before the last possible line break counts, because half a word may still move to the next line. Japanese can break almost
    /// anywhere, and a web address in the middle.
    nonisolated static func settled(_ text: String) -> String {
        let all = text as NSString
        guard let last = text.last, !last.isWhitespace else { return text }
        let words = CFStringTokenizerCreate(nil, all, CFRange(location: 0, length: all.length), kCFStringTokenizerUnitLineBreak, nil)
        CFStringTokenizerGoToTokenAtIndex(words, all.length - 1)
        return all.substring(to: max(0, CFStringTokenizerGetCurrentTokenRange(words).location))
    }

    /// The model writes straight quotation marks. After a number they can be feet and inches, and those stay.
    nonisolated static func curly(_ text: String) -> String {
        let all = Array(text)
        var isQuoting = false
        return String(all.indices.map { n in
            let before = n > 0 ? all[n - 1] : " ", isFirst = before.isWhitespace || "([{\"'-\u{2013}\u{2014}/".contains(before)
            switch all[n] {
            case "\"" where !before.isNumber || isQuoting:
                isQuoting = isFirst
                return isFirst ? "\u{201C}" : "\u{201D}"
            case "'" where !before.isNumber || n + 1 < all.count && all[n + 1].isLetter: return isFirst ? "\u{2018}" : "\u{2019}"
            default: return all[n]
            }
        })
    }
}

/// The card in its panel, which has room for it at its tallest. So only the card itself ever moves.
struct AnswerView: View {
    let model: Answer.Model
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        let isAbove = model.place.side == .top
        AnswerCard(model: model, shown: model.letters, height: model.height)
            .compositingGroup()
            .scaleEffect(isCalm ? 1 : model.size, anchor: model.place.anchor)
            .opacity(model.isShown ? 1 : 0)
            .padding(CardPanel.room)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isAbove ? .bottom : .top)
            // Around all of it, so its place moves along with its size. Otherwise the card above the orb jumps up with every new line and then comes back down.
            // What changes while nobody sees it has no way to go, or the next card would come up as tall as the last one and shrink.
            .animation(isCalm || !model.isShown ? nil : Look.grow, value: model.height)
    }
}

struct AnswerCard: View {
    let model: Answer.Model
    /// The words and the size follow what is written, each at its own pace.
    let shown: Double, height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        let scale = model.scale
        VStack(spacing: 0) {
            head.frame(height: Look.answerHead * scale)
            Color.clear
                .overlay(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        Words(lines: model.lines, height: Look.answerLine * scale, shown: shown)
                            .animation(isCalm || !model.isShown ? nil : Look.write, value: shown)
                            .opacity(model.isReading ? 0 : 1)
                            .accessibilityElement()
                            .accessibilityLabel(model.text)
                            .accessibilityHidden(!model.isWhole)
                        if model.isReading {
                            HStack {
                                Reading()
                                Spacer()
                                if let share = model.share { WaitBar(share: share) }
                            }
                            .padding(.trailing, Look.answerSide * scale)
                            .frame(height: Look.answerLine * scale)
                            .accessibilityElement(children: .combine)
                            .accessibilityValue(model.share.map(Wording.percent) ?? "")
                            .transition(.opacity)
                        }
                    }
                    .font(.system(size: Look.answerFont * scale))
                    .padding(.leading, Look.answerSide * scale)
                    .offset(y: -model.scrolled)
                    .animation(Look.calm, value: model.isReading)
                }
                .mask { edges }
                .overlay(alignment: .topLeading) {
                    ZStack { if let words = model.lookUp { offer(words) } }.animation(Look.words.delay(model.lookUp == nil ? 0 : 0.1), value: model.lookUp)
                }
                .clipped()
        }
        .frame(width: model.place.box.width, height: height)
        .modifier(Card(radius: 20 * scale))
        .accessibilityElement(children: .contain)
    }

    private var head: some View {
        let scale = model.scale
        return HStack(spacing: 0) {
            HStack(spacing: 7 * scale) {
                Drop().fill(LinearGradient(colors: [Tint.warm, Tint.rich, Tint.deep], startPoint: .top, endPoint: .bottom)).frame(width: 8.5 * scale, height: 12.5 * scale).accessibilityHidden(true)
                Text(model.title.isEmpty ? Wording.noTitle : model.title).font(.system(size: 12 * scale, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(EdgeInsets(top: 7 * scale, leading: Look.answerSide * scale, bottom: 0, trailing: 6 * scale))
            Spacer(minLength: 0)
            button(.copy, model.isCopied ? "checkmark" : "square.on.square", model.isCopied ? Wording.copied : Wording.copy)
                .opacity(model.isWhole ? 1 : 0)
                .accessibilityHidden(!model.isWhole)
                .animation(Look.words, value: model.isWhole)
            button(.close, "xmark", Wording.close)
        }
    }

    private func button(_ part: Answer.Part, _ symbol: String, _ name: String) -> some View {
        let scale = model.scale
        return Button { model.press(part) } label: {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 10.5 * scale, weight: .semibold))
                .foregroundStyle(model.over == part ? .primary : .secondary)
                .frame(width: 22 * scale, height: 22 * scale)
                .background(Color.primary.opacity(model.over == part ? 0.09 : 0), in: .circle)
                .padding(EdgeInsets(top: 9 * scale, leading: scale, bottom: 0, trailing: 0))
                .frame(width: (part == .close ? Look.answerClose : Look.answerCopy) * scale, height: Look.answerHead * scale, alignment: .topLeading)
                .contentShape(.rect)
                .animation(Look.calm, value: model.over)
                .animation(Look.words, value: symbol)
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }

    /// It comes in a little after the text, right where it belongs, and the card uncovers it while it grows.
    private func offer(_ words: String) -> some View {
        let scale = model.scale
        return Button(Wording.lookUp) { model.press(.lookUp) }
            .buttonStyle(CardButton(style: .quiet, height: Look.answerButton, scale: scale, isOver: model.over == .lookUp))
            .frame(width: model.button.width)
            .help(Wording.door(.web(words)))
            .offset(x: Look.answerSide * scale, y: model.height - (Look.answerHead + Look.answerButton + Look.answerFoot) * scale)
            .transition(.opacity)
    }

    /// Where a long answer goes on out of sight, it ends softly, and always clear of the button.
    private var edges: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(model.scrolled > 0 ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 12 * model.scale)
            Color.black
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(model.hasMore ? 0 : 1), location: 0.9)], startPoint: .top, endPoint: .bottom).frame(height: 36 * model.scale)
            if model.lookUp != nil, model.hasMore || model.scrolled > 0 { Color.clear.frame(height: (Look.answerGap + Look.answerButton + Look.answerFoot) * model.scale) }
        }
    }
}

/// The words that have come in. The newest still have some of the orb's light in them and settle a moment later.
private struct Words: View, Animatable {
    let lines: [Answer.Line], height: CGFloat
    var shown: Double
    @Environment(\.colorScheme) private var scheme

    nonisolated var animatableData: Double { get { shown } set { shown = newValue } }

    var body: some View {
        let light = scheme.light
        ZStack(alignment: .topLeading) {
            ForEach(lines.indices, id: \.self) { n in
                let line = lines[n], end = (shown - Double(line.start)) / Double(line.length), start = end - Look.answerSoft / Double(line.length)
                if end > 0 {
                    Text(verbatim: line.text)
                        .foregroundStyle(start >= 1 ? AnyShapeStyle(.primary) : AnyShapeStyle(LinearGradient(stops: [.init(color: .primary, location: 0), .init(color: light, location: 0.6), .init(color: light.opacity(0), location: 1)], startPoint: UnitPoint(x: start, y: 0.5), endPoint: UnitPoint(x: end, y: 0.5))))
                        .fixedSize()
                        .frame(height: height)
                        .offset(y: line.top)
                }
            }
        }
        .transaction { $0.animation = nil }
    }
}

/// A light goes over the word again and again, so that nobody thinks it hangs.
private struct Reading: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        if isCalm {
            Text(Wording.reading).foregroundStyle(.secondary).phaseAnimator([1, 0.5]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 1) }
        } else {
            Text(Wording.reading).keyframeAnimator(initialValue: 0.5, repeating: true) { [light = scheme.light] word, at in
                word.foregroundStyle(LinearGradient(colors: [.secondary, light, .secondary], startPoint: UnitPoint(x: at * 2 - 0.9, y: 0.5), endPoint: UnitPoint(x: at * 2 - 0.1, y: 0.5)))
            } keyframes: { _ in
                LinearKeyframe(1, duration: 0.75)
                MoveKeyframe(0)
                LinearKeyframe(0.5, duration: 0.75)
            }
        }
    }
}

private extension ColorScheme {
    /// The light of the orb, so that words in it can be read on a card.
    var light: Color { self == .dark ? Tint.warm : Tint.rich }
}

/// The drop that lives in the orb, as a small mark.
private struct Drop: Shape {
    func path(in box: CGRect) -> Path {
        let body = box.width / 2, tip = body * 0.22
        return Path(Pointer.dropPath(center: CGPoint(x: box.midX, y: body - box.maxY), body: body, tip: tip, height: box.height - body - tip)).applying(CGAffineTransform(scaleX: 1, y: -1))
    }
}
