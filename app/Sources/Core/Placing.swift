/// Where in a text new words go. The model says which place it is, and plain code finds it and sees to what has to stand in between.
public struct Place: Sendable, Hashable {
    public enum Spot: Sendable, Hashable {
        /// Where the cursor is, or in place of what is selected.
        case cursor, start, end
        /// Right next to something that is written there.
        case before(String), after(String)
        /// At one end of the line that has these words, or of the sentence when they are a whole one.
        case startOf(String), endOf(String)
        case instead(String)
        /// What they mean isn't in this text.
        case nowhere

        /// What is written there and says where it is.
        var quote: String? {
            switch self {
            case .before(let quote), .after(let quote), .startOf(let quote), .endOf(let quote), .instead(let quote): quote
            case .cursor, .start, .end, .nowhere: nil
            }
        }
    }
    public var spot = Spot.cursor
    /// They get a line of their own.
    public var isLine = false
    /// Where in the text the words begin that it goes by, when they are there several times. Counted in UTF-16. Without it, it is the closest to the cursor.
    public var near: Int?

    public static let cursor = Place()
    /// How likely a place has to be. Below that the app asks.
    public static let enough = 0.45

    public init(_ spot: Spot = .cursor, isLine: Bool = false) { (self.spot, self.isLine) = (spot, isLine) }

    /// What the model calls it. `words` are those it goes by, or something shorter for them.
    func name(_ words: String) -> String {
        switch spot {
        case .cursor: isLine ? "on a new line" : "at the cursor"
        case .start: "at the start of the text"
        case .end: isLine ? "on a new line at the end of the text" : "at the end of the text"
        case .before: (isLine ? "on a line above " : "before ") + words
        case .after: (isLine ? "on a line below " : "after ") + words
        case .startOf: "at the start of the line " + words
        case .endOf: "at the end of the line " + words
        case .instead: "instead of " + words
        case .nowhere: "nowhere, because what they mean isn't there"
        }
    }

    /// All that the model may call it, first what it was taught. There are many ways to say where something goes, "under" or "below", "the end" or "the very
    /// bottom", and whichever it takes counts for the place it means.
    func names(_ words: String) -> [String] {
        func ways(_ ends: [String]) -> [String] { ends.flatMap { ["at the \($0)", "at the very \($0)"] }.flatMap { ["\($0) of the text", $0] }.map { isLine ? "on a new line " + $0 : $0 } }
        let others = switch spot {
        case .start: ways(["start", "top", "beginning"])
        case .end: ways(["end", "bottom"])
        case .before where isLine: ["on a new line above", "on a new line before", "on a line before", "above"].map { "\($0) \(words)" }
        case .after where isLine: ["on a new line below", "on a new line after", "on a new line under", "on a line under", "on a line after", "below", "under"].map { "\($0) \(words)" }
        case .nowhere: ["nowhere"]
        case .cursor, .before, .after, .startOf, .endOf, .instead: [String]()
        }
        return [name(words)] + others.filter { $0 != name(words) }
    }

    /// What to call it in a sentence, with as much of the quote as is needed to know it by.
    public var called: String { name("\"\(Page.line(spot.quote ?? "", 60))\"") }
    /// The same on a button, where there is only room for the first words of a long quote.
    public var short: String {
        func with(_ start: String) -> String { start + " \"\(Page.opening(spot.quote ?? "", 27 - start.count))\"" }
        return switch spot {
        case .cursor: isLine ? "on a new line" : "at the cursor"
        case .start: "at the start"
        case .end: isLine ? "on a new line at the end" : "at the end"
        case .before: with(isLine ? "above" : "before")
        case .after: with(isLine ? "below" : "after")
        case .startOf: with("at the start of")
        case .endOf: with("at the end of")
        case .instead: with("instead of")
        case .nowhere: name("")
        }
    }
    /// The same behind what was written there. Where the cursor was needs no words.
    var told: String { spot == .cursor && !isLine ? "" : " " + called }

    /// Whether they want something else in place of words that aren't in the text.
    public func isMissing(in text: String) -> Bool {
        switch spot {
        case .nowhere: true
        case .instead(let quote): Passage.find(quote, in: text) == nil
        default: false
        }
    }

