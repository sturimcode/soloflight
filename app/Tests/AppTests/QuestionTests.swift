import AppKit
import Testing
@testable import App

@MainActor @Suite struct QuestionTests {
    @Test(arguments: [0, 1]) func knowsWhichButtonItWas(number: Int) async {
        let question = Question(Words.mayLook)
        #expect(question.buttons.map(\.title) == Words.mayLook.buttons)
        Task { question.buttons[number].performClick(nil) }
        #expect(await question.answered() == (number == 0))
        question.buttons[number].performClick(nil)  // Once more doesn't matter.
    }

    @Test func returnSaysYesAndEscapeSaysNo() {
        #expect(Question(Words.mayLook).buttons.map(\.keyEquivalent) == ["\r", "\u{1b}"])
        #expect(Question(("", "", ["OK"])).buttons.map(\.keyEquivalent) == ["\r"])
    }

    /// Whoever hasn't answered it yet, presses the shortcut and types at once has the question in front of them instead of the field. Their Return belongs to what they have typed.
    @Test(arguments: [false, true]) func returnIsNoYesToOneThatComesByItself(comesByItself: Bool) throws {
        let question = Question(Words.mayLook, comesByItself: comesByItself)
        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        #expect(question.window.performKeyEquivalent(with: key) == !comesByItself)
        #expect(question.buttons.last?.keyEquivalent == "\u{1b}")
    }
}
