@testable import Core
import Testing

struct ExcerptTests {
    private static let small = "People come here from all over the coast, and most of them stay for the afternoon. There is a lot to see, and nobody has to hurry. Whoever likes it quiet comes in the morning."
    /// Twelve walks of a hundred words each. Every one has a heading, a sentence that only stands there, and two that say little.
    private static let walks = ["The lighthouse loop", "The long pier", "The museum steps", "Fish market", "The old mill", "Swan pond", "Tickets", "Opening hours", "Rope bridge", "The dunes", "Night walk", "Getting there"]
    private static let own = ["It takes about forty minutes.", "Come back before sunset, because the lamps don't work.", "Two hundred steps lead to a bench.", "The smoked trout is sold out by noon.", "The wheel turned until 1954.",
                              "Dogs stay on the lead here.", "Grown-ups pay $14, and children get in free.", "On Friday the gate is open until 9 PM.", "Only six people may cross at once.", "Nora painted the signs in 2019.", "Theo leads it with a lantern, starting at 21:30.",
                              "Bus 12 stops at the gate."]
    private let page = WindowText(title: "Harbor Walks", lines: [.init("Harbor Walks", isHeading: true), .init("Twelve easy walks around the old harbor.")]
        + zip(walks, own).flatMap { [.init($0, isHeading: true), .init($1, isSeen: false), .init(small, isSeen: false), .init(small + " " + small, isSeen: false)] })
    private func words(_ lines: [String]) -> Int { lines.reduce(0) { $0 + $1.split(separator: " ").count } }

    private func gaps(_ lines: [String]) -> Int { lines.reduce(0) { $0 + $1.split(separator: " ").count { $0 == "..." } } }

    @Test func aShortTextGoesAsItIs() {
        let lines = ["Harbor Walks", "Three walks.", "Bring a jacket."], text = WindowText(lines: lines.map { .init($0) })
        #expect(Excerpt(of: text, for: "do I need a jacket").lines == lines && Excerpt(of: WindowText(), for: "what is this").lines.isEmpty)
        #expect(Excerpt(of: WindowText(lines: text.lines, isPartial: true), for: "summarize this").lines == lines + ["..."])
    }

    /// The line that answers it, however the question is put, together with what it stands under.
    @Test(arguments: [("how long does the lighthouse loop take", 0), ("why should I be back before the sun sets on the pier", 1), ("when is the trout sold out", 3), ("which year did the mill stop turning", 4), ("can I take my dog to the pond", 5),
                      ("what do tickets cost for grownups", 6), ("when does it close on Friday", 7), ("how many people can cross the bridge", 8), ("who painted the signs", 9), ("which bus goes there", 11)])
    func theRightLineIsInIt(_ question: String, _ i: Int) throws {
        for most in [200, 300, 900] {
            let lines = Excerpt(of: page, for: question, most: most).lines, at = try #require(lines.firstIndex { $0.contains(Self.own[i]) }, "\(question) in \(most)")
            #expect(lines[..<at].last { $0 != "..." } == Self.walks[i] && lines[0] == "Harbor Walks" && lines.contains("..."), "\(question) in \(most): \(lines)")
            #expect(words(lines) <= most + gaps(lines))
            // Everything stays in the order that it has in the window.
            let headings = lines.filter(Self.walks.contains)
            #expect(headings == Self.walks.filter(headings.contains))
        }
    }