    /// Whether the words it goes by aren't in this part of the text.
    public func isElsewhere(than text: String) -> Bool { spot.quote.map { Passage.find($0, in: text) == nil } ?? false }

    /// The same place, and which of the words it goes by when they are there several times.
    public func settled(by said: String, in text: String, cursor: Int?) -> Place {
        guard near == nil else { return self }
        let isAtLine = switch spot { case .startOf, .endOf: true; default: isLine }
        var place = self
        place.near = spot.quote.flatMap { Passage.meant($0, in: text, said: said, cursor: cursor, isLine: isAtLine) }.map { text.utf16.distance(from: text.startIndex, to: $0.lowerBound) }
        return place
    }

    /// Whether they never pointed at the words that would go: they said none of them, by name or by number, and haven't selected them either.
    /// `new` is what would stand there instead, in this field.
    func isGuess(from said: String, writing new: String, in field: Control, on screen: Screen) -> Bool {
        guard case .instead(let old) = spot else { return false }
        let text = screen.text(in: field), isThere = field.id == screen.focus
        func names(_ words: [String]) -> [String] { let names = words.filter { !Names.common.contains($0) }; return names.isEmpty ? words : names }
        let words = Speech.plain(said), gone = names(Speech.plain(old))
        // A line they called by its number is what they pointed at, but not just anything that is in it.
        if Speech.lines(in: said, of: text, at: isThere ? screen.cursor?.lowerBound : nil).contains(where: { names(Speech.plain($0.name)) == gone }) { return false }
        if isThere, screen.selected.flatMap({ Passage.find(old, in: $0) }) != nil { return false }
        if gone.contains(where: { word in words.contains { $0 == word || !Names.common.contains($0) && Names.areAlike($0, word) } }) { return false }
        // "Change this to Friday", and that is where the cursor is.
        guard isThere, let here = screen.placedCursor, let place = Passage.find(old, in: text, near: near ?? here), Speech.pointsHere(said, writing: new) else { return true }
        let cursor = text.utf16.index(text.startIndex, offsetBy: here, limitedBy: text.endIndex) ?? text.endIndex
        return text[min(cursor, place.lowerBound)..<max(cursor, place.upperBound)].contains(where: \.isNewline)
    }

