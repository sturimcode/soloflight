// Small facts about how people talk, shared by the rules.

public enum Speech {
    /// Lower case words without punctuation: "Paste it, please." becomes paste, it, please.
    public static func plain(_ text: String) -> [String] {
        // Nearly every name is made of these alone, and after a step thousands of names are compared with it. So this saves looking up what kind of letter
        // each one is.
        var words: [String] = [], word: [UInt8] = []
        func end() {
            if !word.isEmpty { words.append(String(decoding: word, as: UTF8.self)) }
            word.removeAll(keepingCapacity: true)
        }
        for letter in text.unicodeScalars {
            switch letter.value {
            case 0x61...0x7A, 0x30...0x39: word.append(UInt8(letter.value))
            case 0x41...0x5A: word.append(UInt8(letter.value) + 32)
            case 0x27, 0x2019: continue
            case ..<0x80, 0x2010...0x2027: end()  // The second are the dashes, quotes and dots of longer texts.
            default: return plainInAnyScript(text)
            }
        }
        end()
        return words
    }

    private static func plainInAnyScript(_ text: String) -> [String] {
        var out = "", last: Character = " "
        for c in text.lowercased() {
            if c.isASCII, c.isLetter || c.isNumber { out.append(c) }
            else if c == "'" || c == "\u{2019}" { continue }
            else if c.isLetter || c.isNumber { out.append(c) }
            else if last != " " { out.append(" ") }
            last = out.last ?? " "
        }
        return out.split(separator: " ").map(String.init)
    }

    /// How often they say these words in a row.
    public static func times(_ words: String, in said: String) -> Int {
        let (words, all) = (plain(words), plain(said))
        return words.isEmpty || words.count > all.count ? 0 : (0...(all.count - words.count)).count { all[$0..<($0 + words.count)].elementsEqual(words) }
    }

    /// Most sentences go on after these words. Some end here, as in "the place I came from" or "where it is".
    static let unfinished: Set = ["the", "a", "an", "my", "to", "of", "from", "with", "at", "by", "and", "or", "then", "is"]

    public static func isUnfinished(_ text: String) -> Bool {
        guard let last = plain(text).last else { return true }
        return unfinished.contains(last) || isHum(last)
    }

    /// "Crop this" is a whole sentence and "crop this photo" is too, so these need the longer silence.
    static func mayGoOn(_ text: String) -> Bool { ["this", "that", "me", "on", "in", "for"].contains(plain(text).last ?? "") }

    /// "Play" and "open the first" can be whole requests, but far more often they are the start of one.
    static func isLikelyAStart(_ text: String) -> Bool {
        let all = plain(text)
        if all.count > 1, ["first", "second", "third", "last", "other"].contains(all.last!), ["the", "my"].contains(all[all.count - 2]) { return true }
        let words = all.filter { !Names.small.contains($0) && !["them", "em"].contains($0) && !isHum($0) }  // "Open um" sounds like "open them".
        return words.count == 1 && (Names.verbs.contains(words[0]) || ["turn", "set", "make", "change", "move", "find", "start", "type", "write"].contains(words[0]))
    }

    /// Words someone wants written down stay as they were heard.
    static func dictates(_ text: String) -> Bool { plain(text).contains { ["type", "write", "say", "saying", "says", "enter", "search", "message", "text", "tell"].contains($0) } }

    /// Where in a sentence some words are, going by their letters and numbers alone.
    static func places(of text: String, in words: [String]) -> [Range<Int>] {
        let wanted = plain(text).joined(), plains = words.map { plain($0).joined() }
        guard !wanted.isEmpty else { return words.indices.filter { words[$0] == text }.map { $0..<$0 + 1 } }
        return words.indices.filter { !plains[$0].isEmpty }.compactMap { from in
            var found = ""
            for to in from..<words.count {
                found += plains[to]
                if found == wanted { return from..<to + 1 }
                if !wanted.hasPrefix(found) { return nil }
            }
            return nil
        }
    }

    static let dots = String(repeating: "\u{2022}", count: 6)

    /// The same sentence with dots in place of some words. Only dots if they can't be found in it.
    static func hide(_ text: String, in said: String) -> String {
        let words = said.split(separator: " ").map(String.init), places = places(of: text, in: words)
        guard !places.isEmpty else { return dots }
        var shown: [String] = [], at = 0
        while at < words.count {
            let hidden = places.first { $0.lowerBound == at }
            shown.append(hidden == nil ? words[at] : dots)
            at = hidden?.upperBound ?? at + 1
        }
        return shown.joined(separator: " ")
    }

    /// "Um", "uhh" and "hmm", however long they take.
    static func isHum(_ word: String) -> Bool {
        let rest = Set(word.dropFirst())
        return word.first == "u" && [["m"], ["h"]].contains(rest) || word.first == "h" && rest == ["m"]
    }

    static let joins: Set = ["and", "then", "also", "now", "next"]

    /// True when the only words added are the start of a next step, such as "and archive it".
    static func isNextStep(from before: String, to after: String) -> Bool {
        let a = plain(before), b = plain(after)
        return b.count > a.count && Array(b.prefix(a.count)) == a && joins.contains(b[a.count])
    }

