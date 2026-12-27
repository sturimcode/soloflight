/// Changes of mind: "open the second, no, the third one", "archive this, no wait".
///
/// The words that take something back are a small, closed group, so plain code finds them. The model gets the sentence the way it was meant in the end.
extension Speech {
    /// What somebody wants by now, and what they have taken back. Without any words they want nothing any more.
    public struct Wish: Equatable, Sendable {
        public var words: String, withdrawn = ""
        /// How often they changed their mind, and how many words they have said since the last time.
        public var changes = 0, since = 0
        /// Whether it is certain what they want now: nothing more, the same with another word in it, or something that begins the way requests do. "No, that's
        /// fine" may well be meant for somebody else.
        public var isCertain = false
        /// It is about the request before this one.
        public var corrects = false
    }

    /// `wrote` is what has been written for it so far.
    public static func wish(in said: String, wrote: [String] = []) -> Wish {
        let words = said.split(separator: " ").map(String.init)
        if let wish = corrected(words, wrote: wrote) { return wish }
        guard let change = change(in: Sentence(words)) else { return Wish(words: said) }
        // They may have changed their mind before that, too.
        return mended(wish(in: words[..<change.taken].joined(separator: " "), wrote: wrote), by: Array(words[change.next...]), after: change.cues, said: words[change.taken...], wrote: wrote)
    }

    /// The same for the first words after a request was done. "No, the other one" is still about that. Nil when they begin in another way.
    static func wish(in said: String, after last: String, wrote: [String] = []) -> Wish? {
        let isEnded = last.last.map { ".,;:!?".contains($0) } ?? true, both = last + (isEnded ? " " : ". ") + said
        if var wish = corrected(both.split(separator: " ").map(String.init), wrote: wrote, from: last.split(separator: " ").count) {
            wish.corrects = true
            return wish
        }
        let own = wish(in: said, wrote: wrote), words = own.words.split(separator: " ").map(String.init), sentence = Sentence(words), (end, cues) = sentence.retreat(from: 0)
        let new = end < sentence.all.count ? Array(words[sentence.all[end].from...]) : []
        // "Sorry, open the list" is just polite, and "sorry, the list" isn't.
        guard cues.contains(where: \.isNo) || !cues.isEmpty && isFragment(new) else { return nil }
        var wish = mended(Wish(words: last), by: new, after: cues, said: words[...], wrote: wrote)
        (wish.changes, wish.corrects) = (wish.changes + own.changes, true)
        return wish
    }

    /// What is left of a sentence once they have taken something back. `said` is everything from there on, and `new` is what they want instead.
    private static func mended(_ first: Wish, by new: [String], after cues: [Cue], said: ArraySlice<String>, wrote: [String]) -> Wish {
        let old = first.words.split(separator: " ").map(String.init), withdrawn = first.words.isEmpty ? first.withdrawn : first.words, isPart = isFragment(new)
        let isFresh = cues.contains { $0.kind == .fresh || ["start", "let", "instead"].contains($0.words.first) }
        func wish(_ words: [String], _ withdrawn: String, isCertain: Bool = true) -> Wish {
            Wish(words: words.joined(separator: " "), withdrawn: withdrawn, changes: first.changes + 1, since: new.count, isCertain: isCertain)
        }
        // After "forget it" only a part can still belong to what they had begun to say. An "and" at the end was the beginning of something that never came.
        let whole = Array(old.reversed().drop { joints.contains(plain($0).joined()) }.reversed()), text = written(wrote, in: whole), about = isAboutIt(new)
        if new.isEmpty, let text, canStay(said.joined(separator: " "), after: Array(whole[..<text.lowerBound] + whole[text.upperBound...])) { return wish(old + said, first.withdrawn, isCertain: false) }
        // "Stop" and "hold on" only say that nothing more should happen.
        if new.isEmpty { return wish([], withdrawn, isCertain: !cues.allSatisfy(\.isPause)) }
        // "No, delete that", right after something was written: it is gone again, and nothing else was meant.
        if text != nil, about, new.count == 2, ["delete", "remove", "erase"].contains(plain(new[0]).joined()) { return wish([], withdrawn) }
        if isPart || !isFresh {
            // After a full stop everything begins with a capital, so "No. Butter." is no name.
            let isStart = said.dropLast(new.count).last?.last.map(".!?".contains) ?? false
            var better: [String]?
            if let text {
                let words = Array(whole[text]), rest = Array(whole[text.upperBound...]), first = plain(new[0]).joined(), isPlace = links.contains(first) && rest.contains { plain($0).joined() == first }
                // Mostly it is about the words themselves, and sometimes about where they went: "in the title, no, in the notes".
                let isOldStart = begins(text.lowerBound, in: whole)
                if !isPlace { better = (matched(new, in: words, from: 0, isStart: isStart, isOldStart: isOldStart) ?? exchanged(new, in: words, isText: true, isOldStart: isOldStart)).map { $0.isEmpty ? [] : put($0, at: text, in: whole) } }
                else if !words.contains(where: { plain($0).joined() == first }) { better = exchanged(new, in: rest).map { $0.isEmpty ? [] : whole[..<text.upperBound] + $0 } }
            } else { better = matched(new, in: whole, isStart: isStart) ?? exchanged(new, in: whole) }
            // Whoever says the same again must have meant something else by it.
            if let better, !better.isEmpty, better.map({ plain($0).joined() }) != whole.map({ plain($0).joined() }) { return wish(better, first.withdrawn) }
        }
        // "The live one" says which one, but not what to do, "print it" is about what they have just taken back, and "make that ten" about something in it. So the model has to see all of it.
        // Only after another "make" it is that one, said again.
        let isAboutWords = about && (text != nil || plain(new[0]) == ["make"] && !old.contains { plain($0) == ["make"] })
        if isPart || isAboutWords, !isFresh { return wish(old + said, first.withdrawn, isCertain: false) }
        // "See you tomorrow" after "see you soon" is about these words, too, although "see" could also begin a request. "Type hello Maya" is all of it once more.
        if let text, !isFresh, !["type", "write", "enter", "say", "put", "add"].contains(plain(new[0]).joined()), !whole[..<text.lowerBound].contains(where: { plain($0) == plain(new[0]) }), new.count == 1 || !Set(whole[text].flatMap(plain)).subtracting(determiners).subtracting(links).isDisjoint(with: new.flatMap(plain)) { return wish(old + said, first.withdrawn, isCertain: false) }
        return wish(new, withdrawn, isCertain: new.flatMap(plain).first { !polite.contains($0) }.map { orders.contains($0) || writing.contains($0) || others.contains($0) } ?? false)
    }

    /// "No, don't send it yet" and "no, keep it like that", right after something was written: that can stay. Unless it is what they had asked for: "change oak to pine", and then "no, don't change it".
    static func canStay(_ said: String, after request: String, wrote text: String) -> Bool {
        let all = request.split(separator: " ").map(String.init), place = written([text], in: all)
        return canStay(said, after: place.map { Array(all[..<$0.lowerBound] + all[$0.upperBound...]) } ?? all)
    }

    private static func canStay(_ said: String, after request: [String]) -> Bool {
        let all = plain(said), asked = Set(request.flatMap(plain))
        let own = writing.union(["do", "put", "add", "use", "make"]).union(asked.isDisjoint(with: changing) ? asked : asked.union(changing))
        func isRefused(_ i: Int) -> Bool { i > 0 && (["dont", "never"].contains(all[i - 1]) || i > 1 && all[i - 1] == "not" && all[i - 2] == "do") }
        // "No, don't send it, undo that" says both.
        guard !all.indices.contains(where: { all[$0] == "mind" || undoing.contains(all[$0]) && !isRefused($0) }) else { return false }
        return all.indices.contains { i in
            guard ["keep", "leave"].contains(all[i]) else { return isRefused(i) && orders.contains(all[i]) && !own.contains(all[i]) }
            let rest = all[(i + 1)...].dropFirst()
            return !isRefused(i) && i + 1 < all.count && ["it", "that", "this", "them", "those", "these"].contains(all[i + 1]) && (rest.isEmpty || asItIs.contains { rest.starts(with: $0) })
        }
    }
    /// Other words for what "change oak to pine" asks for.
    private static let changing: Set = ["change", "replace", "swap", "turn", "set", "fix", "correct", "update", "edit", "rename"]
    private static let undoing: Set = ["undo", "back", "forget", "nevermind", "cancel", "scratch", "scrap", "strike", "disregard", "ignore", "drop", "skip", "delete", "remove", "clear"]
    /// How "keep it" can go on when it means what is there now. "Leave it out" and "leave it as it was" mean the opposite.
    private static let asItIs = [["like", "that"], ["like", "this"], ["as", "it", "is"], ["as", "they", "are"], ["the", "way", "it", "is"], ["the", "way", "they", "are"], ["in"], ["there"], ["for", "now"], ["please"], ["its"], ["thats"]]

    /// Whether these words only go on from those. "7:30" doesn't go on from "7", it is another word. But it is the same as "7 30", when that was heard before.
    static func goesOn(_ said: String, from old: String) -> Bool {
        let before = plain(old)
        guard plain(said).starts(with: before) else { return false }
        var count = 0
        for word in said.split(separator: " ") where count < before.count { count += plain(String(word)).count }
        return count == before.count
    }

    /// Other verbs that requests begin with, mostly when somebody has changed their mind: "no, keep it light".
    private static let others: Set = ["keep", "stay", "stick", "try", "give", "get", "read", "call", "listen", "watch"]
    /// What may come before the verb of a request.
    private static let polite: Set = ["and", "then", "please", "just", "to", "you", "now", "lets", "i", "id", "ill", "im", "like", "want", "need", "said", "mean", "meant", "can", "could", "would", "will", "instead", "actually"]