    /// Every place in a text, or in certain parts of it, and what the model calls it. `isBegun` says that the name only has the beginning of a quote.
    /// When they say themselves that it is about a sentence or a paragraph, that is what counts.
    public static func all(in text: String, _ parts: [Range<String.Index>]? = nil, said: String = "", hasSelection: Bool = false) -> [(name: String, place: Place, isBegun: Bool)] {
        var out: [(name: String, place: Place, isBegun: Bool)] = [], known: Set<String> = []
        func add(_ name: String, _ places: [Place], isBegun: Bool = false) {
            for place in places { for one in place.names(name) where known.insert(one).inserted { out.append((one, place, isBegun)) } }
        }
        func add(_ names: String, between line: Range<String.Index>) {
            guard known.insert("between " + names).inserted else { return }
            // There can be several lines like the first one, and only one of them is in front of the other.
            var place = Place(.after(String(text[line])), isLine: true)
            place.near = text.utf16.distance(from: text.startIndex, to: line.lowerBound)
            out.append(("between " + names, place, false))
        }
        if hasSelection { out.append(("instead of what is selected", .cursor, false)) } else { add("", [.cursor]) }
        add("", [Place(isLine: true), Place(.end), Place(.end, isLine: true), Place(.start), Place(.start, isLine: true), Place(.nowhere)])
        /// The line that begins or ends like this is one to write below or above.
        func nextLines(_ quote: String) -> [Place] { [Place(.after(quote), isLine: true), Place(.before(quote), isLine: true)] }
        let extent = Speech.extent(in: said)
        func places(_ one: Passage.Sentence, as kind: String) -> [Place] {
            let quote = String(text[one.words]), isParagraph = kind == "paragraph"
            return [Place(.instead(isParagraph ? String(text[one.line]) : quote)), Place(.after(quote), isLine: isParagraph), Place(.before(quote), isLine: isParagraph)]
        }
        func add(_ name: String, _ one: Passage.Sentence, as kind: String = "sentence") {
            let named = places(one, as: kind), meant = places(one, as: extent ?? kind)
            // To write above or below something is the same whatever that is called.
            for (i, place) in named.enumerated() { for one in place.names(name) where known.insert(one).inserted { out.append((one, i > 0 && extent == "sentence" ? place : meant[i], true)) } }
            if kind == "sentence", one.words.lowerBound == one.line.lowerBound || one.words.upperBound == one.line.upperBound { add(name, nextLines(String(text[one.words])), isBegun: true) }
        }
        // Whole sentences and paragraphs can be quoted from the start, however long they are.
        let all = parts ?? [text.startIndex..<text.endIndex], sentences = Passage.all(of: text, in: all), wholes = sentences + Passage.paragraphs(of: sentences), long = Passage.titles(of: wholes.map(\.seen), in: text, least: 9), runs = Passage.runs(of: text, in: all)
        // A line that begins with the sentence they mean is called the same as that sentence.
        let meant = wholes.map { one in extent == "sentence" && one.isLine ? sentences.first { $0.line == one.line } ?? one : one }
        let titled = Dictionary(zip(long, meant)) { a, _ in a }
        let starts = Set(sentences.map(\.words.lowerBound))
        for (run, isAtEnd) in runs where titled[Page.line(String(text[run]), .max)] == nil {
            let quote = String(text[run]), places = [Place(.instead(quote)), Place(.after(quote)), Place(.before(quote))]
            for one in Passage.spellings(of: run, in: text, isStart: starts.contains(run.lowerBound)) { add("\"\(one)\"", places + (isAtEnd ? nextLines(quote) : [])) }
        }
        for title in Set(long).sorted() { for one in Passage.spellings(of: title.startIndex..<title.endIndex, in: title, isStart: true) { add("\"\(one)\"", titled[title]!) } }
        // Whole lines, as much of them as has been read.
        let lines = all.flatMap { text[$0].split(whereSeparator: \.isNewline) }.filter { $0.contains(where: Passage.isWord) }.map { $0.startIndex..<$0.endIndex }
        for (title, line) in zip(Passage.titles(of: lines, in: text), lines) {
            let quote = String(text[line])
            for one in Passage.spellings(of: title.startIndex..<title.endIndex, in: title, isStart: true) { add("\"\(one)\"", nextLines(quote) + [Place(.endOf(quote)), Place(.startOf(quote))], isBegun: true) }
        }
        // Between two things of a list.
        for (line, next) in zip(lines, lines.dropFirst()) {
            let words = [line, next].map { Passage.titles(of: [$0], in: text, least: 9)[0] }
            if !words.contains(where: { $0.hasSuffix("\u{2026}") }) { add("\"\(words[0])\" and \"\(words[1])\"", between: line) }
        }
        // "That line", "that sentence" or "the whole paragraph" says how much of it is meant.
        for (title, whole) in zip(Passage.titles(of: wholes.map(\.seen), in: text), meant) { add("the line \"\(title)\"", [places(whole, as: extent ?? "sentence")[0]], isBegun: true) }
        for (title, one) in zip(Passage.titles(of: sentences.map(\.seen), in: text), sentences) {
            add("the sentence \"\(title)\"", one)
            add("the paragraph with \"\(title)\"", one, as: "paragraph")
        }
        return out
    }
}

/// Where exactly new words go in a text, and what has to stand between them and what is written there already.
public struct Fit: Sendable, Equatable {
    /// The part of the text they take the place of, which is empty when nothing goes. Counted in UTF-16, like everything macOS says about a text.
    public var at: Range<Int>
    /// All that has to be typed there, and how much of it stands behind the words.
    public var text: String, rest = 0

    /// Signs that end a line of prose, and those that end a sentence.
    private static let closing = ".!?:\u{2026}", ending = ".!?\u{2026}"
    /// Words that go on with a sentence. Behind "Priya, Mark" they aren't one more name.
    private static let joining: Set = ["and", "or", "but", "with", "without", "at", "on", "in", "by", "for", "from", "to", "of", "about", "as", "than", "because", "when", "while", "if", "so", "that", "which", "who", "where", "after", "before", "until", "since"]

