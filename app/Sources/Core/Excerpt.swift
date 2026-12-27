/// All that a window says, in the order in which somebody would read it out.
public struct WindowText: Sendable, Equatable {
    /// A paragraph, a heading, an entry of a list, a row of a table or a message.
    public struct Line: Sendable, Equatable {
        public var words: String, isHeading: Bool
        /// Whether it can be seen without scrolling.
        public var isSeen: Bool
        /// What it is made of, in this order, when it can be seen.
        public var pieces: [Piece]
        public init(_ words: String, isHeading: Bool = false, isSeen: Bool = true, pieces: [Piece] = []) { (self.words, self.isHeading, self.isSeen, self.pieces) = (words, isHeading, isSeen, pieces) }
    }

    /// A text as the app hands it over, with where it stands. A long one goes over several rows.
    public struct Piece: Sendable, Equatable {
        public var words: String, box: Box
        /// What can be seen of the page or of the list that it is in.
        public var view: Box
        /// How the eyes find it again.
        public var key: (any Hashable & Sendable)?
        public init(_ words: String, box: Box, view: Box? = nil, key: (any Hashable & Sendable)? = nil) { (self.words, self.box, self.view, self.key) = (words, box, view ?? box, key) }
        public static func == (a: Piece, b: Piece) -> Bool { (a.words, a.box, a.view) == (b.words, b.box, b.view) }
    }

    public var app: String, title: String
    public var lines: [Line]
    /// How many of them are the text itself. What stands around it comes after that: the other messages, the side of a page and its foot.
    public var main: Int
    /// There is more of it, but the time was up.
    public var isPartial: Bool
    /// What is selected on the page in it. A text field that has the keyboard says that itself.
    public var selected: String?

    public init(app: String = "", title: String = "", lines: [Line] = [], main: Int? = nil, isPartial: Bool = false, selected: String? = nil) {
        (self.app, self.title, self.lines, self.main, self.isPartial, self.selected) = (app, title, lines, main ?? lines.count, isPartial, selected)
    }
}

/// The lines of a long text that go to the model with a question. Nobody would wait until it has read all of a long page.
public struct Excerpt: Sendable, Equatable {
    /// What stands where something was left out.
    public static let gap = "..."
    public let lines: [String]
    /// Whether somebody wants to hear what all of it says, and not one thing in it.
    public let isAboutAll: Bool
    /// The question, the text, and the sentences of it that are in these lines.
    let question: String, text: WindowText, read: [Part]

    /// `selected` is what they have selected, and that comes first. `last` is the question before this one, which may say what "and the first man" is about. `most`
    /// is how many words there is room for.
    public init(of text: WindowText, for question: String, after last: String? = nil, selected: String? = nil, most: Int = 300) {
        self.question = last.map { Speech.goesOn(question) ? question + " " + $0 : question } ?? question
        (lines, read) = Self.lines(of: text, for: self.question, selected, most)
        self.text = text
        let said = Set(Speech.plain(self.question)), asksForOne = ([Self.which, Self.atTheEnd] + Self.kinds.map(\.words)).contains { !$0.isDisjoint(with: said) }
        isAboutAll = Speech.wantsToBeTold(question) || !asksForOne && Self.isGeneral(said)
    }

    /// Whether nothing else is in a question but words about the text as a whole.
    private static func isGeneral(_ said: Set<String>) -> Bool { said.subtracting(Names.common).subtracting(atTheEnd).isSubset(of: general) }
    private static let which: Set = ["who", "whos", "whose", "whom", "where", "wheres", "which", "most", "first"]