    /// Whether the words could hold a second step: "open the first one and archive it", "Drafts. The first one." What people say around a wish doesn't count:
    /// "okay, and now back to where we were, please" is only one.
    package static func couldHoldMore(_ text: String) -> Bool {
        func isAround(_ word: Substring, _ others: Set<String>) -> Bool { plain(String(word)).allSatisfy { filler.contains($0) || yes.contains($0) || isHum($0) || others.contains($0) } }
        var words = text.split(whereSeparator: \.isWhitespace).drop { isAround($0, lead) }
        while let last = words.last, isAround(last, []), !["and", "then"].contains(plain(String(last)).first) { words.removeLast() }
        let inside = words.joined(separator: " ").trimmingSuffix { !$0.isLetter && !$0.isNumber }
        if inside.contains(where: { ".,;!?".contains($0) }) { return true }
        let all = plain(String(inside))
        return all.indices.contains { i in
            ["and", "then", "also", "after"].contains(all[i]) || all[i] == "now" && startsWish(all[(i + 1)...].drop(while: filler.contains))
        }
    }
    private static let lead: Set = ["hey", "hi", "no", "nope", "wait", "actually", "sorry", "ugh", "oops"]
    /// The same for what they say around a name: "open Barnes and Noble" is one wish.
    static func couldHoldMore(_ text: String, around name: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let place = places(of: name, in: words).first, place.upperBound == words.count || !".,;:!?".contains(words[place.upperBound - 1].last!) else { return couldHoldMore(text) }
        return couldHoldMore((words[..<place.lowerBound] + words[place.upperBound...]).joined(separator: " "))
    }

    /// Reading the window can answer several questions together. A request to do something before or after them still needs its own step.
    static func onlyAsks(_ text: String, continuing: Bool = false) -> Bool {
        guard couldHoldMore(text) else { return continuing || wantsToKnow(text) }
        // A polite order can follow an introduction too. "When I print" gives a reason, "when will it print" asks a question.
        var asks = continuing || text.last == "?", asked = false
        if !asks, dictates(text), Written.namesMark(plain(text)) { return false }
        for part in text.split(whereSeparator: { ".,;!?".contains($0) }) {
            let words = plain(String(part)).drop { filler.contains($0) || isHum($0) }
            guard let first = words.first else { continue }
            // Plain spelling makes "we're" look like "were".
            if first == "were", !part.lowercased().contains(first) { continue }
            let request = withoutRequestPrefix(words)
            if request.starts(with: ["tell", "me"]) || wantsToBeTold(String(part)) { asks = true; continue }
            if startsWish(words) || request.startIndex != words.startIndex { return false }
            if ["can", "could", "may"].contains(first), let who = words.dropFirst().first,
               who == "we" || who == "i" && startsWish(words.dropFirst(2)) { return false }
            let isQuestion = text[part.endIndex...].first == "?" || !explains(words) && wantsToKnow(String(part))
            // Behind a question, a new sentence is an order when nothing in front of its verb says who or what: "Is the sum right? Run the numbers again."
            if asked, !isQuestion, words.count > 1, part.first?.isWhitespace == true, ".!?".contains(text[text.index(before: part.startIndex)]), first.first?.isLetter == true,
               !subjects.contains(first), !others.contains(first), !small.contains(first) { return false }
            if isQuestion { (asks, asked) = (true, true) }
        }
        return asks && !isUnfinished(text) && first(of: text) == text
    }

    /// Offering to search for their exact words takes one question, without any other sentences.
    package static func isOneQuestion(_ text: String) -> Bool {
        let words = plain(text).drop { filler.contains($0) || isHum($0) }, inside = text.trimmingSuffix { !$0.isLetter && !$0.isNumber }
        guard questions.contains(words.first ?? ""), wantsToKnow(text), !isUnfinished(text), !inside.contains(where: { ".,;!?".contains($0) }), first(of: text) == text else { return false }
        return !zip(words, words.dropFirst()).contains { joins.contains($0) && questions.contains($1) }
    }

    /// Whether they want something else looked up after these words: "search for shoes and then search for hats".
    static func looksUpMore(_ text: String, after words: String) -> Bool {
        let all = plain(text), known = plain(words)
        guard !known.isEmpty, all.count > known.count, let start = (0...(all.count - known.count)).last(where: { all[$0..<($0 + known.count)].elementsEqual(known) }) else { return false }
        return all[(start + known.count)...].contains { ["search", "look", "find", "google", "type", "enter", "write"].contains($0) }
    }

    /// An explicit count can be followed even when the result of each press is invisible.
    static func repetitions(_ text: String) -> Int? {
        let words = plain(text)
        if words.contains("twice") { return 2 }
        if words.contains("thrice") { return 3 }
        guard let i = words.firstIndex(of: "times"), i > 0 else { return nil }
        return Int(Names.numbers[words[i - 1]] ?? words[i - 1])
    }

