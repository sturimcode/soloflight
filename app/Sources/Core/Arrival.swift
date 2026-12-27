/// How much of what was typed is in a field now. No app says so, but the text before and after does.
public enum Arrival: Sendable, Equatable {
    /// Letter for letter. An address bar may have added the rest of the address by itself.
    case all
    /// Nearly all of it, up to the end. The app may have corrected a word.
    case most
    case part
    /// Some editors draw their text themselves. What they say they hold is empty, or just the last letter.
    case nothing

    /// `replaces` means that the old text was selected, so nothing of it should be left. `selected` is the part of it that was. When the same words
    /// take its place, nothing looks different, and that is right.
    public init(of typed: String, before: String, now: String, replaces: Bool = false, selected: String = "") {
        let wanted = Self.letters(typed), old = replaces ? [] : Self.letters(before), new = Self.letters(now)
        if now == before { self = replaces && new == wanted || !selected.isEmpty && selected == typed ? .all : .nothing; return }
        // Only signs were typed, and something is different.
        guard !wanted.isEmpty else { self = .all; return }
        // What was there before is still around it, except for what was selected.
        let start = zip(old, new).prefix { $0 == $1 }.count, end = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
        let first = max(0, new.count - wanted.count - end), last = min(start, new.count - wanted.count)
        let got = new[start..<max(start, new.count - min(end, old.count - start))]
        let isWhole = first <= last && (first...last).contains { new[$0..<($0 + wanted.count)].elementsEqual(wanted) }
        if isWhole || Self.holds(got, wanted) { self = .all; return }
        // A word is corrected once the next one begins, so the end is there the way it was typed. If it isn't, the field stopped taking letters.
        let isCut = wanted.starts(with: got) || !got.suffix(2).elementsEqual(wanted.suffix(2))
        self = got.count * 4 >= wanted.count * 3 && !isCut ? .most : got.count * 4 >= wanted.count || !got.isEmpty && wanted.starts(with: got) ? .part : .nothing
    }

    /// Whether a field still holds these words. Of a long text it may only show the start.
    package static func isIn(_ now: String, _ words: String) -> Bool {
        let all = letters(now), wanted = letters(words)
        return !all.isEmpty && !wanted.isEmpty && (holds(all[...], wanted) || all.count >= 20 && wanted.starts(with: all))
    }

    private static func holds(_ all: ArraySlice<Character>, _ part: [Character]) -> Bool {
        all.count >= part.count && (all.startIndex...(all.endIndex - part.count)).contains { all[$0] == part[0] && all[$0..<($0 + part.count)].elementsEqual(part) }
    }

    /// Without what apps like to change while someone types: curly quotes, dashes, spaces in phone numbers, a capital at the start.
    private static func letters(_ text: String) -> [Character] { Array(text.lowercased()).filter { $0.isLetter || $0.isNumber } }
}

/// What was typed last, for taking all of it back. Only 20 letters fit into one press of a key, and Chrome makes a step of its own for its Undo out of every one of those.
public struct Typed: Sendable, Equatable {
    /// What the field held before and after.
    public let before: String, after: String
    /// How many presses it took.
    public let presses: Int

    public init(before: String, after: String, presses: Int) { (self.before, self.after, self.presses) = (before, after, presses) }

    /// Whether another Undo would take out more of it and nothing else, now that the field holds this after so many.
    public func isLeft(in now: String, after undone: Int) -> Bool {
        let (old, new, now) = (Self.letters(before), Self.letters(after), Self.letters(now))
        if now == old { return false }
        let start = zip(old, new).prefix { $0 == $1 }.count, end = zip(old[start...].reversed(), new[start...].reversed()).prefix { $0 == $1 }.count
        // What was around it is theirs.
        guard now.count >= start + end, now[..<start] == old[..<start], now.suffix(end) == old.suffix(end) else { return false }
        let left = now[start..<(now.count - end)]
        // An app that has corrected a word takes that back first. And what the words have replaced comes back last, unless that was only a line break of an empty page.
        if (left.isEmpty ? old[start..<(old.count - end)] : left).contains(where: { !$0.properties.isWhitespace }) { return undone < presses + 3 }
        if left.isEmpty { return false }
        // A line break of ours goes too. But some editors leave one of their own behind.
        return undone < presses && new[start...].starts(with: left)
    }

    /// Web pages swap one kind of space for another as they like, and keep empty lines open with signs that nobody sees.
    private static func letters(_ text: String) -> [Unicode.Scalar] { text.unicodeScalars.filter { !["\u{200B}", "\u{FEFF}"].contains($0) }.map { $0 == "\u{A0}" ? " " : $0 } }
}
