import AppKit
import SwiftUI
import Testing
@testable import Stage

/// The card with an answer. Everything counts from the bottom left.
@MainActor @Suite struct AnswerTests {
    private let six = "Eastfield Pool is open every day, from 6:30 in the morning until 9 in the evening on most weekdays. On Fridays it closes at 7, and on weekends it's open from 8 to 6. The last people are let in 45 minutes before that. A single swim costs six dollars, and a card for ten costs fifty. The swimming club has lanes one to three on Tuesday evenings. On the first Sunday of the month everybody swims for free."

    private func lines(_ text: String) -> [Answer.Line] { Answer.lines(of: text, width: 364, font: .systemFont(ofSize: 14), height: 20) }

    private func model(_ text: String? = nil, isWhole: Bool = true, lookUp: String? = nil) -> Answer.Model {
        let model = Answer.Model()
        model.take("")
        if let text { model.take(text, isWhole: isWhole, lookUp: lookUp) }
        return model
    }

    // MARK: Words

    @Test func theFirstWordsTakeTheBarAwayEvenBeforeTheyCanBeShown() {
        for calm in [true, false] {
            let card = model()
            card.share = 0.65
            #expect(card.isReading && card.share == 0.65)
            card.take("The last ", inOnePiece: calm)
            #expect(card.share == nil)
        }
    }

