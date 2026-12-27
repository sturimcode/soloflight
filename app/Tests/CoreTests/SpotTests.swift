@testable import Core
import Testing

/// Which line of a window an answer comes from.
struct SpotTests {
    private static let words = ["Island Ferries", "The first boat leaves at 6:10, and the last one at 22:15.", "On Sundays there are only four boats.", "Dogs ride for free, and bicycles cost $4.", "Nora painted the old harbor office in 2019.",
                                "Route | Price | Time", "North pier | $12 | 40 min", "South pier | $9 | 25 min", "Night boats | on", "Call 555 0142 in the morning.", "Theo steers the small boat, and he has done so for eleven years."]
    /// Every line has a box of its own, and in a row of the table every cell has one.
    private static func window(_ words: [String] = words, seen: (Int) -> Bool = { _ in true }) -> WindowText {
        WindowText(title: "Island Ferries", lines: words.enumerated().map { i, words in
            let cells = words.split(separator: " | ", omittingEmptySubsequences: true).map(String.init)
            return .init(words, isHeading: i == 0, isSeen: seen(i), pieces: seen(i) ? cells.enumerated().map { .init($1, box: Box(x: 100 + Double($0) * 200, y: 100 + Double(i) * 30, width: 180, height: 16)) } : [])
        })
    }
    private func find(_ answer: String, to question: String, in text: WindowText = window()) -> Spot? { if case .spot(let spot) = Excerpt(of: text, for: question).source(of: answer) { spot } else { nil } }
    private func place(_ answer: String, to question: String, in text: WindowText = window()) -> [String]? { find(answer, to: question, in: text)?.pieces.map(\.words) }

    @Test(arguments: [("when does the last boat leave", "At 22:15.", "The first boat leaves at 6:10, and the last one at 22:15."), ("what does a bicycle cost", "$4.", "Dogs ride for free, and bicycles cost $4."), ("what does a bike cost", "A bicycle costs four dollars.", "Dogs ride for free, and bicycles cost $4."),
                      ("can I take my dog", "Yes, dogs ride for free.", "Dogs ride for free, and bicycles cost $4."), ("who painted the office", "Nora did.", "Nora painted the old harbor office in 2019."),
                      ("how many boats are there on Sunday", "Four.", "On Sundays there are only four boats."), ("who is Theo", "He has been steering the small boat for 11 years.", "Theo steers the small boat, and he has done so for eleven years.")])
    func theLineItComesFrom(question: String, answer: String, line: String) { #expect(place(answer, to: question) == [line]) }

    /// Of a row, only the part that says it.
    @Test func theCellsItComesFrom() {
        #expect(place("It costs $9.", to: "how much is it to the south pier") == ["South pier", "$9"])
        #expect(place("40 minutes.", to: "how long does it take to the north pier") == ["North pier", "$12", "40 min"])
    }

    /// The answer says nothing that can be looked for, but the question does.
    @Test func yesAndNo() { #expect(place("Yes, they are on.", to: "are the night boats on") == ["Night boats", "on"]) }

    @Test(arguments: [("what do the boats cost and who painted the office", "The boat to the south pier costs $9, and Nora painted the harbor office in 2019."), ("how much is it to the west pier", "It doesn't say."), ("are there any seals", "No, there are none."),
                      ("what is this about", "Island Ferries has boats from 6:10 to 22:15 to the north pier and the south pier.")])
    func noSinglePlace(question: String, answer: String) { #expect(place(answer, to: question) == nil) }

    /// "12 million views" is something else than "12 years ago".
    @Test func aNumberComesWithWhatItCounts() {
        let films = Self.window(["Films", "Nora sails north | 12 million views | 2 years ago", "Theo mends a sail | 70 thousand views | 12 years ago", "The harbor at night | 3 million views | 1 year ago"])
        #expect(place("12 million views.", to: "how many views does the one with Nora have", in: films) == ["Nora sails north", "12 million views"])
        #expect(place("It is 12 years old.", to: "how old is the film about the sail", in: films) == ["Theo mends a sail", "70 thousand views", "12 years ago"])
    }

    /// Every day closes at some time, and four of them at the same.
    @Test func theRowTheyAskFor() {
        let days = Self.window(["Opening times", "Day | From | To", "Monday | 9:00 | 17:00", "Tuesday | 9:00 | 17:00", "Wednesday | 9:00 | 17:00", "Thursday | 9:00 | 17:00", "Friday | 9:00 | 15:30", "Saturday | closed"])
        #expect(place("At 17:00.", to: "when does it close on Tuesday", in: days) == ["Tuesday", "9:00", "17:00"])
        #expect(place("It closes at 15:30.", to: "and on Friday", in: days) == ["Friday", "9:00", "15:30"])
        #expect(place("No, it is closed on Saturday.", to: "is it open on Saturday", in: days) == ["Saturday", "closed"])
        #expect(place("It is open from 9:00 to 17:00.", to: "what are the hours", in: days) == nil && place("On Sunday it is closed.", to: "what about Sunday", in: days) == nil)
        let sound = Self.window(["Bluetooth: on", "Bluetooth Sharing: off", "Play sound on startup: off"])
        #expect(place("Yes.", to: "is Bluetooth on", in: sound) == ["Bluetooth: on"] && place("Yes, it is on.", to: "is Bluetooth sharing on", in: sound) == ["Bluetooth Sharing: off"])
    }

    /// An answer in words of its own only shares a few with the window, and where those stand says little.
    @Test func ownWordsAreNoPlace() {
        #expect(place("The author worries that tourists are ruining the harbor.", to: "what is the problem here") == nil)
    }

    /// When the best line is out of sight, the next best one would be wrong. The same words in several places are fine as long as one of them can be seen.
    @Test func whatIsOutOfSightIsNoPlace() {
        #expect(place("At 22:15.", to: "when does the last boat leave", in: Self.window { $0 != 1 }) == nil)
    }

    @Test func aSentenceInSeveralPieces() throws {
        let parts = ["Boats leave every hour from the pier behind the old fish market. The", "last boat", "leaves at 22:15, but not on Sundays or when the sea is rough. Ask Theo."]
        let text = WindowText(lines: [.init("Ferries", isHeading: true), .init(parts.joined(separator: " "), pieces: parts.enumerated().map { .init($1, box: Box(x: Double($0) * 100, y: 50, width: 90, height: 16)) })])
        let spot = try #require(find("The last boat leaves at 22:15.", to: "when does the last boat leave", in: text))
        #expect(spot.pieces.map(\.words) == ["The", "last boat", "leaves at 22:15, but not on Sundays or when the sea is rough."] && spot.box == Box(x: 0, y: 50, width: 290, height: 16))
    }

    /// Everything else in the window can be left uncovered by what comes up beside the spot.
    @Test func knowsWhatIsAroundIt() throws {
        let spot = try #require(find("It costs $9.", to: "how much is it to the south pier"))
        #expect(spot.others.count == 16 && !spot.others.contains(spot.pieces[0].box) && spot.others.contains { $0.y == spot.box.y })
    }

    @Test(arguments: [("summarize this", true), ("what does it say", true), ("explain this to me", true), ("what is this about", true), ("when is it", false), ("how much is it", false), ("who wrote this", false), ("does the last boat go to the north pier", false)])
    func aboutAllOfIt(question: String, isAboutAll: Bool) {
        let excerpt = Excerpt(of: Self.window(), for: question)
        #expect(excerpt.isAboutAll == isAboutAll && excerpt.source() == (isAboutAll ? .all : .open))
    }
}
