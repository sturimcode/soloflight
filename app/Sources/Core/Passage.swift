/// Finds words in the text somebody works in, however they are written there.
public enum Passage {
    static func isWord(_ letter: Character) -> Bool { letter.isLetter || letter.isNumber }

    /// A document can have a million letters, and these questions come up a lot. So letters without accents are told by their number alone, and what a
    /// word sounds like is only worked out once.
    private static func words<Text: StringProtocol>(of text: Text) -> [(word: String, place: Range<String.Index>)] where Text.Index == String.Index {
        var out: [(word: String, place: Range<String.Index>)] = [], start: String.Index?, i = text.startIndex, known: [Text.SubSequence: String] = [:]
        while true {
            if i < text.endIndex, let next = next(in: text, after: i), isLetter(text.utf8[i]) { (start, i) = (start ?? i, next); continue }
            // An apostrophe inside a word is part of it. Around one it is a quote.
            let isInside = start != nil && i < text.endIndex && "'\u{2019}".contains(text[i]) && text[text.index(after: i)...].first.map(isWord) ?? false
            if i < text.endIndex, isInside || isWord(text[i]) { start = start ?? i } else if let from = start {
                let part = text[from..<i], word = known[part] ?? Speech.plain(String(part)).joined()
                known[part] = word
                if !word.isEmpty { out.append((word, from..<i)) }
                start = nil
            }
            guard i < text.endIndex else { return out }
            i = text.index(after: i)
        }
    }

