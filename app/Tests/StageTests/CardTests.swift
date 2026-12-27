import Core
import Testing
@testable import Stage

/// What a click on the card means.
@MainActor @Suite struct CardTests {
    private let send = Question.sure(Step(id: 1, action: .press(4), control: Control(id: 4, kind: .button, name: "Send")))
    private let delete = Question.sure(Step(id: 2, action: .press(5), control: Control(id: 5, kind: .button, name: "Delete All")))

    private func content(_ question: Question) -> Bubble.Content {
        var card = Wording.question(question, isTyping: false)
        card.asked = question
        return .question(card)
    }

    @Test func aClickCountsForTheQuestionThatCanBeRead() {
        let model = Bubble.Model(), start = ContinuousClock.now
        (model.content, model.since) = (content(send), start)
        #expect(model.question(at: start + .seconds(2)) == nil)  // It isn't open yet.
        model.isOpen = true
        // Somebody was about to click right there when it came up.
        #expect(model.question(at: start + .milliseconds(100)) == nil && model.question(at: start + .milliseconds(400)) == send)
        // Another question takes its place, right under the pointer.
        (model.content, model.since) = (content(delete), start + .seconds(1))
        #expect(model.question(at: start + .milliseconds(1100)) == nil && model.question(at: start + .milliseconds(1400)) == delete)
        model.content = .note("That didn't work")
        #expect(model.question(at: start + .seconds(9)) == nil)
    }

    // MARK: Notes

    @Test func thePillSaysWhenTheyCanBegin() {
        let waking = Stage.Loading(picking: true)
        #expect(waking.line(.talking, microphone: false) == BarModel.Line())
        #expect(waking.line(.talking, microphone: true) == BarModel.Line(text: "Listening"))
        #expect(waking.line(.typing, microphone: false) == BarModel.Line(text: "Type what to do"))
        #expect(waking.isBusy && waking.line(.talking, microphone: true, words: "archive") == BarModel.Line(kind: .words, text: "archive", symbol: "hourglass", breathes: true))
        #expect(Stage.Loading(speech: true).line(.talking, microphone: true).text == "Listening")
        #expect(Stage.Loading(speech: true).line(.talking, microphone: false).text.isEmpty)
        #expect(Stage.Loading().line(.talking, microphone: true, words: "archive").symbol == nil)
    }

    private static let troubles: [Trouble] = [.notFound, .notUnderstood, .doneAlready, .cannotAnswer, .cannotUndo, .tooManySteps, .grayedOut, .didNotWork, .nowhereToType, .unknownKey, .cannotGoOn, .covered, .halfTyped, .signIn,
                                              .noAccessibility, .noMicrophone, .noModel, .noMemory, .micBusy, .notYet]
    private let archive = Control(id: 3, kind: .button, name: "Archive"), wifi = Control(id: 7, kind: .checkbox, name: "Wi-Fi", value: "on"), message = Control(id: 10, kind: .field, name: "Message")