    private static func isBreak(_ unit: UInt16) -> Bool { [10, 11, 12, 13, 0x85, 0x2028, 0x2029].contains(unit) }
    private static func letter(_ unit: UInt16) -> Character? { Unicode.Scalar(unit).map(Character.init) }
    private static func isBlank(_ unit: UInt16) -> Bool { letter(unit)?.isWhitespace ?? false }
    private static func isOne(_ unit: UInt16, of signs: String) -> Bool { letter(unit).map(signs.contains) ?? false }

    /// Whether a space has to stand between two pieces of text. A sign can belong to what is in front of it or to what comes behind it: "(", "$" and the
    /// first of two quotation marks to the next word, "," and the second one to the last word, and the line in "well-known" to both.
    private static func areApart<A: StringProtocol, B: StringProtocol>(_ old: A, _ next: B) -> Bool {
        guard let a = old.last, let b = next.first, !a.isWhitespace, !b.isWhitespace else { return false }
        let before = old.dropLast().last, after = next.dropFirst().first, ends = ".,;:!?)]}>%\u{2019}\u{201D}\u{BB}\u{2026}\u{B0}", starts = "([{<\u{201C}\u{2018}\u{201E}\u{AB}\u{BF}\u{A1}#@$\u{A3}\u{20AC}_/\\~*"
        let opens = starts.contains(a) || "\"'".contains(a) && before.map { $0.isWhitespace || starts.contains($0) } ?? true || "-\u{2013}+=&|".contains(a) && before.map(Passage.isWord) ?? false
        let closes = ends.contains(b) || "\"'".contains(b) && after.map { $0.isWhitespace || ends.contains($0) } ?? true || "-\u{2013}+=&|/\\_".contains(b) && after.map(Passage.isWord) ?? false
        return !opens && !closes
    }

    /// With a capital at the start, unless the first word has its own way to be written, like "iPhone".
    private static func capital(_ words: String) -> String {
        let word = words.prefix { !$0.isWhitespace }, bare = word[..<(word.lastIndex(where: Passage.isWord).map(word.index(after:)) ?? word.startIndex)]
        guard let first = words.first, first.isLowercase, bare.allSatisfy({ $0.isLowercase || "'\u{2019}-".contains($0) }) else { return words }
        return first.uppercased() + words.dropFirst()
    }