    /// Words about the text as a whole. With nothing else in a question, somebody wants to know what it is about.
    private static let general: Set = ["summarize", "summarise", "summary", "sum", "short", "shorter", "version", "gist", "nutshell", "main", "key", "point", "points", "idea", "overview", "brief", "briefly", "recap", "tldr", "takeaway", "takeaways",
                                       "highlights", "explain", "understand", "describe", "break", "down", "tell", "give", "read", "reading", "write", "written", "say", "says", "said", "saying", "talk", "talking", "mean", "means", "page", "article",
                                       "text", "document", "window", "screen", "site", "website", "email", "message", "story", "content", "contents", "thing", "things", "anything", "something", "everything", "important", "interesting", "worth",
                                       "whole", "all", "quick", "quickly", "simple", "plain", "english", "words", "sentence", "sentences", "how", "why", "whats", "thats", "am", "were", "been", "should", "us", "help", "looking", "look", "know", "need",
                                       "want", "like", "some", "any", "more", "most", "these", "those", "one", "two", "three", "few", "get", "got", "going", "happening", "take", "kind"]
    /// What the answer has in it, whatever else was asked: a time, a price, a reason, or at least a number.
    private static let number: UInt64 = 1 << 63, time: UInt64 = 1 << 62, price: UInt64 = 1 << 61, reason: UInt64 = 1 << 60
    private static let kinds: [(words: Set<String>, kind: UInt64)] = [
        (["when", "time", "times", "date", "day", "hours", "early", "late", "soon", "until", "deadline"], time), (["much", "cost", "costs", "price", "prices", "pay", "expensive", "cheap", "fee", "fees"], price),
        (["many", "long", "often", "old", "far", "big", "large", "high", "tall", "number", "percent", "size"], number), (["why", "reason", "cause"], reason)]
    static let times: Set = ["am", "pm", "noon", "midnight", "today", "tomorrow", "yesterday", "ago", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mon", "tue", "wed", "thu", "fri", "sat", "sun",
                                     "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec"]
    private static let reasons: Set = ["because", "since", "reason", "reasons", "due", "cause", "caused", "causes", "therefore", "avoid"]
    /// "Closes" and "closing" are the same as "close".
    private static let endings: Set = ["", "e", "s", "es", "d", "ed", "r", "er", "ers", "ing", "ings", "y", "ies", "ied"]
    private static let pointers: Set = ["he", "she", "it", "they", "his", "her", "its", "their", "this", "that", "these", "those"]
    /// The newest is often at the end, like in a chat.
    private static let atTheEnd: Set = ["last", "latest", "newest", "recent", "end", "final", "finally", "bottom", "conclusion"]

    /// A line, or a sentence of a long one.
    struct Part: Sendable, Equatable {
        /// Two that follow each other in the window have numbers that do so too.
        var number: Int
        var words: Substring, line: Int, size: Int, isHeading: Bool, isStart: Bool
        /// The number of the heading that it stands under, and that of the first row of its table, which says what the columns are.
        var heading: Int?, columns: Int?
        var isSeen = false
        /// Which of the words that were asked for are in it, one bit for each. The last bits stand for a number, a time, a price and a reason.
        var found: UInt64 = 0
        /// Those it only has something like, such as "planet" for "plane".
        var alike: UInt64 = 0
    }

    /// The sentence that has the most to do with a question, with the heading it stands under. Nil when none of what they ask about is in the text, or when they
    /// ask about all of it: "what does it say".
    public static func best(in text: WindowText, for question: String) -> String? {
        let (asked, kinds, little) = words(of: question), wanted = Array(asked.prefix(60))
        guard !asked.isSubset(of: little) else { return nil }
        var parts = split(text.lines)
        find(wanted, in: &parts)
        let scores = scores(of: parts, wanted, kinds)
        let telling = wanted.indices.reduce(UInt64(0)) { little.contains(wanted[$1]) ? $0 : $0 | 1 << UInt64($1) }
        guard let i = scores.indices.filter({ (parts[$0].found | parts[$0].alike) & telling != 0 }).max(by: { (scores[$0], $1) < (scores[$1], $0) }) else { return nil }
        // A heading says what it is about, and what comes right below it says something.
        let below = parts[i].isHeading && i + 1 < parts.count && !parts[i + 1].isHeading ? i + 1 : i, heading = parts[below].heading.map { "\(parts[$0].words): " } ?? ""
        return (heading + parts[below].words).split { $0.isWhitespace || $0 == "\"" }.prefix(40).joined(separator: " ")
    }

    /// Whether the answer to a question can be in a text at all. At least one of the words that say what it is about has to be in there. "How much does he want
    /// for it" has no such words, so only reading it can tell.
    public static func mayAnswer(_ question: String, in text: WindowText) -> Bool {
        let (asked, _, little) = words(of: question)
        return asked.isSubset(of: little) || best(in: text, for: question) != nil
    }

    /// The words of a question that are worth looking for, what the answer may have in it, and the words that only say so: "when" alone is in no way about the
    /// time that stands there.
    private static func words(of question: String) -> (asked: Set<String>, kinds: UInt64, little: Set<String>) {
        let all = Set(Speech.plain(question)), kinds = kinds.filter { !$0.words.isDisjoint(with: all) }
        return (all.subtracting(Names.common).subtracting(general).subtracting(atTheEnd), kinds.reduce(0) { $0 | $1.kind }, kinds.reduce([]) { $0.union($1.words) })
    }