    /// A note in the pill has one line. Beside a control there is room for two.
    @Test func notesFit() {
        for trouble in Self.troubles {
            #expect(Field.width(of: Wording.trouble(trouble)) + 20 <= Look.widest, "\(trouble)")
            for control in [archive, wifi, message] { #expect(Answer.lines(of: Wording.trouble(trouble, at: control), width: 230, font: Field.font, height: 16).count <= 2, "\(trouble) \(control.name)") }
        }
        for site in ["larkmail.com", "a-very-long-name-that-nobody-reads-to-its-end.com"] {
            let text = Wording.trouble(.signIn, at: message, on: site)
            #expect(Field.width(of: text) + 20 <= Look.widest && Answer.lines(of: text, width: 230, font: Field.font, height: 16).count <= 2 && Wording.time(for: text) <= 5, "\(text)")
        }
    }

    /// The search may have led to somebody who only looks like the right one.
    @Test func itSaysWhereTheyWouldSignIn() {
        #expect(Wording.trouble(.signIn, on: "larkmail.com") == "Sign in to larkmail.com, and I\u{2019}ll go on" && Wording.trouble(.signIn) == "Sign in, and I\u{2019}ll go on from there")
        #expect(Wording.trouble(.signIn, on: "larkmail.com.sign-in-here.xyz").contains("sign-in-here.xyz"))
    }

    /// It says what to say, and that has to be something they can say.
    @Test func whatComesClosestIsNamed() {
        #expect(Wording.trouble(.notFound, at: archive) == "I\u{2019}m not sure. If you mean this, say \u{201C}Archive\u{201D}")
        #expect(Wording.trouble(.notUnderstood, at: wifi, isTyping: true).hasSuffix("type \u{201C}Wi-Fi\u{201D}"))
        #expect(Wording.trouble(.notFound, at: Control(id: 5, kind: .row, name: "Dentist, 8:30 AM to 9:15 AM, Corner Dental")).hasSuffix("say its name"))
        #expect(Wording.trouble(.notFound, at: message).hasSuffix("Say \u{201C}write\u{201D} and what goes in here"))
        // What was looked for inside of it isn't there, and what is gray can't be used by any name.
        var (full, gray) = (message, archive)
        (full.value, gray.isEnabled) = ("See you at nine", false)
        #expect(Wording.trouble(.notFound, at: full) == "I can\u{2019}t find that in here")
        #expect(Wording.trouble(.notFound, at: gray) == Wording.trouble(.grayedOut, at: archive))
        #expect(Wording.trouble(.doneAlready, at: wifi) == "This is on already" && Wording.trouble(.doneAlready, at: archive) == Wording.trouble(.doneAlready))
    }

    /// A longer note stays longer. But at the end of a request the orb goes after five seconds, and by then the drop should be home.
    @Test func thereIsTimeToReadIt() {
        #expect(Wording.time(for: Wording.trouble(.grayedOut, at: archive)) == 3.2 && Wording.time(for: Wording.trouble(.notFound, at: archive)) > 4)
        for trouble in Self.troubles { for control in [archive, wifi, message, nil] { #expect(Wording.time(for: Wording.trouble(trouble, at: control)) <= 4.5, "\(trouble)") } }
    }

    // MARK: Questions

    /// "It may send what you wrote" would be wrong when a button has the keyboard.
    @Test func theQuestionAboutReturnSaysWhatItPresses() {
        var step = Step(id: 1, action: .key("return"))
        func hint() -> String { Wording.question(.sure(step), isTyping: true).hint }
        #expect(hint().contains("It may send what you wrote."))
        step.focus = Control(id: 1, kind: .field, name: "Message")
        #expect(hint().contains("It may send what you wrote."))
        step.focus = Control(id: 1, kind: .button, name: "Delete All")
        #expect(hint().contains("That presses \u{201C}Delete All\u{201D}."))
    }

    /// The window may have changed since the question came up. Then there is only the name left to go by.
    @Test func whatIsGoneStillHasItsName() {
        let which = Wording.question(.which([Option("Budget [field]", .press(1), sure: 0.5), Option("5 + 4 =", .keys([1, 2]), sure: 0.4)], goal: nil), isTyping: true)
        #expect(which.choices == ["Press \u{201C}Budget\u{201D}", "Press \u{201C}5 + 4 =\u{201D}"])
    }

    /// It only says that it won't ask again when that is so.
    @Test func theQuestionBeforeASearchSaysWhetherThereWillBeAnotherOne() {
        let search = Question.sure(Step(id: 1, action: .go(.web("horoscope"))))
        #expect(Wording.question(search, isTyping: true).hint.contains("After this I only ask if") && !Wording.question(search, isTyping: true, asksAlways: true).hint.contains("After this"))
    }

    /// After somebody lets go of the keys nobody hears them, so a bare "Say yes" would lead nowhere.
    @Test func saysToHoldTheKeysAgain() {
        let which = Question.which([Option("Budget", .press(1), sure: 0.5), Option("Trip", .press(2), sure: 0.4)])
        for question in [send, which] {
            #expect(Wording.question(question, isTyping: false, holdsKeys: true).hint.contains("Hold the keys and say"))
            #expect(!Wording.question(question, isTyping: true, holdsKeys: true).hint.contains("Hold"))
        }
    }
}
