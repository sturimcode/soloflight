import Testing
@testable import Core

struct WrittenTests {
    static func field(_ value: String, _ name: String = "Width") -> Control { Control(id: 1, kind: .field, name: name, value: value) }

    @Test(arguments: [("ten", "10"), ("twenty five", "25"), ("twenty-five", "25"), ("a hundred and fifty", "150"), ("two thousand twenty six", "2026"), ("twenty twenty six", "2026"), ("nineteen eighty four", "1984"),
                      ("three point one four", "3.14"), ("point five", "0.5"), ("two and a half", "2.5"), ("minus four", "-4"), ("five five five one two", "55512"), ("one million", "1000000"),
                      ("three hundred twenty thousand", "320000"), ("nine oh two one oh", "90210"), ("10", "10"), ("8.5", "8.5"), ("forty percent", "40")] as [(String, String)])
    func numbers(said: String, written: String) { #expect(Written.entry(said, into: Self.field("12")) == written) }

    /// The hearing writes many numbers in digits, and somebody who types does as well. Nothing is left to do then.
    @Test(arguments: ["555-0142", "007", "2026-01-05", "90210-1234", "078-05-1120", "2-5", "-5", "1,050", "10 things", "12/24", "555 0142", "10 000", "+49 170 0001234", "9 11"])
    func whatIsInDigitsStaysThatWay(said: String) { for value in ["", "12"] { #expect(Written.entry(said, into: Self.field(value, "Phone")) == said) } }

    @Test(arguments: [("5 5 5 0 1 4 2", "5550142"), ("0 5", "05"), ("twenty 05", "2005"), ("five 05", "505")])
    func digitsThatAreSpelledOutAreOneNumber(said: String, written: String) { #expect(Written.entry(said, into: Self.field("", "Phone")) == written) }

    /// Nobody means one of these, but the app must not fall over them either.
    @Test func numbersCanBeTooBig() {
        for said in ["one" + String(repeating: " hundred", count: 12), "9999999999 billion", "nine nine nine nine nine nine nine nine nine nine billion", "one hundred 9223372036854775807"] { #expect(Written.entry(said, into: Self.field("12")) == said) }
        #expect(Written.entry("nine hundred ninety nine billion", into: Self.field("12")) == "999000000000")
    }

    @Test(arguments: [("half past twelve", "12:30 PM"), ("two", "2:00 PM"), ("quarter to nine", "8:45 AM"), ("a quarter past ten", "10:15 AM"), ("nine thirty", "9:30 AM"), ("nine oh five", "9:05 AM"),
                      ("eight pm", "8:00 PM"), ("eight in the evening", "8:00 PM"), ("noon", "12:00 PM"), ("midnight", "12:00 AM"), ("twenty five past six", "6:25 PM"), ("quarter to one", "12:45 PM"),
                      ("eleven o'clock", "11:00 AM"), ("4:15", "4:15 PM"), ("9am", "9:00 AM"), ("18:30", "6:30 PM"), ("ten fifteen", "10:15 AM"), ("ten 05", "10:05 AM"), ("0:30", "12:30 AM")] as [(String, String)])
    func times(said: String, written: String) { #expect(Written.entry(said, into: Self.field("11:00 AM", "Start time")) == written) }

    @Test func timesLookLikeTheOnesInTheField() {
        #expect(Written.entry("half past two", into: Self.field("09:00")) == "14:30" && Written.entry("eight in the morning", into: Self.field("09:00")) == "08:00")
        #expect(Written.entry("half past two", into: Self.field("9:00 am")) == "2:30 pm" && Written.entry("half past two", into: Self.field("")) == "2:30" && Written.entry("three pm", into: Self.field("")) == "3:00 PM")
    }

    /// Only a field that has a time or a number in it wants one, or an empty one that isn't for searching.
    @Test func wordsAboutTheTimeAreNotAlwaysOne() {
        for said in ["midnight", "noon", "quarter past nine", "nine to five", "ten to five", "seven", "9 to 5"] {
            #expect(Written.entry(said, into: Self.field("", "Search")) == said && Written.entry(said, into: Self.field("top 10 films", "Search")) == said && Written.entry(said, into: Self.field("Untitled", "Name")) == said, "\(said)")
        }
        for said in ["nine to five", "9 to 5", "two to one"] { #expect(Written.entry(said, into: Self.field("")) == said, "\(said)") }
        #expect(Written.entry("nine to five", into: Self.field("11:00 AM")) == "4:51 PM" && Written.entry("nine minutes to five", into: Self.field("")) == "4:51" && Written.entry("ten to five", into: Self.field("")) == "4:50")
        // Some fields for a time show lines before there is one.
        #expect(Written.entry("three pm", into: Self.field("--:-- --")) == "3:00 PM" && Written.entry("forty", into: Self.field("-")) == "40")
        // Whoever says 18:30 counts to 24.
        #expect(Written.entry("18:30", into: Self.field("")) == "18:30" && Written.entry("half past eighteen", into: Self.field("")) == "18:30" && Written.entry("0:30", into: Self.field("")) == "0:30")
    }

    @Test(arguments: [("youtube dot com", "youtube.com"), ("New York Times dot com", "NewYorkTimes.com"), ("slash Applications", "/Applications"), ("final report dot pdf", "final report.pdf"),
                      ("anna at example dot org", "anna@example.org"), ("bbc dot co dot uk slash news", "bbc.co.uk/news"), ("youtube.com", "youtube.com"), ("hotels on Marsh Island", "hotels on Marsh Island"),
                      ("seven", "seven"), ("Budget", "Budget"), ("lunch at the pier", "lunch at the pier"), ("example dot com forward slash news", "example.com/news"), ("example.com slash news", "example.com/news"),
                      ("notes dot v2 dot txt", "notes.v2.txt"), ("about dot me", "about.me"), ("nora at example dot me", "nora@example.me"), ("my script dot py", "my script.py"), ("192 dot 168 dot 1 dot 1", "192.168.1.1")] as [(String, String)])
    func addresses(said: String, written: String) { #expect(Written.entry(said, into: Self.field("", "Search or type an address")) == written) }

    /// A dot can also be a dot.
    @Test(arguments: ["polka dot dress", "the orange dot on my screen", "is the red dot in the corner", "the dot com bubble", "dot matrix printer", "used dot matrix printer", "polka dot", "vector dot product", "where the red dot is", "put a dot on it", "Echo Dot 5",
                      "... dot 5", "forward", "fast forward", "slash"])
    func dotsAreWordsToo(said: String) { #expect(Written.entry(said, into: Self.field("", "Search")) == said) }

    /// Nobody says how the name of a file ends. Without that, Finder asks whether it should really go.
    @Test func aNewNameKeepsTheEndingOfTheFile() {
        func name(_ value: String) -> Control { var field = Self.field(value, "Name"); field.isInPlace = true; return field }
        #expect(Written.entry("Plan", into: name("Budget.txt")) == "Plan.txt" && Written.entry("Plan 2.0", into: name("Budget 1.5.PDF")) == "Plan 2.0.PDF")
        #expect(Written.entry("plan dot md", into: name("Budget.txt")) == "plan.md" && Written.entry("Plan", into: name("Dr. Lee")) == "Plan" && Written.entry("Plan", into: Self.field("Budget.txt", "Name")) == "Plan")
    }

    @Test func wordsStayWordsWhereWordsAre() {
        #expect(Written.entry("seven", into: Self.field("Untitled", "Name")) == "seven" && Written.entry("ten things to do", into: Self.field("3")) == "ten things to do" && Written.entry("one", into: nil) == "1")
        #expect(Written.entry("forty percent", into: Self.field("100%")) == "40%")
    }

    @Test(arguments: [("start the first week of December, question mark, thank you, Alex", "start the first week of December? Thank you, Alex"), ("see you soon exclamation mark", "see you soon!"),
                      ("dear Anna comma new paragraph thanks for the book period it was great period", "dear Anna,\n\nThanks for the book. It was great."), ("the trial period ends today", "the trial period ends today"),
                      ("I need milk", "I need milk"), ("we have a new line of shoes", "we have a new line of shoes"), ("there is still a question mark over the trip", "there is still a question mark over the trip"),
                      ("is it this question mark", "is it this?")])
    func dictation(said: String, written: String) { #expect(Written.prose(said) == written) }
}