    /// Nil when they simply go where the cursor is. `takesLines` means that a line break can be written there.
    public init?(_ words: String, in text: String, selected: Range<Int>, place: Place, takesLines: Bool) {
        var words = words
        let all = Array(text.utf16)
        guard let first = words.first, let last = words.last, selected.lowerBound >= 0, selected.upperBound <= all.count, !all.allSatisfy(Self.isBlank) else { return nil }
        func index(_ place: Int) -> String.Index { text.utf16.index(text.startIndex, offsetBy: place) }
        func offset(_ index: String.Index) -> Int { text.utf16.distance(from: text.startIndex, to: index) }
        /// The line around a place, without its end.
        func line(at place: Int) -> Range<Int> { (all[..<place].lastIndex(where: Self.isBreak).map { $0 + 1 } ?? 0)..<(all[place...].firstIndex(where: Self.isBreak) ?? all.count) }
        func isEmpty(_ line: Range<Int>) -> Bool { all[line].allSatisfy(Self.isBlank) }
        /// The last letter or sign in there, and the first.
        func end(of part: Range<Int>) -> Int? { all[part].lastIndex { !Self.isBlank($0) } }
        func start(of part: Range<Int>) -> Int? { all[part].firstIndex { !Self.isBlank($0) } }
        func sentences(at place: Int) -> [(words: Range<String.Index>, end: String.Index)] { let line = line(at: place); return Passage.sentences(of: text[index(line.lowerBound)..<index(line.upperBound)]) }

        // An app opens a document with the cursor before the first word, and a line below doesn't go in front of all of it.
        // A sign alone never gets a line of its own, though, and takes nothing's place.
        let hasWords = words.contains(where: Passage.isWord), opens = place.isLine && selected == 0..<0 && !isEmpty(line(at: 0))
        var spot = place.spot == .cursor && opens ? .end : place.spot
        let named = spot.quote.flatMap { Passage.find($0, in: text, near: place.near ?? selected.lowerBound) }.map { offset($0.lowerBound)..<offset($0.upperBound) }
        // It may have gone in the meantime.
        if spot.quote != nil, named == nil { spot = .cursor }

        // What they take the place of. A line break or a space at the ends of what is selected stays.
        let isInstead = if case .instead = spot { true } else { false }, isOver = spot == .cursor && place.spot == .cursor && !place.isLine && hasWords
        if let old = isInstead ? named : isOver ? start(of: selected).map({ $0..<(end(of: selected)! + 1) }) : nil {
            let gone = Passage.covered(by: words, at: index(old.lowerBound)..<index(old.upperBound), in: text)
            (at, self.text) = (offset(gone.lowerBound)..<offset(gone.upperBound), words)
            // Whoever starts all over writes it the way they like.
            guard !isEmpty(0..<at.lowerBound) || !isEmpty(at.upperBound..<all.count) else { return }
            // What began with a capital at the start of a line or a sentence still does, unless the new word has its own way to be written, like "iPhone".
            let isStart = sentences(at: at.lowerBound).contains { $0.words.contains(gone.lowerBound) && !text[$0.words.lowerBound..<gone.lowerBound].contains(where: \.isLetter) }
            if isStart, text[gone].first!.isUppercase { self.text = Self.capital(words) }
            // And a sentence ends with one sign, not with two or none.
            if Self.ending.contains(last), all[at.upperBound...].first.map({ Self.isOne($0, of: Self.ending) }) ?? false { at = at.lowerBound..<(at.upperBound + 1) }
            if text[gone].last == ".", !".,;:!?\u{2026}".contains(last) { self.text += "." }
            if at.upperBound == offset(gone.upperBound) { at = at.lowerBound..<offset(Passage.withPoint(gone, in: text).upperBound) }
            return
        }

        /// All of the sentence they named, or of several, with the sign that ends it. Nil when it isn't a whole one.
        let sentence = named.flatMap { named in Passage.whole(index(named.lowerBound)..<index(named.upperBound), in: text).flatMap { $0.isEnded ? named.lowerBound..<offset($0.place.upperBound) : nil } }
        var at: Range<Int>
        switch spot {
        // What is selected stays, except for a space, or there is nothing selected at all.
        case .cursor, .instead, .nowhere:
            let last = end(of: selected).map { $0 + 1 } ?? selected.lowerBound
            at = last..<(isOver ? all[selected].firstIndex(where: Self.isBreak) ?? selected.upperBound : last)
        case .start: at = 0..<0
        // Empty lines at the end stay where they are, below.
        case .end: at = (end(of: all.indices)! + 1)..<(end(of: all.indices)! + 1)
        case .before: at = named!.lowerBound..<named!.lowerBound
        case .after: at = (sentence ?? named!).upperBound..<(sentence ?? named!).upperBound
        case .startOf:
            let line = line(at: named!.lowerBound), first = start(of: line)!, isMark = Self.isOne(all[first], of: "-*\u{2022}\u{2013}\u{B7}") && first + 1 < line.upperBound && Self.isBlank(all[first + 1])
            let place = sentence?.lowerBound ?? (isMark ? start(of: (first + 1)..<line.upperBound) : nil) ?? first
            at = place..<place
        case .endOf:
            let last = sentence.map { $0.upperBound - 1 } ?? end(of: line(at: named!.lowerBound))!
            // "With Pete" belongs into the sentence, and "See you soon." doesn't.
            let isOwn = first.isUppercase || words.last.map(Self.ending.contains) ?? false, place = isOwn ? last + 1 : (all[...last].lastIndex { !Self.isOne($0, of: Self.ending) } ?? last) + 1
            at = place..<place
        }

        let line = line(at: at.lowerBound), isFirst = switch spot { case .start, .before, .startOf: true; default: false }, isInside = switch spot { case .startOf, .endOf: true; default: false }
        /// Whether one of these stands in the line with a space behind it. The one in "10:30" or "1,500" is part of a number.
        func has(_ sign: UInt16) -> Bool { line.contains { all[$0] == sign && ($0 + 1 == line.upperBound || Self.isBlank(all[$0 + 1])) } }
        /// A list, or the lines under a letter. A paragraph ends with a full stop.
        let hasLines = all.split(whereSeparator: Self.isBreak).filter { !$0.allSatisfy(Self.isBlank) }.count > 1
        let isClosed = all[line].last { !Self.isBlank($0) && !Self.isOne($0, of: "\"')]\u{2019}\u{201D}") }.map { Self.isOne($0, of: Self.closing) } ?? false
        let isWhole = named.map { Passage.areSame(String(decoding: all[$0], as: UTF16.self), String(decoding: all[line], as: UTF16.self)) } ?? false
        /// "Priya, Mark": one more of those comes behind a comma.
        let hasCommas = hasWords && !isClosed && has(44) && !Self.joining.contains(Speech.plain(words)[0])
        let isItem = named.map { named in
            let old = end(of: line.lowerBound..<max(line.lowerBound, named.lowerBound)), next = start(of: min(named.upperBound, line.upperBound)..<line.upperBound)
            return old.map { Self.isOne(all[$0], of: ",:;") } ?? true && next.map { Self.isOne(all[$0], of: ",;") } ?? true
        } ?? false
        let isLabeled = isInside && isFirst && has(58), isNext = hasCommas && (isInside && !isLabeled || isItem && !isWhole && !isInside)
        var before = "", after = ""
        if !isEmpty(line), place.isLine || hasWords && !isInside && (spot == .start || isWhole || hasLines && !isClosed && !isNext && spot == .end) {
            if isFirst { (at, after) = (line.lowerBound..<line.lowerBound, "\n") } else { (at, before) = (line.upperBound..<line.upperBound, "\n") }
            // In a list where every line begins with a capital, every new one does, too.
            let starts = text.split(whereSeparator: \.isNewline).compactMap { $0.first { $0.isLetter || $0.isNumber } }.filter(\.isLetter)
            if takesLines, starts.count > 1, starts.allSatisfy(\.isUppercase) { words = words.split(separator: "\n", omittingEmptySubsequences: false).map { Self.capital(String($0)) }.joined(separator: "\n") }
        } else if isNext || spot == .end && hasCommas && !Self.isOne(all[at.lowerBound - 1], of: ",;:") {
            if isFirst { after = ", " } else { before = ", " }
        } else {
            if Self.areApart(text[..<index(at.lowerBound)], words) { before = " " }
            if Self.areApart(words, text[index(at.upperBound)...]) { after = " " }
        }
        if !takesLines {
            if before == "\n" { before = at.lowerBound == 0 || Self.isBlank(all[at.lowerBound - 1]) ? "" : " " }
            if after == "\n" { after = " " }
        }
        (self.at, self.text, rest) = (at, before + words + after, after.utf16.count)
        if selected == self.at, self.text == words { return nil }
    }

}