    private static func lines(of text: WindowText, for question: String, _ selected: String?, _ most: Int) -> (lines: [String], read: [Part]) {
        let chosen = (selected ?? "").split(whereSeparator: \.isNewline).filter { size(of: $0) > 0 }.map { WindowText.Line(String($0)) }
        let said = Set(Speech.plain(question)), asked = said.subtracting(Names.common), isGeneral = isGeneral(said)
        // "Summarize this" is about what is selected, when that is enough to be meant.
        if isGeneral, size(of: chosen) > 30 { return (lines(of: WindowText(lines: chosen), for: question, nil, most).lines, []) }
        var first = Choice(split(chosen), room: most * 2 / 5)
        for i in first.parts.indices where !first.take(i) { break }
        let front = chosen.isEmpty ? [] : first.lines(isPartial: true), room = most - (most * 2 / 5 - first.left)
        if size(of: text.lines) <= room { return (front + text.lines.map(\.words) + (text.isPartial ? [gap] : []), split(text.lines)) }

        // What is selected is worth looking for as well. The sentences around it say what it means.
        let more = Set(chosen.flatMap { Speech.plain($0.words) }).subtracting(Names.common).subtracting(asked).sorted { ($1.count, $0) < ($0.count, $1) }
        let wanted = Array((asked.sorted() + more).prefix(60)), kinds = kinds.filter { !$0.words.isDisjoint(with: said) }.reduce(0) { $0 | $1.kind }
        var out = Choice(split(text.lines), room: room)
        find(wanted, in: &out.parts)
        let parts = out.parts, main = 0..<(parts.firstIndex { $0.line >= text.main } ?? parts.count)
        // Headings that have only words they said, like "Key points" for "what are the key points". What a page is called stands all over it, so that doesn't tell.
        let named = parts.indices.filter { i in
            guard parts[i].isHeading, parts[i].size < 8, case let words = Set(Speech.plain(String(parts[i].words))).subtracting(Names.common), !words.isEmpty, words.isSubset(of: asked) else { return false }
            return parts.count { $0.found & parts[i].found == parts[i].found } * 10 < parts.count
        }
        let scores = scores(of: parts, wanted, kinds), isOverview = isGeneral && chosen.isEmpty && named.isEmpty && kinds == 0 || scores.allSatisfy { $0 == 0 }
        for i in main where room - out.left < room / (isOverview ? 3 : 6) { if !out.take(i) { break } }
        if !said.isDisjoint(with: atTheEnd) { for i in main.reversed() where out.left > room / 2 { if !out.take(i) { break } } }
        for heading in named { for i in heading..<min(heading + 8, parts.count) where out.left > room / 2 { out.take(i) } }
        if isOverview { out.spread(over: main) } else {
            let best = scores.indices.filter { scores[$0] > 0 }.sorted { (scores[$1], $0) < (scores[$0], $1) }
            // What is nearly as good as the best is worth more than what stands around that.
            for i in best where scores[i] > scores[best[0]] * 0.8 { if out.take(i) { out.take(above: i) } }
            for i in best where out.left > 0 { out.take(around: i) }
            for i in parts.indices where parts[i].isSeen { out.take(i) }
        }
        for i in main { out.take(i) }
        return (front + out.lines(isPartial: text.isPartial), out.taken.sorted().map { parts[$0] })
    }

    /// Those that were taken, for as long as there is room.
    private struct Choice {
        var parts: [Part], left: Int, taken = Set<Int>()
        init(_ parts: [Part], room: Int) { (self.parts, left) = (parts, room) }

        /// False when there is no more room for it.
        @discardableResult mutating func take(_ i: Int) -> Bool {
            if taken.contains(i) { return true }
            guard parts[i].size <= left else { return false }
            taken.insert(i)
            left -= parts[i].size
            return true
        }

        /// What it is under, and the sentence before "His device had a ripcord", which says whose.
        mutating func take(above i: Int) {
            for above in [parts[i].heading, parts[i].columns].compactMap(\.self) where parts[above].size < 30 { take(above) }
            if i > 0, parts[i - 1].line == parts[i].line, let first = Speech.plain(String(parts[i].words.prefix { $0 != " " })).first, Excerpt.pointers.contains(first) { take(i - 1) }
        }