    /// What is left of an answer after its no: "no, wait, play Northbound" leaves "play Northbound", and "no, thanks" leaves nothing. What they don't want
    /// done is no request either: "don't delete it" leaves nothing, and "don't send it, open drafts" only what comes after that.
    static func afterCorrection(_ words: [Word]) -> [Word] {
        let sentence = Sentence(words.map(\.text)), end = sentence.retreat(from: 0, isAnswer: true).end
        let rest = words[(end < sentence.all.count ? sentence.all[end].from : words.count)...]
        return rest.allSatisfy { asksNothing($0.text) } ? [] : Array(rest)
    }

    static func afterCorrection(_ said: String) -> String { afterCorrection(said.split(separator: " ").map { Word(String($0), 0, 0) }).map(\.text).joined(separator: " ") }

    /// These turn down the whole card. Outside an answer, "none" can be a name or part of a text.
    private static let declined = phrases("""
        none, neither, (none|neither|not either) of (these|those|them|the above|the two), not (these|those|them|either), something else
        """)

    static func declinesChoices(_ words: [String]) -> Bool {
        let start = words.drop { noes.contains($0) || filler.contains($0) || isHum($0) }
        guard let word = start.first else { return false }
        return declined[word]?.contains { start.starts(with: $0) } == true
    }

    /// What these words end, if they do nothing else. "Stop" and "hold on" only say that nothing more should happen. "No, wait!" and "oh, forget it" are
    /// also about what was just done.
    static func retreats(_ text: String) -> Ending? {
        let sentence = Sentence(text.split(separator: " ").map(String.init)), (end, cues) = sentence.retreat(from: 0)
        guard end == sentence.all.count, cues.contains(where: \.isNo) else { return nil }
        return cues.allSatisfy(\.isPause) ? .request : .step
    }

    /// "Hold on" and "one second", but not "stop": nothing is to end, it should only wait for them.
    static func asksToWait(_ text: String) -> Bool { retreats(text) == .request && !plain(text).contains("stop") }

    private static let pauses: Set = ["wait", "stop", "hold", "hang", "on", "up", "off", "a", "one", "sec", "second", "minute", "moment", "it", "that", "this", "please", "actually", "sorry"]

    /// Where the last thing that was written stands in the sentence.
    private static func written(_ wrote: [String], in old: [String]) -> Range<Int>? {
        let all = old.map { plain($0).joined() }
        return wrote.reduce(nil) { found, text in
            let words = text.split(separator: " ").map { plain(String($0)).joined() }
            guard !words.isEmpty, let start = all.indices.last(where: { all[$0...].starts(with: words) }) else { return found }
            return start..<(start + words.count)
        }
    }

    /// "Print it", "make that bold", and "delete that", but not "delete that line".
    private static func isAboutIt(_ words: [String]) -> Bool {
        let all = words.map { plain($0).joined() }
        guard all.count > 1, orders.contains(all[0]) || writing.contains(all[0]) || others.contains(all[0]) else { return false }
        return ["it", "them"].contains(all[1]) || ["that", "this", "these", "those"].contains(all[1]) && (all.count == 2 || all[0] == "make" || links.contains(all[2]))
    }

    // MARK: "Make that"

    /// What they meant from the start, when they end with "actually, make that Thursday" or "make that two pairs". With `start`, those have to be the words from there on.
    /// Nil when it isn't certain what they mean by it, as with "make it bigger" and "make that bold".
    private static func corrected(_ words: [String], wrote: [String], from start: Int? = nil) -> Wish? {
        let sentence = Sentence(words), all = sentence.all, said = sentence.plains
        guard let make = said.indices.last(where: { $0 > 0 && $0 + 2 < said.count && said[$0] == "make" && ["that", "this", "it", "those", "these", "them"].contains(said[$0 + 1]) }) else { return nil }
        let no = (max(1, make - 8)..<make).first { let (end, cues) = sentence.retreat(from: $0); return end == make && !cues.isEmpty }, place = sentence.humming(before: no ?? make)
        // "Turn it up, make it forty" can just be the next thing they want.
        guard place > 0, no != nil || !["this", "it", "them"].contains(said[make + 1]) && sentence.mark(after: place - 1) != nil, start.map({ all[place].from == $0 }) ?? true else { return nil }
        guard let end = said.lastIndex(where: { !filler.contains($0) && $0 != "instead" }), end > make + 1 else { return nil }
        // They may have changed their mind before that, too.
        let first = wish(in: words[..<all[place].from].joined(separator: " "), wrote: wrote), old = first.words.split(separator: " ").map(String.init)
        var value = Array(words[all[make + 2].from...all[end].from])
        value[value.count - 1] = String(value[value.count - 1].reversed().drop { ".,;:!?".contains($0) }.reversed())
        guard let better = remade(old, with: value, wrote: wrote) else { return nil }
        return Wish(words: better.joined(separator: " "), withdrawn: first.withdrawn, changes: first.changes + 1, since: words.count - all[make].from, isCertain: true)
    }

    /// The sentence with that in it. Nil when it isn't certain what it takes the place of.
    private static func remade(_ old: [String], with value: [String], wrote: [String]) -> [String]? {
        let all = old.map { plain($0).joined() }, many = plain(value[0]).joined(), place = written(wrote, in: old)
        // That is about how it looks, also right after "Big plans".
        guard !["bigger", "larger", "smaller"].contains(many) else { return nil }
        // What was just written is still in the sentence. "Make that Helvetica" isn't about somebody called Nora.
        let text = place.map { old[$0].dropLast() + [unmarked(old[$0.upperBound - 1])] } ?? old, isStart = place.map { begins($0.lowerBound, in: old) } ?? true
        if let better = matched(value, in: text, from: 0, isOldStart: isStart, hasNames: false), !better.isEmpty {
            return better.map { plain($0).joined() } == text.map { plain($0).joined() } ? nil : place.map { put(better, at: $0, in: old) } ?? better
        }
        // How many there should be is about what was just written, or about what is going to be when they say it all in one go.
        guard let place = place ?? toWrite(in: old), case let thing = Array(old[place].dropLast()) + [unmarked(old[place.upperBound - 1])], !isName(thing[0]) else { return nil }
        return counted(thing, by: value).map { put($0, at: place, in: old) }
    }

    /// The thing that they want to have written: "swimming goggles" in "open the list and add swimming goggles because I always forget those".
    private static func toWrite(in words: [String]) -> Range<Int>? {
        let all = words.map { plain($0).joined() }
        // "Jot down sunscreen", but not "a note called groceries".
        func isDown(_ i: Int) -> Bool { i + 1 < all.count && all[i + 1] == "down" }
        guard let verb = all.indices.last(where: { (noting.contains(all[$0]) || ["note", "jot"].contains(all[$0]) && isDown($0)) && ($0 == 0 || !determiners.contains(all[$0 - 1])) }),
              case let start = verb + (isDown(verb) ? 2 : 1), start < all.count else { return nil }
        // "A beach towel" is all of it, but "the towels" are there already.
        var end = ["a", "an"].contains(all[start]) ? start + 1 : start
        while end < all.count, !joining.contains(all[end]) || all[end] == "of" && end > start {
            end += 1
            if mark(after: words[end - 1]) != nil { break }
        }
        return ["a", "an"].contains(all[start]) && end == start + 1 || end == start ? nil : start..<end
    }

    /// What somebody says to have a thing written on a list.
    private static let noting: Set = ["add", "write", "type", "enter", "put"]

    private static func isNumber(_ word: String) -> Bool { kind(of: word) == number }

    private static let irregular = ["child": "children", "person": "people", "man": "men", "woman": "women", "foot": "feet", "tooth": "teeth", "mouse": "mice", "knife": "knives", "wife": "wives", "shelf": "shelves",
                                    "scarf": "scarves", "loaf": "loaves", "leaf": "leaves", "half": "halves"]

    /// "Boxes" and "berries" are several of what is one "box" and one "berry".
    private static func single(_ word: String) -> String {
        if let one = irregular.first(where: { $0.value == word }) { return one.key }
        if word.hasSuffix("ies"), word.count > 4 { return word.dropLast(3) + "y" }
        return String(word.dropLast(["sses", "xes", "ches", "shes"].contains(where: word.hasSuffix) ? 2 : word.hasSuffix("s") && !word.hasSuffix("ss") ? 1 : 0))
    }