    /// Whether the same thing may be meant to happen more than once: "skip two songs", "keep scrolling until the end". A number that is in what was used or
    /// written, like the one in "chapter 3", doesn't say how often.
    package static func asksForSeveral(_ text: String, besides used: [String] = []) -> Bool {
        let many: Set = ["twice", "thrice", "times", "couple", "few", "several", "both", "until", "till", "keep"], known = Set(used.flatMap(plain).map { Names.numbers[$0] ?? $0 })
        let words = plain(text)
        return words.indices.contains { i in
            let number = Names.numbers[words[i]] ?? words[i]
            return many.contains(words[i]) || (Int(number) ?? 0) > 1 && !known.contains(number) && !(i > 0 && counters.contains(words[i - 1]))
        } || words.count { $0 == "again" } > 1
    }
    /// A number after one of these says when, which one or how far: "tell Theo that three is fine" may be anything, but "at three" is a time.
    private static let counters: Set = ["at", "around", "about", "past", "before", "to", "from", "of", "for", "number", "page", "line", "item", "chapter"]

    /// Whether they say how far to go from what there is now: "a bit bigger", "twice as wide". With a number of their own, that number is meant.
    static func saysHowMuchMore(_ text: String) -> Bool {
        let words = plain(text)
        return !words.contains { $0.first?.isNumber ?? false } && words.contains(where: more.contains)
    }

    /// Whether there is a number in it: "30", "thirty". The "one" in "make this one bigger" isn't.
    static func saysNumber(_ text: String) -> Bool { plain(text).contains { $0 != "one" && (Written.number([$0]) != nil || $0.first!.isNumber || ["half", "hundred", "thousand"].contains($0)) } }
    private static let more: Set = ["bigger", "larger", "smaller", "more", "less", "higher", "lower", "wider", "narrower", "taller", "shorter", "longer", "thicker", "thinner", "bit", "little",
                                    "half", "double", "twice", "triple"]

    static let filler: Set = ["please", "thanks", "thank", "you", "okay", "ok", "um", "uh", "hmm", "mm", "mhm", "yeah", "yep", "yes", "great", "cool", "nice",
                              "perfect", "awesome", "good", "so", "well", "and", "then", "now", "just", "right", "alright", "all", "very", "much", "for", "me", "oh", "ah"]

    /// The words that name the destination, still in their original positions. "Bring the sheet back up" names the sheet.
    static func destination(_ words: ArraySlice<String>) -> ArraySlice<String>? {
        guard let verb = words.first else { return nil }
        var rest = words.dropFirst()
        switch verb {
        case "open", "launch", "start", "visit":
            return verb == "open" && rest.first == "up" ? rest.dropFirst() : rest
        case "bring", "pull":
            if rest.first == "up" { return rest.dropFirst() }
            if verb == "pull" || !["me", "us"].contains(rest.first) {
                while rest.last.map(courtesies.contains) == true { rest = rest.dropLast() }
                guard let end = fronts.first(where: { rest.suffix($0.count).elementsEqual($0) }) else { return nil }
                rest = rest.dropLast(end.count)
                return rest.last == "back" ? rest.dropLast() : rest
            }
            rest = rest.dropFirst()
        case "take":
            guard ["me", "us"].contains(rest.first) else { return nil }
            rest = rest.dropFirst()
        case "go", "switch", "jump", "hop", "head", "get", "return", "back": break
        default: return nil
        }
        rest = rest.drop { ["back", "over", "straight"].contains($0) }
        guard rest.first == "to" else { return nil }
        let name = rest.dropFirst()
        // "Back to the previous page" points into the history. "Back to Last Light" names something.
        if words[..<rest.startIndex].contains("back") || verb == "return" || verb == "take" {
            let bare = name.drop { ["the", "my"].contains($0) }
            if ["previous", "last"].contains(bare.first), bare.count == 1 || ["page", "screen", "window", "tab", "app", "site", "one", "place"].contains(bare.dropFirst().first) { return nil }
        }
        return name
    }

    static let courtesies: Set = ["please", "thanks", "now"]
    private static let fronts = [["up"], ["forward"], ["to", "the", "front"], ["up", "front"]]

    /// "Back to" can begin a request, but "move it back to Friday" doesn't ask to go anywhere.
    static func opening(in words: [String]) -> (verb: Int, name: ArraySlice<String>)? {
        for i in words.indices {
            if words[i] == "back", !words[..<i].allSatisfy({ filler.contains($0) || isHum($0) }) { continue }
            if let name = destination(words[i...]) { return (i, name) }
        }
        return nil
    }

    package static func wantsOpen(_ text: String) -> Bool {
        let words = plain(text)
        return opening(in: words) != nil || zip(words, words.dropFirst()).contains { ["log", "sign", "logged", "signed"].contains($0) && ["me", "in", "into", "on"].contains($1) }
    }