extension Speech {
    private static let same: Set = ["the", "this", "that", "my", "our"]

    /// Whether they say anything besides the words they want written, apart from asking for it: "can you write ... please".
    public static func saysMore(_ said: String, than written: String) -> Bool {
        let all = plain(said), words = plain(written), start = all.indices.last { all[$0...].starts(with: words) }
        let rest = start.map { Array(all[..<$0] + all[($0 + words.count)...]) } ?? all
        return !rest.allSatisfy { isHum($0) || yes.contains($0) || ["write", "type", "say", "please", "can", "could", "would", "you", "that", "it", "just", "now", "me"].contains($0) }
    }

    /// Whether they mean what is at the cursor: "change this to", "make it Friday". Not "where it says" or "in this note". `new` are the words they want there.
    static func pointsHere(_ said: String, writing new: String) -> Bool {
        let all = plain(said), words = plain(new)
        return all.indices.contains { i in
            guard ["this", "that", "it", "here"].contains(all[i]), i == 0 || !["in", "of", "on", "with", "about", "from", "at", "under", "below", "above", "behind", "after", "before"].contains(all[i - 1]) else { return false }
            let next = all[(i + 1)...]
            return next.isEmpty || !words.isEmpty && next.starts(with: words) || ["to", "into", "with", "for", "by", "should", "must", "needs", "has", "is", "isnt", "was", "wasnt", "instead", "and", "please", "one", "word", "line", "sentence", "part", "bit"].contains(next.first!)
        }
    }