    /// "Swimming goggles", and then "two pairs": two pairs of swimming goggles. Nil when this isn't only about how many there are, or when nobody can tell whether there can be
    /// two of it: "buy stamps", "lunch at noon", "Shopping list".
    private static func counted(_ thing: [String], by value: [String]) -> [String]? {
        let things = thing.map { plain($0).joined() }, many = value.map { plain($0).joined() }, isOne = ["a", "an", "one", "1"].contains(things[0]), hasNumber = isOne || isNumber(things[0])
        guard isNumber(many[0]) || ["a", "an"].contains(many[0]) && many.count > 1, many.count < 3, things.count < 6, isOne || !joining.contains(things[0]), !wishes.contains(things[0]),
              !things.dropFirst().contains(where: { joining.contains($0) && $0 != "of" || $0.contains(where: \.isNumber) || isNumber($0) }) else { return nil }
        let rest = Array(thing.dropFirst(hasNumber || things[0] == "some" ? 1 : 0)), names = things.suffix(rest.count).map(single), isMeasured = names.count > 2 && names[1] == "of" && measures.contains(names[0]) && names[0] != "couple"
        // "Ten eggs" instead of "a dozen eggs" aren't ten dozen.
        guard let last = names.last, isMeasured || !names.contains("of"), !hasNumber || !["dozen", "couple", "few", "hundred", "thousand"].contains(names[0]) else { return nil }
        if many.count == 2 {
            // "A pack of gum" and "make that three packs", or "a beach towel" and "make that two towels".
            if isMeasured { return measures.contains(single(many[1])) ? value + Array(rest.dropFirst()) : nil }
            if last == single(many[1]) { return [value[0]] + Array(rest.dropLast()) + [value[1]] }
            guard !hasNumber else { return nil }
            return many[1] == "dozen" ? last != things.last ? value + rest : nil : measures.contains(single(many[1])) ? value + ["of"] + rest : nil
        }
        // "Make that 24" after "Shopping list" is about the size of the letters.
        guard isOne else { return hasNumber || last == things.last || ["1", "one"].contains(many[0]) ? nil : value + rest }
        guard !["1", "one"].contains(many[0]) else { return value + rest }
        // "A towel" becomes "two towels".
        let at = isMeasured ? 0 : rest.count - 1, name = names[at]
        guard name == things[at + 1], irregular[name] != nil || !["f", "fe", "man", "child", "foot", "tooth", "person", "mouse"].contains(where: name.hasSuffix) else { return nil }
        let first = String(rest[at].prefix(1)), isBerry = name.last == "y" && !"aeiou".contains(name.dropLast().last ?? "a"), end = ["s", "x", "ch", "sh"].contains(where: name.hasSuffix) ? "es" : "s"
        var several = rest
        several[at] = irregular[name].map { first + String($0.dropFirst()) } ?? (isBerry ? String(rest[at].dropLast()) + "ies" : rest[at] + end)
        return value + several
    }

    /// What doesn't belong to the name of a thing.
    private static let joining = clauses.union(links).union(determiners).union(["and", "or", "then", "because", "but", "so", "half", "quarter", "am", "pm"]).subtracting(["can"])

    /// What things come in, or are counted by.
    private static let measures: Set = ["pair", "couple", "set", "box", "bag", "bottle", "pack", "packet", "package", "can", "cup", "glass", "jar", "roll", "tube", "carton", "case", "crate", "bowl", "bar", "bunch", "stick",
                                        "slice", "piece", "loaf", "loave", "sheet", "copy", "kilo", "kilogram", "gram", "pound", "ounce", "liter", "litre", "gallon", "pint", "quart", "teaspoon", "tablespoon", "spoon"]

    /// What a thing can be so many of without being several: "a 27 inch screen".
    private static let units: Set = ["volt", "watt", "amp", "inch", "foot", "mile", "meter", "metre", "centimeter", "millimeter", "star", "person", "page", "ring"]
    /// The same, where another number mostly means more or less of it: "a 5 minute timer".
    private static let amounts: Set = ["second", "minute", "hour", "day", "week", "month", "year", "percent", "dollar", "euro", "degree"]

    // MARK: Mending

    /// What stands in the sentence now in place of what was written for it: "dinner at eight" after "dinner at seven, no, eight". Nil when something else has changed, too.
    static func rewritten(_ words: String, from old: String, to new: String) -> String? {
        func split(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }
        let first = split(old).map { plain($0).joined() }, then = split(new), plains = then.map { plain($0).joined() }, gone = split(words).map { plain($0).joined() }
        // When it is there twice, nobody can tell which of them was meant.
        guard !gone.isEmpty, first != plains, case let starts = first.indices.filter({ first[$0...].starts(with: gone) }), starts.count == 1 else { return nil }
        let start = starts[0], rest = first[(start + gone.count)...], end = then.count - rest.count
        guard end > start, plains[..<start] == first[..<start], plains[end...] == rest else { return nil }
        // More words at the end can also be about the place: "eight, in the title". That needs somebody who thinks about it.
        guard end - start <= gone.count || plains[end - 1] == gone.last else { return nil }
        let better = then[start..<end].joined(separator: " "), marks = ".,;:!?"
        return words.last.map(marks.contains) ?? false ? better : String(better.reversed().drop(while: marks.contains).reversed())
    }

    /// The sentence with other words in that place. What follows was the end of it, and now it goes on there.
    private static func put(_ new: [String], at place: Range<Int>, in old: [String]) -> [String] {
        let rest = Array(old[place.upperBound...])
        func open(_ words: [String]) -> [String] { words.dropLast() + words.suffix(1).map { String($0.reversed().drop { ",.;:".contains($0) }.reversed()) } }
        return old[..<place.lowerBound] + (rest.isEmpty ? new : open(new) + open(rest))
    }

    /// The mark after a word, where a part of the sentence ends. The period of "Dr." and "p.m." doesn't end anything.
    private static func mark(after word: String) -> Character? {
        guard let mark = word.last, ".,;:!?".contains(mark) else { return nil }
        return mark == "." && ((["mr", "mrs", "ms", "dr", "prof"].contains(plain(word).joined()) || word.lowercased() == "st.") || word.dropLast().contains(".")) ? nil : mark
    }

    /// Whether a sentence begins there, so that its capital doesn't tell that it is a name.
    private static func begins(_ i: Int, in words: [String]) -> Bool { i == 0 || mark(after: words[i - 1]).map(".!?".contains) ?? false }

    private static func unmarked(_ word: String) -> String { mark(after: word) == nil ? word : String(word.trimmingSuffix { ".,;:!?".contains($0) }) }

    /// A word of a sentence, or several that only mean something together: "two hundred and fifty", "Priya Nair".
    private struct Part {
        var place: Range<Int>, word: String, kind: Int?
        /// "The blue one": it stands for whatever has been said there.
        var standsIn = false
    }

    /// `isStart` means that nobody can tell from its capital whether the first word is a name.
    private static func parts(of words: [String], isStart: Bool = true) -> [Part] {
        let all = words.map { plain($0).joined() }
        func ends(_ i: Int) -> Bool { mark(after: words[i]) != nil }
        func begins(_ i: Int) -> Bool { i == 0 ? isStart : Self.begins(i, in: words) }
        var parts: [Part] = [], i = 0
        while i < words.count {
            var part = Part(place: i..<(i + 1), word: all[i], kind: kind(of: all[i])), end = i + 1
            let isMany = ["hundred", "thousand"].contains, before = i > 0 ? all[i - 1] : "", after = end < all.count && !ends(i) ? all[end] : ""
            if ["one", "ones"].contains(all[i]), !isMany(after), all[max(0, i - 2)..<i].contains(where: determiners.contains) {
                (part.kind, part.standsIn) = (nil, true)
            } else if ["this", "next", "last"].contains(all[i]), kind(of: after).map([day, daytime, span].contains) ?? false {
                // "Next Friday" can become "this Friday".
                part.kind = which
            } else if ["may", "march"].contains(all[i]), begins(i) || words[i].first?.isLowercase ?? true, !links.contains(before), !isNumber(before), !isNumber(after) {
                // "We may go", and "march to the lake".
                part.kind = nil
            } else if ["first", "last"].contains(all[i]), before == "at" {
                part.kind = nil
            } else if part.kind == number || before != "half" && ["a", "one"].contains(all[i]) && isMany(after) {
                while end < all.count, !ends(end - 1) {
                    if all[end...].starts(with: ["and", "a", "half"]) || all[end...].starts(with: ["and", "a", "quarter"]) { end += 3; break }
                    let isAnd = all[end] == "and" && isMany(all[end - 1]) && end + 1 < all.count && !ends(end), next = isAnd ? end + 1 : end
                    // "5 2027" are two numbers, a day and a year. "Twenty five" is one, and so is "1 1/2".
                    guard isNumber(all[next]), isAnd || all[next].first?.isNumber == false || words[next].contains("/") else { break }
                    end = next + 1
                }
                part.kind = number
            } else if part.kind == nil, isName(words[i]), !begins(i), i > 0 || !wishes.union(saying).union(["thank", "thanks", "meet"]).contains(all[i]) {
                // Nobody is called "TV" or "PDF".
                let isShort = words[i].count > 1 && !words[i].contains(where: \.isLowercase)
                while !isShort, end < all.count, !ends(end - 1), isName(words[end]), kind(of: all[end]) == nil { end += 1 }
                part.kind = isShort ? letters : name
            }
            (part.place, part.word) = (i..<end, all[i..<end].joined(separator: " "))
            parts.append(part)
            i = end
        }
        return parts
    }

    /// Only the last part of a sentence is corrected: "open the letter and close the list, no, the note" is about the list. This is where it begins.
    private static func clause(of parts: [Part], in old: [String]) -> Int {
        parts.indices.last { i in
            guard i > 0, case let isAnd = ["and", "then"].contains(parts[i - 1].word), isAnd || mark(after: old[parts[i].place.lowerBound - 1]) != nil else { return false }
            // "Nora and Theo" belong together.
            return parts[i].kind == nil || i < 2 && isAnd || parts[i].kind != parts[isAnd ? i - 2 : i - 1].kind
        } ?? 0
    }