    /// Whether they want to know something, as far as the first words and the mark at the end tell. "Can you make it bigger?" is a wish in the form of a question.
    package static func wantsToKnow(_ text: String) -> Bool {
        let words = plain(text).drop { filler.contains($0) || isHum($0) }
        if words.count > 2, ["can", "could", "would", "will"].contains(words.first!), words.dropFirst().first == "you" { return ["tell", "say"].contains(words.dropFirst(2).first!) || wantsToBeTold(text) }
        // "Do it" and "have a look" are none, and "how about the blue one" is an idea.
        let next = words.dropFirst().first ?? ""
        if next == "about", ["what", "how"].contains(words.first!) { return false }
        if words.first.map(questions.contains) ?? false || ["do", "have"].contains(words.first) && subjects.contains(next) || text.last(where: { !$0.isWhitespace }) == "?" || wantsToBeTold(text) { return true }
        // "Will it rain tomorrow", but not "Will Smith" or "would love to see it".
        if ["will", "would"].contains(words.first), others.contains(next) { return true }
        // "Go to the ferry page and tell me if the last boat is late", and "town hall - when is it open".
        if zip(words, words.dropFirst()).contains(where: { $0 == "tell" && $1 == "me" }) { return true }
        let heard = text.split(whereSeparator: \.isWhitespace)
        return zip(heard, heard.dropFirst()).contains { ".,;:-\u{2013}\u{2014}".contains($0.last!) && asking.contains(plain(String($1)).first ?? "") }
    }
    /// Whether they ask for a search in so many words: "search for Reykjavik".
    package static func saysSearch(_ text: String) -> Bool { plain(text).first { !filler.contains($0) && !isHum($0) } == "search" }

    /// Whether they say themselves that it is in front of them: "find Theo in here", "it's further down". Then nobody has to look for it anywhere else.
    package static func saysHere(_ text: String) -> Bool {
        let words = plain(text), sides: Set = ["down", "up"], asks = wantsToKnow(text)
        return words.indices.dropLast().contains { i in
            let next = words[i + 1], last = i + 2 < words.count ? words[i + 2] : ""
            if ["in", "on"].contains(words[i]), next == "here" || next == "this" && windows.contains(last) { return true }
            // "Close that ad along the bottom" is about this screen. "Why do they drive on the left" isn't.
            if !asks, ["at", "on", "along", "near", "to", "in"].contains(words[i]), next == "the", places.contains(["very", "far"].contains(last) ? words.dropFirst(i + 3).first ?? "" : last) { return true }
            return words[i] == "further" && sides.contains(next) || sides.contains(words[i]) && ["here", "there"].contains(next)
        }
    }
    /// Where something is on a screen.
    private static let places: Set = ["top", "bottom", "side", "left", "right", "corner", "middle", "upper", "lower"]

    /// Whether it points at something in front of them: "what percentage of this is in Python". "This week" points at nothing.
    static func points(_ text: String) -> Bool {
        let words = plain(text)
        return words.indices.contains { ["this", "these"].contains(words[$0]) && !($0 + 1 < words.count && times.contains(words[$0 + 1])) }
    }
    private static let times: Set = ["morning", "afternoon", "evening", "night", "week", "weekend", "month", "year", "season", "spring", "summer", "fall", "autumn", "winter", "time", "monday", "tuesday", "wednesday",
                                     "thursday", "friday", "saturday", "sunday", "weeks", "months", "years", "days"]

    /// What people call the window in front of them, or all that is in it.
    private static let windows: Set = ["page", "window", "screen", "app", "document", "file", "letter", "text", "article", "list", "folder", "table", "chat", "mail", "email", "message", "site", "website", "tab"]

    /// Whether it goes on from the question before it, like "what about Friday" or "and the first man". Without one it is only an idea: "how about the blue one".
    package static func asksOn(_ text: String) -> Bool {
        let all = plain(text).drop { isHum($0) || filler.contains($0) && $0 != "and" }, words = all.drop { filler.contains($0) || isHum($0) || joins.contains($0) || $0 == "but" }
        if ["what", "how"].contains(words.first ?? ""), words.dropFirst().first == "about" { return true }
        return ["and", "but"].contains(all.first ?? "") && !words.isEmpty && !words.contains(where: orders.contains) && !wantsOpen(text)
    }

    /// Whether the question before it tells what this one is about.
    package static func goesOn(_ text: String) -> Bool { asksOn(text) || asksAboutThis(text) || asksAboutSomebody(text) }

    /// Whether they ask about somebody they haven't named, who has to be in front of them: "is he married", "what's her number". Not "how old was Einstein when he
    /// died": there the question says itself who that is.
    package static func asksAboutSomebody(_ text: String) -> Bool {
        let words = plain(text)
        return wantsToKnow(text) && zip(words, words.dropFirst()).contains { before.contains($0) && ["he", "she", "his", "her"].contains($1) }
    }
    private static let before: Set = ["is", "was", "does", "did", "has", "had", "can", "could", "will", "would", "should", "are", "were", "whats", "whens", "wheres", "whos", "hows"]

    /// Whether only what is in front of them can say what this is about: "how long do they live", "who made this". When there is more in it than that one thing, it
    /// says so itself: "why do they drive on the left in Britain".
    package static func asksAboutThis(_ text: String) -> Bool {
        let words = plain(text), pointers: Set = ["it", "they", "them", "this", "that", "these", "those"]
        guard wantsToKnow(text), !points(text), !saysTheir(text) else { return wantsToKnow(text) }
        guard pointers.contains(words.last ?? "") || zip(words, words.dropFirst()).contains(where: { (before.contains($0) || $0 == "do") && pointers.contains($1) }) else { return false }
        // What it says is what stands there, whatever that is about.
        if zip(words, words.dropFirst()).contains(where: { $0 == "it" && ["say", "says"].contains($1) }) { return true }
        return words.count { !little.contains($0) && !pointers.contains($0) && !questions.contains($0) && !Names.common.contains($0) && !filler.contains($0) } < 2
    }
    private static let little: Set = ["long", "much", "many", "old", "big", "far", "tall", "high", "often", "late", "early", "time", "kind", "sort", "else", "still", "already", "again", "really", "exactly", "ever",
                                      "yet", "my", "one", "up", "off", "whats", "whens", "hows", "whos", "wheres"]