    /// Where the next letter or sign is, if this one is a simple one and nothing like an accent can belong to it.
    private static func next<Text: StringProtocol>(in text: Text, after i: String.Index) -> String.Index? where Text.Index == String.Index {
        let next = text.utf8.index(after: i)
        return text.utf8[i] < 0x80 && (next == text.endIndex || text.utf8[next] < 0x80) ? next : nil
    }
    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte) || (0x41...0x5A).contains(byte) || (0x30...0x39).contains(byte) }

    /// Where these words stand next to each other. Capitals, signs and line breaks between them don't matter.
    public static func places<Text: StringProtocol>(of words: String, in text: Text) -> [Range<String.Index>] where Text.Index == String.Index {
        let all = Self.words(of: text), wanted = Self.words(of: words).map(\.word)
        guard !wanted.isEmpty, all.count >= wanted.count else { return [] }
        return (0...(all.count - wanted.count)).filter { i in wanted.indices.allSatisfy { all[i + $0].word == wanted[$0] } }.map { all[$0].place.lowerBound..<all[$0 + wanted.count - 1].place.upperBound }
    }

    /// Where they do that for the first time, or closest to a certain place, counted in UTF-16.
    public static func find<Text: StringProtocol>(_ words: String, in text: Text, near place: Int? = nil) -> Range<String.Index>? where Text.Index == String.Index {
        let all = places(of: words, in: text)
        guard let place, all.count > 1 else { return all.first }
        func distance(_ one: Range<String.Index>) -> Int { abs(text.utf16.distance(from: text.startIndex, to: one.lowerBound) - place) }
        return all.min { distance($0) < distance($1) }
    }

    /// The part of a text that new words take the place of, together with what they say again: "the invoices" in place of the budget takes the "the" in
    /// front of it as well, and "Wednesday at 3" in place of Tuesday the "at 3" behind it.
    static func covered(by new: String, at old: Range<String.Index>, in text: String) -> Range<String.Index> {
        let all = words(of: text), new = words(of: new).map(\.word)
        guard let first = all.firstIndex(where: { $0.place.lowerBound >= old.lowerBound }), let last = all.lastIndex(where: { $0.place.upperBound <= old.upperBound }), first <= last else { return old }
        /// How many words around it, with nothing but a space in between, are the same.
        func count(_ isSame: (Int) -> Bool, _ gap: (Int) -> Range<String.Index>?) -> Int {
            let near = (0..<new.count).prefix { gap($0).map { text[$0].allSatisfy { $0 == " " } } ?? false }.count
            return near == 0 ? 0 : (1...near).last { $0 < new.count && isSame($0) } ?? 0
        }
        let front = count({ all[(first - $0)..<first].map(\.word) == Array(new.prefix($0)) }, { $0 < first ? all[first - $0 - 1].place.upperBound..<all[first - $0].place.lowerBound : nil })
        let back = count({ all[(last + 1)...(last + $0)].map(\.word) == Array(new.suffix($0)) }, { last + $0 + 1 < all.count ? all[last + $0].place.upperBound..<all[last + $0 + 1].place.lowerBound : nil })
        return (front > 0 ? all[first - front].place.lowerBound : old.lowerBound)..<(back > 0 ? all[last + back].place.upperBound : old.upperBound)
    }

    /// The same with the point that shortens its last word: "Mrs." in "Dear Mrs. Okafor". The one in "2. Eggs" stands for something else.
    static func withPoint(_ words: Range<String.Index>, in text: String) -> Range<String.Index> {
        guard text[words].last?.isLetter ?? false, text[words.upperBound...].first == ".", case let next = text.index(after: words.upperBound), text[next...].first?.isWhitespace ?? false,
              sentences(of: text[line(at: words.lowerBound, in: text)]).contains(where: { $0.words.lowerBound <= words.lowerBound && next < $0.words.upperBound }) else { return words }
        return words.lowerBound..<next
    }

    /// Which of several places with these same words they mean: the one in the line they called by its number, or else one that is a whole line, if they
    /// spoke of a line, or else one that stands by itself, and not the 5 in 1.5. Of those it is the closest to the cursor. Nil when there is only one.
    static func meant(_ words: String, in text: String, said: String, cursor: Int?, isLine: Bool = false) -> Range<String.Index>? {
        let all = places(of: words, in: text)
        guard all.count > 1 else { return nil }
        let called = Speech.lines(in: said, of: text, at: cursor).lazy.compactMap { line in all.first { line.place.lowerBound <= $0.lowerBound && $0.upperBound <= line.place.upperBound } }.first
        if let called { return called }
        /// Everything around it up to the next space or line, without the signs at its ends.
        func isAlone(_ place: Range<String.Index>, _ ends: (Character) -> Bool) -> Bool {
            ![text[..<place.lowerBound].last { ends($0) || isWord($0) }, text[place.upperBound...].first { ends($0) || isWord($0) }].contains { $0.map(isWord) ?? false }
        }
        let lines = isLine ? all.filter { isAlone($0, \.isNewline) } : [], alone = all.filter { isAlone($0, \.isWhitespace) }
        let here = cursor.map { text.utf16.index(text.startIndex, offsetBy: $0, limitedBy: text.endIndex) ?? text.endIndex } ?? text.startIndex
        func distance(_ place: Range<String.Index>) -> Int { abs(text.utf16.distance(from: here, to: place.lowerBound)) }
        return (!lines.isEmpty ? lines : !alone.isEmpty ? alone : all).min { distance($0) < distance($1) }
    }

    /// Whether two pieces of text have the same words.
    public static func areSame(_ a: String, _ b: String) -> Bool { words(of: a).map(\.word) == words(of: b).map(\.word) }

    /// What of a request stands in the text too, as it is written there: "put Dear Margaret in blue" gives "Dear Margaret". What says the most comes first.
    static func quotes(from said: String, in text: String, most: Int = 5) -> [String] {
        let said = words(of: said).map(\.word), all = words(of: text)
        var places: [String: [Int]] = [:], out: [(weight: Int, text: String)] = [], end = 0
        for (i, one) in all.enumerated() { places[one.word, default: []].append(i) }
        for from in said.indices {
            var starts = places[said[from]] ?? [], count = 0
            while !starts.isEmpty {
                count += 1
                guard from + count < said.count, case let next = starts.filter({ $0 + count < all.count && all[$0 + count].word == said[from + count] }), !next.isEmpty else { break }
                starts = next
            }
            // Part of a longer one that is known already, or nothing anybody would point at.
            guard let start = starts.first, from + count > end, case let weight = said[from..<(from + count)].reduce(0, { $0 + (Names.common.contains($1) ? 0 : $1.count) }), weight > 0 else { continue }
            end = from + count
            out.append((weight, Page.line(String(text[all[start].place.lowerBound..<all[start + count - 1].place.upperBound]), .max)))
        }
        return out.sorted { $0.weight > $1.weight }.prefix(most).map(\.text)
    }

    /// Every run of up to so many words within a line, each only once, and whether its line begins or ends with it anywhere.
    static func runs(of text: String, in parts: [Range<String.Index>]? = nil, most: Int = 8) -> [(words: Range<String.Index>, isAtEnd: Bool)] {
        var out: [(words: Range<String.Index>, isAtEnd: Bool)] = [], known: [Substring: Int] = [:]
        for line in (parts ?? [text.startIndex..<text.endIndex]).flatMap({ text[$0].split(whereSeparator: \.isNewline) }) {
            let all = words(of: line).map(\.place)
            for from in all.indices {
                for to in from..<min(from + most, all.count) {
                    let run = all[from].lowerBound..<all[to].upperBound, isAtEnd = from == 0 || to == all.count - 1
                    if let i = known[text[run]] { out[i].isAtEnd = out[i].isAtEnd || isAtEnd } else {
                        known[text[run]] = out.count
                        out.append((run, isAtEnd))
                    }
                }
            }
        }
        return out
    }

    /// The ways to quote what stands there: as it is, with the signs right behind it, and without the capital that it only has because a sentence begins there.
    /// Always with single spaces, like everything the model reads.
    static func spellings(of words: Range<String.Index>, in text: String, isStart: Bool) -> [String] {
        let quote = text[words], signs = text[words.upperBound...].prefix { !$0.isWhitespace && !isWord($0) }, next = text[signs.endIndex...].first
        var out = [Page.line(String(quote), .max)]
        if !signs.isEmpty, !signs.contains("\""), next?.isWhitespace ?? true { out.append(out[0] + signs) }
        if isStart, quote.first!.isUppercase, quote.dropFirst().first?.isLowercase ?? false { out += out.map { $0.first!.lowercased() + $0.dropFirst() } }
        return out
    }

    /// What whole lines and sentences go by: their first words, as many as it takes to tell them apart, and three dots when that isn't all. The model may
    /// quote more of it, or its signs too. As long as it begins like this, that makes no difference.
    static func titles(of all: [Range<String.Index>], in text: String, least: Int = 4) -> [String] {
        let words = all.map { Self.words(of: text[$0]) }, different = Array(Set(words.map { $0.map(\.word) }))
        return words.map { one in
            guard let first = one.first, let last = one.last else { return "" }
            var count = min(least, one.count)
            while count < one.count, case let start = one[..<count].map(\.word), different.contains(where: { $0.starts(with: start) && $0 != one.map(\.word) }) { count += 1 }
            // On one line and with single spaces, like everything the model reads.
            return Page.line(String(text[first.place.lowerBound..<(count == one.count ? last : one[count - 1]).place.upperBound]), .max) + (count == one.count ? "" : "\u{2026}")
        }
    }

    /// What is said first by somebody who quotes that: `the line "Dear` of `the line "Dear…"`.
    public static func start(of name: String) -> String { String(name.dropLast(name.hasSuffix("\u{2026}\"") ? 2 : 1)) }

    /// A sentence, and the line it is in, both without the signs around them. A line of several sentences is a paragraph, and that goes by any of them,
    /// because whoever talks about a paragraph says something that is in there.
    struct Sentence: Hashable {
        var words: Range<String.Index>, line: Range<String.Index>
        /// The part of it that has been read.
        var seen: Range<String.Index>
        /// Whether it has the line to itself.
        var isLine: Bool { words == line }
    }

    /// Every sentence of a text, or those that are in certain parts of it, even when they go on outside of them.
    static func all(of text: String, in parts: [Range<String.Index>]? = nil) -> [Sentence] {
        var out: [Sentence] = []
        for part in parts ?? [text.startIndex..<text.endIndex] {
            var start = line(at: part.lowerBound, in: text).lowerBound
            while start < part.upperBound {
                let line = start..<(text[start...].firstIndex(where: \.isNewline) ?? text.endIndex), all = sentences(of: text[line]).map(\.words)
                for one in all where one.overlaps(part) && text[one.clamped(to: part)].contains(where: isWord) {
                    out.append(Sentence(words: one, line: all[0].lowerBound..<all.last!.upperBound, seen: one.clamped(to: part)))
                }
                start = line.upperBound == text.endIndex ? text.endIndex : text.index(after: line.upperBound)
            }
        }
        return out
    }

    /// The paragraphs with at least two of these sentences. The part that has been read begins with the first of those.
    static func paragraphs(of all: [Sentence]) -> [Sentence] {
        var out: [Sentence] = []
        for (last, one) in zip(all, all.dropFirst()) where last.line == one.line {
            if out.last?.line == one.line { out[out.count - 1].seen = out.last!.seen.lowerBound..<one.seen.upperBound } else { out.append(Sentence(words: one.line, line: one.line, seen: last.seen.lowerBound..<one.seen.upperBound)) }
        }
        return out
    }

    /// The line around a place, without its end.
    private static func line(at place: String.Index, in text: String) -> Range<String.Index> {
        let place = text.index(place, offsetBy: 0)  // A cursor can be in the middle of a letter, or between the two signs that end a line on Windows.
        return (text[..<place].lastIndex(where: \.isNewline).map(text.index(after:)) ?? text.startIndex)..<(text[place...].firstIndex(where: \.isNewline) ?? text.endIndex)
    }

    /// The part of a text that the model reads: all of a short one, and of a long one how it begins, what is around the cursor, and how it ends.
    static func pieces(of text: String, cursor: Int?, most: Int = 600) -> [Range<String.Index>] {
        guard text.count > most else { return [text.startIndex..<text.endIndex] }
        let here = cursor.flatMap { text.utf16.index(text.startIndex, offsetBy: $0, limitedBy: text.endIndex) }
        let all = [text.startIndex..<away(text.startIndex, most / 4, in: text), here.map { away($0, -most / 4, in: text)..<away($0, most / 4, in: text) }, away(text.endIndex, -most / 4, in: text)..<text.endIndex].compactMap(\.self)
        return joined(all)
    }

    /// So many letters from there, or a few less, so that no word is cut in two. In a long web address or a text in Japanese there may be no space, though.
    private static func away(_ from: String.Index, _ count: Int, in text: String) -> String.Index {
        guard let far = text.index(from, offsetBy: count, limitedBy: count < 0 ? text.startIndex : text.endIndex) else { return count < 0 ? text.startIndex : text.endIndex }
        let near = text.index(far, offsetBy: count < 0 ? 30 : -30)
        return (count < 0 ? text[far..<near].firstIndex(where: \.isWhitespace) : text[near..<far].lastIndex(where: \.isWhitespace)) ?? far
    }

    /// In the order of the text, and those that overlap as one.
    private static func joined(_ parts: [Range<String.Index>]) -> [Range<String.Index>] {
        parts.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { out, one in
            if let last = out.last, one.lowerBound <= last.upperBound { out[out.count - 1] = last.lowerBound..<max(last.upperBound, one.upperBound) } else { out.append(one) }
        }
    }

    /// How the model reads it: on one line, with a stroke for each new line, because nothing that is written there may look like a line of the page itself.
    public static func shown(_ text: String, cursor: Int?) -> String {
        let here = cursor.flatMap { text.utf16.index(text.startIndex, offsetBy: $0, limitedBy: text.endIndex) }
        return pieces(of: text, cursor: cursor).map { piece in
            var part = String(text[piece])
            if let here, piece.lowerBound <= here, here <= piece.upperBound { part = text[piece.lowerBound..<here] + "[cursor]" + text[here..<piece.upperBound] }
            return part.split(whereSeparator: \.isNewline).map { Page.line(String($0), .max) }.filter { !$0.isEmpty }.joined(separator: " / ")
        }.joined(separator: " \u{2026} ")
    }

    /// The sentences they may be talking about, as in "the one about the lake": those that have the most of their words come first. A word counts for less
    /// the more often it is in the text, and one that is everywhere says nothing. Without full stops a sentence can be as long as the text, and then `seen` is
    /// the part of it that has the most of their words.
    static func about(_ said: String, in text: String, most: Int = 3) -> [Sentence] {
        let wanted = Set(words(of: said).map(\.word)).filter { !Names.common.contains($0) }, starts = Dictionary(grouping: wanted) { $0.prefix(3) }
        var places: [String: [String.Index]] = [:], out: [String.Index: (sentence: Sentence, weight: Double, places: [String.Index])] = [:], lines: [String.Index: [Sentence]] = [:]
        for one in words(of: text) {
            guard let near = starts[one.word.prefix(3)] else { continue }
            for word in near where Names.areAlike(word, one.word) { places[word, default: []].append(one.place.lowerBound) }
        }
        // Always added up in the same order. Otherwise two that weigh the same wouldn't, in the last digit.
        for (_, all) in places.sorted(by: { $0.key < $1.key }) where all.count <= 20 {
            for place in all {
                let line = line(at: place, in: text), near = lines[line.lowerBound] ?? Self.all(of: text, in: [line])
                lines[line.lowerBound] = near
                guard let one = near.first(where: { $0.words.contains(place) }) else { continue }
                out[one.words.lowerBound, default: (one, 0, [])].weight += 1 / Double(all.count)
                out[one.words.lowerBound]!.places.append(place)
            }
        }
        return out.values.sorted { ($1.weight, $0.sentence.words.lowerBound) < ($0.weight, $1.sentence.words.lowerBound) }.prefix(most).map { one in
            var out = one.sentence
            guard text.index(out.words.lowerBound, offsetBy: 200, limitedBy: out.words.upperBound) != nil else { return out }
            let parts = one.places.map { (away($0, -50, in: text)..<away($0, 150, in: text)).clamped(to: out.words) }
            out.seen = parts.max { a, b in one.places.count(where: a.contains) < one.places.count(where: b.contains) }!
            return out
        }
    }

    /// Those of a long text that the model hasn't read.
    static func further(in text: String, cursor: Int?, said: String) -> [Range<String.Index>] {
        let read = pieces(of: text, cursor: cursor)
        return about(said, in: text).map(\.seen).filter { one in !read.contains { $0.lowerBound <= one.lowerBound && one.upperBound <= $0.upperBound } }
    }

    /// The parts of a text in which the model can name a place: those it has read, and those they talk about.
    public static func known(in text: String, cursor: Int?, said: String) -> [Range<String.Index>] {
        joined(pieces(of: text, cursor: cursor) + further(in: text, cursor: cursor, said: said))
    }

    /// The sentences that can always be asked for: how each line begins, and what comes first in the text.
    static func main(of text: String, most: Int = 12) -> [Sentence] {
        let all = all(of: text), starts = all.filter { $0.words.lowerBound == $0.line.lowerBound }
        return all.count < 2 ? [] : [starts, all].flatMap { $0.count <= most ? $0 : $0.prefix(most - 1) + [$0.last!] }
    }

    /// All of a sentence, or of several, with the signs around it, and whether one of them ends it. Nil when these words are only a part of one.
    static func whole(_ words: Range<String.Index>, in text: String) -> (place: Range<String.Index>, isEnded: Bool)? {
        let from = line(at: words.lowerBound, in: text).lowerBound, to = line(at: words.upperBound, in: text).upperBound, all = sentences(of: text[from..<to])
        guard let first = all.first(where: { $0.words.contains(words.lowerBound) }), !text[first.words.lowerBound..<words.lowerBound].contains(where: isWord),
              let last = all.first(where: { $0.words.lowerBound < words.upperBound && words.upperBound <= $0.words.upperBound }), !text[words.upperBound..<last.words.upperBound].contains(where: isWord) else { return nil }
        // An opening quote belongs to it, and the "- " of a list doesn't.
        let start = text[first.words.lowerBound..<words.lowerBound].lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? first.words.lowerBound
        return (start..<last.end, last.end > last.words.upperBound)
    }

    /// What to select for these words. `goes` means that it is about to be deleted.
    public static func selection(for words: Range<String.Index>, in text: String, goes: Bool) -> Range<String.Index> { goes ? leaving(words, in: text) : whole(words, in: text)?.place ?? words }

    /// Whether this is what is selected for these words: they themselves, or with the number their line begins with.
    public static func isSelected(_ words: String, in selected: String) -> Bool {
        areSame(words, selected) || places(of: words, in: selected).contains { isMark(selected[..<$0.lowerBound]) && !selected[$0.upperBound...].contains(where: isWord) }
    }

    /// What goes with these words when they are deleted: the space next to them, the comma of a list, or the whole line when nothing else is in it.
    /// Otherwise there would be two spaces left, or an empty line.
    private static func leaving(_ words: Range<String.Index>, in text: String) -> Range<String.Index> {
        let part = whole(words, in: text)?.place ?? words, from = line(at: part.lowerBound, in: text).lowerBound, to = line(at: part.upperBound, in: text).upperBound
        let front = text[from..<part.lowerBound], back = text[part.upperBound..<to]
        if isMark(front), !back.contains(where: isWord) {
            // The last line has no break of its own, so it takes the one in front of it.
            return to < text.endIndex ? from..<text.index(after: to) : (from > text.startIndex ? text.index(before: from) : from)..<to
        }
        func isSpace(_ letter: Character) -> Bool { letter.isWhitespace }
        let last = front.lastIndex { !isSpace($0) }, next = back.firstIndex { !isSpace($0) }, isListed = last.map { ",;:".contains(text[$0]) } ?? true
        // "eggs, milk, bread" and "eggs, milk."
        if isListed, let next, ",;".contains(text[next]) { return part.lowerBound..<(text[text.index(after: next)..<to].firstIndex { !isSpace($0) } ?? to) }
        if let last, ",;".contains(text[last]), next.map({ ending.contains(text[$0]) }) ?? true { return last..<part.upperBound }
        if back.first.map(isSpace) ?? false, last != nil || front.isEmpty { return part.lowerBound..<(next ?? to) }
        return (last.map(text.index(after:)) ?? part.lowerBound)..<part.upperBound
    }

    /// Whether this is only what a line of a list begins with: "- ", "2. ", or nothing at all.
    private static func isMark(_ front: Substring) -> Bool {
        let mark = front.filter { !$0.isWhitespace }, number = mark.filter(isWord)
        return number.isEmpty || number.count < 4 && number.allSatisfy(\.isNumber) && mark.hasPrefix(number) && (mark.count == number.count + 1 && ".)".contains(mark.last!) || mark == number && front.last == "\t")
    }

    /// The line, sentence or word where the cursor is. Right behind a full stop that is the sentence they have just finished.
    static func around(_ cursor: Int, in text: String, as kind: String) -> Range<String.Index>? {
        let here = text.utf16.index(text.startIndex, offsetBy: cursor, limitedBy: text.endIndex) ?? text.endIndex, line = text[line(at: here, in: text)]
        let all = kind == "word" ? line.split { !(isWord($0) || "'\u{2019}-".contains($0)) }.map { ($0.startIndex..<$0.endIndex, $0.endIndex) }.filter { !Speech.plain(String(text[$0.0])).isEmpty } : units(of: line, inSentences: kind == "sentence")
        let near = all.filter { $0.0.lowerBound <= here }
        return (near.last { $0.0.lowerBound < here && here <= $0.1 } ?? near.last)?.0
    }

    /// The lines of a text that say something, or its sentences, and where the signs that end each are over.
    static func units<Text: StringProtocol>(of text: Text, inSentences: Bool) -> [(words: Range<String.Index>, end: String.Index)] where Text.Index == String.Index {
        inSentences ? sentences(of: text) : text.split(whereSeparator: \.isNewline).filter { $0.contains(where: isWord) }.map { ($0.startIndex..<$0.endIndex, $0.endIndex) }
    }

    private static let ending = ".!?\u{2026}"

    /// The sentences of a text, without the signs and spaces around them. A new line ends one too, and the point in "3.50", "example.com" or "Dr. Lee" doesn't.
    static func sentences<Text: StringProtocol>(of text: Text) -> [(words: Range<String.Index>, end: String.Index)] where Text.Index == String.Index {
        var out: [(words: Range<String.Index>, end: String.Index)] = [], start = text.startIndex, i = text.startIndex
        func close(_ words: String.Index, _ end: String.Index) {
            let part = text[start..<words]
            if part.contains(where: isWord), let first = part.firstIndex(where: { !$0.isWhitespace }), let last = part.lastIndex(where: { !$0.isWhitespace }) { out.append((first..<text.index(after: last), end)) }
            (start, i) = (end, end)
        }
        while i < text.endIndex {
            if let next = next(in: text, after: i), isLetter(text.utf8[i]) || text.utf8[i] == 0x20 { i = next; continue }
            if text[i].isNewline { close(i, i); i = text.index(after: i); start = i; continue }
            guard ending.contains(text[i]) else { i = text.index(after: i); continue }
            let end = text[i...].firstIndex { !ending.contains($0) && !")]}\"'\u{2019}\u{201D}".contains($0) } ?? text.endIndex
            if end == text.endIndex || text[end].isWhitespace, !isShort(text[start..<i], before: text[end...]) { close(i, end) } else { i = end }
        }
        close(text.endIndex, text.endIndex)
        return out
    }

    /// Whether a point only shortens the word in front of it, as in "Dr.", "J." or "e.g.", or makes a number of it that a line begins with, as in "2. Eggs".
    private static func isShort<Text: StringProtocol>(_ text: Text, before next: Text) -> Bool where Text.Index == String.Index {
        let text = text.trimmingSuffix(while: \.isWhitespace), word = text[(text.lastIndex(where: \.isWhitespace).map(text.index(after:)) ?? text.startIndex)...]
        let plain = String(word.filter(isWord)), isFirst = text[..<word.startIndex].allSatisfy(\.isWhitespace)
        if isFirst, !plain.isEmpty, plain.allSatisfy(\.isNumber) { return true }
        if ["mr", "mrs", "ms", "dr", "prof", "st", "vs", "approx", "eg", "ie"].contains(plain.lowercased()) || plain.count == 1 && plain != "I" && plain.allSatisfy(\.isUppercase) { return true }
        let isMaybe = ["etc", "am", "pm", "jr", "sr", "inc", "ltd"].contains(plain.lowercased())
        return isMaybe && next.first { !$0.isWhitespace }.map { $0.isLowercase || $0.isNumber } ?? false
    }

}
