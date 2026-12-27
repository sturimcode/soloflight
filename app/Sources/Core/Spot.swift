/// The one place in a window that says something.
public struct Spot: Sendable, Equatable {
    /// What it is made of, each with only those of its words that count.
    public var pieces: [WindowText.Piece]
    /// Where the rest of the text stands. Whatever comes up beside the spot shouldn't hide much of it.
    public var others: [Box]
    public init(_ pieces: [WindowText.Piece], others: [Box] = []) { (self.pieces, self.others) = (pieces, others) }

    /// Around all of it.
    public var box: Box { pieces.dropFirst().reduce(pieces.first?.box ?? .none) { $0.union($1.box) } }
}

/// Where an answer comes from.
public enum Source: Sendable, Equatable {
    /// Nobody can tell before it is whole.
    case open
    /// All of the window, several places in it, or one that can't be seen.
    case all
    case spot(Spot)
}

extension Excerpt {
    /// Where an answer comes from, before it is written and once it is whole.
    public func source(of answer: String? = nil) -> Source { isAboutAll ? .all : answer.map { spot(of: $0).map(Source.spot) ?? .all } ?? .open }

    /// The place in the window that this answer comes from: the lines that say the same, going by the rarest words in it and most of all by its numbers and names.
    /// Nil when it is put together from several places, when others say it just as well, and when it can't be seen. A wrong place is worse than none.
    func spot(of answer: String) -> Spot? {
        let said = Term.all(in: answer), asked = Term.all(in: question).filter { one in !said.contains { $0.word == one.word } }
        guard !read.isEmpty, !Reply.isMissing(answer), said.count + asked.count < 200 else { return nil }
        let names = Self.names(in: answer), known = Set(Speech.plain(question)), wanted = said + asked
        /// How well each of these words is in each of the parts, from 0 to 1.
        let found = read.map { part in
            let own = Set(Term.all(in: part.words))
            return wanted.map { one in own.reduce(0) { max($0, one.fits($1)) } }
        }
        // What the question says already tells less than what is new in the answer. When nothing is, as in "Yes, it is on", the question has to do.
        let isOnlyYes = said.allSatisfy { known.contains($0.word) }, telling = isOnlyYes ? wanted.indices : said.indices, counts = wanted.indices.map { n in found.count { $0[n] > 0.5 } }
        let weights = wanted.indices.map { n in
            Self.log(1 + Double(read.count) / Double(max(counts[n], 1))) * (wanted[n].isNumber ? 2 : names.contains(wanted[n].word) ? 1.5 : 1) * (isOnlyYes || !known.contains(wanted[n].word) ? 1 : 0.5)
        }
        // A word that is nowhere counts as well, and speaks against a single place.
        let all = telling.reduce(0) { $0 + weights[$1] }, places = Dictionary(uniqueKeysWithValues: read.indices.map { (read[$0].number, $0) })
        guard all > 0 else { return nil }

        /// The words of a line count, and half as much those that say what it is about. A line that says nothing else is the best.
        let scores = read.indices.map { i -> Double in
            let above = [read[i].heading, read[i].columns].compactMap { $0.flatMap { places[$0] } }.filter { $0 != i }
            let score = wanted.indices.reduce(0) { sum, n in sum + weights[n] * max(found[i][n], above.reduce(0) { max($0, found[$1][n]) } / 2) }
            let count = Set(Term.all(in: read[i].words)).count, hits = found[i].count { $0 > 0.5 }
            return score * (0.75 + 0.25 * Double(min(hits, count)) / Double(max(count, 1)))
        }
        let best = scores.indices.max { (scores[$0], read[$0].isSeen ? 1 : 0, $1) < (scores[$1], read[$1].isSeen ? 1 : 0, $0) }!
        guard read[best].isSeen else { return nil }

        // The sentence next to it may say the rest. The next row of a table is about something else.
        var run = best...best, covered = found[best]
        func areRows(_ a: Int, _ b: Int) -> Bool { read[a].words.contains("|") && read[b].words.contains("|") }
        func more(_ i: Int) -> Double { telling.reduce(0) { $0 + weights[$1] * max(0, found[i][$1] - covered[$1]) } }
        while run.count < 6 {
            let next = [(run.lowerBound, run.lowerBound - 1), (run.upperBound, run.upperBound + 1)].filter { read.indices.contains($1) && read[$1].isSeen && abs(read[$0].number - read[$1].number) == 1 && !areRows($0, $1) }.map(\.1)
            guard let i = next.max(by: { more($0) < more($1) }), more(i) > all * 0.12 else { break }
            run = min(run.lowerBound, i)...max(run.upperBound, i)
            covered = zip(covered, found[i]).map { max($0, $1) }
        }
        let rest = read.indices.filter { !run.contains($0) }
        guard telling.reduce(0, { $0 + weights[$1] * covered[$1] }) >= all * 0.6, rest.allSatisfy({ more($0) < all * 0.25 }),
              rest.allSatisfy({ scores[$0] < scores[best] * 0.85 || read[$0].words == read[best].words }) else { return nil }

        let hits = wanted.indices.filter { counts[$0] > 0 }.map { wanted[$0] }, pieces = run.flatMap { text.lines[read[$0].line].pieces(in: isOnlyYes ? read[$0].words : Self.cells(of: read[$0].words, with: hits)) }
        let own = pieces.map(\.box)
        return pieces.isEmpty ? nil : Spot(pieces, others: text.lines.flatMap { $0.pieces.map(\.box) }.filter { !own.contains($0) })
    }