    /// The sentence with the new words in place of those that are like them, one by one and in the same order, and everything else as it was: "the second page of the letter, no, the third",
    /// "I will be 10 minutes late, no, 15 minutes", "two tickets for Friday, no, three for Sunday". Nil when there is nothing like them, and empty when it could be meant in several ways.
    /// Whoever has seen their words written can correct any of them, and then `start` is where those begin.
    private static func matched(_ new: [String], in old: [String], from start: Int? = nil, isStart: Bool = false, isOldStart: Bool = true, hasNames: Bool = true) -> [String]? {
        let wanted = parts(of: new, isStart: isStart), all = parts(of: old, isStart: isOldStart)
        guard !wanted.isEmpty else { return nil }
        func word(_ i: Int) -> String { all.indices.contains(i) ? all[i].word : "" }
        func isLike(_ new: Part, _ i: Int) -> Bool {
            let old = all[i], halves: Set = ["am", "pm"]
            /// What stands with the digits, like the "k" of "10k".
            func unit(_ word: String) -> String? { word.contains(where: \.isNumber) ? word.filter { !$0.isNumber } : nil }
            if new.word == old.word || halves.isSuperset(of: [new.word, old.word]) || isSame(new, old) { return true }
            // In "the Berlin photos" the name is only a part of what something is called.
            if let kind = new.kind ?? old.kind { return new.kind == old.kind && (kind != name || hasNames && (!determiners.contains(word(i - 1)) || wanted.count > 1)) }
            guard let a = unit(new.word), let b = unit(old.word) else { return false }
            return a == b || halves.isSuperset(of: [a, b])
        }
        /// "Melon" and "melons".
        func isSame(_ new: Part, _ old: Part) -> Bool {
            [new, old].allSatisfy { $0.kind == nil || $0.kind == span || $0.kind == daytime } && min(new.word.count, old.word.count) > 2 && single(new.word) == single(old.word)
        }
        /// The word there, when it goes on naming what stands before it.
        func thing(_ at: Int) -> String? {
            at < all.count && mark(after: old[all[at].place.lowerBound - 1]) == nil && !joining.contains(all[at].word) && !after.contains(all[at].word) && ![day, month].contains(all[at].kind) ? all[at].word : nil
        }
        /// Where all of them could stand from there on, right after each other or `apart`.
        func places(from start: Int, apart: Bool) -> [[Int]] {
            var found: [[Int]] = [], looks = 0
            func look(from i: Int, _ chosen: [Int]) {
                guard chosen.count < wanted.count else { return found.append(chosen) }
                // "At two" isn't about the three friends in "at noon with three friends".
                let one = wanted[chosen.count], isNext = !chosen.isEmpty && (!apart || one.standsIn || links.contains(wanted[chosen.count - 1].word))
                for at in i..<max(i, min(all.count, isNext ? i + 1 : all.count)) where looks < 2000 {
                    looks += 1
                    let isThing = one.standsIn && !chosen.isEmpty && all[at].kind == nil && !joining.contains(all[at].word)
                    let isBeforeSame = !apart && chosen.count + 1 < wanted.count && at + 1 < all.count && isSame(wanted[chosen.count + 1], all[at + 1])
                    // "Two melons" after "a melon", but not after "a melon salad" or "half a melon". With other words in between, those are somewhere else.
                    let isCounted = one.kind == number && isOne(all[at].word) && all[at].kind != number && isBeforeSame && (thing(at + 2) == nil || all[at + 1].word == "dozen") && word(at - 1) != "half"
                    let isUncounted = ["a", "an"].contains(one.word) && all[at].kind == number && isBeforeSame
                    if isThing || isCounted || isUncounted || isLike(one, at) && (!apart || one.word == all[at].word || one.kind != nil) { look(from: at + 1, chosen + [at]) }
                }
            }
            look(from: start, [])
            return looks < 2000 ? found : []
        }
        /// "One towel" doesn't become "two towel", "a quarter past seven" can become a quarter past eight or eight, and "nine volt batteries" aren't nine of them.
        func fits(_ new: Part, at i: Int, after isLastSaid: Bool, before said: Part?) -> Bool {
            guard new.kind == number, all[i].kind == number, new.word != all[i].word else { return true }
            let before = word(i - 1), isOne = { ["1", "one"].contains($0) }
            if !isLastSaid, before == "past" || before == "to" && i > 1 && (all[i - 2].word == "quarter" || all[i - 2].kind == number) { return false }
            guard let next = thing(i + 1), !old[all[i].place.lowerBound].contains(where: signs.contains) else { return true }
            // They have said what there should be so many of. "Those two bold" and "that one bold" isn't about how many.
            if let said { return said.word != next || said.kind != nil || isOne(new.word) == isOne(all[i].word) }
            let isFirst = thing(i + 2) != nil
            if amounts.contains(next), isFirst { return true }
            let isInName = ["a", "an"].contains(before) || kind(of: next) == 1 || isFirst && !isOne(all[i].word) && units.union(measures).contains(next)
            return !isInName && isOne(new.word) == isOne(all[i].word)
        }
        /// What takes the place of that one, and which words go. Nil when nobody can tell whether they mean it.
        func change(_ n: Int, at i: Int, _ places: [Int]) -> (gone: Range<Int>, words: [String])? {
            let one = wanted[n], isAfterSaid = n > 0 && places[n - 1] == i - 1
            var words = Array(new[one.place]), gone = all[i].place
            guard fits(one, at: i, after: isAfterSaid, before: n + 1 < places.count && places[n + 1] == i + 1 ? wanted[n + 1] : nil) else { return nil }
            let first = old[gone.lowerBound], end = old[gone.upperBound - 1], last = unmarked(end), owner = ["'s", "\u{2019}s"].first(where: last.hasSuffix)
            switch all[i].kind {
            case number where one.kind == number:
                // Not one digit of "4 5 2 1", not the two in "a week or two", and not the minutes of "7:30".
                func digits(_ word: String) -> String? { Written.number(word.split(separator: " ").map(String.init)) }
                func value(_ word: String) -> Double { digits(word).flatMap(Double.init) ?? 0 }
                func marks(_ words: ArraySlice<String>) -> String {
                    let said = words.map { plain($0).joined() }, isClock = said.count > 1 && (1...12).contains(value(said[0])) && (10...59).contains(value(said.dropFirst().joined(separator: " ")))
                    return isClock ? ":" : words.prefix(1).flatMap { unmarked($0).filter { "/:-".contains($0) } }.map(String.init).joined()
                }
                let (a, b) = (marks(words[...]), marks(old[gone]))
                func isAlone(_ at: Int) -> Bool { !all.indices.contains(at) || all[at].kind != number || places.contains(at) || mark(after: old[all[max(at, i)].place.lowerBound - 1]) != nil }
                guard isAlone(i - 1), isAlone(i + 1), word(i - 1) != "or", a == b || a.isEmpty && b == ":" && value(one.word) < 13 || b.isEmpty && a == ":" && value(all[i].word) < 25 else { return nil }
                // "$20" becomes "$25", and nobody says so again.
                let sign = first.prefix { signs.contains($0) }, unit = String(last.reversed().prefix { signs.contains($0) })
                if !sign.isEmpty || !unit.isEmpty, !words.joined().contains(where: signs.contains) {
                    let bare = unmarked(words[words.count - 1]), end = words[words.count - 1].dropFirst(bare.count)
                    guard let digits = bare.first?.isNumber == true ? bare : digits(one.word) else { return nil }
                    words = [sign + digits + unit + end]
                }
            case day where one.kind == day && relative.contains(one.word) && !relative.contains(all[i].word):
                // "On Friday" becomes "tomorrow".
                guard word(i - 1) != "every", one.word != "tonight" || i + 1 == all.count || all[i + 1].kind != daytime else { return nil }
                while gone.lowerBound > 0, ["on", "this", "next", "last"].contains(plain(old[gone.lowerBound - 1]).joined()) { gone = (gone.lowerBound - 1)..<gone.upperBound }
            case name where one.kind == name:
                let isOwner = ["'s", "\u{2019}s"].contains(where: unmarked(words[words.count - 1]).hasSuffix), owners: Set = ["my", "your", "his", "her", "their", "our"]
                /// "To the team", "for my dad", but not "for the book".
                func isSomebody(_ at: Int) -> Bool { ["to", "with", "from"].contains(all[at].word) && determiners.contains(word(at + 1)) || ["for", "by"].contains(all[at].word) && owners.contains(word(at + 1)) }
                // "Theo's" doesn't stand for somebody who has nothing there, and "Theo" could also be who "my parents" are in "Easter lunch with my parents".
                guard !isOwner || owner != nil, isAfterSaid || ["to", "with", "from", "for", "by"].contains(word(i - 1)) || !all.indices.contains(where: isSomebody) else { return nil }
                // "Dr. Patel" becomes "Dr. Lee".
                if gone.count > 1, titles.contains(plain(old[gone.lowerBound]).joined()), !titles.contains(plain(words[0]).joined()) { gone = (gone.lowerBound + 1)..<gone.upperBound }
                // "Oakwood Primary", and then "Oakfield": only one of the two words was wrong.
                let alike = gone.filter { words.count == 1 && gone.count > 1 && sounds(unmarked(old[$0]), like: unmarked(words[0])) }
                if alike.count == 1 { gone = alike[0]..<(alike[0] + 1) }
                // "Invite Theo" begins with a capital, too, and nobody is called that.
                if gone.lowerBound == 0, gone.count > words.count { return nil }
                // "Theo's birthday" becomes "Maya's birthday".
                if let owner, !isOwner, gone.upperBound == all[i].place.upperBound { words[words.count - 1] = unmarked(words[words.count - 1]) + owner + words[words.count - 1].dropFirst(unmarked(words[words.count - 1]).count) }
            default: break
            }
            // "Two tickets" becomes "Three tickets". Days and months have a capital of their own.
            if first.first?.isUppercase ?? false, let kind = all[i].kind, ![0, which, day, month, name, letters].contains(kind) { words[0] = words[0].prefix(1).uppercased() + words[0].dropFirst() }
            if gone.upperBound < old.count { words[words.count - 1] = unmarked(words[words.count - 1]) + old[gone.upperBound - 1].dropFirst(unmarked(old[gone.upperBound - 1]).count) }
            return (gone, words)
        }
        func sentence(_ places: [Int]) -> [String] {
            var words = old, isMany: Bool?
            for (n, i) in places.enumerated().reversed() where !wanted[n].standsIn && wanted[n].word != all[i].word {
                guard let (gone, better) = change(n, at: i, places) else { return [] }
                words.replaceSubrange(gone, with: better)
                if wanted[n].kind == number || all[i].kind == number, isOne(wanted[n].word) != isOne(all[i].word) { isMany = !isOne(wanted[n].word) }
                if isSame(wanted[n], all[i]) { isMany = wanted[n].word.count > all[i].word.count }
            }
            // What follows was the end of it, and now it goes on there.
            if let last = places.last, all[last].place.upperBound < old.count || wanted[places.count - 1].word == all[last].word || wanted[places.count - 1].standsIn { words[words.count - 1] = unmarked(words[words.count - 1]) }
            guard let isMany else { return words }
            return agreed(words, around: all[places[0]].place.lowerBound..<(all[places[places.count - 1]].place.upperBound + words.count - old.count), isMany: isMany) ?? []
        }
        let clause = start ?? clause(of: all, in: old)
        var found = places(from: clause, apart: false)
        if found.isEmpty, clause > 0 { found = places(from: 0, apart: false) }
        // "On June 3rd, no, the 4th"
        if found.isEmpty, wanted.count == 2, wanted[0].word == "the", wanted[1].kind == ordinal { return matched(Array(new[wanted[1].place]), in: old, from: start, isStart: true, isOldStart: isOldStart, hasNames: false) }
        if found.isEmpty, wanted.count > 1 { found = places(from: clause, apart: true) }
        // "The blue one on the right" is rather the one on the right than the one on the left.
        func same(_ places: [Int]) -> Int { zip(wanted, places).count { $0.word == all[$1].word } }
        let best = found.map(same).max() ?? 0, ways = found.filter { same($0) == best }
        // "Four on Monday" isn't about the two on Tuesday, when there was something else on Monday.
        let isElsewhere = ways.contains { way in
            wanted.enumerated().contains { n, one in [day, month, name].contains(one.kind) && one.word != all[way[n]].word && all.indices.contains { all[$0].word == one.word && !way.contains($0) } }
        }
        let sentences = Set(ways.map(sentence))
        return sentences.count > 1 || isElsewhere ? [] : sentences.first
    }

