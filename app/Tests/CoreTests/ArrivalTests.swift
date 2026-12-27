import Testing
@testable import Core

/// How much of what was typed is in the field afterwards.
@Suite struct ArrivalTests {
    @Test func aWholeTextArrived() {
        #expect(Arrival(of: "hello there", before: "", now: "hello there") == .all)
        #expect(Arrival(of: "hello there", before: "Dear Nora, Thanks", now: "Dear Nora, hello there Thanks") == .all)
        #expect(Arrival(of: "hello there", before: "old name", now: "hello there", replaces: true) == .all)
        // Typing what is there already changes nothing, and is fine when it takes the place of it.
        #expect(Arrival(of: "Budget", before: "Budget", now: "Budget", replaces: true) == .all)
        #expect(Arrival(of: "Friday", before: "On Friday", now: "On Friday", selected: "Friday") == .all && Arrival(of: "Friday", before: "On Friday", now: "On Friday") == .nothing)
        #expect(Arrival(of: "Friday", before: "On Friday", now: "On Friday", selected: "On Friday") == .nothing && Arrival(of: "!", before: "On Friday", now: "On Friday") == .nothing)
        // With a capital or a sign more it would look different.
        #expect(Arrival(of: "Friday", before: "On friday", now: "On friday", selected: "friday") == .nothing && Arrival(of: "Hello!", before: "Hello", now: "Hello", selected: "Hello") == .nothing)
        // Apps like to change quotes, dashes, spaces and the first letter.
        #expect(Arrival(of: "it's 555-1234 -- \"fine\"", before: "", now: "It\u{2019}s (555) 1234 \u{2014} \u{201C}fine\u{201D}") == .all)
        #expect(Arrival(of: "!!", before: "Hi", now: "Hi!!") == .all)
        // An address bar writes the rest by itself.
        #expect(Arrival(of: "youtu", before: "", now: "youtube.com/feed") == .all && Arrival(of: "youtu", before: "news.example.com", now: "youtube.com", replaces: true) == .all)
    }

    /// The same letters may have been there before, so only what is new counts.
    @Test func itIsNotFooledByWhatWasThere() {
        #expect(Arrival(of: "hello there", before: "hello there", now: "hello there") == .nothing)
        #expect(Arrival(of: "hello there", before: "hello there", now: "hello therehel") == .part)
        #expect(Arrival(of: "hello", before: "hello hello", now: "hello hello hello") == .all)
        #expect(Arrival(of: "an", before: "banana", now: "bananana") == .all)
        // Part of the old text was selected.
        #expect(Arrival(of: "Friday", before: "See you on Monday at noon", now: "See you on Friday at noon") == .all)
        #expect(Arrival(of: "Friday", before: "See you on Monday at noon", now: "See you on Fri at noon") == .part)
    }

    @Test func aCorrectedWordIsStillNearlyAll() {
        #expect(Arrival(of: "see you tomorow at noon", before: "", now: "See you tomorrow at noon") == .most)
        #expect(Arrival(of: "teh cat sat down", before: "Note: ", now: "Note: The cat sat down") == .most)
    }

    /// A field that only takes so many letters, like one for a name or a code. Return would make that the new name.
    @Test func aTextThatStopsTooEarlyIsNotNearlyAll() {
        for (typed, now) in [("abcd", "abc"), ("ball", "bal"), ("bananana", "banana"), ("Budget 2026", "Budget 202"), ("see you tomorow at noon", "See you tomorrow at no")] {
            #expect(Arrival(of: typed, before: "", now: now, replaces: true) == .part, "\(typed)")
        }
        // Some fields write it their own way, up to the end.
        #expect(Arrival(of: "2pm", before: "", now: "2:00 PM") == .most && Arrival(of: "3/14/2026", before: "", now: "03/14/2026") == .all)
    }

    @Test func partOfItIsNotEnough() {
        #expect(Arrival(of: "see you tomorrow at noon", before: "", now: "see you to") == .part)
        #expect(Arrival(of: "see you tomorrow at noon", before: "Dear Theo, ", now: "Dear Theo, see") == .part)
        #expect(Arrival(of: "a new name", before: "old name", now: "a n", replaces: true) == .part)
    }