    /// Whether something is "theirs" without a word about who they are: "what are their hours", "where do I sign up for their emails". Not "how do birds find their way".
    package static func saysTheir(_ text: String) -> Bool {
        let words = plain(text)
        guard let i = words.firstIndex(of: "their") else { return false }
        return words[..<i].allSatisfy { little.contains($0) || questions.contains($0) || Names.common.contains($0) || filler.contains($0) || before.contains($0) }
            || zip(words, words.dropFirst()).prefix(i).contains { (before.contains($0) || $0 == "do") && ["i", "you", "we", "there"].contains($1) }
    }

    /// Whether they want to hear what something says, in other words or in fewer: "summarize this", "give me the gist". That is as good as a question.
    package static func wantsToBeTold(_ text: String) -> Bool {
        var words = plain(text).drop { filler.contains($0) || isHum($0) }
        for start in [["can", "you"], ["could", "you"], ["would", "you"], ["will", "you"], ["i", "want"], ["i", "need"], ["id", "like"], ["give"], ["get"]] where words.starts(with: start) { words = words.dropFirst(start.count) }
        words = words.drop { filler.contains($0) || ["me", "us", "a", "an", "the", "quick", "short", "brief"].contains($0) }
        guard let first = words.first else { return false }
        return ["summarize", "summarise", "recap", "explain", "describe", "summary", "gist", "overview", "rundown", "tldr"].contains(first) || first == "sum" && words.contains("up") || first == "version" && text.lowercased().contains("short version")
    }

    /// Those that hardly ever begin anything else, also in the middle of what somebody says.
    private static let asking: Set = ["who", "whos", "what", "whats", "when", "whens", "where", "wheres", "how", "hows", "why", "whys"]
    private static let questions: Set = ["who", "whos", "whose", "what", "whats", "when", "whens", "where", "wheres", "which", "how", "hows", "why", "whys", "is", "are", "am", "was", "were", "does", "did", "has", "had", "should"]
    private static let subjects: Set = ["i", "you", "we", "they", "any", "anyone", "anybody", "people"]
    private static let others: Set = ["it", "this", "that", "the", "there", "he", "she", "they", "these", "those", "my"]
    /// The other little words a sentence begins with when it only tells something.
    private static let small: Set = ["a", "an", "our", "your", "his", "her", "their", "its", "im", "ive", "id", "ill", "were", "youre", "theyre", "thats", "theres", "one", "some", "no", "not", "because", "since", "maybe",
                                     "perhaps", "probably", "or", "but", "like", "about", "only", "in", "on", "at", "by", "from", "with", "to", "of", "under", "over", "before", "after", "between", "around", "if"]

    /// What they want, one after another: "open the list", "zoom in" and "save it".
    static func parts(of text: String) -> [String] {
        var rest = text.split(whereSeparator: \.isWhitespace).map(String.init), all: [String] = []
        while !rest.isEmpty {
            let one = first(of: rest.joined(separator: " "))
            all.append(one)
            rest = Array(rest.dropFirst(max(1, one.split(whereSeparator: \.isWhitespace).count)).drop { word in plain(word).allSatisfy { joins.contains($0) || filler.contains($0) } })
        }
        return all
    }

    /// As much of that as is still the same: "open the list" when "zoom in" has become "zoom out".
    static func unchanged(from old: String, to new: String) -> [String] {
        zip(parts(of: old), parts(of: new)).prefix { plain($0) == plain($1) }.map(\.0)
    }

    /// The first thing they want, when their words go on with another one: "show me my loans" of "show me my loans, and then open Taskbarn". Everything when it is
    /// only one. A name or a place in front isn't something to do: "Taskbarn, open the chat with Olu".
    package static func first(of text: String, isAnswer: Bool = false) -> String {
        let all = text.split(whereSeparator: \.isWhitespace), words = all.map { plain(String($0)).first ?? "" }
        func isJoint(_ i: Int) -> Bool { joins.contains(words[i]) || ["after", "that"].elementsEqual(words[i...].prefix(2)) || i > 0 && ["after", "that"].elementsEqual(words[(i - 1)...].prefix(2)) }
        func isWish(_ start: ArraySlice<String>) -> Bool {
            wantsToKnow(start.joined(separator: " ")) || start.indices.contains { startsWish(start[$0...]) && !(start[$0] == "go" && start[$0...].dropFirst().first == "ahead") }
        }
        var i = 1, explaining = false
        while i < words.count {
            var next = i
            while next < words.count, isJoint(next) || filler.contains(words[next]) { next += 1 }
            // "Because I copy and then paste" describes a choice until the next clause.
            if isAnswer, explains(words[(i - 1)...]) { explaining = true }
            let joint = words[i..<next]
            let isApart = ".,;:!?".contains(all[i - 1].last!) || !explaining && joint.contains { joins.contains($0) || $0 == "after" }
            if isApart, next < words.count {
                let followUp = isAnswer && !describes(words[next...]) && (asking.contains(words[next]) || joint.contains("then") || joint.contains("also")
                    || joint.contains("and") && (all[i - 1].hasSuffix(",") || words[next...].contains("too") || Safety.contains(words, ["as", "well"])))
                if startsWish(words[next...]) || followUp, isAnswer || isWish(words[..<i]) {
                    if isAnswer, Safety.refuses(all[next...].joined(separator: " ")) { return text }
                    return all[..<i].joined(separator: " ")
                }
            }
            i = max(next, i + 1)
        }
        return text
    }

