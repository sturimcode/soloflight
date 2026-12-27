import Testing
@testable import Core

/// Which of these names the model means with an answer: the one it says, or the one that begins the most like it.
func meant(by answer: String, _ all: [(name: String, isBegun: Bool)]) -> Int? {
    all.firstIndex { !$0.isBegun && $0.name == answer } ?? all.indices.filter { all[$0].isBegun && answer.hasPrefix(Passage.start(of: all[$0].name)) }.max { all[$0].name.count < all[$1].name.count }
}

struct PlacingTests {
    private func place(_ name: String, in text: String, _ parts: [Range<String.Index>]? = nil, said: String = "", hasSelection: Bool = false) -> Place? {
        let all = Place.all(in: text, parts, said: said, hasSelection: hasSelection)
        return meant(by: name, all.map { ($0.name, $0.isBegun) }).map { all[$0].place }
    }

    /// Puts words into a text the way the hands do, at the place that the model gives a name to. A stroke is where the cursor is, and two are around what is selected.
    private func put(_ words: String, _ name: String = "at the cursor", in text: String, takesLines: Bool = true, said: String = "") -> String {
        let parts = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init), all = parts.joined()
        let start = parts[0].utf16.count, selected = start..<(parts.count > 2 ? start + parts[1].utf16.count : start)
        guard let place = place(name, in: all, said: said, hasSelection: !selected.isEmpty)?.settled(by: said, in: all, cursor: start) ?? (name == "at the cursor" ? .cursor : nil) else { return "no such place" }
        if place.isMissing(in: all) { return "missing" }
        let old = Array(all.utf16), fit = Fit(words, in: all, selected: selected, place: place, takesLines: takesLines), at = fit?.at ?? selected
        return String(decoding: old[..<at.lowerBound], as: UTF16.self) + (fit?.text ?? words) + String(decoding: old[at.upperBound...], as: UTF16.self)
    }

    @Test func wordsGoWhereTheCursorIs() {
        #expect(put("hello", in: "|") == "hello")
        #expect(put("in May", in: "Trip to Oslo|") == "Trip to Oslo in May")
        #expect(put(", by train", in: "Trip to Oslo|") == "Trip to Oslo, by train")
        #expect(put("(by train)", in: "Trip to Oslo|") == "Trip to Oslo (by train)")
        #expect(put("in May", in: "Trip to Oslo |") == "Trip to Oslo in May")
        #expect(put("Saturday", in: "|milk and eggs") == "Saturday milk and eggs")
        #expect(put("big", in: "a |tent") == "a big tent")
        #expect(put("known", in: "well-|") == "well-known")
        #expect(put("See you soon.", in: "Dear Sam,\n|\nBest,\nNoor") == "Dear Sam,\nSee you soon.\nBest,\nNoor")
        #expect(put("\u{1F389}", in: "We did it|") == "We did it \u{1F389}" && put("too", in: "Party \u{1F389}|") == "Party \u{1F389} too")
        #expect(put("by train", in: "Trip to Oslo, Bergen|") == "Trip to Oslo, Bergen by train")
        // In an empty text every place is the same.
        #expect(put("hello", "on a new line at the end of the text", in: "|") == "hello" && put("hello", "at the start of the text", in: "\n|\n") == "\nhello\n")
    }

    /// Whoever adds something to a list doesn't say how it is written there.
    @Test func aNewLineLooksLikeTheOthers() {
        let end = "on a new line at the end of the text"
        #expect(put("swimming goggles", end, in: "|Packing list\nPassport\n\n- Rain jacket\n2 maps") == "Packing list\nPassport\n\n- Rain jacket\n2 maps\nSwimming goggles")
        #expect(put("ham", "on a line below \"Milk\"", in: "|Milk\nEggs") == "Milk\nHam\nEggs" && put("ham", "on a line above \"Milk\"", in: "|Milk\nEggs") == "Ham\nMilk\nEggs")
        #expect(put("ham\niPad\nrye bread", end, in: "|Milk\nEggs") == "Milk\nEggs\nHam\niPad\nRye bread" && put("ham\nrye bread", end, in: "|Milk\neggs") == "Milk\neggs\nham\nrye bread")
        // One line doesn't say much, not everybody writes that way, and some words have their own.
        #expect(put("ham", end, in: "|Milk") == "Milk\nham" && put("ham", end, in: "|Milk\neggs") == "Milk\neggs\nham" && put("ham", end, in: "|1\n2") == "1\n2\nham")
        #expect(put("iPhone charger", end, in: "|Milk\nEggs") == "Milk\nEggs\niPhone charger" && put("ham", end, in: "|Milk\nEggs", takesLines: false) == "Milk\nEggs ham")
    }

    /// Behind a whole sentence means behind its full stop, and behind the first words of one doesn't.
    @Test func onlyAWholeSentenceTakesItsSignAlong() {
        #expect(put("We left.", "after \"It rained\"", in: "It rained. Bye|") == "It rained. We left. Bye" && put("again", "after \"It\"", in: "It rained. Bye|") == "It again rained. Bye")
    }

    /// A sign can belong to the word in front of it or to the one behind it.
    @Test(arguments: [("him", "Pay |$5 today", "Pay him $5 today"), ("Saturday", "|(by train)", "Saturday (by train)"), ("again", "She said \"hi\"|", "She said \"hi\" again"), ("hello", "She said \"|\"", "She said \"hello\""),
                      ("Noor", "\"|hi\"", "\"Noor hi\""), ("very", "\u{201C}|big\u{201D}", "\u{201C}very big\u{201D}"), ("20", "$|", "$20"), ("20", "|%", "20%"), ("done", "100%|", "100% done"), ("Noor", "Sam &|", "Sam & Noor"),
                      ("D", "R&|", "R&D"), ("by train", "Oslo -|", "Oslo - by train"), ("noir", "cafe\u{301}|", "cafe\u{301} noir"), ("e\u{301}te\u{301}", "un |bel", "un e\u{301}te\u{301} bel"), ("about", "example.com/|", "example.com/about"),
                      ("a", "f(|)", "f(a)"), ("Sam", "hi @|", "hi @Sam"), ("milk", "|\u{1F95B}", "milk \u{1F95B}"), ("well", "|-known", "well-known"), ("the dogs", "|' house", "the dogs' house"),
                      ("said", "Noor| 'hi'", "Noor said 'hi'"), ("said", "Noor |\"hi\"", "Noor said \"hi\"")] as [(String, String, String)])
    func signsStandWhereTheyBelong(_ words: String, _ text: String, _ then: String) { #expect(put(words, in: text) == then) }

    @Test func theyTakeThePlaceOfWhatIsSelected() {
        #expect(put("the green one", in: "Bring |the tent|, please") == "Bring the green one, please" && put("the green one", in: "Bring the |tent|, please") == "Bring the green one, please")
        // The line that was selected with its end is still a line.
        #expect(put("ham", in: "milk\n|eggs\n|bread") == "milk\nham\nbread" && put("ham", in: "milk | eggs |bread") == "milk  ham bread")
        // A sign alone never does, and neither does a new line.
        #expect(put(",", in: "milk |eggs| bread") == "milk eggs, bread" && put("ham", "on a new line", in: "milk\n|eggs|") == "milk\neggs\nham")
        // The sentence is still one.
        #expect(put("we got soaked", in: "We went up. |It rained all day.| Then we slept.") == "We went up. We got soaked. Then we slept.")
        #expect(put("Did it rain?", in: "We went up. |It rained all day.|") == "We went up. Did it rain?" && put("we slept", in: "|It rained.|\nBye") == "We slept.\nBye")
        // Whoever starts all over writes it the way they like.
        #expect(put("we slept", in: "|It rained.|") == "we slept" && put("milk\neggs", in: "|Line 1\nLine 2|") == "milk\neggs")
        #expect(put("iPhone case", in: "|Tent|\nRope") == "iPhone case\nRope" && put("invoices", in: "Bring the |Budget|") == "Bring the invoices" && put("ham", in: "|eggs|") == "ham")
        #expect(put("3 eggs", in: "|Two eggs|") == "3 eggs" && put("ham", in: "milk\n| |") == "milk\nham")
        // The end of a line that is selected stays, and so does the space that has to be there. A sign or a new line goes behind the words.
        #expect(put("ham", in: "milk\n|\n|eggs") == "milk\nham\neggs" && put("ham", in: "milk|\n|eggs") == "milk ham\neggs" && put("red", in: "big| |tent") == "big red tent" && put(",", in: "milk| |eggs") == "milk, eggs")
        #expect(put("ham", "on a new line", in: "milk\n|eggs\n|bread") == "milk\neggs\nham\nbread" && put(",", in: "milk\n|eggs\n|bread") == "milk\neggs,\nbread")
    }

    @Test func theyCanGoToTheEndOrTheTop() {
        // One more goes on a list below the others, in a letter it is the next sentence, and in a row of names it comes behind a comma.
        #expect(put("bread", "at the end of the text", in: "|milk\neggs\n\n") == "milk\neggs\nbread\n\n" && put("bread", "at the end of the text", in: "|milk|\neggs") == "milk\neggs\nbread")
        #expect(put("Then it got cold.", "at the end of the text", in: "Rain.|\nThe rain stopped.") == "Rain.\nThe rain stopped. Then it got cold.")
        #expect(put("bread", "at the end of the text", in: "milk, eggs|") == "milk, eggs, bread" && put("bread", "at the end of the text", in: "milk, eggs, |") == "milk, eggs, bread " && put("bread", "at the end of the text", in: "milk, eggs,|") == "milk, eggs, bread")
        #expect(put("!", "at the end of the text", in: "|milk\neggs") == "milk\neggs!" && put(", and thanks", "at the end of the text", in: "Dear Sam,\nthanks for asking.|") == "Dear Sam,\nthanks for asking., and thanks")
        #expect(put("Then it got cold.", "on a new line at the end of the text", in: "|The rain stopped.") == "The rain stopped.\nThen it got cold.")
        #expect(put("Saturday", "at the start of the text", in: "milk\neggs|") == "Saturday\nmilk\neggs" && put("Saturday", "at the start of the text", in: "\nmilk\neggs|") == "Saturday\nmilk\neggs")
        #expect(put("Saturday", "at the start of the text", in: "milk and eggs|") == "Saturday\nmilk and eggs")
        // Not every comma is one between names, and not every point ends a line.
        #expect(put("units", "at the end of the text", in: "We sold 1,500|") == "We sold 1,500 units" && put("with Pete", "at the end of the text", in: "On Monday, we met|") == "On Monday, we met with Pete")
        #expect(put("and Lee", "at the end of the text", in: "Priya, Mark|") == "Priya, Mark and Lee" && put("bread", "at the end of the text", in: "milk\neggs 3.50|") == "milk\neggs 3.50\nbread")
        #expect(put("bread", "at the end of the text", in: "Sam said:\n\"It rained.\"|") == "Sam said:\n\"It rained.\" bread")
    }

    @Test func aNewLineComesBelowTheCursor() {
        #expect(put("coffee", "on a new line", in: "mi|lk\neggs") == "milk\ncoffee\neggs" && put("coffee", "on a new line", in: "milk\n|\neggs") == "milk\ncoffee\neggs")
        // An app that has just opened a document has the cursor before the first word. Unless somebody left the first line empty, nobody means that.
        #expect(put("coffee", "on a new line", in: "|milk\neggs") == "milk\neggs\ncoffee" && put("coffee", "on a new line", in: "|\nmilk") == "coffee\nmilk")
    }

    @Test func theyCanStandNextToSomething() {
        #expect(put("butter", "after \"eggs\"", in: "|milk\neggs\nbread") == "milk\neggs\nbutter\nbread" && put("butter", "before \"milk\"", in: "milk\neggs|") == "butter\nmilk\neggs")
        #expect(put("butter", "on a line below \"eggs\"", in: "|milk\neggs\nbread") == "milk\neggs\nbutter\nbread" && put("butter", "on a line above \"eggs\"", in: "|milk\neggs") == "milk\nbutter\neggs")
        #expect(put("Water the plants", "on a line above \"Call the plumber\"", in: "Pay the gas\nCall the plumber|") == "Pay the gas\nWater the plants\nCall the plumber")
        // In a row of names it is one more of them, and in a sentence it is the next word.
        #expect(put("Joanne", "after \"Mark\"", in: "|Attendees: Priya, Mark\nAgenda: budget, hiring") == "Attendees: Priya, Mark, Joanne\nAgenda: budget, hiring")
        #expect(put("Joanne", "before \"Priya\"", in: "|Attendees: Priya, Mark\nAgenda") == "Attendees: Joanne, Priya, Mark\nAgenda")
        #expect(put("and the flowers", "after \"invitation\"", in: "|Dear Sam, thanks for the invitation. See you soon.") == "Dear Sam, thanks for the invitation and the flowers. See you soon.")
        #expect(put("many", "before \"thanks\"", in: "Dear Sam, thanks for the invitation.|") == "Dear Sam, many thanks for the invitation.")
        #expect(put("big", "before \"tent\"", in: "Packing\nBring the red tent|") == "Packing\nBring the red big tent")
        #expect(put("again", "after \"thanks\"", in: "|Dear Sam, thanks for the invitation") == "Dear Sam, thanks again for the invitation")
        // After a whole sentence means after the sign that ends it. And a title is a whole line, whatever it ends with.
        #expect(put("So kind!", "after \"Thanks for the invitation\"", in: "|Thanks for the invitation. I would love to come.") == "Thanks for the invitation. So kind! I would love to come.")
        #expect(put("bread", "after \"Shopping\"", in: "|Shopping:\nmilk") == "Shopping:\nbread\nmilk")
        // Other apps have other signs for a new line.
        #expect(put("butter", "on a line below \"milk\"", in: "milk\u{0B}eggs|").hasPrefix("milk\nbutter\u{0B}") && put("butter", "on a line below \"milk\"", in: "milk\r\neggs|") == "milk\nbutter\r\neggs")
        // The one closest to the cursor.
        #expect(put("ham", "after \"milk\"", in: "milk\neggs\nmilk|") == "milk\neggs\nmilk\nham" && put("ham", "after \"milk\"", in: "|milk\neggs\nmilk") == "milk\nham\neggs\nmilk")
    }

    /// When the same words are there several times, what they say or the line itself tells which are meant.
    @Test func itKnowsWhichOfSeveralTheyMean() {
        let list = "milk\neggs\nbread and milk|", twice = "milk\neggs\nmilk", one = "milk\neggs\nbread and milk"
        #expect(put("ham", "instead of \"milk\"", in: list, said: "change the first line to ham") == "ham\neggs\nbread and milk" && put("ham", "instead of \"milk\"", in: list, said: "change milk to ham") == "milk\neggs\nbread and ham")
        #expect(put("ham", "on a line below \"milk\"", in: list, said: "ham goes under milk") == "milk\nham\neggs\nbread and milk" && put("big", "at the start of the line \"milk\"", in: list) == "big milk\neggs\nbread and milk")
        #expect(put("ham", "after \"milk\"", in: "|" + twice, said: "ham after the last item") == "milk\neggs\nmilk\nham" && put("ham", "after \"milk\"", in: "|" + twice, said: "ham after the milk") == "milk\nham\neggs\nmilk")
        // The 5 in 1.5 isn't one, as long as there is a real one.
        #expect(put("6", "instead of \"5\"", in: "5 dogs\nIt costs $1.5 million|") == "6 dogs\nIt costs $1.5 million" && put("cats", "instead of \"dogs\"", in: "big dogs\nhot-dogs|") == "big cats\nhot-dogs")
        // With one of them there is nothing to find out.
        #expect(Place(.instead("eggs")).settled(by: "", in: one, cursor: 0).near == nil && Place(.end).settled(by: "", in: one, cursor: 0) == Place(.end) && Place(.instead("milk")).settled(by: "the last line", in: twice, cursor: 0).near == 10)
        #expect(Place(.instead("milk")).settled(by: "", in: twice, cursor: nil).near == 0 && Place(.instead("milk")).settled(by: "", in: twice, cursor: 99).near == 10)
    }

    @Test func theyCanGoToTheEndsOfALine() {
        #expect(put("with Pete", "at the end of the line \"Dear Sam, thanks for coming\"", in: "|Dear Sam, thanks for coming.") == "Dear Sam, thanks for coming with Pete.")
        #expect(put("See you soon.", "at the end of the line \"Dear Sam, thanks for coming\"", in: "|Dear Sam, thanks for coming.") == "Dear Sam, thanks for coming. See you soon.")
        #expect(put("!", "at the end of the line \"Attendees: Priya, Mark\"", in: "|Attendees: Priya, Mark\nAgenda") == "Attendees: Priya, Mark!\nAgenda")
        #expect(put("Lee", "at the end of the line \"Attendees: Priya, Mark\"", in: "|Attendees: Priya, Mark\nAgenda") == "Attendees: Priya, Mark, Lee\nAgenda")
        #expect(put("Main", "at the start of the line \"Agenda: budget, hiring\"", in: "|Attendees: Priya, Mark\nAgenda: budget, hiring") == "Attendees: Priya, Mark\nMain Agenda: budget, hiring")
        #expect(put("by train", "at the end of the line \"Trip to Oslo\"", in: "Trip to |Oslo\nHotel") == "Trip to Oslo by train\nHotel")
        // The mark in front of an item stays there, and the time isn't a heading.
        #expect(put("cold", "at the start of the line \"milk\"", in: "- milk\n- eggs|") == "- cold milk\n- eggs" && put("Sam", "at the start of the line \"10:30, 11:30\"", in: "10:30, 11:30|") == "Sam, 10:30, 11:30")
    }

    @Test func theyCanTakeThePlaceOfOthers() {
        let letter = "The meeting is on Tuesday at 3. Bring the budget.|"
        #expect(put("ham", "instead of \"eggs\"", in: "milk\neggs\nbread|") == "milk\nham\nbread" && put("Wednesday", "instead of \"Tuesday\"", in: letter) == "The meeting is on Wednesday at 3. Bring the budget.")
        // What stands next to it already isn't written twice, and a sentence ends with one sign and begins with a capital.
        #expect(put("the invoices", "instead of \"budget\"", in: letter) == "The meeting is on Tuesday at 3. Bring the invoices." && put("Wednesday at 3", "instead of \"Tuesday\"", in: letter) == "The meeting is on Wednesday at 3. Bring the budget.")
        #expect(put("bring nothing.", "instead of \"Bring the budget\"", in: letter) == "The meeting is on Tuesday at 3. Bring nothing." && put("budget", "instead of \"meeting\"", in: letter).hasPrefix("The budget is"))
        #expect(put("ham", "instead of \"milk\"", in: "milk\neggs\nmilk|") == "milk\neggs\nham" && put("milk", "instead of \"eggs\"", in: "milk eggs bread|") == "milk milk bread")
        // A capital is for what begins a sentence, and an address is written its own way.
        #expect(put("noon", "instead of \"Tuesday\"", in: "Ask Dr. Lee approx. Tuesday|") == "Ask Dr. Lee approx. noon" && put("milk", "instead of \"Eggs\"", in: "1. Eggs\n2. Ham|") == "1. Milk\n2. Ham")
        for new in ["noor@example.com", "example.com", "iPhone"] { #expect(put(new, "instead of \"Sam\"", in: "Sam\nRope|") == new + "\nRope") }
        // Quotation marks around a word aren't part of it.
        #expect(put("boat", "instead of \"tent\"", in: "Bring the 'tent' and the dogs' food|") == "Bring the 'boat' and the dogs' food" && put("cats", "instead of \"dogs\"", in: "Bring the 'tent' and the dogs' food|") == "Bring the 'tent' and the cats' food")
        // The line above is another one, even if it says the same.
        #expect(put("milk and eggs", "instead of \"bread\"", in: "milk\nbread|") == "milk\nmilk and eggs")
        // What they mean may not be there, or not any more.
        #expect(put("ham", "nowhere, because what they mean isn't there", in: "milk|") == "missing" && Place(.instead("eggs")).isMissing(in: "milk") && !Place(.after("eggs")).isMissing(in: "milk"))
        #expect(Fit("butter", in: "milk", selected: 4..<4, place: Place(.after("eggs")), takesLines: true)?.text == " butter")
        // What is selected has nothing to do with it, so it stays.
        #expect(Fit("butter", in: "milk bread", selected: 5..<10, place: Place(.after("eggs")), takesLines: true).map { "\($0.at)\($0.text)" } == "10..<10 butter")
        #expect(Place(.after("eggs")).isElsewhere(than: "milk") && !Place(.after("eggs")).isElsewhere(than: "milk and eggs") && !Place(.end).isElsewhere(than: "milk"))
    }

    /// The model has words of its own for where something goes, and they all count for the same place.
    @Test func aPlaceGoesByManyNames() {
        let list = "|Packing\n- tent\n- rope", letter = "|Dear Mrs. Okafor,\nThe boiler broke. Can you call?\nKind regards"
        for name in ["at the end of the text", "at the very end", "on a new line at the bottom of the text", "under \"rope\"", "on a new line after \"rope\""] { #expect(put("map", name, in: list) == "Packing\n- tent\n- rope\nmap", "\(name)") }
        for name in ["at the top", "at the very beginning of the text", "on a new line at the start", "above \"Packing\"", "on a line before \"packing\""] { #expect(put("Friday", name, in: list) == "Friday\nPacking\n- tent\n- rope", "\(name)") }
        for name in ["between \"tent\" and \"rope\"", "below \"tent\"", "on a line under \"tent\""] { #expect(put("map", name, in: list) == "Packing\n- tent\nmap\n- rope", "\(name)") }
        // Of several lines that say the same, it is the one in front of the other.
        #expect(put("Swim", "between \"Lunch\" and \"Hike\"", in: "|Lunch\nMuseum\nLunch\nHike") == "Lunch\nMuseum\nLunch\nSwim\nHike")
        // What it quotes can have the signs behind it, or no capital, because it stands in the middle of its own sentence.
        for name in ["after \"The boiler broke\"", "after \"the boiler broke.\"", "before \"can you call\""] { #expect(put("It is cold.", name, in: letter) == "Dear Mrs. Okafor,\nThe boiler broke. It is cold. Can you call?\nKind regards", "\(name)") }
        for name in ["under \"Dear Mrs. Okafor,\"", "on a new line above \"the boiler broke\"", "on a new line below \"Dear Mrs. Okafor\""] { #expect(put("It is cold.", name, in: letter) == "Dear Mrs. Okafor,\nIt is cold.\nThe boiler broke. Can you call?\nKind regards", "\(name)") }
        for name in ["on a new line after \"Can you call?\"", "above \"Kind regards\""] { #expect(put("Thanks", name, in: letter) == "Dear Mrs. Okafor,\nThe boiler broke. Can you call?\nThanks\nKind regards", "\(name)") }
        // A quotation mark at its end would be the end of the quote.
        #expect(!Place.all(in: "He said \"hi\" twice").contains { $0.name.contains("hi\"\"") })
    }

    /// The point in "Mrs." is part of the word, and goes with it.
    @Test func aShortWordGoesWithItsPoint() {
        for name in ["instead of \"Mrs\"", "instead of \"Mrs.\""] { #expect(put("Grace", name, in: "Dear Mrs. Okafor|") == "Dear Grace Okafor") }
        #expect(put("Dr.", "instead of \"Mrs\"", in: "Dear Mrs. Okafor|") == "Dear Dr. Okafor" && put("John", in: "Ask |J|. Smith.") == "Ask John Smith.")
        // Not the number of a line, the end of a sentence, or a part of an address.
        #expect(put("3", "instead of \"2\"", in: "2. Eggs|") == "3. Eggs" && put("snow", "instead of \"rain\"", in: "We had rain. It was cold.|") == "We had snow. It was cold." && put("ship", "instead of \"example\"", in: "See example.com for more|") == "See ship.com for more")
    }

    /// Taking something away that they never spoke of is a guess, and then they get asked.
    @Test func itKnowsWhatTheyPointedAt() {
        func isGuess(_ said: String, _ old: String, writing new: String = "ham", in text: String = "Shopping\nthe milk\nbake the bread|\n3 eggs", selected: String? = nil) -> Bool {
            let parts = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init), start = parts[0].utf16.count
            var screen = Screen(version: 1, controls: [Control(id: 1, kind: .field, name: "Note", value: "").with { $0.isText = true }], focus: 1)
            (screen.text, screen.selected, screen.cursor) = (parts.joined(), selected, parts.count > 1 ? start..<(start + (selected ?? "").utf16.count) : nil)
            return Place(.instead(old)).isGuess(from: said, writing: new, in: screen.controls[0], on: screen)
        }
        // Words like "the" name nothing, and what stands at the cursor is only meant when they say so.
        #expect(isGuess("change the butter to ham", "the milk") && isGuess("where it says butter, write ham", "Shopping") && isGuess("ham instead", "milk") && isGuess("change butter to ham", "bake the bread"))
        // They said it, or some of it, or nearly.
        #expect(!isGuess("change the milk to ham", "milk") && !isGuess("no bread, cake", "bake the bread") && !isGuess("for the baking put cake", "bake the bread") && !isGuess("4, not 3", "3") && isGuess("4, not 6", "3"))
        // They counted to it, it is like the new words, or it is where they are.
        #expect(!isGuess("the title should be ham", "Shopping") && !isGuess("make the second line ham", "milk") && !isGuess("chocolate milk please", "the milk"))
        #expect(!isGuess("change this to ham", "bake the bread") && isGuess("change this to ham", "milk") && isGuess("change this to ham", "bake the bread", in: "milk\nbake the bread"))
        #expect(!isGuess("this line should be ham", "bake the bread") && isGuess("this line should be ham", "eggs"))
        // They selected it themselves.
        #expect(!isGuess("make that Bergen", "Oslo", writing: "Bergen", in: "Trip to |Oslo", selected: "Oslo") && isGuess("make that Bergen", "Trip", writing: "Bergen", in: "Trip to |Oslo", selected: "Oslo"))
        // Of two that say the same it is the one at the cursor.
        #expect(!isGuess("make it ham", "eggs", in: "eggs\nmilk\neggs|") && isGuess("make it ham", "eggs", in: "eggs\nmilk|\neggs"))
        // Small words, and words that only begin alike, say nothing.
        #expect(isGuess("change the butter to ham", "Theatre tickets", in: "Theatre tickets|") && isGuess("change butter to ham and cheese", "Call Anna and pay", writing: "ham and cheese", in: "Call Anna and pay\n|") && isGuess("add ham", "address", in: "address\n|") && isGuess("change butter to ham and cheese", "Andy", writing: "ham and cheese", in: "Andy\n|"))
        #expect(!isGuess("no egg, ham", "3 eggs") && !isGuess("change is to was", "is", writing: "was", in: "it is late\n|"))
        // In the second line, but not butter.
        #expect(isGuess("in the second line change butter to ham", "milk", in: "Shopping\nmilk and eggs|") && !isGuess("the second line should be ham", "milk and eggs", in: "Shopping\nmilk and eggs|"))
        #expect(isGuess("where it says butter, write ham", "bake the bread") && isGuess("in this note change butter to ham", "bake the bread") && !isGuess("make it ham", "bake the bread"))
        // Nothing goes away anywhere else.
        let note = Control(id: 1, kind: .field, name: "Note", value: "milk\neggs").with { $0.isText = true }
        #expect(!Place(.after("milk")).isGuess(from: "ham", writing: "ham", in: note, on: Screen(version: 1)) && !Place.cursor.isGuess(from: "ham", writing: "ham", in: note, on: Screen(version: 1)))
        // In a field without the keyboard there is no cursor to point with.
        var other = Screen(version: 1, controls: [note, Control(id: 2, kind: .field, name: "Subject", value: "eggs and ham")], focus: 2)
        other.text = "eggs and ham"
        for said in ["change butter to ham", "make it ham"] { #expect(Place(.instead("eggs")).isGuess(from: said, writing: "ham", in: note, on: other)) }
        for (selected, cursor) in [("eggs", 0..<4), (nil, 7..<7)] {
            var here = other
            (here.selected, here.cursor) = (selected, cursor)
            #expect(Place(.instead("eggs")).isGuess(from: "make it ham", writing: "ham", in: note, on: here))
        }
        #expect(!Place(.instead("eggs")).isGuess(from: "change the eggs to ham", writing: "ham", in: note, on: other) && !Place(.instead("eggs")).isGuess(from: "the last line should say ham", writing: "ham", in: note, on: other))
    }

    @Test func aLineBreakBecomesASpaceWhereItCouldSend() {
        #expect(put("bread", "at the end of the text", in: "|milk\neggs", takesLines: false) == "milk\neggs bread" && put("Saturday", "at the start of the text", in: "milk\neggs|", takesLines: false) == "Saturday milk\neggs")
        #expect(put("coffee", "on a new line", in: "milk |", takesLines: false) == "milk coffee")
    }

    /// What stands behind the words, so that the next ones go on right after them.
    @Test func itKnowsWhereTheWordsEnd() {
        let fit = Fit("Saturday", in: "milk", selected: 4..<4, place: Place(.start), takesLines: true)
        #expect(fit?.at == 0..<0 && fit?.text == "Saturday\n" && fit?.rest == 1)
        #expect(Fit("ham", in: "milk", selected: 4..<4, place: Place(.instead("milk")), takesLines: true) == Fit("ham", in: "milk", selected: 0..<4, place: .cursor, takesLines: true))
    }

    @Test func everyPlaceHasAName() {
        let text = "Dear Sam,\nthanks for coming. See you", all = Place.all(in: text).map(\.name)
        for name in ["instead of \"thanks for coming\"", "after \"Sam\"", "before \"See\"", "on a line below \"Dear Sam\"", "at the end of the line \"thanks for coming. See\u{2026}\"", "instead of \"See you\""] { #expect(all.contains(name), "\(name)") }
        // Two that begin with the same words have a name each.
        let twins = ["Anna", "Mark"].map { "Please send the report to \($0) by Friday at noon" }, both = Place.all(in: twins.joined(separator: "\n"))
        #expect(twins.allSatisfy { twin in both.contains { $0.place == Place(.instead(twin)) } && both.contains { $0.place == Place(.after(twin), isLine: true) } } && Set(both.map(\.name)).count == both.count)
        #expect(Set(all).count == all.count && !all.contains { $0.contains("Sam, thanks") || $0.contains("\n") } && !all.contains("instead of what is selected"))
        // The model reads single spaces, whatever there is between the words.
        let table = Place.all(in: "Milk\t3\u{A0}bottles  today\nIt\train\u{A0}ed. We left").map(\.name)
        #expect(table.contains("instead of \"Milk 3 bottles today\"") && table.contains("after \"It rain ed\"") && !table.contains { name in ["\t", "\u{A0}", "  "].contains { name.contains($0) } })
        #expect(Place.all(in: "milk", hasSelection: true).first?.name == "instead of what is selected")
        // What it is says how much of it they mean. What they call a line can be a sentence, and one sentence can be a paragraph.
        for (name, spot) in [("instead of the line \"Dear Sam,\"", Place(.instead("Dear Sam,"))), ("instead of the sentence \"Dear Sam\"", Place(.instead("Dear Sam,"))), ("instead of the paragraph with \"Dear Sam\"", Place(.instead("Dear Sam,"))),
                             ("instead of the line \"See you\"", Place(.instead("See you"))), ("instead of the sentence \"See you\"", Place(.instead("See you"))), ("after the sentence \"thanks for coming.\"", Place(.after("thanks for coming"))),
                             ("instead of the line \"thanks for coming\"", Place(.instead("thanks for coming"))), ("instead of the line \"thanks for coming. See you\"", Place(.instead("thanks for coming. See you"))),
                             ("instead of the paragraph with \"See you\"", Place(.instead("thanks for coming. See you"))), ("on a line below the paragraph with \"thanks for coming\"", Place(.after("thanks for coming"), isLine: true))] {
            #expect(place(name, in: text) == spot, "\(name)")
        }
        // Only what is in the parts that have been read, but all of a sentence or a paragraph that goes on.
        let some = text.range(of: "for coming. See")!
        #expect(place("instead of the paragraph with \"See\"", in: text, [some]) == Place(.instead("thanks for coming. See you")) && place("instead of the sentence \"for coming\"", in: text, [some]) == Place(.instead("thanks for coming")))
        #expect(!Place.all(in: text, [some]).contains { $0.name.contains("thanks") || $0.name.contains("you\"") })
        // What they talk about in a long one comes after what was read before, but not in the order of the text. It is all in one paragraph here.
        let rest = (1...80).map { "Day \($0) was fine." }.joined(separator: " "), page = rest + " The old lamp broke. " + rest + " The lamp and the table are new. " + rest, said = "delete the sentence about the lamp and the table"
        let known = Passage.known(in: page, cursor: 0, said: said)
        #expect(known.count == 4 && zip(known, known.dropFirst()).allSatisfy { $0.upperBound < $1.lowerBound } && known.map { page[$0] }[1...2].elementsEqual(["The old lamp broke", "The lamp and the table are new"]))
        #expect(place("instead of the sentence \"The old lamp broke\"", in: page, known, said: said) == Place(.instead("The old lamp broke")))
        // A long one can be quoted from its beginning, wherever that stops, and a few words of it are only those.
        let long = "We went up the hill in the rain and then we slept. It was cold."
        for name in ["\"We went up the hill in the rain and then we slept\"", "\"We went up the hill in the rain and then we slept.\"", "the sentence \"We went up the hill\"", "the line \"We went up the hill in the rain and then we slept.\""] {
            #expect(place("instead of " + name, in: long) == Place(.instead("We went up the hill in the rain and then we slept")), "\(name)")
        }
        #expect(place("instead of the paragraph with \"We went up the hill\"", in: long) == Place(.instead("We went up the hill in the rain and then we slept. It was cold")) && place("after \"up the hill\"", in: long) == Place(.after("up the hill")))
        #expect(place("instead of \"It was cold.\"", in: long) == Place(.instead("It was cold")))
        #expect(place("instead of \"We went up the hill in the rain and\u{2026}\"", in: String(long.dropLast(13))) == Place(.instead("We went up the hill in the rain and then we slept")))
    }

    /// On a card there isn't much room, and still every word on it can be said.
    @Test func placesFitOnAButton() {
        let long = "We leave from the station at eight on Saturday, whatever the weather is like"
        for (place, short) in [(Place(isLine: true), "on a new line"), (Place(.end, isLine: true), "on a new line at the end"), (Place(.start), "at the start"), (Place(.after("stove")), "after \"stove\""), (Place(.after(long), isLine: true), "below \"We leave from the\u{2026}\""),
                               (Place(.before("tent"), isLine: true), "above \"tent\""), (Place(.instead(long)), "instead of \"We leave from\u{2026}\""), (Place(.endOf("two torches")), "at the end of \"two torches\""), (Place(.instead(String(repeating: "a", count: 40))), "instead of \"aaaaaaaaaaaaaaaa\u{2026}\"")] {
            #expect(place.short == short && short.count <= 31 && Set(Speech.plain(short)).isSubset(of: Speech.plain(place.called)) || place.spot.quote?.hasPrefix("aaa") == true && place.short == short, "\(place.short)")
        }
        // The last word is only left out when the cut goes right through it.
        #expect(Page.opening("one two three", 8) == "one two\u{2026}" && Page.opening("one two three", 9) == "one two\u{2026}" && Page.opening("one two three", 12) == "one two\u{2026}" && Page.opening("one  two\nthree", 13) == "one two three")
        #expect(Option("instead of what is selected", .type("ham"), sure: 1, place: .cursor).called == "instead of what is selected" && Option("x", .type("ham"), sure: 1, place: Place(.end)).called == "at the end of the text")
    }

    /// "The whole paragraph about the rain" is a paragraph, whatever the model calls it.
    @Test func whatTheyCallItCounts() {
        let text = "Dear Sam,\nWe left. It rained all day long. We slept.\nBye", all = "We left. It rained all day long. We slept", one = "It rained all day long"
        for name in ["\"It rained all day long\"", "the line \"It rained\"", "the sentence \"It rained\"", "the paragraph with \"It rained\""].map({ $0.replacing("rained\"", with: "rained all day long\"") }) {
            #expect(place("instead of " + name, in: text, said: "the paragraph about the rain") == Place(.instead(all)) && place("instead of " + name, in: text, said: "that sentence about the rain") == Place(.instead(one)), "\(name)")
        }
        // A line begins with its first sentence, and that is the one when they say sentence.
        for name in ["\"We left. It rained all day long. We slept.\"", "the line \"We left. It rained all day long. We slept.\""] {
            #expect(place("instead of " + name, in: text, said: "that sentence about leaving") == Place(.instead("We left")) && place("instead of " + name, in: text, said: "that line") == Place(.instead(all)), "\(name)")
        }
        #expect(place("instead of \"It rained all day\"", in: text, said: "the paragraph about the rain") == Place(.instead("It rained all day")))
        #expect(place("after \"It rained all day long\"", in: text, said: "after that paragraph") == Place(.after(one), isLine: true) && place("after the sentence \"It rained all day long\"", in: text, said: "after that sentence") == Place(.after(one)))
        #expect(place("on a line below the paragraph with \"It rained all day long\"", in: text, said: "after that sentence") == Place(.after(one), isLine: true))
    }

    @Test(arguments: [("throw out the paragraph with the peppermints", "paragraph"), ("Those two sentences can go", "sentence"), ("start a new paragraph after the bit about the lake", nil), ("add a sentence to the last paragraph", "paragraph"),
                      ("make the first sentence of this paragraph bold", nil), ("delete the line about the rain", nil), ("paragraph three can go", "paragraph"), ("", nil)])
    func howMuchTheySayItIs(_ said: String, _ expected: String?) { #expect(Speech.extent(in: said) == expected) }

    /// What it has written, and where, so that the model knows what is dealt with.
    @Test func itSaysWhereItWrote() {
        func did(_ place: Place, _ action: Action = .type("ham")) -> String {
            var step = Step(id: 1, action: action, control: Control(id: 1, kind: .field, name: "Body", value: ""), name: "Body")
            step.place = place
            return Lesson.did(step)
        }
        #expect(did(.cursor) == "wrote \"ham\"" && did(Place(.end, isLine: true)) == "wrote \"ham\" on a new line at the end of the text" && did(Place(.instead("eggs"))) == "wrote \"ham\" instead of \"eggs\"")
        #expect(did(Place(isLine: true)) == "wrote \"ham\" on a new line" && did(Place(.after("eggs"), isLine: true)) == "wrote \"ham\" on a line below \"eggs\"" && did(Place(.start), .set(1, "ham")) == "wrote \"ham\" in \"Body\" at the start of the text")
    }

    @Test(arguments: [("hello there", "hello there", false), ("type hello there please", "hello there", false), ("can you write hello there", "Hello there", false), ("um, okay, hello there", "hello there", false),
                      ("add hello there", "hello there", true), ("hello there at the top", "hello there", true), ("and hello there", "hello there", true), ("say hello, no, goodbye", "goodbye", true)])
    func onlyWhatIsSaidAroundThemNamesAPlace(_ said: String, _ words: String, _ isMore: Bool) { #expect(Speech.saysMore(said, than: words) == isMore) }

    @Test(arguments: [("start a new line with kind regards", true), ("write kind regards on a line by itself", true), ("below that write kind regards", true), ("above it write done", true), ("on its own line, done", true),
                      ("write done on the line after", true), ("the next paragraph is wrong", true), ("write above all, thanks", false), ("draw a line", false), ("a line of its own for thanks", true)])
    func knowsWhenTheyWantALineForIt(_ said: String, _ wants: Bool) { #expect(Speech.wantsLine(said) == wants) }

    @Test func linesHaveNumbers() {
        let list = "Groceries\n\nmilk\neggs", letter = "Dear Sam,\nThanks for asking. I would love to come."
        func lines(_ said: String, _ text: String) -> [String] { Speech.lines(in: said, of: text).map { "\($0.words): \($0.name)" } }
        #expect(lines("delete the second line", list) == ["the second line: milk"] && lines("second line should be ham", list) == ["the second line: milk"])
        #expect(lines("make the title bold and the last item red", list) == ["the title: Groceries", "the last item: eggs"])
        // Counted from the end, it isn't the last one, and not the second one either.
        for rank in ["second to last line", "second last line", "2nd to last line", "second line from the bottom", "second line from the end"] { #expect(lines("delete the \(rank)", list + "\nham") == ["the \(rank): eggs"]) }
        #expect(lines("the third to last paragraph and the last one", list) == ["the third to last paragraph: Groceries"] && lines("delete the fifth to last line and the 0th line", list).isEmpty)
        #expect(lines("copy the second sentence", letter) == ["the second sentence: Thanks for asking"] && lines("delete the last sentence", "Buy it today. It costs 3.50") == ["the last sentence: It costs 3.50"])
        // A new one, one that isn't there, the only one, and one of something else.
        for said in ["add a second line", "delete the ninth line", "last step, bake it", "delete the first line of the poem", "it needs a title"] { #expect(lines(said, list).isEmpty, "\(said)") }
        #expect(lines("delete the first line", "milk").isEmpty && lines("delete the first line of the list", list) == ["the first line: Groceries"])
    }

    /// "This line" is where the cursor is.
    @Test(arguments: [("Groceries\nmi|lk\neggs", "at the end of this line, too", "this line: milk"), ("Groceries\n|milk\neggs", "delete the current line", "the current line: milk"),
                      ("Groceries\nmilk|\neggs", "make this paragraph bold", "this paragraph: milk"), ("We left. It rained.| We came back.", "delete this sentence", "this sentence: It rained"),
                      ("We left. It rained. |We came back.", "delete this sentence", "this sentence: We came back"), ("We left.\n|It rained.", "delete this sentence", "this sentence: It rained"),
                      ("it was |very cold", "delete this word", "this word: very"), ("it was ve|ry cold", "delete this word", "this word: very"), ("it was very, |", "delete this word", "this word: very"),
                      ("|it was", "delete this word", "this word: it")] as [(String, String, String)])
    func knowsWhereTheCursorIs(_ text: String, _ said: String, _ found: String) {
        let parts = text.split(separator: "|", omittingEmptySubsequences: false).map(String.init), all = parts.joined()
        #expect(Speech.lines(in: said, of: all, at: parts[0].utf16.count).map { "\($0.words): \($0.name)" } == [found])
        #expect(Speech.lines(in: said, of: all).isEmpty)
    }

    @Test(arguments: [("change this to", "ham", true), ("make it ham", "ham", true), ("make that ham please", "ham", true), ("it should say ham", "ham", true), ("this word is wrong, ham", "ham", true), ("put ham here", "ham", true), ("no, that", "", true),
                      ("where it says butter write ham", "ham", false), ("in this note write ham", "ham", false), ("put ham in it", "ham", false), ("change butter to ham", "ham", false), ("make it say ham", "", false)])
    func knowsWhetherTheyMeanTheCursor(_ said: String, _ words: String, _ points: Bool) { #expect(Speech.pointsHere(said, writing: words) == points) }

    @Test func anEmptyLineIsNoLine() {
        #expect(Speech.lines(in: "delete this line", of: "milk\n\neggs", at: 5).isEmpty && Speech.lines(in: "delete this line", of: "", at: 0).isEmpty)
        #expect(Speech.lines(in: "delete this line", of: "milk", at: 99).map(\.name) == ["milk"])
    }
}