    private static let titles: Set = ["mr", "mrs", "ms", "dr", "prof", "miss", "doctor", "professor", "aunt", "uncle", "grandma", "grandpa", "coach"]
    private static let signs = "$\u{20AC}\u{A3}\u{A5}%#\u{B0}"
    private static func isOne(_ word: String) -> Bool { ["1", "one", "a", "an"].contains(word) }

    /// Whether somebody could have heard or typed one for the other.
    private static func sounds(_ word: String, like other: String) -> Bool {
        let (a, b) = (word.lowercased(), other.lowercased())
        return zip(a, b).prefix { $0 == $1 }.count > 2 || zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count > 2
    }

    /// These are the same for one and for several.
    private static let steady: Set = ["will", "won't", "can", "can't", "could", "couldn't", "would", "wouldn't", "should", "shouldn't", "did", "didn't", "had", "hadn't", "may", "might", "must"]

    /// With "two problems" in place of "a problem", "there is" has to be "there are". Nil when another word may have to change, too, as in "the kids needs a coat".
    private static func agreed(_ words: [String], around thing: Range<Int>, isMany: Bool) -> [String]? {
        let pairs = [("is", "are"), ("was", "were"), ("has", "have"), ("does", "do"), ("isn't", "aren't"), ("wasn't", "weren't"), ("hasn't", "haven't"), ("doesn't", "don't")]
        var better = words
        func said(_ i: Int) -> String { words.indices.contains(i) ? unmarked(words[i]).lowercased().replacing("\u{2019}", with: "'") : "" }
        func agrees(_ i: Int) -> Bool {
            guard let pair = pairs.first(where: { (isMany ? $0.0 : $0.1) == said(i) }) else { return false }
            let other = isMany ? pair.1 : pair.0
            better[i] = (words[i].first?.isUppercase == true ? other.prefix(1).uppercased() + other.dropFirst() : other) + words[i].dropFirst(unmarked(words[i]).count)
            return true
        }
        let (before, start) = (thing.lowerBound - 1, thing.upperBound)
        if ["there", "here"].contains(said(before - 1)), agrees(before) || said(before) != "" && pairs.contains(where: { [$0.0, $0.1].contains(said(before)) }) { return better }
        if said(before) == "there", agrees(before - 1) { return better }
        if isMany, ["there's", "here's"].contains(said(before)) { better.replaceSubrange(before...before, with: [String(words[before].dropLast(2)), "are"]); return better }
        guard start < words.count, mark(after: words[start - 1]) == nil else { return better }
        // "A tray of lasagne is", "one of the shelves is", "a dozen eggs are"
        let isMore = said(start) == "of" || ["dozen", "couple", "hundred", "thousand"].contains(said(start - 1)), end = isMore ? phrase(from: start, in: words).end : start
        if end >= words.count || agrees(end) || mark(after: words[end - 1]) != nil || steady.contains(said(end)) { return better }
        return joining.contains(said(end)) || extras.contains(said(end)) || kind(of: said(end)) != nil || hasVerb(Array(words[..<thing.lowerBound])) ? better : nil
    }

    /// What is said about one thing: "the green couch" in "I love the green couch most".
    private struct Phrase {
        enum Kind { case thing, time, amount, number }
        var end: Int, kind = Kind.thing
        /// How many words could be its name. When there are several, the last one may also say what it does: "my knee hurts".
        var names = 0
        /// "My sister Nora": somebody is called two things.
        var hasName = false
    }

    private static func phrase(from start: Int, in words: [String]) -> Phrase {
        let said = words.map { plain($0).joined() }
        var phrase = Phrase(end: start), hasNumber = false
        var isOver: Bool { phrase.end >= said.count || phrase.end > start && mark(after: words[phrase.end - 1]) != nil }
        while !isOver, links.contains(said[phrase.end]) { phrase.end += 1 }
        let isAfterLink = phrase.end > start
        if !isOver, determiners.contains(said[phrase.end]), !["this", "next", "last"].contains(said[phrase.end]) || phrase.end + 1 == said.count || ![day, daytime, span].contains(kind(of: said[phrase.end + 1])) { phrase.end += 1 }
        // "Quarter to eight", "half past seven"
        if !isOver, ["quarter", "half"].contains(said[phrase.end]), phrase.end + 2 < said.count, ["to", "past", "after"].contains(said[phrase.end + 1]), isNumber(said[phrase.end + 2]) { return Phrase(end: phrase.end + 3, kind: .time) }
        while !isOver, !isStandIn(phrase.end), let kind = kind(of: said[phrase.end]) ?? (["old", "new"].contains(said[phrase.end]) ? 5 : nil), ![0, day, month, daytime, span].contains(kind) {
            hasNumber = hasNumber || kind == number
            let isSigned = words[phrase.end].contains { signs.contains($0) && $0 != "#" }
            phrase.end += 1
            if isSigned { phrase.kind = .amount; return phrase }
        }
        if hasNumber {
            while !isOver, ["am", "pm", "oclock"].contains(said[phrase.end]) { phrase.end += 1; phrase.kind = .time }
            if !isOver, case let unit = single(said[phrase.end]), amounts.contains(unit) || measures.contains(unit) || sizes.contains(unit) {
                phrase.end += 1
                phrase.kind = ["second", "minute", "hour", "day", "week", "month", "year"].contains(unit) ? .time : .amount
                return phrase
            }
            if phrase.kind == .thing, isOver || isEnd(phrase.end) && !isStandIn(phrase.end) { phrase.kind = isAfterLink ? .time : .number }
        }
        if !isOver, let kind = kind(of: said[phrase.end]), [day, month, daytime, span].contains(kind) || said[phrase.end] == "noon" {
            phrase.kind = .time
            while !isOver, let kind = Self.kind(of: said[phrase.end]), [day, month, daytime, span, ordinal, number].contains(kind) { phrase.end += 1 }
            return phrase
        }
        if !isOver, ["noon", "midnight"].contains(said[phrase.end]) { return Phrase(end: phrase.end + 1, kind: .time) }
        while !isOver, isStandIn(phrase.end) || (phrase.names == 0 ? !links.contains(said[phrase.end]) && !joining.contains(said[phrase.end]) : !isEnd(phrase.end)) {
            phrase.end += 1
            phrase.names += 1
        }
        phrase.hasName = !isOver && phrase.names > 0 && isName(words[phrase.end])
        return phrase

        /// "The third one"
        func isStandIn(_ i: Int) -> Bool { ["one", "ones"].contains(said[i]) && i > start && !links.contains(said[i - 1]) }
        /// "Tomorrow", "again", "at" and "is" don't belong to the name of a thing, and "happy birthday Nora" is about two.
        func isEnd(_ i: Int) -> Bool { joining.contains(said[i]) || saying.contains(said[i]) && said[i] != "can" || extras.contains(said[i]) || kind(of: said[i]) != nil || isName(words[i]) && !isName(words[i - 1]) }
    }