    static let noes: Set = ["no", "nope", "nah"]

    /// "Where I keep my letters" describes the answer. "Where is it?" asks something else.
    static func explains(_ words: ArraySlice<String>) -> Bool {
        words.first == "because" || ["where", "when", "how", "why"].contains(words.first) && words.dropFirst().first.map(subjects.contains) == true
    }

    /// A reason describes the choice. A short phrase without a verb can still ask for something else.
    static func isReason(_ text: String, afterChoice: Bool = true) -> Bool {
        let all = plain(text), words = all.drop { filler.contains($0) || isHum($0) }
        // "No, the one with stars" replaces a choice. After "the first one" it describes that choice.
        if !afterChoice, words.starts(with: ["the", "one"]) { return false }
        if describes(words) { return true }
        // A refusal may name a different choice before explaining it.
        guard let and = words.firstIndex(of: "and"), !words[..<and].contains(where: wishes.contains) else { return false }
        return describes(words[(and + 1)...])
    }

    private static func describes(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first else { return false }
        if explains(words) { return true }
        // "Its cover too" adds something even though "its" sounds just like "it's".
        if words.last == "too" || words.suffix(2).elementsEqual(["as", "well"]) { return false }
        // The ears can join "it's the" or "I keep" into one word on the next hearing.
        if ["its", "thats", "theyre"].contains(where: first.hasPrefix) { return true }
        if first.first == "i" {
            let verb = words.prefix(3).joined().dropFirst()
            // A short noise can cling to "I". A whole word before "use", as in "instead use", is no pronoun.
            if ["keep", "use", "store", "always", "usually"].contains(where: { verb.hasPrefix($0) || first.count <= 3 && words.dropFirst().first == $0 }) { return true }
        }
        if ["it", "that", "this", "they"].contains(first), ["is", "was", "are", "were"].contains(words.dropFirst().first) { return true }
        if first == "like" { return !startsWish(words) }
        guard words.starts(with: ["the", "one"]) else { return false }
        let rest = words.dropFirst(2)
        return rest.first.map(subjects.contains) == true || !rest.contains(where: wishes.contains)
    }

    private static func withoutRequestPrefix(_ words: ArraySlice<String>) -> ArraySlice<String> {
        if ["can", "could", "would", "will"].contains(words.first), words.dropFirst().first == "you" {
            return words.dropFirst(2).drop(while: filler.contains)
        }
        return words
    }

    /// A named control comes first even when its name also occurs in the text.
    package static func asksForWords(_ text: String, on screen: Screen) -> Bool {
        let words = withoutRequestPrefix(plain(text).drop { filler.contains($0) || isHum($0) })
        guard ["select", "highlight", "mark"].contains(words.first), words.count > 1 else { return false }
        let what = words.dropFirst()
        return !what.elementsEqual(["all"]) && !Names.namesSomething(what.joined(separator: " "), on: screen)
    }

    /// A box can be described at length without a single word meant to go into it.
    package static func asksForKeyboard(_ text: String) -> Bool {
        let words = withoutRequestPrefix(plain(text).drop { filler.contains($0) || isHum($0) })
        if words.contains(where: joins.contains), dictates(text) { return false }
        if zip(words, words.dropFirst().dropLast()).contains(where: { $0 == "to" && ["type", "write", "enter"].contains($1) }) { return false }
        if ["click", "tap", "focus"].contains(words.first) { return true }
        guard let i = words.firstIndex(where: { $0 == "cursor" || $0 == "caret" }), ["in", "into", "on"].contains(words[(i + 1)...].first) else { return false }
        return !dictates(words[..<i].joined(separator: " "))
    }

    /// The place they want back. A direction or a position in the current document has no name to look for.
    package static func backTo(_ text: String) -> String? {
        var words = withoutRequestPrefix(plain(text).drop { filler.contains($0) || isHum($0) })
        while let last = words.last, filler.contains(last) { words = words.dropLast() }
        let name: ArraySlice<String>
        if words.last == "back", words.first == "bring" { name = words.dropFirst().dropLast() }
        else if words.last == "back", words.dropFirst().starts(with: ["i", "have"]) { name = words.dropFirst(3).dropLast() }
        else if words.starts(with: ["wheres", "my"]) { name = words.dropFirst(2) }
        else if words.starts(with: ["where", "is", "my"]) { name = words.dropFirst(3) }
        else {
            guard let to = words.firstIndex(of: "to"), words[..<to].last == "back" || words.first == "return", wantsOpen(text) else { return nil }
            name = words[(to + 1)...]
        }
        let place = name.drop { Names.small.contains($0) }
        guard let first = place.first, ordinal(first) == nil else { return nil }
        return place.joined(separator: " ")
    }