        /// This one with what it takes to understand it: the heading, the rest of a short paragraph or how a long one begins, and what stands next to it.
        mutating func take(around i: Int) {
            guard take(i) else { return }
            take(above: i)
            let line = parts[i].line, from = parts[..<i].lastIndex { $0.line != line }.map { $0 + 1 } ?? 0, to = parts[i...].firstIndex { $0.line != line } ?? parts.count
            if parts[from..<to].reduce(0, { $0 + $1.size }) <= max(left / 2, 60) { for i in from..<to { take(i) } } else { take(from) }
            for near in [i + 1, i - 1] where parts.indices.contains(near) && parts[near].size < 40 { take(near) }
        }

        /// As many of these as there is room for, from everywhere in the text.
        private mutating func take(evenly all: [Int], room: Int) {
            let size = all.reduce(0) { $0 + parts[$1].size }, count = size <= room ? all.count : all.count * room / size
            for i in 0..<count { take(all[i * all.count / count]) }
        }

        /// What it is about: the headings, and then the first sentences under them. Without any, the sentences that paragraphs begin with.
        mutating func spread(over all: Range<Int>) {
            let headings = all.filter { parts[$0].isHeading && !taken.contains($0) }, starts = all.filter { parts[$0].isStart }
            if headings.count > 2 {
                take(evenly: headings, room: left / 2)
                // What a picture shows and "See also: Kites" often come before the first real sentence.
                var first: [Int: Int] = [:]
                for i in starts { if let heading = parts[i].heading, taken.contains(heading), first[heading].map({ !isSentence($0) && isSentence(i) }) ?? true { first[heading] = i } }
                take(evenly: first.values.filter { !taken.contains($0) }.sorted(), room: left)
            }
            take(evenly: starts.filter { !taken.contains($0) && parts[$0].size > 7 }, room: left)
        }
        private func isSentence(_ i: Int) -> Bool { parts[i].words.utf8.last.map(Excerpt.ends.contains) ?? false }

        func lines(isPartial: Bool) -> [String] {
            var out: [String] = [], last = -1
            for i in taken.sorted() {
                if last >= 0, parts[last].line == parts[i].line { out[out.count - 1] += (i > last + 1 ? " \(gap) " : " ") + parts[i].words } else {
                    if i > last + 1 { out.append(gap) }
                    out.append(String(parts[i].words))
                }
                last = i
            }
            return last < parts.count - 1 || isPartial ? out + [gap] : out
        }
    }

    // MARK: pieces

    /// A full stop, a question mark and an exclamation mark.
    private static let ends: [UInt8] = [0x2E, 0x3F, 0x21]

    /// How long the model takes for it, in words. Some languages don't put spaces between them, and an address is more than a word.
    private static func size(of text: some StringProtocol) -> Int {
        var spaces = 0, all = 0
        for letter in text.utf8 { (spaces, all) = (spaces + (letter == 0x20 ? 1 : 0), all + 1) }
        return all == 0 ? 0 : max(spaces + 1, all / 6)
    }
    private static func size(of lines: [WindowText.Line]) -> Int { lines.reduce(0) { $0 + size(of: $1.words) } }

    /// Long lines are cut between two sentences, so that not all of a long paragraph has to be read for one of them.
    private static func split(_ lines: [WindowText.Line]) -> [Part] {
        var out: [Part] = [], heading: Int?, columns: Int?
        for (i, line) in lines.enumerated() {
            let bytes = line.words.utf8, isLong = !line.isHeading && size(of: line.words) > 25
            columns = bytes.contains(0x7C) ? columns ?? out.count : nil
            var from = bytes.startIndex, word = from, last: UInt8 = 0, count = 0
            func add(_ words: Substring) {
                out.append(Part(number: out.count, words: words, line: i, size: size(of: words), isHeading: line.isHeading, isStart: out.last?.line != i && !line.isHeading, heading: line.isHeading ? nil : heading, columns: columns, isSeen: line.isSeen))
            }
            if isLong {
                for at in bytes.indices {
                    count += 1
                    if bytes[at] == 0x20 {
                        // Behind a sentence, but not behind "St." or "U.S.", or where there is no end in sight.
                        let isShort = 0x41...0x5A ~= bytes[word] && 3...4 ~= bytes.distance(from: word, to: at)
                        if count > 60 && ends.contains(last) && !isShort || count > 400 {
                            add(line.words[from..<at])
                            (from, count) = (bytes.index(after: at), 0)
                        }
                        word = bytes.index(after: at)
                    }
                    last = bytes[at]
                }
            }
            if from < bytes.endIndex { add(line.words[from...]) }
            if line.isHeading { heading = out.count - 1 }
        }
        return out
    }