    /// However the words come in, even letter by letter, what can be read already stays where it is.
    @Test(arguments: ["The strike began on March 3, after the crews had asked for a ninth person.\n\nThe company said \"no\" for eleven days, and then it didn't.",
                      "Siehe https://harbour-courier.example/archiv/fahrplan/winter/sonntage-und-feiertage?insel=nord&boot=alle, Donaudampfschifffahrtsgesellschaft.",
                      "\u{1F9C1} One cupcake is left, and Theo \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} wants it. Nora said that he can have it when the dishes are done, or after dinner.",
                      "\u{6700}\u{7D42}\u{306E}\u{8239}\u{306F}\u{FF12}\u{FF12}\u{6642}\u{FF11}\u{FF15}\u{5206}\u{306B}\u{51FA}\u{307E}\u{3059}\u{3002}\u{65E5}\u{66DC}\u{65E5}\u{3068}\u{795D}\u{65E5}\u{306F}\u{300C}\u{5348}\u{524D}\u{4E2D}\u{3060}\u{3051}\u{300D}\u{904B}\u{822A}\u{3057}\u{307E}\u{3059}\u{3002}\u{6D77}\u{304C}\u{8352}\u{308C}\u{305F}\u{3089}\u{3001}\u{8239}\u{306F}\u{51FA}\u{307E}\u{305B}\u{3093}\u{3002}"])
    func wordsNeverMove(text: String) {
        let model = model(), whole = lines(Answer.curly(text))
        #expect(whole.count > 1)
        for n in 1...text.count {
            model.take(String(text.prefix(n)), isWhole: n == text.count)
            let now = model.lines
            for (line, last) in zip(now, whole) { #expect(line == last || line == now.last && last.text.hasPrefix(line.text) && line.top == last.top) }
        }
        #expect(model.lines == whole && model.lines.map(\.text).joined().count >= text.count - 2)
    }

    @Test func anEmptyLineIsHalfAsHigh() {
        #expect(lines("One\ntwo\n\n\nthree").map(\.top) == [0, 20, 50])
        #expect(lines("One\n  two").map(\.text) == ["One", "  two"])
    }

    @Test func holdsBackHalfAWord() {
        #expect(["", "The", "The last bo", "The last boat ", "at 22:1"].map(Answer.settled) == ["", "", "The last ", "The last boat ", "at "])
    }

    @Test func setsQuotationMarks() {
        #expect(Answer.curly("\"Closed until 2027\", since the 1990's.") == "\u{201C}Closed until 2027\u{201D}, since the 1990\u{2019}s.")
        #expect(Answer.curly("It doesn't say \"calm\" ('flat'), but 5'10\" is \"it\".") == "It doesn\u{2019}t say \u{201C}calm\u{201D} (\u{2018}flat\u{2019}), but 5'10\" is \u{201C}it\u{201D}.")
    }

    // MARK: Size

    /// The edge at the orb stays where it is. A short answer needs no more room than the word that says that it is reading.
    @Test(arguments: [Edge.top, .bottom]) func growsAwayFromTheOrb(side: Edge) {
        let model = model()
        model.place = Answer.Place(box: CGRect(x: 100, y: 200, width: 400, height: 247), side: side)
        let small = model.box
        func fixed(_ box: CGRect) -> CGFloat { side == .top ? box.minY : box.maxY }
        var last = small, words = ""
        for word in (six + "\n\n" + six).split(separator: " ") {
            words += word + " "
            model.take(words)
            let box = model.box
            #expect(fixed(box) == fixed(small) && box.height >= last.height && box.height - last.height <= 31 && model.place.box.contains(box))
            if model.lines.count == 1 { #expect(box == small) }
            last = box
        }
        #expect(last == model.place.box && model.hasMore)
    }

    /// Nor does that edge jump on the screen when more comes in, because everything moves along from where it was.
    @Test(arguments: [Edge.top, .bottom]) func theEdgeAtTheOrbDoesNotJump(side: Edge) throws {
        let model = model(), view = NSHostingView(rootView: AnswerView(model: model))
        (model.place.side, model.isShown) = (side, true)
        view.frame = model.place.box.insetBy(dx: -CardPanel.room, dy: -CardPanel.room)
        func edge() throws -> Int {
            view.layoutSubtreeIfNeeded()
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let rows = (0..<image.pixelsHigh).filter { image.colorAt(x: image.pixelsWide / 2, y: $0)?.alphaComponent ?? 0 > 0.9 }
            return try #require(side == .top ? rows.last : rows.first)
        }
        let before = try edge()
        model.take(six)
        #expect(try edge() == before)
    }

    @Test func scrollsWhatDoesNotFit() {
        let long = model(six + "\n\n" + six), short = model(six)
        long.scroll(by: 30)
        #expect(long.scrolled == 0 && long.hasMore && !short.hasMore)
        long.scroll(by: -10_000)
        #expect(long.scrolled > 0 && !long.hasMore)
        short.scroll(by: -50)
        #expect(short.scrolled == 0)
        long.take("")
        #expect(long.scrolled == 0 && long.box.height == model().box.height)
    }

    @Test func knowsWhatThePointerIsOn() {
        let model = model("The last boat", isWhole: false), corner = CGPoint(x: model.box.maxX, y: model.box.maxY)
        func part(_ x: CGFloat, _ y: CGFloat) -> Answer.Part? { model.part(at: CGPoint(x: corner.x - x, y: corner.y - y)) }
        #expect(part(20, 20) == .close && part(1, 1) == .close && part(44, 20) == .text && part(200, 20) == .text && part(20, 40) == .text)
        model.take("The last boat leaves at 22:15.", isWhole: true)
        #expect(part(44, 20) == .copy && part(-1, 20) == nil && part(200, model.box.height + 1) == nil)
        #expect(model.close(for: .hand) && part(20, 20) == nil)
    }

    // MARK: Place

    /// The orb with its pill, as it is on the screen: 26 points above the lower edge, unless somebody has moved it.
    private func orb(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: x - 100, y: y - 8, width: 200, height: 104) }

    @Test(arguments: [CGSize(width: 1512, height: 868), CGSize(width: 3840, height: 2100), CGSize(width: 1024, height: 600), CGSize(width: 1920, height: 1055)], [1, 1.5, 2])
    func standsClearOfTheOrbOnEveryScreen(screen: CGSize, scale: CGFloat) {
        for corner in [CGPoint.zero, CGPoint(x: -1920, y: 300)] {
            for (x, y) in [0, 0.04, 0.5, 0.97, 1].flatMap({ x in [0, 0.3, 0.5, 0.8, 1].map { (x, $0) } }) {
                let room = CGRect(origin: corner, size: screen).insetBy(dx: 8, dy: 8), orb = orb(corner.x + 60 + x * (screen.width - 120), corner.y + 26 + y * (screen.height - 140))
                let place = Answer.place(CGSize(width: 400 * scale, height: 247 * scale), beside: orb, in: room)
                #expect(room.contains(place.box) && !place.box.intersects(orb) && place.box.width == 400 * scale)
                #expect(place.side == .top ? abs(place.box.minY - orb.maxY - 13) <= 0.5 : abs(orb.minY - place.box.maxY - 13) <= 0.5)
                // At least a title and three lines fit, wherever it is.
                #expect(place.box.height >= 107 * scale)
            }
        }
    }

    @Test func standsAboveTheOrbWhereItUsuallyIs() {
        let room = CGRect(x: 0, y: 0, width: 1512, height: 868).insetBy(dx: 8, dy: 8), place = Answer.place(Look.answer, beside: orb(756, 26), in: room)
        #expect(place == Answer.Place(box: CGRect(x: 556, y: 135, width: 400, height: 247), side: .top, orb: 0.5))
        // Below it, where there is room, no word has to move when it gets longer.
        #expect(Answer.place(Look.answer, beside: orb(756, 500), in: room).side == .bottom)
        // In a corner it still grows out of the orb.
        #expect(Answer.place(Look.answer, beside: orb(60, 26), in: room).orb == 0.13)
    }

    // MARK: Beside a line

    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 868).insetBy(dx: 8, dy: 8), card = CGSize(width: 400, height: 96)