    static func startsWish(_ all: ArraySlice<String>) -> Bool {
        let words = withoutRequestPrefix(all)
        // In a comparison, "like" doesn't ask for a press.
        if words.first == "like", let next = words.dropFirst().first, subjects.contains(next) || ["last", "before", "always", "usual"].contains(next) { return false }
        if words.first == "zoom", ["in", "out"].contains(words.dropFirst().first) { return true }
        return words.first.map(wishes.contains) == true || destination(words) != nil || Names.making(words) != nil
    }

    /// A repeat can refer back to the last step without naming it. "Show more maps" names a different task.
    static func asksAgain(_ text: String) -> Bool {
        let words = plain(text).filter { !joins.contains($0) && !filler.contains($0) && !isHum($0) }
        let repeats: Set = ["again", "another", "more", "repeat"]
        return !repeats.isDisjoint(with: words) && words.allSatisfy { repeats.contains($0) || ["one", "once", "same", "time", "the", "do", "that", "it", "a", "bit", "little"].contains($0) }
    }

    /// Whether this is something of its own: a wish, a question, a change of mind or one more thing. "Folder" and "in this window" only end what was said before them.
    static func beginsAnew(_ text: String) -> Bool {
        let all = plain(text), words = all.drop { joins.contains($0) || filler.contains($0) || isHum($0) }
        guard let first = words.first else { return false }
        return startsWish(words) || questions.contains(first) || isCorrection(text) || couldHoldMore(text) || all[..<words.startIndex].contains { ["and", "then", "also"].contains($0) }
    }

    /// Words that begin a wish. Some of them can be things as well, like "text" and "book".
    static let wishes = orders.union(["tell", "look", "google", "pull", "log", "sign", "get", "give", "launch", "visit", "watch", "listen", "read", "ask", "answer", "call", "text", "email", "message", "post",
                                              "pay", "buy", "order", "book", "reserve", "cancel", "follow", "star", "like", "summarize", "explain", "translate"])

    /// Words that ask for nothing: "okay, thank you".
    public static func asksNothing(_ text: String) -> Bool { plain(text).allSatisfy { filler.contains($0) || isHum($0) } }

    private static let corrections: [[String]] = [["no"], ["nope"], ["not", "that"], ["not", "this"], ["wait"], ["actually"], ["i", "meant"], ["i", "mean"], ["sorry"],
                                                  ["the", "other"], ["other", "one"], ["undo"], ["put", "it", "back"]]

    /// "No, drafts" and "I meant the other one" only make sense together with what was said before.
    public static func isCorrection(_ text: String) -> Bool {
        let words = plain(text).filter { !isHum($0) }
        return corrections.contains { words.starts(with: $0) }
    }

    /// Words that say what to do, not with what.
    static let empty: Set = ["the", "a", "an", "my", "this", "that", "it", "to", "me", "of", "on", "in", "for", "from", "with", "at", "by", "and", "or", "then", "is",
                             "please", "can", "could", "would", "you", "i", "want", "like", "go", "open", "show", "click", "press", "select", "pick", "choose", "tap",
                             "hit", "take", "put", "make", "turn", "set", "one", "up", "off", "do", "let", "lets", "into", "all", "some", "um", "uh", "there", "here"]

    /// What a request usually begins with.
    static let orders: Set = Names.verbs.union([
        "turn", "set", "make", "change", "type", "write", "scroll", "close", "move", "send", "delete", "archive", "reply", "find", "search", "start", "hide", "add", "create", "copy", "paste", "undo", "redo", "save",
        "share", "mark", "flag", "mute", "print", "rename", "duplicate", "lock", "unlock", "rotate", "crop", "pause", "resume", "skip", "insert", "remove", "replace", "clear", "minimize", "enter", "quit", "export",
        "import", "download", "upload", "remind", "check", "uncheck", "pin", "snooze", "sort", "join", "leave", "increase", "decrease", "raise", "lower", "enable", "disable", "bring", "drag", "eject", "empty"])

