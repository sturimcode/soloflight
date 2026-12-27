/// The app hears a request again and again while someone is still talking. Each time, words can change or move a little.
/// Going by the clock alone, the last word of a finished request would look new and get acted on again.
package enum Hearing {
    /// How many of the words heard now were dealt with before. `taken` is what they sounded like then.
    static func count(of taken: [Word], in words: [Word], before next: Word? = nil) -> Int {
        guard let last = taken.last, let first = words.first else { return 0 }
        // Far enough from the last word in time there is no doubt. In between, the words themselves decide.
        let old = words.prefix { $0.end <= last.start + 0.1 }.count
        let new = words.firstIndex { $0.start >= last.end + 0.3 } ?? words.count
        guard old < new else { return new }
        let before = taken.filter { $0.end > first.start - 0.3 }.map { plain($0.text) }, now = words.map { plain($0.text) }
        func cost(_ k: Int) -> Double { Double(distance(before, Array(now[..<k]))) + abs((k > 0 ? words[k - 1].end : first.start) - last.end) / 2 }
        let best = (old...new).min { cost($0) < cost($1) }!
        guard best > 0, now[best - 1] != before.last else { return best }
        // A word that still needs doing can survive a deletion or a split just before it.
        // Only take more words if they spell exactly what was already taken.
        if let next, let i = words[old..<new].firstIndex(where: {
            $0.start < next.end && $0.end > next.start && plain($0.text) == plain(next.text)
        }), i < best || now[..<i].joined() == before.joined() { return i }
        // "App" that turned into "appointment" since is a new word.
        return words[best - 1].end > last.end + 0.12 ? best - 1 : best
    }

    private static func plain(_ word: String) -> String { Speech.plain(word).joined() }

    /// A missing word costs one. Changing a word costs the fraction of its letters that changed.
    package static func difference(_ a: [String], _ b: [String]) -> Double {
        let start = zip(a, b).prefix { $0 == $1 }.count
        let end = zip(a.dropFirst(start).reversed(), b.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        let left = a.dropFirst(start).dropLast(end), right = b.dropFirst(start).dropLast(end)
        if left.isEmpty || right.isEmpty { return Double(left.count + right.count) }
        var row = (0...right.count).map(Double.init)
        for (i, x) in left.enumerated() {
            var corner = row[0]
            row[0] = Double(i + 1)
            for (j, y) in right.enumerated() {
                let cost = x == y ? 0 : Double(distance(Array(x), Array(y))) / Double(max(x.count, y.count))
                (corner, row[j + 1]) = (row[j + 1], min(corner + cost, row[j] + 1, row[j + 1] + 1))
            }
        }
        return row[right.count]
    }

    /// How many words or letters have to be added, dropped or changed to get from one to the other.
    static func distance<Item: Equatable>(_ a: [Item], _ b: [Item]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var corner = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() { (corner, row[j + 1]) = (row[j + 1], min(corner + (x == y ? 0 : 1), row[j] + 1, row[j + 1] + 1)) }
        }
        return row[b.count]
    }
}

/// Speech models write "weak view" when someone says "week view". If a word isn't on screen and one that sounds the same is, that one was meant.
struct Spelling: Sendable {
    private var words: Set<String> = []
    private var bySound: [String: String] = [:]
    /// Everyday words are never swapped for a name on screen.
    private static let everyday = Speech.empty.union(Speech.orders).union(["down", "back", "next", "last", "first", "here", "there", "more", "them", "some", "than", "when", "what", "where", "have", "been", "were"])

    init(_ names: [String] = []) {
        var twice: Set<String> = []
        for word in names.flatMap({ $0.split { !$0.isLetter && !$0.isNumber && $0 != "'" } }).map(String.init) where word.count > 3 && words.insert(word.lowercased()).inserted {
            if bySound.updateValue(word, forKey: Self.sound(of: word)) != nil { twice.insert(Self.sound(of: word)) }
        }
        for sound in twice { bySound[sound] = nil }  // Two names that sound the same are no help.
    }

    func fix(_ text: String) -> String {
        guard !Speech.dictates(text) else { return text }
        return text.split(separator: " ").map { part in
            let word = part.trimmingSuffix { !$0.isLetter }, plain = word.lowercased()
            guard word.count > 3, !words.contains(plain), !Self.everyday.contains(plain), let found = bySound[Self.sound(of: plain)] else { return String(part) }
            return found + part.dropFirst(word.count)
        }.joined(separator: " ")
    }

    private static let groups = [("tch", "C"), ("igh", "I"), ("ph", "f"), ("wh", "w"), ("ck", "k"), ("ch", "C"), ("sh", "S"), ("th", "T"), ("qu", "kw"), ("x", "ks"), ("ce", "se"), ("ci", "si"), ("cy", "sy"), ("c", "k"),
                                 ("ea", "E"), ("ee", "E"), ("ie", "E"), ("ai", "A"), ("ay", "A"), ("oa", "O"), ("oo", "U"), ("ew", "U"), ("ue", "U")]

    /// Letters turned into rough sounds. "Weak" and "week" both become "wEk", "mail" and "male" become "mAl".
    static func sound(of word: String) -> String {
        var s = word.lowercased().filter(\.isLetter)
        if s.hasPrefix("kn") || s.hasPrefix("wr") { s.removeFirst() }
        // Looking for the first letter is a lot faster than looking for all of them, and a window can have thousands of words.
        for (letters, sound) in groups where s.utf8.contains(letters.utf8.first!) { s = s.replacing(letters, with: sound) }
        // An e at the end is silent and makes the vowel before it long.
        if s.last == "e", let parts = s.wholeMatch(of: /(.+)([aeiou])([^aeiouAEIOU])e/) { s = "\(parts.1)\(parts.2.uppercased())\(parts.3)" }
        else if s.last == "e", let parts = s.wholeMatch(of: /(.*[AEIOU].*[^aeiou])e/) { s = String(parts.1) }
        if s.last == "h", let parts = s.wholeMatch(of: /(.*[aeiouAEIOU])h/) { s = String(parts.1) }
        return s.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
    }
}