    /// Wherever the line is, the card is never on it, nor on the orb or beyond the edge of the screen.
    @Test(arguments: [CGSize(width: 40, height: 16), CGSize(width: 700, height: 18), CGSize(width: 900, height: 290)]) func standsBesideItsLine(size: CGSize) throws {
        let orb = orb(756, 26)
        for x in stride(from: 8, through: 1504 - size.width, by: 61) {
            for y in stride(from: 8, through: 860 - size.height, by: 47) {
                let line = CGRect(origin: CGPoint(x: x, y: y), size: size), place = Answer.place(card, at: line, avoiding: orb, others: [], in: screen)
                guard !line.intersects(orb) else { #expect(place == nil); continue }
                let found = try #require(place), from = CGPoint(x: found.box.minX + found.anchor.x * 400, y: found.box.maxY - found.anchor.y * 96)
                #expect(screen.contains(found.box) && !found.box.intersects(line) && !found.box.intersects(orb))
                // It grows out of the edge that is at the line.
                #expect(line.insetBy(dx: -14, dy: -14).contains(from))
            }
        }
    }

    /// Below a line the text goes on, and beside a short one there is often nothing at all.
    @Test func hidesAsLittleAsPossible() {
        let line = CGRect(x: 100, y: 500, width: 200, height: 16), text = (0..<20).map { CGRect(x: 100, y: 200 + CGFloat($0) * 30, width: 300, height: 16) }.filter { !$0.intersects(line) }
        func side(_ others: [CGRect]) -> Edge? { Answer.place(card, at: line, avoiding: .null, others: others, in: screen)?.side }
        #expect(side([]) == .bottom && side(text) == .trailing && side(text.filter { $0.minY > 500 }) == .bottom && side(text.filter { $0.minY < 500 }) == .top)
    }

    /// Nobody sees any of it before it is clear where it goes. Until then it goes with its request, and after that it is like every other one.
    @Test func isHeldBackUntilItComes() {
        let model = model("The first boat leaves at 6."), boat = "The last boat leaves at 22:15."
        #expect(model.close(for: .hand))
        model.hold(about: "Island Ferries")
        #expect(model.take("The last") && model.held?.text == "The last" && !model.isOpen && model.close(for: .end) && model.held == nil && !model.take(boat, isWhole: true))
        model.hold(about: "Island Ferries")
        #expect(model.take(boat, isWhole: true) && !model.close(for: .step) && !model.close(for: .end) && !model.isOpen)
        let place = Answer.Place(box: CGRect(x: 100, y: 200, width: 400, height: 90), side: .bottom)
        model.comes(to: place)
        #expect(model.isOpen && model.isWhole && model.text == boat && model.place == place && model.held == nil && model.lines.count == 1)
        // Its request was over before it came up, so the next one takes it away.
        #expect(model.close(for: .step) && !model.isOpen)
    }

    // MARK: How it goes

    @Test func onlyWhatIsWholeOutlivesItsRequest() {
        for (text, isWhole) in [(nil, false), ("The last boat", false), ("The last boat leaves at 22:15.", true)] as [(String?, Bool)] {
            #expect(model(text, isWhole: isWhole).close(for: .end) == !isWhole && model(text, isWhole: isWhole).close(for: .hand))
        }
    }

    /// A step that belongs to the same request leaves it alone.
    @Test func goesWhenTheNextRequestDoesSomething() {
        let model = model("It doesn't say.")
        #expect(!model.close(for: .step) && !model.close(for: .end) && model.isOpen)
        #expect(model.close(for: .step) && !model.isOpen && !model.close(for: .hand))
    }

    @Test func theRestOfAClosedOneStaysAway() {
        let model = model("The last boat", isWhole: false)
        #expect(model.close(for: .hand) && !model.take("The last boat leaves") && !model.take("The last boat leaves at 22:15.", isWhole: true) && !model.isOpen)
        #expect(model.take("") && model.isOpen && model.isReading)
        #expect(model.take("The first one leaves at 6.", isWhole: true) && !model.isReading)
        // The same once more is no news, so nobody hears it twice.
        #expect(!model.take("The first one leaves at 6.", isWhole: true))
    }

    @Test func aNewOneStartsFromNothing() {
        let model = model(six + "\n\n" + six), place = Answer.Place(box: CGRect(x: 100, y: 200, width: 400, height: 247), side: .bottom)
        model.scroll(by: -50)
        #expect(!model.close(for: .end))
        // It comes up where the orb is now. What it is about doesn't change with the words.
        model.write("", about: "Trip", isWhole: false, at: place)
        #expect(model.title == "Trip" && model.text.isEmpty && !model.isWhole && model.scrolled == 0 && model.letters == 0 && model.place == place && !model.close(for: .step))
        model.write("Six days", about: "Trip", isWhole: false, at: Answer.Place())
        #expect(model.place == place && model.lines.map(\.text) == ["Six "])
    }

    /// Nobody reads slower than this, and nobody who only sits there loses it.
    @Test func goesByItselfOnceTheyAreBusyWithSomethingElse() {
        func time(_ text: String, isBusy: Bool, over: Answer.Part? = nil) -> Int {
            let model = model(text)
            model.over = over
            return (1...10_000).first { _ in model.ages(by: 1, isBusy: isBusy) } ?? 0
        }
        let short = "The last boat leaves at 22:15.", words = Double(six.split(separator: " ").count)
        #expect((30...40).contains(time(short, isBusy: true)) && (300...400).contains(time(short, isBusy: false)))
        #expect(Double(time(six, isBusy: true)) > words / 2 && time(six, isBusy: true, over: .text) == time(six, isBusy: false))
        #expect(!model("The last", isWhole: false).ages(by: 10_000, isBusy: true))
    }

    /// Who wants less motion gets it when it is whole.
    @Test func comesInOnePieceWhenAsked() {
        let model = model()
        #expect(model.take("The last boat leaves", inOnePiece: true) && model.isReading && model.letters == 0)
        #expect(model.take("The last boat leaves at 22:15.", isWhole: true, inOnePiece: true) && !model.isReading && model.lines.count == 1)
    }

    // MARK: Looking it up

    private let asked = "when does it close on Friday"
    /// Long after the button has come up.
    private var later: ContinuousClock.Instant { .now + .seconds(60) }

    /// The button comes once there is nothing more to wait for, and only when there is something to look up. Without it the card is as it always was.
    @Test func offersToLookUpWhatTheWindowDoesNotSay() {
        let model = model(), small = model.height
        #expect(model.take("It doesn't ", lookUp: asked) && model.lookUp == nil && model.height == small)
        // On the smallest screen 107 points are left for it.
        #expect(model.take("It doesn't say.", isWhole: true, lookUp: asked) && model.lookUp == asked && model.height == small + 38 && model.height <= 107)
        #expect(model.take("") && model.lookUp == nil && model.height == small)
        for words in [nil, "", " \n"] {
            let plain = self.model("It doesn't say.", lookUp: words)
            #expect(plain.lookUp == nil && plain.height == small && plain.wanted(at: later) == nil && plain.part(at: CGPoint(x: plain.button.midX, y: plain.button.midY), now: later) == .text)
        }
    }

    /// Somebody may be about to click right there when it comes up. One press is enough, and the card is gone.
    @Test func looksUpWhatTheyAskedOnce() {
        let start = ContinuousClock.now, soon = start + .milliseconds(300), model = model("It doesn't say.", lookUp: asked), middle = CGPoint(x: model.button.midX, y: model.button.midY)
        #expect(model.wanted(at: soon) == nil && model.part(at: middle, now: soon) == .text)
        #expect(model.wanted(at: later) == asked && model.part(at: middle, now: later) == .lookUp)
        #expect(model.close(for: .hand) && model.wanted(at: later) == nil && model.part(at: middle, now: later) == nil)
    }

    /// Where the card looks different while the pointer is on the button, counted like its `box`.
    private func lights(_ model: Answer.Model) throws -> CGRect {
        func picture(over: Answer.Part?) throws -> (image: CGImage, bytes: Data) {
            model.over = over
            let image = try #require(ImageRenderer(content: AnswerCard(model: model, shown: model.letters, height: model.height)).cgImage)
            return (image, try #require(image.dataProvider?.data) as Data)
        }
        // macOS draws the first few pictures of a program before its fastest way is ready, and after that some pixels all over the card are a tiny bit different.
        // So both pictures have to come from the same side of that: the one without the pointer is drawn again and has to look the same.
        let first = try picture(over: nil), row = first.image.bytesPerRow, pixel = first.image.bitsPerPixel / 8
        var without = first.bytes, with = without, isSame = false
        for _ in 0..<20 where !isSame {
            with = try picture(over: .lookUp).bytes
            let again = try picture(over: nil).bytes
            (isSame, without) = (again == without, again)
        }
        return (0..<first.image.height).reduce(CGRect.null) { box, y in
            let off = without[y * row..<(y + 1) * row], on = with[y * row..<(y + 1) * row]
            let lit = off == on ? [] : zip(off, on).enumerated().filter { $1.0 != $1.1 }.map { CGFloat($0.offset / pixel) }
            guard let first = lit.first, let last = lit.last else { return box }
            return box.union(CGRect(x: model.box.minX + first, y: model.box.maxY - CGFloat(y + 1), width: last + 1 - first, height: 1))
        }
    }

    /// The pointer finds the button exactly where it is drawn. Beside it a click moves the card, and beside the card it goes to the window behind.
    @Test(arguments: [Edge.top, .bottom], [1, 2]) func theButtonIsWhereItIsDrawn(side: Edge, scale: CGFloat) throws {
        for text in ["It doesn't say.", six + "\n\n" + six] {
            let model = Answer.Model(scale: scale), place = Answer.Place(box: CGRect(x: 100, y: 200, width: 400 * scale, height: 247 * scale), side: side)
            for (text, isWhole) in [("", false), (text, true)] { model.write(text, about: "Eastfield Pool", isWhole: isWhole, lookUp: asked, at: place) }
            let button = model.button, x = button.midX, y = button.midY, right = model.box.maxX, top = model.box.maxY - 20 * scale
            let lit = try lights(model)
            #expect(lit == button, "\(lit) instead of \(button)")
            func parts(_ points: (CGFloat, CGFloat)...) -> [Answer.Part?] { points.map { model.part(at: CGPoint(x: $0, y: $1), now: later) } }
            #expect(parts((x, y), (button.minX + 1, y), (button.maxX - 1, y), (x, button.minY + 1), (x, button.maxY - 1)).allSatisfy { $0 == .lookUp })
            #expect(parts((button.minX - 1, y), (button.maxX + 1, y), (x, button.minY - 1), (x, button.maxY + 1), (button.minX + 1, button.maxY - 1)).allSatisfy { $0 == .text })
            #expect(parts((x, model.box.minY - 1), (right - 20 * scale, top), (right - 44 * scale, top)) == [nil, .close, .copy])
        }
    }

    /// A long answer is scrolled above the button, and its last line ends clear of it.
    @Test func theButtonStaysBelowALongAnswer() throws {
        let model = model(six + "\n\n" + six, lookUp: asked), button = model.button, last = try #require(model.lines.last)
        #expect(model.height == 247 && model.hasMore)
        model.scroll(by: -10_000)
        #expect(!model.hasMore && model.button == button && model.box.maxY - 33 - (last.top + 20 - model.scrolled) == button.maxY + 10)
    }

    /// It keeps the card no longer than without it, unless the pointer is on it.
    @Test func theButtonHasNoTimeOfItsOwn() {
        func time(_ lookUp: String?, over: Answer.Part? = nil) -> Int {
            let model = model("It doesn't say.", lookUp: lookUp)
            model.over = over
            return (1...10_000).first { _ in model.ages(by: 1, isBusy: true) } ?? 0
        }
        #expect(time(asked) == time(nil) && time(asked, over: .lookUp) == time(nil, over: .copy) && time(asked, over: .lookUp) > 9 * time(asked))
    }

    /// VoiceOver says that there is a button, comes to it right after the words, and a press there is the same as a click.
    @Test func voiceOverFindsTheButton() throws {
        let model = model("It doesn't say.", lookUp: asked)
        var pressed: [Answer.Part] = []
        (model.isShown, model.press) = (true, { pressed.append($0) })
        func all(_ element: NSObject) -> [NSObject] { [element] + (element.value(forKey: "accessibilityChildren") as? [NSObject] ?? []).flatMap(all) }
        let view = NSHostingView(rootView: AnswerView(model: model).environment(\.accessibilityEnabled, true)), found = all(view)
        #expect(found.compactMap { $0.value(forKey: "accessibilityLabel") as? String }.filter { !$0.isEmpty } == ["Copy", "Close (Esc)", "It doesn't say.", "Look it up"])
        _ = try #require(found.last).perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress))
        #expect(pressed == [.lookUp] && Wording.offering(after: model.text) == "It doesn't say. Look it up, button.")
    }
}

private extension Answer.Model {
    @discardableResult func take(_ text: String, isWhole: Bool = false, lookUp: String? = nil, inOnePiece: Bool = false) -> Bool {
        write(text, about: "Eastfield Pool", isWhole: isWhole, lookUp: lookUp, at: Answer.Place(), inOnePiece: inOnePiece)
    }
}
