@testable import Core
import Foundation
import Testing

struct PassageTests {
    let letter = "Dear Margaret,\nthank you for the weekend at the lake. The children\u{2019}s rowing-boat is still dry.\n\nLove, Ruth"

    @Test(arguments: [("dear margaret", "Dear Margaret"), ("Margaret thank you", "Margaret,\nthank you"), ("childrens", "children\u{2019}s"), ("boat", "boat"), ("ROWING boat", "rowing-boat"), ("Ruth", "Ruth")])
    func findsWordsHoweverTheyAreWritten(_ words: String, _ expected: String) {
        #expect(Passage.find(words, in: letter).map { String(letter[$0]) } == expected)
    }

    @Test(arguments: ["", "...", "Marga", "lake weekend", "thank you for the weekend at the lake the children's rowing boat is still dry love ruth and tom"])
    func findsNothingElse(_ words: String) { #expect(Passage.find(words, in: letter) == nil) }

    @Test func findsThemInAPartOfTheText() {
        let text = "one two, one three", end = text[text.index(text.startIndex, offsetBy: 5)...]
        #expect(Passage.find("one", in: end).map { text.distance(from: text.startIndex, to: $0.lowerBound) } == 9)
    }

    /// An accent can be a sign of its own behind the letter it belongs to.
    @Test func accentsStayWithTheirLetters() {
        for (text, count) in [("un cafe\u{301} noir", 5), ("un caf\u{E9} noir", 4)] { #expect(Passage.find("caf\u{E9}", in: text).map { text[$0].unicodeScalars.count } == count, "\(count)") }
    }

    @Test(arguments: [("baking", "bake", true), ("question", "questions", true), ("lamp", "lamps", true), ("add", "address", false), ("house", "hours", false), ("the", "theatre", false), ("", "a", false), ("", "", true)])
    func knowsWhichWordsAreAlike(_ a: String, _ b: String, _ alike: Bool) { #expect(Names.areAlike(a, b) == alike && Names.areAlike(b, a) == alike) }

    @Test(arguments: [("put Dear Margaret in blue", ["Dear Margaret"]), ("make the lake and the rowing boat bold", ["rowing-boat", "the lake"]), ("make the title bigger", []), ("", []),
                      // What says the most comes first, and words that are in every sentence say nothing.
                      ("the lake with Margaret and it was", ["Margaret", "the lake"])] as [(String, [String])])
    func quotesWhatTheyPointAt(_ said: String, _ expected: [String]) {
        #expect(Passage.quotes(from: said, in: letter) == expected)
    }

    /// A point ends a sentence only when a space comes behind it, and not in what is always written with one.
    @Test(arguments: [("It rained. We left!", ["It rained", "We left"]), ("It costs 3.50. Buy it", ["It costs 3.50", "Buy it"]), ("See example.com or ask Dr. Lee. Bye", ["See example.com or ask Dr. Lee", "Bye"]),
                      ("Bring e.g. a map. J. Smith has one", ["Bring e.g. a map", "J. Smith has one"]), ("Come at 3 p.m. on Friday. At 4 p.m. We eat", ["Come at 3 p.m. on Friday", "At 4 p.m", "We eat"]),
                      ("1. Buy milk. 2. Cook", ["1. Buy milk", "2. Cook"]), ("It was in 1998. We left", ["It was in 1998", "We left"]), ("She said \"Go!\" Then we went.", ["She said \"Go", "Then we went"]), ("Wait... what?! Yes", ["Wait", "what", "Yes"]),
                      ("So am I. We left", ["So am I", "We left"]), ("it rained. we left", ["it rained", "we left"]), ("milk\neggs. ham\n", ["milk", "eggs", "ham"]), (" . \n - \n", []), ("", [])] as [(String, [String])])
    func knowsTheSentences(_ text: String, _ expected: [String]) { #expect(Passage.sentences(of: text).map { String(text[$0.words]) } == expected) }

    @Test func aSentenceEndsBehindItsSigns() {
        let text = "Well?! \"Go.\" Bye"
        #expect(Passage.sentences(of: text).map { String(text[..<$0.end]) } == ["Well?!", "Well?! \"Go.\"", text])
    }

    /// How each line begins, and then every sentence. Of a long text it is some of them, and always the last.
    @Test func knowsWhatIsThere() {
        func main(_ text: String) -> [String] { Passage.main(of: text).map { String(text[$0.words].prefix(9)) } }
        #expect(main(letter) == ["Dear Marg", "thank you", "Love, Rut"] + ["Dear Marg", "thank you", "The child", "Love, Rut"])
        #expect(main("only one").isEmpty && main("milk\n  \n---\neggs") == ["milk", "eggs", "milk", "eggs"])
        let long = main((1...40).map { "line \($0). it is short" }.joined(separator: "\n"))
        #expect(long.count == 24 && long[11] == "line 40" && Array(long[12...14]) == ["line 1", "it is sho", "line 2"] && long.last == "it is sho")
    }

    /// A line of several sentences is a paragraph, and each of them knows it.
    @Test func aSentenceKnowsItsLine() {
        let text = "Dear Sam,\n(We left. It rained.) \nBye", all = Passage.all(of: text)
        #expect(all.map { String(text[$0.words]) } == ["Dear Sam,", "(We left", "It rained", "Bye"] && all.map(\.isLine) == [true, false, false, true])
        #expect(all.map { String(text[$0.line]) } == ["Dear Sam,", "(We left. It rained", "(We left. It rained", "Bye"])
        // Of certain parts only what is all there, and it still knows that its line goes on.
        let part = text.range(of: "am,\n(We left. It ra")!
        let some = Passage.all(of: text, in: [part])
        #expect(some.map(\.words) == all.prefix(3).map(\.words) && some.map(\.line) == all.prefix(3).map(\.line) && some.map { String(text[$0.seen]) } == ["am,", "(We left", "It ra"])
        // Nobody has read anything of a sentence yet when the cut is right behind its bracket.
        #expect(Passage.all(of: text, in: [text.range(of: "am,\n(")!]).map(\.words) == [all[0].words])
        #expect(all.allSatisfy { $0.seen == $0.words } && Passage.all(of: text, in: [text.range(of: "Bye")!]) == [all[3]] && Passage.all(of: "").isEmpty)
    }

    @Test func aParagraphHasSeveralSentences() {
        let text = "Dear Sam,\nWe left. It rained. We slept.\nBye. See you"
        func paragraphs(_ part: String? = nil) -> [String] { Passage.paragraphs(of: Passage.all(of: text, in: part.map { [text.range(of: $0)!] })).map { String(text[$0.words]) + " | " + text[$0.seen] } }
        #expect(paragraphs() == ["We left. It rained. We slept | We left. It rained. We slept", "Bye. See you | Bye. See you"])
        #expect(paragraphs("rained. We") == ["We left. It rained. We slept | rained. We"] && paragraphs("It rained").isEmpty && paragraphs("slept.\nBye").isEmpty)
    }

    /// Lines and sentences go by how they begin, and by as much of it as tells them apart.
    @Test func whatIsLongGoesByItsBeginning() {
        func titles(_ text: String, least: Int = 4) -> [String] { Passage.titles(of: Passage.all(of: text).map(\.words), in: text, least: least) }
        #expect(titles("We went up the hill in the rain. It was cold!\nThe big, red bus came.") == ["We went up the\u{2026}", "It was cold", "The big, red bus\u{2026}"])
        #expect(titles("We went up the hill. We went up the road. we went, up!") == ["We went up the hill", "We went up the road", "we went, up"])
        #expect(titles("It rained. It rained all day long. It rained") == ["It rained", "It rained all day\u{2026}", "It rained"] && titles("One two three. Four", least: 1) == ["One\u{2026}", "Four"])
        #expect(Passage.start(of: "the line \"We went up the\u{2026}\"") == "the line \"We went up the" && Passage.start(of: "the line \"It was cold\"") == "the line \"It was cold")
    }

    /// Whoever deletes a sentence by hand takes the space with it, and with the last thing in a line the line is gone too.
    @Test(arguments: [("We left. It [really] rained.", "We left. It rained."), ("[We left]. It rained.", "It rained."), ("We left. [It rained].", "We left."), ("We left. [It rained]. We slept.", "We left. We slept."),
                      ("We left. \u{201C}[Hello there]!\u{201D} Then we slept.", "We left. Then we slept."), ("He said \"[Go]\" and left", "He said \"\" and left"), ("Dear Sam,\n[We left. It rained]. \nBye", "Dear Sam,\nBye"),
                      ("milk\n[eggs]\nham", "milk\nham"), ("[milk]\neggs", "eggs"), ("milk\neggs\n[ham]", "milk\neggs"), ("a\n[b\nc]\nd", "a\nd"), ("[milk]", ""), ("milk\n[eggs, ham],\nbread", "milk\nbread"),
                      ("- milk\n- [eggs]\n- ham", "- milk\n- ham"), ("1. milk\n2. [eggs]\n3. ham", "1. milk\n3. ham"), ("\t1\tmilk\n\t2\t[eggs]", "\t1\tmilk"), ("milk\n3 [eggs]\nham", "milk\n3\nham"),
                      ("eggs, [milk], bread", "eggs, bread"), ("[eggs], milk", "milk"), ("We need: [eggs], milk", "We need: milk"), ("eggs, [milk].", "eggs."), ("eggs, [milk]", "eggs"), ("eggs and [milk]", "eggs and"), ("[eggs] and milk", "and milk")] as [(String, String)])
    func whatGoesWithThem(_ text: String, _ expected: String) {
        let from = text.firstIndex(of: "[")!, to = text.firstIndex(of: "]")!, plain = String(text[..<from] + text[text.index(after: from)..<to] + text[text.index(after: to)...]), start = plain.index(plain.startIndex, offsetBy: text.distance(from: text.startIndex, to: from))
        let words = start..<plain.index(start, offsetBy: text.distance(from: from, to: to) - 1)
        #expect(plain.replacingCharacters(in: Passage.selection(for: words, in: plain, goes: true), with: "") == expected)
    }

    /// For a command like Bold it is just them, and all of a sentence that is one.
    @Test(arguments: [("rained", "rained"), ("It rained", "It rained."), ("Hello there", "\u{201C}Hello there!\u{201D}"), ("there", "there"), ("eggs", "eggs"), ("It rained Hello there", "It rained. \u{201C}Hello there!\u{201D}")])
    func whatIsSelectedForThem(_ words: String, _ expected: String) {
        let text = "We left. It rained. \u{201C}Hello there!\u{201D} We slept.\n- eggs\n- ham"
        #expect(String(text[Passage.selection(for: Passage.find(words, in: text)!, in: text, goes: false)]) == expected)
    }

    @Test(arguments: [("milk", "milk\n", true), ("milk", "- milk\n", true), ("eggs", "2. eggs\n", true), ("eggs", "ham and eggs", false), ("eggs", "eggs and ham", false), ("eggs", "", false), ("The end", "The end.", true)])
    func knowsWhatIsSelected(_ words: String, _ selected: String, _ isIt: Bool) { #expect(Passage.isSelected(words, in: selected) == isIt) }

    /// Everything in a text that somebody could point at.
    @Test func runsStayWithinALine() {
        func runs(_ text: String) -> [String] { Passage.runs(of: text, most: 3).map { String(text[$0.words]) } }
        #expect(runs("Dear Sofia,\nthe big, red bus.") == ["Dear", "Dear Sofia", "Sofia", "the", "the big", "the big, red", "big", "big, red", "big, red bus", "red", "red bus", "bus"])
        #expect(runs("so so so") == ["so", "so so", "so so so"] && runs(" \n - \n").isEmpty)
        let text = "milk\nrope and tent", some = [text.range(of: "ilk")!, text.range(of: "tent")!]
        #expect(Passage.runs(of: text, in: some).map { String(text[$0.words]) } == ["ilk", "tent"])
    }

    /// The model reads a text on one line, so that nothing in it looks like a line of the page.
    @Test func theTextIsShownOnOneLine() {
        #expect(Passage.shown("Dear Sam,\n\n  thanks for asking.\nNoor", cursor: 9) == "Dear Sam,[cursor] / thanks for asking. / Noor")
        #expect(Passage.shown("milk\n\neggs", cursor: 5) == "milk / [cursor] / eggs" && Passage.shown("milk\neggs", cursor: nil) == "milk / eggs" && Passage.shown("milk", cursor: 99) == "milk")
        #expect(Passage.shown("a \u{1F389} b", cursor: 4) == "a \u{1F389}[cursor] b")
    }

    /// "The sentence about the lamp"
    @Test func knowsWhichSentencesTheyMean() {
        let text = "The kitchen has a stone floor. We liked the kitchen.\nThe old lamp in the kitchen broke.\nAsk Theo about the lamps. The rent is fine. Bye"
        func about(_ said: String, most: Int = 3) -> [String] { Passage.about(said, in: text, most: most).map { String(text[$0.words]) + ($0.isLine ? " (a line)" : "") } }
        // What is only there once says more than what is there three times.
        #expect(about("delete the one about the kitchen floor").first == "The kitchen has a stone floor" && about("the kitchen with the lamp", most: 1) == ["The old lamp in the kitchen broke (a line)"])
        #expect(about("the sentence about the lamp") == ["The old lamp in the kitchen broke (a line)", "Ask Theo about the lamps"] && about("the lamp", most: 1).count == 1)
        for said in ["the sentence about the garden", "it is about the", "", "?"] { #expect(about(said).isEmpty, "\(said)") }
        let days = "Rain, wind.\nRain and wind.\nWind and rain.\nSnow."
        #expect(Passage.about("rain and wind or snow", in: days, most: 1).map { String(days[$0.words]) } == ["Snow"])
        let many = (1...30).map { "Day \($0) had rain." }.joined(separator: " ") + " Then snow."
        #expect(Passage.about("the day with rain", in: many).isEmpty && Passage.about("the day with snow", in: many).count == 1)
    }

    /// Not every text has spaces, and there can be none anywhere near the cursor.
    @Test func aTextWithoutSpacesIsShownToo() {
        let rain = String(repeating: "\u{4ECA}\u{65E5}\u{306F}\u{96E8}\u{304C}\u{964D}\u{308A}\u{307E}\u{3057}\u{305F}\u{3002}", count: 40), link = "The link: https://example.com/open?token=" + String(repeating: "aB3x", count: 120) + " and " + String(repeating: "more words ", count: 30)
        for (text, cursor) in [(rain + "\n" + rain, 200), (rain + rain, nil), (link, 250), (link, link.utf16.count), ("Notes " + String(repeating: "a", count: 700) + " end", 350)] {
            let shown = Passage.shown(text, cursor: cursor)
            #expect(shown.count > 200 && shown.count < 700 && shown.contains("[cursor]") == (cursor != nil), "\(shown.count)")
        }
    }

    /// All of this is worked out again after every heard word, also in a text without a single line break. Twice as long may take twice as long, and not four times.
    @Test func longParagraphsTakeNoTime() {
        let text = String(repeating: "J. K. Lee and A. B. Moss went home ", count: 600) + "in the rain.", cursor = text.utf16.count
        // On a busy Mac one try can take longer than that, but not all of them.
        let tries = (0..<5).lazy.map { _ in
            ContinuousClock().measure {
                for kind in ["word", "sentence", "paragraph"] { #expect(Passage.around(cursor, in: text, as: kind) != nil) }
                #expect(Speech.lines(in: "make the last sentence and the last sentence bold", of: text + " We slept.").map(\.name) == ["We slept", "We slept"])
                #expect(Passage.meant("home", in: text, said: "home", cursor: cursor, isLine: true) != nil && !Passage.known(in: text, cursor: cursor, said: "home in the rain").isEmpty)
            }
        }
        #expect(tries.contains { $0 < .seconds(4) })
    }

    /// A cursor between the two signs that end a line on Windows is at the end of that line.
    @Test func aCursorCanBeInTheMiddleOfALineBreak() {
        let text = "milk\r\neggs\r\nham"
        for (cursor, line) in [(4, "milk"), (5, "milk"), (6, "eggs"), (11, "eggs"), (12, "ham")] { for kind in ["word", "sentence", "paragraph"] { #expect(Passage.around(cursor, in: text, as: kind).map { String(text[$0]) } == line, "\(cursor)") } }
    }

    @Test func ofALongTextOnlySomeIsShown() {
        let text = "Minutes of May. " + (1...200).map { "Point \($0) took a while." }.joined(separator: " ") + "\nThe lamp is broken.\n" + (1...200).map { "Talk \($0) went on." }.joined(separator: " ") + "\nThat was all"
        let end = text.utf16.count, shown = Passage.shown(text, cursor: end)
        #expect(shown.hasPrefix("Minutes of May. Point 1 took") && shown.hasSuffix("That was all[cursor]") && shown.contains(" \u{2026} ") && shown.count < 400)
        // No word is cut in two, and what is around the cursor is there as well.
        let middle = text.utf16.distance(from: text.startIndex, to: text.range(of: "The lamp")!.lowerBound), parts = Passage.shown(text, cursor: middle).components(separatedBy: " \u{2026} ")
        #expect(parts.count == 3 && parts[1].contains("while. / [cursor]The lamp is broken. / Talk 1 went") && parts.allSatisfy { part in part.split(separator: " ").allSatisfy { text.contains($0) || $0.contains("[cursor]") || $0 == "/" } })
        // What they talk about is added when it hasn't been shown.
        func further(_ said: String) -> [String] { Passage.further(in: text, cursor: end, said: said).map { String(text[$0]) } }
        #expect(further("the lamp in there is broken") == ["The lamp is broken"])
        #expect(further("fix the lamp") == ["The lamp is broken"] && Passage.further(in: text, cursor: middle, said: "fix the lamp").isEmpty && Passage.further(in: "The lamp", cursor: nil, said: "the lamp").isEmpty)
        // Without full stops a sentence can be as long as the text, and only the part with those words says something.
        let endless = (1...400).map { "point \($0) took a while" }.joined(separator: " and ") + " and the green parrot sat on the lamp and " + (1...400).map { "talk \($0) went on" }.joined(separator: " and ")
        let found = Passage.further(in: endless, cursor: 0, said: "write bird after the green parrot").map { String(endless[$0]) }
        #expect(found.count == 1 && found[0].contains("while and the green parrot sat on the lamp and") && found[0].count <= 200)
        let known = Passage.known(in: text, cursor: end, said: "fix the lamp").map { String(text[$0]) }
        #expect(known.count == 3 && known[0].hasPrefix("Minutes of May") && known[1] == "The lamp is broken" && known[2].hasSuffix("That was all"))
    }
}