    /// Which of the things somebody was asked about these words mean: by its name, by a part of it that no other one has, by its place, or
    /// "yes" when there is only one.
    static func choice(_ said: String, among names: [String]) -> Int? {
        guard !Safety.refuses(said) else { return nil }
        if names.count == 1, agrees(said, to: names + ["open show select choose pick take want mean meant"]) { return 0 }
        let between: Set = ["the", "a", "an", "my", "to", "in", "of", "on", "for", "from", "with", "by", "at", "i", "mean", "meant", "want", "choose", "pick", "take", "option", "number",
                            "one", "thing", "that", "thats", "its", "it", "is", "called", "named", "says", "please", "um", "uh"]
        // The card shows a number in front of each. A bare "one" is mostly the start of "the one from Theo".
        if [["number", "one"], ["option", "one"]].contains(plain(said)) { return 0 }
        // A reason can follow a choice. A comma by itself could introduce a different choice or request.
        let parts = said.split(separator: " ")
        let end = parts.indices.dropFirst().first { i in
            if parts[i].lowercased() == "because" { return true }
            guard parts[i - 1].hasSuffix(",") else { return false }
            let tail = plain(parts[i...].joined(separator: " ")).drop(while: filler.contains)
            return describes(tail)
        }
        let words = parts[..<(end ?? parts.count)].flatMap { plain(String($0).replacing(/['\u{2019}]s\b/, with: "")) }.filter { !between.contains($0) && !isHum($0) }
        // Something can be called OK. In "okay, the second one" that word means nothing.
        guard let chosen = find(words, among: names) ?? find(words.filter { !filler.contains($0) }, among: names) else { return nil }
        if let end {
            let reason = plain(parts[end...].joined(separator: " "))
            if names.indices.contains(where: { $0 != chosen && Safety.contains(reason, plain(names[$0])) }) { return nil }
        }
        return chosen
    }

    private static func find(_ words: [String], among names: [String]) -> Int? {
        guard !words.isEmpty else { return nil }
        let known = names.map { Set(plain($0)) }, fits = names.indices.filter { known[$0].isSuperset(of: words) }
        // "Drafts" is Drafts, also when the other one is called Old drafts.
        if let n = fits.count == 1 ? fits[0] : fits.first(where: { known[$0].count == Set(words).count && plain(names[$0]).count == words.count }) { return n }
        if words == ["last"], names.count > 1 { return names.count - 1 }
        let place = [["first", "1"], ["second", "two", "2"], ["third", "three", "3"]].firstIndex { words.count == 1 && $0.contains(words[0]) }
        return place.flatMap { names.indices.contains($0) ? $0 : nil }
    }

    /// Whether these words make sense without the ones before them: "play Northbound", but not "make it bigger" or "the other one".
    static func standsAlone(_ text: String, on screen: Screen? = nil) -> Bool {
        let all = plain(text)
        // A greeting before the comma can lead into a request. An "and then" joins it to the one before.
        let words = withoutRequestPrefix(screen != nil || text.contains(",") ? all.drop { filler.contains($0) || isHum($0) } : all[...])
        guard let first = words.first else { return false }
        if words.count == 1 { return screen.map { orders.contains(first) && Names.instant(text, on: $0) != nil } ?? false }
        guard words.count < all.count ? startsWish(words) : orders.contains(first) else { return false }
        return !words.contains { ["it", "that", "this", "them", "one", "ones", "other"].contains($0) }
    }

    static let yes: Set = ["yes", "y", "yeah", "yea", "ya", "yep", "yup", "sure", "right", "correct", "exactly", "absolutely", "definitely", "course", "okay", "ok", "k"]
    /// What people put around a yes without saying anything more.
    private static let around: Set = ["please", "now", "just", "do", "go", "ahead", "it", "that", "thats", "this", "them", "these", "those", "the", "one", "ones", "and", "of", "oh", "i", "thanks",
                                      "thank", "press", "click", "hit", "tap", "push"]

    /// Whether these words only talk about what a question was about. "Yes, the other one" and "okay, open Safari" say something it didn't, and
    /// "okay, did you send it?" asks something back.
    static func addsNothing(_ words: [String], to question: Set<String>) -> Bool {
        words.indices.allSatisfy { i in
            let word = words[i], before = i > 0 ? words[i - 1] : ""
            switch word {
            case "you": return before == "thank"
            case "did": return before == "i" && i == words.count - 1
            case "i" where before == "do": return false
            default: return yes.contains(word) || around.contains(word) || question.contains(word) || isHum(word)
            }
        }
    }

    /// What is left after the yes and the please. An order has its verb in front: "yes, please send it", but not "you did send it".
    static func order(in words: [String]) -> [String] {
        Array(words.drop { yes.contains($0) || isHum($0) || ["please", "oh", "and", "just", "now", "then", "thanks"].contains($0) })
    }

    static let pressing: Set = ["do", "press", "click", "hit", "tap", "push"]

    /// Whether this says yes to a question about these things, and nothing else.
    static func agrees(_ text: String, to names: [String] = []) -> Bool {
        let words = plain(text).filter { !isHum($0) }
        guard !Safety.refuses(text), addsNothing(words, to: Set(names.flatMap(plain))) else { return false }
        let first = words.first { !["please", "oh", "of", "i", "did", "and", "thats"].contains($0) }
        return first.map(yes.contains) ?? false || saysGo(words) || Safety.contains(words, ["that", "one"])
    }

    /// "Do it", "go ahead" and "press it" are a yes to anything.
    static func saysGo(_ words: [String]) -> Bool {
        let start = Array(order(in: words).prefix(2))
        return start == ["go", "ahead"] || start.count == 2 && pressing.contains(start[0]) && ["it", "that", "this"].contains(start[1])
    }

    enum Ending { case step, request, session }

    /// "Never mind" drops the request and the step that was just done, "stop" only the request. "Stop listening" ends the session.
    static func ends(_ text: String) -> Ending? {
        let words = plain(text).filter { !["okay", "ok", "please", "now", "um", "uh", "oh", "hey"].contains($0) }
        if [["stop", "listening"], ["stop", "recording"], ["thats", "all"], ["im", "done"], ["were", "done"], ["go", "to", "sleep"], ["goodbye"], ["bye"], ["thats", "it"]].contains(words) { return .session }
        return retreats(text)
    }
}

extension StringProtocol {
    func trimmingSuffix(while drop: (Character) -> Bool) -> SubSequence {
        var end = endIndex
        while end > startIndex, drop(self[index(before: end)]) { end = index(before: end) }
        return self[startIndex..<end]
    }
}