    /// Those that begin with a capital letter in the middle of a sentence, or have one inside.
    private static func names(in text: String) -> Set<String> {
        let words = text.split(whereSeparator: \.isWhitespace)
        return Set(words.indices.flatMap { i -> [String] in
            let word = words[i].drop { !$0.isLetter }, isFirst = i == 0 || ".?!:".contains(words[i - 1].last!)
            return word.first?.isUppercase ?? false && !isFirst || word.dropFirst().contains(where: \.isUppercase) ? Speech.plain(String(word)) : []
        })
    }

    /// The part of a row that has these words in it, from the first cell with one to the last.
    private static func cells(of words: Substring, with hits: [Term]) -> Substring {
        var cells: [Substring] = [], from = words.startIndex, at = from
        while let bar = words[at...].firstIndex(of: "|") {
            at = words.index(after: bar)
            guard bar > from, words[words.index(before: bar)] == " " else { continue }
            cells.append(words[from..<words.index(before: bar)])
            from = words[at...].firstIndex { $0 != " " } ?? words.endIndex
        }
        cells.append(words[from...])
        func isHit(_ cell: Substring) -> Bool { Term.all(in: cell).contains { one in hits.contains { $0.fits(one) > 0.5 } } }
        guard cells.count > 1, let first = cells.first(where: isHit), let last = cells.last(where: isHit) else { return words }
        return words[first.startIndex..<last.endIndex]
    }

    /// Close enough to the logarithm to the base of two.
    private static func log(_ number: Double) -> Double { Double(number.exponent) + number.significand - 1 }
}

/// A word that says something. A number comes with what stands right behind it, because "12 million" is something else than "12 years".
private struct Term: Hashable {
    var word: String, isNumber = false, unit = ""

    static func all(in text: some StringProtocol) -> [Term] {
        var out: [Term] = [], isBehind = false
        for word in Speech.plain(String(text)) {
            // "Six" is 6, but "one" is mostly no number.
            let word = word == "one" ? word : Names.numbers[word].flatMap { Int($0) == nil ? nil : $0 } ?? word, digits = word.prefix { $0.isNumber }, rest = String(word.dropFirst(digits.count))
            if isBehind, digits.isEmpty, !Names.common.contains(word) { out[out.count - 1].unit = word }
            isBehind = !digits.isEmpty && rest.isEmpty
            if !digits.isEmpty { out.append(Term(word: String(digits), isNumber: true, unit: ["st", "nd", "rd", "th"].contains(rest) ? "" : rest)) } else if !Names.common.contains(word), !Speech.yes.contains(word) { out.append(Term(word: word)) }
        }
        return out.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// How far another one says the same, from 0 to 1.
    func fits(_ other: Term) -> Double {
        guard isNumber == other.isNumber, word.utf8.first == other.word.utf8.first else { return 0 }
        if isNumber { return word != other.word ? 0 : unit.isEmpty || other.unit.isEmpty || unit.hasPrefix(other.unit) || other.unit.hasPrefix(unit) || Names.areAlike(unit, other.unit) ? 1 : 0.4 }
        if word == other.word { return 1 }
        // "Dec" is December.
        let short = word.count < other.word.count ? self : other, long = short == self ? other : self
        return Excerpt.times.contains(long.word) && short.word.count > 2 && long.word.hasPrefix(short.word) ? 1 : Names.areAlike(word, other.word) ? 0.7 : 0
    }
}

extension WindowText.Line {
    /// The pieces that a part of the line is in, each with only what belongs to that part.
    func pieces(in part: Substring) -> [WindowText.Piece] {
        var at = words.startIndex, out: [WindowText.Piece] = []
        for var piece in pieces {
            // The point behind a name goes when what is set there follows: "Sound: on"
            let rest = words[at...], short = piece.words.hasSuffix(".") ? piece.words.dropLast() : piece.words[...]
            guard let place = rest.firstRange(of: piece.words) ?? rest.firstRange(of: short) else { continue }
            at = place.upperBound
            let from = max(place.lowerBound, part.startIndex), own = from..<max(from, min(at, part.endIndex))
            guard words[own].contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            piece.words = String(words[own])
            out.append(piece)
        }
        return out
    }
}