    /// "How much is it" has no word in it that could be looked for, but the answer has a price in it.
    @Test(arguments: [("how much is it", 6), ("when does it start", 10), ("when was this", 9)])
    func theAnswerCanBeToldByItsKind(_ question: String, _ i: Int) { #expect(Excerpt(of: page, for: question).lines.contains { $0.contains(Self.own[i]) }) }

    @Test(arguments: ["summarize this page", "what is this about", "give me the short version", "tl;dr", "what were the key points", "what should I know about this", "break it down for me", "is this worth reading", "what does the text say about zebras"])
    func anOverviewComesFromEverywhere(_ question: String) {
        let lines = Excerpt(of: page, for: question).lines
        #expect(lines.starts(with: ["Harbor Walks", "Twelve easy walks around the old harbor."]) && Self.walks.allSatisfy(lines.contains) && words(lines) <= 300 + gaps(lines))
        let third = [0..<4, 4..<8, 8..<12].map { $0.contains { i in lines.contains { $0.contains(Self.own[i]) } } }
        #expect(third == [true, true, true])
    }

    /// Without headings, it is what the paragraphs begin with.
    @Test func anOverviewWithoutHeadings() {
        let text = WindowText(lines: (0..<60).map { .init("Paragraph \($0) begins with this sentence of nine words. \(Self.small)") }), lines = Excerpt(of: text, for: "summarize this").lines
        #expect(lines.contains { $0.hasPrefix("Paragraph 0 ") } && lines.contains { $0.hasPrefix("Paragraph 3") } && lines.contains { $0.hasPrefix("Paragraph 5") })
    }

    /// "World" is on every line here, and that is like "word". But "word" itself is only on one of them, so that is the one they mean.
    @Test func aRareWordSaysMore() {
        let days = (0..<60).map { "The World Harbor Day of \(1950 + $0) was a warm one." }, boats = (0..<8).map { "Boat number \($0) will come from the other side of the harbor." }
        #expect(Excerpt(of: WindowText(lines: (days + boats + ["Monks made up the word harbor for a shelter."] + days).map { .init($0) }), for: "where does the word harbor come from", most: 60).lines.contains("Monks made up the word harbor for a shelter."))
        // Every part of this page is about harbor walks, so its title doesn't tell which one.
        #expect(Excerpt(of: page, for: "which harbor walks need a ticket", most: 120).lines.contains { $0.contains(Self.own[6]) })
    }

    /// "Most read" is a part of the page, and not a question about all of it.
    @Test func aHeadingCanBeWhatTheyAskFor() {
        var text = page
        text.lines += [.init("Most read", isHeading: true), .init("1 The ferry is back", isHeading: true), .init("2 A seal in the harbor", isHeading: true)]
        text.main = text.lines.count
        #expect(Excerpt(of: text, for: "what's the most read story").lines.contains("1 The ferry is back"))
    }

    /// The one sentence that shows whether a page is about it at all.
    @Test func theBestSentenceForAQuestion() {
        for (question, best) in [("which bus goes there", "Getting there: Bus 12 stops at the gate."), ("how long does the lighthouse loop take", "The lighthouse loop: It takes about forty minutes."),
                                 ("who painted the signs", "The dunes: Nora painted the signs in 2019."), ("what's a harbor walk", "Harbor Walks: Twelve easy walks around the old harbor.")] {
            #expect(Excerpt.best(in: page, for: question) == best)
        }
        // None of it is in there, or they ask about all of it, or only about a time, and there are many of those.
        for question in ["who won the match", "what does it say", "summarize this page", "what time is it", ""] { #expect(Excerpt.best(in: page, for: question) == nil, "\(question)") }
        // It goes into a line with quotation marks around it.
        let quoted = WindowText(lines: [.init("She said \"never\" to the ferry.\n\tTwice.")])
        #expect(Excerpt.best(in: quoted, for: "what about the ferry") == "She said never to the ferry. Twice.")
    }

    /// "And the last one" says nothing about what it is. The question before it does, but only to a question that goes on from it.
    @Test func theQuestionBeforeSaysWhatItIsAbout() {
        let text = WindowText(lines: (0..<80).map { .init("Boat number \($0) will come from the other side of the harbor.") } + [.init("The first keeper of the lighthouse was Ada Brandt.")] + (0..<80).map { .init("Boat number \($0) goes back at night.") })
        func has(_ question: String, _ last: String?) -> Bool { Excerpt(of: text, for: question, after: last, most: 60).lines.contains("The first keeper of the lighthouse was Ada Brandt.") }
        #expect(has("what about her", "who was the keeper of the lighthouse") && !has("what about her", nil) && !has("which boat is boat number 9", "who was the keeper of the lighthouse"))
    }

    /// "How much does he want for it" has no word in it that could be looked for. So only reading the window can tell.
    @Test func aQuestionWithoutTellingWordsMayBeAboutAnything() {
        for question in ["how much does he want for it", "when is she coming", "what does it say", "who painted the signs"] { #expect(Excerpt.mayAnswer(question, in: page), "\(question)") }
        for question in ["who won the match", "does he need a parking spot"] { #expect(!Excerpt.mayAnswer(question, in: page), "\(question)") }
    }

    @Test func whatIsSelectedComesFirst() {
        #expect(Excerpt(of: page, for: "what does this mean", selected: "at once").lines.starts(with: ["at once", "..."]))
        let lines = Excerpt(of: page, for: "what does this mean", selected: "Only six people").lines
        #expect(lines.starts(with: ["Only six people", "..."]) && lines.contains(Self.own[8]) && lines.contains("Rope bridge") && words(lines) <= 300 + gaps(lines))
        // Enough of it, and nothing else is meant.
        let own = Self.own.joined(separator: "\n")
        #expect(Excerpt(of: page, for: "summarize this", selected: own).lines == Self.own)
        // The whole page may be selected.
        #expect(words(Excerpt(of: page, for: "where can I buy trout", selected: page.lines.map(\.words).joined(separator: "\n")).lines) <= 340)
    }

    /// A row with three prices in it says nothing without the first one.
    @Test func aRowComesWithWhatItsColumnsAre() {
        let drinks = ["Latte", "Mocha", "Flat white", "Cortado", "Matcha"].flatMap { name in (1...20).map { "\(name) number \($0) | $\($0).10 | $\($0).60 | $\($0 + 1).20" } }
        let text = WindowText(lines: page.lines + [.init("Drinks", isHeading: true)] + (["Name | Small | Medium | Large"] + drinks).map { .init($0) }), lines = Excerpt(of: text, for: "how much is a cortado number 14").lines
        #expect(lines.contains("Cortado number 14 | $14.10 | $14.60 | $15.20") && lines.contains("Name | Small | Medium | Large") && lines.contains("Drinks"))
    }

    /// The newest message is at the bottom, and most of a long chat says nothing about it.
    @Test func theLastOneIsAtTheEnd() {
        let chat = WindowText(lines: (0..<200).map { .init("\(["Nora", "Theo"][$0 % 2]) | message number \($0) about this and that | 9:41 AM") })
        for question in ["what was the last message", "what is the latest"] { #expect(Excerpt(of: chat, for: question).lines.contains { $0.contains("number 199 ") }, "\(question)") }
        // A number is only the same when all of it is.
        #expect(Excerpt(of: chat, for: "what was in message 150").lines.contains { $0.contains("number 150 ") })
    }

    /// Not all of a long paragraph is needed for one of its sentences, but how it begins says who it is about.
    @Test func aLongParagraphIsCutBetweenSentences() {
        let filler = Array(repeating: Self.small, count: 12).joined(separator: " "), text = WindowText(lines: [.init("Maya built the very first of the boats here. \(filler) She sold it to a fisherman from the harbor of St. Ives. \(filler)")])
        let lines = Excerpt(of: text, for: "who bought it from her, a fisherman", most: 200).lines
        #expect(lines.count == 2 && lines[0].hasPrefix("Maya built the very first of the boats here.") && lines[0].contains(" ... ") && lines[0].contains("She sold it to a fisherman from the harbor of St. Ives.") && lines[1] == "...")
        // "His" is about somebody in the sentence before it. And a long dash stands between two words.
        let boat = WindowText(lines: [.init("\(filler) Theo came here from the other side of the world with a box of tools. His boat had something new\u{2014}a folding keel\u{2014}that nobody had seen before. \(filler)")])
        #expect(Excerpt(of: boat, for: "who had the idea with the keel", most: 50).lines[0].contains("Theo came here from the other side of the world with a box of tools. His boat had"))
        // Not a single full stop, and no spaces.
        for text in [String(repeating: "and so on ", count: 2000), String(repeating: "\u{6E2F}", count: 9000)] { #expect(words(Excerpt(of: WindowText(lines: [.init(text)]), for: "what is it", most: 200).lines) <= 201) }
    }

    /// A document can have a million letters. In the app this takes 30 milliseconds, and here everything is some twenty times slower. On a busy Mac one try can take longer than that, but not all of them.
    @Test func aLongTextIsNoProblem() {
        let text = WindowText(lines: (0..<50).flatMap { _ in page.lines } + [.init("The ferry to Elba leaves at six.")])
        let tries = (0..<5).lazy.map { _ in ContinuousClock().measure { #expect(Excerpt(of: text, for: "when does the ferry to Elba leave").lines.contains("The ferry to Elba leaves at six.")) } }
        #expect(tries.contains { $0 < .seconds(2) })
    }
}