    @Test func nothingArrived() {
        #expect(Arrival(of: "hello", before: "", now: "") == .nothing)
        #expect(Arrival(of: "hello", before: "Dear Nora", now: "Dear Nora") == .nothing)
        // What was selected is gone, but nothing took its place.
        #expect(Arrival(of: "hello", before: "old", now: "", replaces: true) == .nothing)
        #expect(Arrival(of: "hello", before: "Dear Nora", now: "Dear No") == .nothing)
        // An editor that draws its text itself only has the last letter in its hands.
        #expect(Arrival(of: "see you tomorrow at noon", before: "", now: "n") == .nothing)
    }
}

/// Chrome's Undo takes back what one press of a key brought, and that is 20 letters at most.
@Suite struct TypedTests {
    /// What the field holds after every Undo, and how often it is pressed for that.
    private func presses(_ before: String, _ after: String, in count: Int, _ steps: [String]) -> Int {
        let typed = Typed(before: before, after: after, presses: count)
        for (n, now) in steps.enumerated() where !typed.isLeft(in: now, after: n + 1) { return n + 1 }
        return steps.count + 1
    }

    @Test func allOfItGoesAndNothingElse() {
        #expect(presses("Hello. ", "Hello. Wednesday works for me and I can bring the big ladder", in: 3, ["Hello. Wednesday works for me and I can bring t", "Hello. Wednesday works for ", "Hello. ", "Hel"]) == 3)
        // In the middle of a text.
        #expect(presses("Dear Nora, Bye", "Dear Nora, I can bring the big ladder on Friday. Bye", in: 2, ["Dear Nora, I can bring the big Bye", "Dear Nora, Bye", ""]) == 2)
        // The words are the same as the ones around them.
        #expect(presses("the end", "the big ladder is at the end", in: 2, ["the big ladder is at tthe end".replacing("tthe", with: "the"), "the end", ""]) == 2)
        #expect(presses("aaaa", String(repeating: "a", count: 29), in: 2, [String(repeating: "a", count: 24), "aaaa", "a"]) == 2)
        // Most apps take back all of it at once.
        #expect(presses("", "Wednesday works for me and I can bring the big ladder", in: 3, ["", "Hello"]) == 1)
    }

    @Test func whatWasReplacedComesBack() {
        let old = "See you on Monday.", new = "See you on Tuesday, at the old lighthouse by the harbor."
        #expect(presses(old, new, in: 3, ["See you on Tuesday, at the old lighthouse.", old, "See you"]) == 2)
        // Some apps take the old words out first, as a step of its own.
        #expect(presses(old, new, in: 3, ["See you on Tuesday, at the old lighthouse.", "See you on Tuesday, at.", "See you on .", old, "See you"]) == 4)
    }

    @Test func aCorrectedWordIsPutBackFirst() {
        #expect(presses("", "See you tomorrow at the lighthouse", in: 2, ["See you tomorow at the lighthouse", "See you tomorow at t", "", "Hello"]) == 3)
    }

    @Test func whatIsTheirsStays() {
        let before = "Hello. ", after = "Hello. Wednesday works for me and I can"
        // Their own words went along with ours.
        #expect(presses(before, after, in: 2, ["", "x"]) == 1)
        #expect(presses(before, after, in: 2, ["Hello. Wednesday works for ", "Hel", ""]) == 2)
        // An editor leaves an empty line of its own behind, or another kind of space.
        #expect(presses("Hello.", "Hello. Wednesday works for me", in: 2, ["Hello. Wednesday works", "Hello.\n", "Hel"]) == 2)
        #expect(presses("Hello.\u{A0}", "Hello. Wednesday works for me", in: 2, ["Hello. Wednesday works", "Hello. ", "Hel"]) == 2)
        #expect(presses("\u{200B}", "Wednesday works for me", in: 2, ["Wednesday works for ", "\u{FEFF}", "Hel"]) == 2)
        // An empty page said that it holds a line break, and now it says nothing.
        #expect(presses("\n", "Wednesday works for me", in: 2, ["Wednesday works for ", "", "Hel"]) == 2)
        #expect(presses("Hello.\n\n", "Hello.\nWednesday works for me", in: 2, ["Hello.\nWednesday works for ", "Hello.\n", "Hel"]) == 2)
        // A line break of ours goes too.
        #expect(presses("Hello.", "Hello.\nSee you", in: 2, ["Hello.\n", "Hello.", "Hel"]) == 2)
    }

    /// An app that takes back and brings back in turn would never end.
    @Test func itEnds() { #expect(presses("", "Wednesday works for me", in: 2, Array(repeating: "Wednesday works for me", count: 20)) == 5) }
}