    /// Whether something was already said there that somebody does, so that nothing like it comes any more: "I left my keys in", "buy", "Nora drives".
    private static func hasVerb(_ words: [String]) -> Bool {
        let start = words.indices.last { mark(after: words[$0]) != nil || ["and", "but", "so", "because", "then"].contains(plain(words[$0]).joined()) }.map { $0 + 1 } ?? 0
        let said = words[start...].map { plain($0).joined() }, subjects: Set = ["i", "we", "you", "he", "she", "they", "it", "im", "ill", "id", "ive", "lets"]
        return said.indices.contains { i in
            wishes.contains(said[i]) && !writing.contains(said[i]) || saying.contains(said[i])
                || i + 1 < said.count && (subjects.contains(said[i]) || isName(words[start + i]) && !isName(words[start + i + 1]) && !joining.contains(said[i + 1]) && kind(of: said[i + 1]) == nil)
        }
    }

    /// Whoever corrects a part of a sentence starts again at a word they have said already, or with another one of its kind: "check off the stamps, no, the books", "turn it up, no, down". This is the
    /// sentence with the new words in place of all that was said about that. Nil if there is nothing like it, or if nobody can tell what they mean. In a text more can follow that has to stay.
    private static func exchanged(_ new: [String], in old: [String], isText: Bool = false, isOldStart: Bool = true) -> [String]? {
        let start = new.map { plain($0).joined() }, said = old.map { plain($0).joined() }, all = parts(of: old, isStart: isOldStart)
        guard let first = start.first, !all.isEmpty else { return nil }
        let clause = isText ? 0 : all[clause(of: all, in: old)].place.lowerBound, kind = links.contains(first) ? nil : kind(of: first)
        func alike(_ i: Int) -> Int {
            // "Where do the things I downloaded go" has nothing to do with "go to next week".
            // "The keys to the office" begins like "the keys to the van", and not like "the van".
            if said[i] == first { return !orders.contains(first) || i == clause || leads.contains(said[i - 1]) ? 2 + zip(start, said[i...]).prefix { $0 == $1 }.count : 0 }
            return kind != nil && all.contains { $0.place.lowerBound == i && $0.kind == kind } ? 1 : 0
        }
        // "Quarter to eight, no, quarter past eight": the new words begin and end like some of the old ones.
        let last = start[start.count - 1], twins = said.indices[clause...].filter { said[$0] == first && $0 + start.count <= said.count && said[$0 + start.count - 1] == last }
        if start.count > 2, twins.count == 1, !small.contains(last) { return put(new, at: twins[0]..<(twins[0] + start.count), in: old) }
        let fits = said.indices[clause...].map(alike), best = fits.max() ?? 0
        // "Room for two, no, a room for three"
        if best == 0, new.count > 1, isThe(new[0]), said.contains(start[1]), !small.contains(start[1]), let better = exchanged(Array(new.dropFirst()), in: old, isText: isText, isOldStart: isOldStart) {
            return said.firstIndex(of: start[1]).map { Array(better[..<$0]) + [new[0]] + better[$0...] }
        }
        guard best > 0, fits.count(where: { $0 == best }) == 1, let place = fits.firstIndex(of: best).map({ clause + $0 }) else { return nil }
        // "Call me when you get home, no, when you get there"
        if ["when", "if", "because", "while", "where", "until"].contains(first), new.count > 1 {
            let end = old.indices[place...].first { mark(after: old[$0]) != nil }.map { $0 + 1 } ?? old.count
            return put(new, at: place..<end, in: old)
        }
        // "Copy the list and print it, no, print the letter": what to do is said once more from there on. "Make that four instead of three, no, make it five" is a sentence of its own.
        if !isText, best > 2, orders.contains(first) {
            return place > 0 || !said.contains { (links.contains($0) || $0 == "instead") && !start.contains($0) } ? put(new, at: place..<old.count, in: old) : nil
        }
        // "Turn left and then right, no, left again" can be about both. "Four tables" is about the shelves in "four shelves instead of three".
        func isCount(_ part: Part) -> Bool { let next = part.place.upperBound; return next < said.count && mark(after: old[next - 1]) == nil && !joining.contains(said[next]) && !after.contains(said[next]) }
        guard kind == nil || isThe(new[0]) || best == 1 || !all.contains(where: { $0.kind == kind && $0.place.lowerBound != place && (kind != number || new.count == 1 || isCount($0)) }) else { return nil }
        let isWritten = isText || said[clause..<place].contains(where: writing.contains), a = phrase(from: place, in: old), b = phrase(from: 0, in: new), standsIn = parts(of: new).last?.standsIn ?? false
        guard a.end > place, b.end > 0, a.kind == b.kind, !a.hasName || !isThe(new[0]) else { return nil }
        // "My knee hurts, no, my ankle": nobody can tell from these letters that it isn't called "knee hurts".
        let isAlike = best > 2 && !small.contains(first) && (a.end - place == b.end || said[a.end - 1] == start[b.end - 1])
        if isWritten, a.names > 1, !isAlike, !hasVerb(Array(old[clause..<place])) { return nil }
        // "No, that looks silly"
        if b.names > 1, ["that", "this", "these", "those"].contains(first), !isAlike { return nil }
        var (i, n) = (a.end, b.end), words = new
        // "In charge of the tickets, no, in charge of the food"
        while i < said.count, n < start.count, links.contains(start[n]), start[n] == said[i] {
            let (a, b) = (phrase(from: i, in: old), phrase(from: n, in: new))
            guard a.kind == b.kind else { return nil }
            (i, n) = (a.end, b.end)
        }
        while i < said.count, n < start.count, start[n] == said[i] { (i, n) = (i + 1, n + 1) }
        if standsIn, a.names > 0, a.names > 1 || !["one", "ones"].contains(said[a.end - 1]), isWritten || a.names == 1 {
            // "The white shirt, no, the striped one"
            guard i == a.end else { return nil }
            words[words.count - 1] = unmarked(old[a.end - 1]) + words[words.count - 1].dropFirst(unmarked(words[words.count - 1]).count)
        } else if i < old.count {
            // "Nora, no, Nora and Theo"
            let more = start[n...], isMore = ["and", "or"].contains(more.first) && !["and", "or"].contains(i < said.count ? said[i] : "") && !more.contains { orders.contains($0) || clauses.contains($0) || saying.contains($0) }
            guard more.isEmpty || isMore || links.contains(start[n]) && !said[i...].contains(start[n]) || more.allSatisfy({ filler.contains($0) || polite.contains($0) }) else { return nil }
        }
        // What they say again was somewhere else: "the letter from Nora to Theo, no, the note to Theo".
        let rest = said[..<place] + said[i...], kinds = Set(all.filter { $0.place.lowerBound >= place && $0.place.lowerBound < i }.compactMap(\.kind)), others = Set(all.filter { $0.place.lowerBound < place || $0.place.lowerBound >= i }.compactMap(\.kind))
        guard !start.contains(where: { word in !small.contains(word) && !joining.contains(word) && Self.kind(of: word) == nil && rest.contains { $0 == word || word.count > 2 && single($0) == single(word) } }) else { return nil }
        // "The 3rd of June, no, July 4th": the 3rd would still be there.
        guard !parts(of: new).contains(where: { part in part.kind.map { $0 > 1 && ($0 != number || a.kind == .thing) && others.contains($0) && !kinds.contains($0) } ?? false }) else { return nil }
        // "Put the red one in the trash, no, the blue one": the trash still counts, and only the whole sentence says so.
        guard i == old.count || isWritten || (kind == nil || best == 3 && !isThe(new[0])) && !orders.contains(first) && !start.contains(where: links.contains) else { return nil }
        // "Two a dozen"
        guard !isThe(new[0]) || place == 0 || all.last(where: { $0.place.upperBound <= place }).map({ $0.kind != number && $0.kind != 0 }) ?? true else { return nil }
        // "The other font" is about something else than "the interview".
        guard start.count < 3 || start[1] != "other" || standsIn || said.contains(start[b.end - 1]) else { return nil }
        let better = put(words, at: place..<i, in: old), isMany = seems(start[b.end - 1], counted: start), wasMany = seems(said[a.end - 1], counted: Array(said[place..<a.end]))
        return (b.names > 0 || isNumber(first)) && !standsIn && isMany != wasMany ? agreed(better, around: place..<(place + words.count), isMany: isMany) : better

        /// Whether that is about several: "the boxes", "two of them".
        func seems(_ word: String, counted words: [String]) -> Bool { words.first { !determiners.contains($0) && !links.contains($0) }.map { isNumber($0) ? !isOne($0) : seems(word) } ?? seems(word) }
        func seems(_ word: String) -> Bool { word.hasSuffix("s") && !["ss", "us", "is"].contains(where: word.hasSuffix) || irregular.values.contains(word) }
    }

    private static func isThe(_ word: String) -> Bool { plain(word).first.map(determiners.contains) ?? false }