    /// Whether they want something on a line of its own: "on its own line", "start a new line with", "below that". The new line comes with the words then.
    public static func wantsLine(_ said: String) -> Bool {
        let words = plain(said)
        return words.indices.contains { i in
            let next = words[(i + 1)...]
            if ["below", "under", "underneath", "beneath"].contains(words[i]) { return true }
            if words[i] == "above" { return next.first.map(["it", "that", "this"].contains) ?? false }
            guard ["line", "paragraph"].contains(words[i]) else { return false }
            return i > 0 && ["own", "new", "next", "separate", "extra", "another"].contains(words[i - 1]) || [["of", "its", "own"], ["by", "itself"], ["after"], ["below"]].contains { next.starts(with: $0) }
        }
    }

    /// How much they mean when they say it themselves: "that sentence", or "the whole paragraph". Not "a new paragraph", which isn't there yet.
    static func extent(in said: String) -> String? {
        let all = plain(said), kinds = ["sentence", "paragraph"].filter { kind in
            all.indices.contains { [kind, kind + "s"].contains(all[$0]) && ($0 == 0 || !["a", "an", "new", "another", "next", "own", "separate", "extra", "every", "each", "any", "no"].contains(all[$0 - 1])) }
        }
        return kinds.count == 1 ? kinds[0] : nil
    }

    /// The lines and sentences they call by a number, or by where the cursor is: "delete the last line", "make the title bold", "at the end of this line".
    static func lines(in said: String, of text: String, at cursor: Int? = nil) -> [(words: String, name: String, kind: String, place: Range<String.Index>)] {
        let all = plain(said), whole: Set = ["all", "everything", "list", "note", "notes", "text", "document", "doc", "page", "letter", "file", "email", "mail", "message", "it"]
        // In a long text it takes a while to find them, so that happens only once.
        lazy var sentences = Passage.units(of: text, inSentences: true).map(\.words)
        lazy var rows = Passage.units(of: text, inSentences: false).map(\.words)
        return all.indices.compactMap { i in
            if ["this", "current"].contains(all[i]), i + 1 < all.count, let cursor, ["line", "paragraph", "sentence", "word"].contains(all[i + 1]) {
                return Passage.around(cursor, in: text, as: all[i + 1]).map { ((all[i] == "this" ? "this " : "the current ") + all[i + 1], Page.line(String(text[$0]), .max), all[i + 1], $0) }
            }
            let isTitle = ["title", "heading", "headline"].contains(all[i]), order = isTitle ? (index: 0, count: 0) : order(at: i, in: all), isNamed = i > 0 && same.contains(all[i - 1])
            guard var (index, count) = order, case let end = i + count, end < all.count, isTitle ? isNamed : ["line", "paragraph", "sentence"].contains(all[end]) && (i == 0 || !["a", "an", "every", "any"].contains(all[i - 1]))
                || isNamed && ["item", "step", "point", "entry", "bullet"].contains(all[end]) else { return nil }
            // With only one of them, a number says nothing.
            let isSentence = all[end] == "sentence", next = all[(end + 1)...], lines = isSentence ? sentences : rows
            // "The second line from the bottom".
            if index >= 0, [["from", "the", "bottom"], ["from", "the", "end"]].contains(where: { next.starts(with: $0) }) { (index, count) = (-index - 1, count + 3) }
            if index < 0 { index += lines.count }
            guard lines.count > 1, lines.indices.contains(index) else { return nil }
            // "The first line of the poem" may be the first one of something else.
            if next.first == "of" { guard next.dropFirst().first(where: { !same.contains($0) }).map(whole.contains) ?? false else { return nil } }
            return ("the " + all[i...(i + count)].joined(separator: " "), Page.line(String(text[lines[index]]), .max), isSentence ? "sentence" : "line", lines[index])
        }
    }
}
