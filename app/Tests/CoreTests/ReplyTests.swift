import Testing
@testable import Core

/// What the model reads and says when it answers a question about a window.
@Suite struct ReplyTests {
    @Test func whatOnlySaysThatItIsNotThereIsNoAnswer() {
        for text in ["It doesn't say.", "It doesn\u{2019}t say.", "It doesn't say when it closes."] { #expect(Reply.isMissing(text), "\(text)") }
        for text in ["It's 12 years old.", "It is at six.", "It does say so.", "No, it doesn't say who.", "At six.", "$4.", "10:00", "2", "+", "It doesn't."] { #expect(!Reply.isMissing(text), "\(text)") }
    }

    /// While it is written nobody can tell yet how "It" goes on, so that isn't shown. Anything else is.
    @Test func halfOfItMayStillBecomeThat() {
        for text in ["", "It", "It doesn't s", "It doesn't", "It doesn't say", "It doesn't say when", "$"] { #expect(Reply.mayBeMissing(text), "\(text)") }
        for text in ["It's 1", "It i", "It doesn't r", "No, it", "At", "$4", "1", "10:"] { #expect(!Reply.mayBeMissing(text), "\(text)") }
    }
}