    private static let determiners: Set = ["the", "a", "an", "my", "this", "that", "these", "those", "your", "his", "her", "their", "our"]
    private static let links: Set = ["to", "from", "for", "about", "with", "without", "at", "by", "in", "on", "of", "into", "onto", "as", "over", "under", "above", "below", "before", "after", "behind", "between",
                                     "until", "through"]
    private static let small = determiners.union(links).union(["one", "ones", "me", "it"])
    /// One of these is often corrected to another one of the same line.
    private static let kinds: [Set<String>] = [
        determiners, ["up", "down", "left", "right", "top", "bottom", "back", "forward", "on", "off", "in", "out"],
        ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth",
         "eighteenth", "nineteenth", "twentieth", "last", "next", "previous"],
        ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "today", "tomorrow", "tonight", "yesterday"],
        ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"],
        ["small", "medium", "large", "big", "smaller", "larger", "bigger", "huge", "tiny"], ["morning", "afternoon", "evening", "night"], ["week", "weekend", "month", "year"], ["red", "orange", "yellow", "green", "blue", "purple", "pink", "black", "white", "gray", "grey", "brown"],
        ["thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand"]]

    private static let number = kinds.count - 1, ordinal = 2, day = 3, month = 4, daytime = 6, span = 7
    /// These can't be listed: names, short ones like "TV", and "this", "next" and "last" before a day.
    private static let name = kinds.count, letters = kinds.count + 1, which = kinds.count + 2
    private static let relative: Set = ["today", "tomorrow", "tonight", "yesterday"]
    /// They say when, where or how often, so the name of a thing is over before them.
    private static let extras: Set = ["again", "too", "also", "now", "soon", "later", "early", "late", "please", "home", "away", "ago", "old", "inside", "outside", "here", "there", "more", "most", "max", "every", "each", "both",
                                      "all", "only", "already", "still", "yet", "ever", "never", "always", "often", "once", "twice", "instead", "together", "alone", "upstairs", "downstairs", "maybe", "not", "noon", "midnight"]
    /// These only come after a thing. "More", "old" and "early" can also come before it.
    private static let after = extras.subtracting(["early", "late", "old", "more", "most", "max", "every", "each", "both", "all", "only", "already", "not"])
    /// What else things are measured in.
    private static let sizes: Set = ["gram", "kilo", "kilogram", "pound", "ounce", "liter", "litre", "milliliter", "teaspoon", "tablespoon", "kilometer", "kilometre", "mile", "meter", "metre", "centimeter", "inch", "km", "kg", "lb", "oz", "ml"]
    /// With one of these, something is said about somebody or something.
    private static let saying: Set = ["is", "are", "was", "were", "am", "im", "its", "thats", "theres", "be", "has", "have", "had", "can", "cant", "could", "couldnt", "would", "should", "will", "wont", "do", "does", "did",
                                      "dont", "doesnt", "didnt", "isnt", "arent", "wasnt"]

    private static func kind(of word: String) -> Int? {
        if Int(Names.numbers[word] ?? word) != nil { return number }
        let isPlace = word.first?.isNumber == true && ["st", "nd", "rd", "th"].contains(word.suffix(2))  // "12th"
        return kinds.firstIndex { $0.contains(isPlace ? "first" : word) }
    }
    private static func isName(_ word: String) -> Bool {
        guard word.first?.isUppercase == true, let plain = plain(word).first else { return false }
        return !["i", "im", "ill", "id", "ive", "dear", "hello", "hi", "hey"].contains(plain) && !orders.contains(plain) && !determiners.contains(plain)
    }

    private static let clauses: Set = ["i", "im", "ill", "id", "ive", "we", "were", "you", "he", "she", "they", "it", "its", "is", "are", "can", "could", "would", "should", "want", "need", "lets", "have", "has",
                                       "do", "does", "get", "give", "show", "look", "put", "take", "go", "make", "keep", "let", "what", "whats", "where", "wheres", "how", "who", "when", "why"]
    /// "The third one", "from Dale, and write back": it makes no sense without what came before.
    private static func isFragment(_ words: [String]) -> Bool {
        guard let first = words.first.map(plain)?.first, small.contains(first) || kind(of: first) != nil || isName(words[0]) else { return false }
        let end = words.indices.first { $0 > 0 && ",.;:!?".contains(words[$0 - 1].last ?? " ") || ["and", "then"].contains(plain(words[$0]).first) } ?? words.count
        return !words[..<end].flatMap(plain).contains { orders.contains($0) || clauses.contains($0) }
    }

    // MARK: Finding it

    fileprivate struct Cue {
        enum Kind {
            /// It drops everything and may be the start of something new.
            case fresh
            /// It takes something back, wherever it stands.
            case clear
            /// It means many other things as well, so it depends on what stands around it.
            case vague
        }
        var words: ArraySlice<String>, kind: Kind

        /// "Sorry" and "actually" can also be polite.
        var isNo: Bool { kind != .vague || ["no", "nope", "nah", "wait", "stop", "dont"].contains(words.first) }
        var isPause: Bool { words.allSatisfy(pauses.contains) }
        /// "How about Saturday" and "I'd rather go by train" are also what people write to each other.
        var isIdea: Bool { ["how", "id"].contains(words.first) }
    }

    // "(a|b) c" stands for "a c" and "b c".
    private static let fresh = phrases("""
        never mind, never mind (it|that|this|about that|what i said), nevermind, nevermind that, disregard, forget about (it|that|this), forget i (said|mentioned) (it|that|anything), forget i asked, cancel that,
        (forget|ignore|disregard|scratch|scrap|strike) (it|that|this|all that|all of that|what i said|what i just said|that last part|the last part),
        changed my mind, i changed my mind, ive changed my mind, on second (thought|thoughts), i take (it|that) back, let me (start over|start again|try again|try that again|rephrase|rephrase that|change that)
        """)
    private static let clear = phrases("""
        no (no|wait|sorry|actually|dont|stop), (wait|sorry|actually|oh) no, wait wait, (wait|actually|please) dont, dont do (it|that|this), (hold|hang) on, hold (up|off), hold off on (it|that|this),
        (wait|hold on|hang on) (a|one) (second|sec|minute|moment), or (rather|no|wait|sorry|actually|you know what), better yet, or better yet, i (mean|meant) to say, what i (mean|meant) (is|was|to say is|to say was),
        what i really (want|mean) is, what i really (wanted|meant) was
        """)
    /// These only take something back when the sentence ends there.
    private static let closing = phrases("dont bother, lets not, lets not do (it|that), maybe not, better not, id rather not, no (thanks|thank you|need), just kidding, maybe later, some other time, false alarm")
    private static let vague = phrases("no, nope, nah, wait, sorry, im sorry, actually, dont, stop, stop (it|that), i mean, i meant")
    /// These say that something was wrong, and count like the others when they stand between two marks.
    private static let denials = phrases("""
        not (this|this one|that|that one|like that), thats wrong, thats not (it|right|the one|what i meant|what i want|what i wanted|what i said), that was (wrong|the wrong one), wrong one, instead,
        instead of that, i (didnt|dont) mean that, i (got|said) that wrong, i misspoke, i made a mistake
        """)
    /// Something else after a pause: "the first one, how about the second one".
    private static let turns = phrases("how about, id rather, id rather you")
    /// What else belongs to "no" and "never mind".
    private static let partners = phrases("not (now|right now|yet|today), cancel, bother, really, way, maybe, yet")
    /// The same for these when nothing follows. "Leave it" is a request like any other when it stands alone, but not in "no, leave it".
    private static let reasons = phrases("""
        (leave|keep|skip|drop|cancel) (it|that|them|those|these), (leave|keep) (it|them) (like that|as it is|as it was|as they are|as they were),
        (leave|keep) (that|those) (be|alone|on|off|open|there|in|out|like that|as it is|as it was|as they are|as they were),
        (leave|keep) (it|that|them|those) the way (it is|it was|they are|they were), start (over|again), (it|that) can wait, do (it|that),
        i dont (need|want) (it|that|this), i dont (need|want) (it|that|this) (now|anymore|any more|after all), its (fine|okay|nothing|not important), (it|that) doesnt matter, doesnt matter, dont worry,
        dont worry about (it|that), ill do (it|that) myself, ill do (it|that) later, go back, undo, undo (it|that|this), (take|put) (it|that|this|them) back
        """)
    /// What people put around them. It also shows that they stopped for a moment.
    private static let hums = phrases("""
        oh, ah, eh, um, uh, hmm, hm, er, ugh, well, okay, ok, but, yeah, oops, whoops, shoot, gosh, jeez, darn, damn, oh dear, dear, please, thanks, thank you, you know what, my bad, my mistake, silly me, excuse me,
        let me (see|think)
        """)

    private static func phrases(_ list: String) -> [String: [[String]]] {
        let all = list.split { $0 == "," || $0 == "\n" }.flatMap { line in
            line.split(omittingEmptySubsequences: false) { $0 == "(" || $0 == ")" }.enumerated().reduce([""]) { found, part in
                part.offset % 2 == 0 ? found.map { $0 + part.element } : found.flatMap { start in part.element.split(separator: "|").map { start + $0 } }
            }
        }
        return Dictionary(grouping: all.map { plain($0) }.filter { !$0.isEmpty }) { $0[0] }.mapValues { $0.sorted { $0.count > $1.count } }
    }

    /// The words of a sentence without their marks, and where each one comes from.
    struct Sentence {
        let words: [String], all: [(word: String, from: Int)], plains: [String]

        init(_ words: [String]) {
            self.words = words
            all = words.indices.flatMap { i in plain(words[i]).map { ($0, i) } }
            plains = all.map(\.word)
        }

        func mark(after i: Int) -> Character? {
            guard i >= 0, i < all.count, i == all.count - 1 || all[i + 1].from != all[i].from else { return nil }
            return words[all[i].from].last.flatMap { ".,;:!?\u{2026}-\u{2013}\u{2014}".contains($0) ? $0 : nil }
        }

        private func found(_ list: [String: [[String]]], at i: Int) -> Int? { list[plains[i]]?.first { plains[i...].starts(with: $0) }?.count }
        /// The same, but only where the sentence stops.
        private func foundLast(_ list: [String: [[String]]], at i: Int) -> Int? { list[plains[i]]?.first { plains[i...].starts(with: $0) && (i + $0.count == all.count || mark(after: i + $0.count - 1) != nil) }?.count }

        fileprivate func cue(at i: Int) -> Cue? {
            var best: Cue?
            func add(_ count: Int?, _ kind: Cue.Kind) { if let count, count > best?.words.count ?? 0 { best = Cue(words: plains[i..<i + count], kind: kind) } }
            add(found(fresh, at: i), .fresh)
            add(found(clear, at: i), .clear)
            add(foundLast(closing, at: i), .clear)
            add(found(vague, at: i), .vague)
            if mark(after: i - 1) != nil, let count = foundLast(denials, at: i) ?? found(turns, at: i), i + count < all.count { add(count, .clear) }
            // "No, don't lock it": the don't belongs to what follows.
            if let words = best?.words, words.count > 1, words.last == "dont", refusal(at: words.endIndex - 1) != nil {
                best = found(vague, at: i) == words.count - 1 ? Cue(words: words.dropLast(), kind: .vague) : nil
            }
            return best
        }

        /// Where "don't delete it" is over. Without a comma or a "but", nobody can tell.
        private func refusal(at i: Int) -> Int? {
            let next = plains[i...].prefix(3), isOrder = next.dropFirst().first.map { orders.contains($0) || ["want", "need"].contains($0) } ?? false
            guard next.first == "dont" && next.count > 1 && isOrder || next.starts(with: ["do", "not"]) || ["not", "never"].contains(next.first) && isOrder else { return nil }
            let end = (i..<all.count).first { mark(after: $0) != nil || ["but", "instead"].contains(plains[$0]) }
            return end.map { $0 + 1 } ?? all.count
        }

        /// Everything from here on that takes something back: "oh no, sorry, wait". An answer to a question can also begin with what they don't want.
        fileprivate func retreat(from i: Int, isAnswer: Bool = false) -> (end: Int, cues: [Cue]) {
            var end = i, cues: [Cue] = []
            while end < all.count {
                let goesOn = isAnswer || !cues.isEmpty
                if isAnswer, let count = found(declined, at: end) {
                    end += count
                    if end < all.count, ["ones", "two", "choices", "options"].contains(plains[end]) { end += 1 }
                    continue
                }
                if goesOn, let next = refusal(at: end) { end = next; continue }
                let more = goesOn ? found(denials, at: end) ?? found(partners, at: end) ?? foundLast(reasons, at: end) ?? keeping(at: end) : nil
                if let cue = cue(at: end) ?? more.map({ Cue(words: plains[end..<end + $0], kind: .vague) }) { cues.append(cue); end = cue.words.endIndex }
                else if let count = found(hums, at: end) { end += count }
                else if isAnswer, ["and", "just", "i", "mean", "meant"].contains(plains[end]) { end += 1 }
                else { break }
            }
            return (end, cues)
        }

        /// "No, keep it light": however it is, that's how it stays.
        private func keeping(at i: Int) -> Int? {
            let next = plains[i...].prefix(3)
            guard next.count == 3, ["keep", "leave"].contains(next.first), ["it", "them"].contains(next[i + 1]), i + 3 == all.count || mark(after: i + 2) != nil else { return nil }
            return 3
        }

        /// Where the hums before this begin.
        func humming(before i: Int) -> Int {
            var start = i
            while let hum = hums.values.joined().first(where: { $0.count <= start && plains[(start - $0.count)..<start].elementsEqual($0) }) { start -= hum.count }
            return start
        }
    }

    /// The last change of mind: the first `taken` words are what they took back, and what they want instead starts at `next`.
    private static func change(in sentence: Sentence) -> (taken: Int, next: Int, cues: [Cue])? {
        let all = sentence.all, plains = sentence.plains, opening = sentence.retreat(from: 0).end
        var at = opening, last: (taken: Int, next: Int, cues: [Cue])?
        while at < all.count {
            guard sentence.cue(at: at) != nil else { at += 1; continue }
            let (end, cues) = sentence.retreat(from: at), start = sentence.humming(before: at)
            guard start > opening else { at = max(end, at + 1); continue }
            let clause = (opening..<start).last { $0 > opening && (sentence.mark(after: $0 - 1) != nil || ["and", "then"].contains(plains[$0 - 1])) } ?? opening
            let place = Place(before: Array(plains[opening..<start]), clause: Array(plains[clause..<start]),
                              mark: (start...at).compactMap { sentence.mark(after: $0 - 1) }.min { ".!?".contains($0) && !".!?".contains($1) }, hums: start < at,
                              areNames: end < all.count && isName(sentence.words[all[start - 1].from]) && isName(sentence.words[all[end].from]),
                              after: Array(plains[end...].prefix(2)), isMarkAfter: sentence.mark(after: end - 1) != nil)
            guard place.takesBack(cues) else { at = max(end, at + 1); continue }
            last = (all[start].from, end < all.count ? all[end].from : sentence.words.count, cues)
            at = end
        }
        return last
    }

    /// After one of these something has to come, so what follows belongs to the request: "search for never mind", "the answer is no".
    private static let openEnds: Set = unfinished.union(["for", "as", "if", "than", "are", "was", "be", "called", "named", "titled", "say", "says", "saying", "said", "theres", "its", "have",
                                                         "has", "had", "got", "get", "im", "were", "your", "any", "some", "but", "so", "thats", "not", "very", "into", "until"])
    private static let joints: Set = ["and", "then", "or", "but", "so"]
    /// Things that have names. "The song never mind" is one.
    private static let named: Set = ["song", "album", "track", "film", "movie", "show", "episode", "book", "playlist", "note", "word", "words", "title", "button"]
    /// Words that can begin something new. "No, the other one" is a change of mind, and "no sound" isn't.
    private static let openers: Set = orders.union(determiners).union(["i", "id", "im", "ill", "ive", "it", "its", "we", "lets", "you", "can", "could", "would", "will", "please", "go", "show", "what",
        "whats", "where", "wheres", "how", "when", "who", "is", "do", "just", "make", "give", "get", "look", "put", "take", "to", "on", "in", "at", "from", "not", "actually", "another", "all", "both",
        "only", "first", "second", "third", "last", "other", "next", "instead"])
    private static let writing: Set = ["type", "write", "say", "enter", "search", "message", "text", "tell", "reply", "answer", "email", "google", "ask"]
    /// What stands before a verb. In "the search filter" nobody searches.
    private static let leads: Set = ["and", "then", "please", "just", "to", "you", "now", "also", "lets", "me", "i", "dont", "or", "but", "ill", "well"]

    /// What stands around words that may take something back.
    private struct Place {
        /// Everything before them, and the last part of that.
        var before: [String], clause: [String]
        /// `areNames` is about the words right before and right after: "open Slack no Discord".
        var mark: Character?, hums: Bool, areNames: Bool
        var after: [String], isMarkAfter: Bool

        func takesBack(_ cues: [Cue]) -> Bool {
            func content(_ words: [String]) -> [String] { words.filter { !filler.contains($0) && !isHum($0) && !["on", "in", "to"].contains($0) } }
            // There has to be something to take back.
            guard let first = cues.first, let cue = first.words.first, let last = before.last, !content(before).isEmpty else { return false }
            let isClear = first.kind != .vague || cues.count > 1, isPause = mark != nil || hums, rest = content(clause), next = after.first
            let isNew = next.map { determiners.contains($0) || orders.contains($0) } ?? false
            // "Open the list and, no, wait": they had begun to say more. In "play it and stop", the stop is more.
            let isBrokenOff = joints.contains(last) && (isClear || hums || ["no", "nope", "nah"].contains(cue)), end = isBrokenOff ? before.last { !joints.contains($0) } ?? last : last
            if mark == nil {
                // Right after a verb, and after a word that needs another one, it is what the request is about.
                if openEnds.contains(end) || rest.count == 1 && orders.contains(rest[0]) { return false }
                if named.contains(end), cues.count == 1, !hums, !isNew, !isBrokenOff { return false }
            }
            // "Tell her no, I can't" is all meant to be written.
            if let verb = before.indices.last(where: { writing.contains(before[$0]) && ($0 == before.count - clause.count || $0 == 0 || leads.contains(before[$0 - 1])) }) {
                let written = before[(verb + 1)...].filter { !["to", "her", "him", "them", "me", "that", "for", "in", "it"].contains($0) }
                guard isClear, !first.isIdea, !cues[1...].contains(where: { $0.words == ["really"] }), mark.map(".!?".contains) ?? false || isPause && written.count > 1 else { return false }
            }
            let goesOn = next.map { isMarkAfter || areNames || openers.contains($0) || kind(of: $0) != nil }
            // "Cancel that meeting"
            if isClear { return goesOn ?? true || cues.count > 1 || !["it", "that", "this", "on", "up", "off"].contains(first.words.last) }
            if !isPause, let next, breaksOff(cue, end, next) { return true }
            switch cue {
            case "sorry", "im", "actually", "i": return isPause && goesOn ?? false
            case "stop": return isPause && next == nil
            case "wait": return isPause && goesOn ?? true
            case "dont": return next == nil ? !["i", "you", "we", "they"].contains(end) : isPause && isMarkAfter
            default: return next == nil || isPause && goesOn ?? true
            }
        }

        /// Whether the sentence can't go on like this, so that they must have stopped, even if nobody heard it: "the previous one no the next one", "eighty no forty".
        private func breaksOff(_ cue: String, _ end: String, _ next: String) -> Bool {
            let isTwin = areNames || kind(of: end).map { $0 == kind(of: next) } ?? false
            let isNew = determiners.contains(next) || orders.contains(next) && after.count > 1 && small.contains(after[1])
            switch cue {
            case "no", "nope", "nah": return isNew || isTwin
            case "wait": return isTwin || isNew && !["a", "an"].contains(next)
            case "sorry", "im", "actually": return isTwin || isNew && !["im", "is", "are", "was", "its", "thats", "i", "you", "we", "they", "he", "she", "not", "so"].contains(end)
            case "i": return isTwin || isNew && !["what", "that", "one", "ones", "know"].contains(end)
            default: return false
            }
        }
    }
}