    // MARK: what was asked for

    /// Marks which of these words are in which part. A text can have a million letters, so every word is only compared once.
    private static func find(_ wanted: [String], in parts: inout [Part]) {
        var known: [String: (same: UInt64, alike: UInt64)] = [:], word: [UInt8] = []
        func isDigit(_ letter: UInt8?) -> Bool { letter.map { 0x30...0x39 ~= $0 } ?? false }
        func compare(_ one: String) -> (same: UInt64, alike: UInt64) {
            var out = (same: UInt64(0), alike: UInt64(0))
            // A long dash can stand between two words.
            for word in one.utf8.contains(where: { $0 >= 0x80 }) ? Speech.plain(one) : [one] {
                // Without the numbers in front, as in "7pm".
                let isTime = times.contains(String(word.drop(while: \.isNumber)))
                out.same |= (isDigit(word.utf8.first) ? number : 0) | (isTime ? time : 0) | (reasons.contains(word) ? reason : 0)
                // 2019 is not 2018.
                for (i, other) in wanted.enumerated() where other == word || !isDigit(other.utf8.first) && Names.areAlike(other, word) {
                    let same = zip(other, word).prefix { $0 == $1 }.count
                    if [other, word].allSatisfy({ endings.contains(String($0.dropFirst(same))) }) { out.same |= 1 << UInt64(i) } else { out.alike |= 1 << UInt64(i) }
                }
            }
            return out
        }
        for i in parts.indices {
            var last: UInt8 = 0
            func end() {
                guard !word.isEmpty else { return }
                let one = String(decoding: word, as: UTF8.self), marks = known[one] ?? compare(one)
                word.removeAll(keepingCapacity: true)
                known[one] = marks
                parts[i].found |= marks.same
                parts[i].alike |= marks.alike
            }
            for letter in parts[i].words.utf8 {
                // "18:30", and "$" and the signs of other countries: U+00A3, U+00A5 and those behind U+20A0.
                if last == 0x3A, isDigit(letter), word.isEmpty { parts[i].found |= time }
                if letter == 0x24 || last == 0xC2 && [0xA3, 0xA5].contains(letter) || last == 0x82 && 0xA0...0xBF ~= letter { parts[i].found |= price }
                switch letter {
                case 0x61...0x7A, 0x30...0x39, 0x80...: word.append(letter)
                case 0x41...0x5A: word.append(letter + 32)
                case 0x27: break
                default: end()
                }
                last = letter
            }
            end()
        }
    }

    /// How much each part has to do with the question. Rare words say more than common ones, and those in the heading above it or in the lines around it count
    /// for something too.
    private static func scores(of parts: [Part], _ wanted: [String], _ kinds: UInt64) -> [Double] {
        let little = Self.kinds.reduce(general.union(atTheEnd)) { $0.union($1.words) }
        func weights(_ found: (Part) -> UInt64) -> (UInt64) -> Double {
            let all = wanted.indices.map { i -> Double in
                let count = parts.count { found($0) & (1 << UInt64(i)) != 0 }, rarity = count == 0 ? 0 : Int.bitWidth - (parts.count / count).leadingZeroBitCount
                return Double(rarity) * (little.contains(wanted[i]) ? 0.3 : 1)
            }
            return { found in all.indices.reduce(0) { $0 + (found & (1 << UInt64($1)) == 0 ? 0 : all[$1]) } }
        }
        // "World" is like "word", but that doesn't make "word" any less rare.
        let weight = weights(\.found), looseWeight = weights { $0.found | $0.alike }
        return parts.indices.map { i in
            let own = parts[i].found, above = parts[i].heading.map { parts[$0].found } ?? 0
            let near = (i > 0 ? parts[i - 1].found : 0) | (i + 1 < parts.count ? parts[i + 1].found : 0)
            let words = weight(own) + weight(above & ~own) / 2 + looseWeight(parts[i].alike & ~own & ~above) / 2 + weight(near & ~above & ~own) / 4
            let all = words + (own & kinds != 0 ? 1.5 : kinds != 0 && own & number != 0 ? 0.5 : 0)
            return all == 0 ? 0 : all + (parts[i].isSeen ? 0.25 : 0)
        }
    }
}
