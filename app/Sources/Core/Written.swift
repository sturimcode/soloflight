/// How something that was said looks when it is written down: "half past twelve" is 12:30, "youtube dot com" is youtube.com.
///
/// The model only chooses which of the person's words go somewhere. Turning those into digits, times and addresses is plain code, so nothing
/// can end up in a field that nobody said.
public enum Written {
    /// Whole texts are written down as sentences. In a field for one line it depends on the field: a number, a time, an address.
    public static func text(_ said: String, into field: Control?, for ask: Ask) -> String {
        let isLine = field.map { $0.kind == .field && !$0.isText } ?? false
        if ask.isTyped && (!isLine || field!.isSecret) { return said }
        if isLine {
            let value = entry(said, into: field, of: ask.said)
            if ask.isTyped || value != said || field!.looksUp || field!.isSecret || field!.isInPlace { return value }
        }
        let request = ask.own ?? ask.said
        guard let marked = withMarks(said, in: request) else { return isLine ? said : prose(said) }
        return prose(marked)
    }

    /// For a field that holds one thing. What is in it now shows what it wants: a number, a time, or just words.
    /// `request` is all they said, which may also say what a number is measured in.
    public static func entry(_ said: String, into field: Control? = nil, of request: String = "") -> String {
        let text = plainEntry(said, into: field)
        guard let field, !field.looksUp else { return text }
        // Hardly anybody says how the name of a file ends, and without that no app knows what is in it. Finder would ask about it in a box.
        if field.isInPlace { return ending(of: text) == nil ? text + (ending(of: field.value) ?? "") : text }
        guard field.value.contains(where: \.isNumber) else { return text }
        if let share = Units.share(of: field, for: said, in: request) { return share }
        return text.allSatisfy { $0.isNumber || ".,-".contains($0) } ? Units.written(text, Units.said(with: said, in: request), into: field) : text
    }

    /// The ".txt" of "Budget.txt".
    package static func ending(of name: String) -> Substring? { name.lastIndex(of: ".").flatMap { files.contains(name[name.index(after: $0)...].lowercased()) ? name[$0...] : nil } }

    private static func plainEntry(_ said: String, into field: Control?) -> String {
        let words = said.split(whereSeparator: \.isWhitespace).map { $0.trimming(",;\"") }.filter { !$0.isEmpty }, plain = words.map { $0.lowercased().trimming(".?!") }
        let value = field?.value ?? ""
        if let address = address(words, plain) { return address }
        // "Seven" and "Midnight" are films when they go into a search field, and a number and a time where there is one now.
        guard field?.looksUp != true, value.contains(where: \.isNumber) || !value.contains(where: \.isLetter) else { return said }
        let old = clock(value)
        if let time = time(plain, isExpected: old != nil) { return written(time, like: value) }
        if plain.last == "percent" || plain.last == "%", let number = number(Array(plain.dropLast())) { return !value.isEmpty && value.allSatisfy { $0.isNumber || ".,-".contains($0) } ? number : number + "%" }
        if plain.count > 1, Units.isSaid(plain.last!), value.contains(where: \.isNumber), !value.contains(where: \.isLetter), let number = number(Array(plain.dropLast())) { return number }
        return number(plain) ?? said
    }

    // MARK: numbers

    private static let small = Dictionary(uniqueKeysWithValues: ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
                                                                 "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"].enumerated().map { ($1, $0) })
    private static let tens = Dictionary(uniqueKeysWithValues: ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"].enumerated().map { ($1, $0 * 10 + 20) })
    private static let scales = ["hundred": 100.0, "thousand": 1000, "million": 1_000_000, "billion": 1_000_000_000]

    /// "Twenty five" is 25, "two and a half" is 2.5, "nineteen eighty four" is 1984 and "five five five one two" is 55512. Nil when it isn't a number.
    /// What is in digits already stays the way it is: "555-0142", "10 000" and "007" would be something else without their line, their space and their zeros.
    static func number(_ words: [String]) -> String? {
        var words = words.flatMap { $0.contains("-") && $0.first != "-" && !$0.contains(where: \.isNumber) ? $0.split(separator: "-").map(String.init) : [$0] }
        guard let first = words.first else { return nil }
        if ["minus", "negative"].contains(first) { return number(Array(words.dropFirst())).map { "-" + $0 } }
        // Only single digits that somebody spells out belong together: "5 5 5 0 1 4 2".
        if words.allSatisfy({ $0.contains(where: \.isNumber) }), words.count == 1 || words.contains(where: { $0.count > 1 }) {
            return words.joined().allSatisfy { $0.isNumber || "+.,-".contains($0) } ? words.joined(separator: " ") : nil
        }
        if let point = words.firstIndex(of: "point") {
            let whole = point == 0 ? "0" : number(Array(words[..<point])), rest = words[(point + 1)...].map { digit in small[digit].map(String.init) ?? (digit == "oh" ? "0" : digit.allSatisfy(\.isNumber) ? digit : "") }
            guard let whole, !rest.isEmpty, !rest.contains("") else { return nil }
            return whole + "." + rest.joined()
        }
        var half = ""
        if words.count > 2, words.suffix(3) == ["and", "a", "half"] { (half, words) = (".5", words.dropLast(3)) }
        if first == "a", words.count > 1, scales[words[1]] != nil { words[0] = "one" }

        // Pairs such as "twenty five" belong together. With a hundred or a thousand they are added up, without they are read one after another.
        var groups: [String] = [], total = 0.0, part = 0.0, isScaled = false, joins = false
        for word in words {
            if let scale = scales[word] {
                guard !groups.isEmpty || part > 0 else { return nil }
                if !isScaled { part = Double(groups.joined()) ?? 0 }
                isScaled = true
                if scale == 100 { part *= 100 } else { (total, part) = (total + part * scale, 0) }
                (groups, joins) = (["scaled"], false)
                continue
            }
            if word == "and", isScaled { continue }
            guard let value = small[word] ?? tens[word] ?? (word == "oh" ? 0 : Int(word)) else { return nil }
            if isScaled { part += Double(value); continue }
            if joins, value > 0, value < 10, word.first != "0" { groups[groups.count - 1] = String(Int(groups.last!)! + value) } else { groups.append(Int(word) == nil ? String(value) : word) }
            joins = tens[word] != nil
        }
        // Beyond that, the last digits of a sum wouldn't be right.
        guard total + part < 1e15 else { return nil }
        return (isScaled ? String(Int(total + part)) : groups.joined()) + half
    }

    // MARK: times

    private struct Time { var hour: Int, minute: Int, isLate: Bool? }

    /// The time in a text such as "11:00 AM" or "14:30", and whether it counts to 12.
    private static func clock(_ text: String) -> (hour: Int, minute: Int, half: String)? {
        guard let found = text.firstMatch(of: /(\d{1,2}):(\d\d)(?::\d\d)?\s?([AaPp]\.?[Mm]\.?)?/), let hour = Int(found.1), let minute = Int(found.2) else { return nil }
        return (hour, minute, String(found.3 ?? ""))
    }

    private static func time(_ words: [String], isExpected: Bool) -> Time? {
        var words = words, isLate: Bool?, isTime = isExpected
        if words == ["noon"] || words == ["midday"] { return Time(hour: 12, minute: 0, isLate: true) }
        if words == ["midnight"] { return Time(hour: 12, minute: 0, isLate: false) }
        for (phrase, late) in [(["in", "the", "morning"], false), (["in", "the", "afternoon"], true), (["in", "the", "evening"], true), (["at", "night"], true), (["tonight"], true), (["a", "m"], false),
                               (["p", "m"], true), (["am"], false), (["pm"], true), (["a.m"], false), (["p.m"], true)] where words.count > phrase.count && words.suffix(phrase.count) == phrase[...] {
            (words, isLate, isTime) = (words.dropLast(phrase.count), late, true)
            break
        }
        // "9:30", "9am" and "9:30pm" as one word.
        if words.count == 1, let found = words[0].wholeMatch(of: /(\d{1,2})(?::(\d\d))?(am|pm)?/), found.2 != nil || found.3 != nil || isTime {
            return check(Int(found.1), Int(found.2 ?? "0"), found.3.map { $0 == "pm" } ?? isLate)
        }
        if let end = words.last, ["oclock", "o'clock", "o\u{2019}clock"].contains(end) { return check(number(words.dropLast()).flatMap(Int.init), 0, isLate) }
        // "Half past twelve", "a quarter to nine", "twenty five past six".
        if let at = words.firstIndex(where: { ["past", "to", "after"].contains($0) }), at > 0, let hour = number(Array(words[(at + 1)...])).flatMap(Int.init), (1...24).contains(hour) {
            let before = words[..<at].filter { !["a", "minutes", "minute"].contains($0) }
            // "Nine to five" goes from one to the other. Nobody says 4:51 like that, unless a time has to go there.
            guard let minutes = before == ["half"] ? 30 : before == ["quarter"] ? 15 : number(before).flatMap(Int.init), (1...59).contains(minutes), isTime || minutes % 5 == 0 || before.count < at else { return nil }
            return words[at] == "to" ? check(hour == 1 ? 12 : hour - 1, 60 - minutes, isLate) : check(hour, minutes, isLate)
        }
        guard isTime, let first = words.first else { return nil }
        guard words.count > 1 else { return check(number([first]).flatMap(Int.init), 0, isLate) }
        // "Nine thirty", "nine oh five" and "twenty one fifteen".
        for split in (1..<words.count).reversed() {
            guard let hour = number(Array(words[..<split])).flatMap(Int.init), hour < 25 else { continue }
            let rest = words[split...].filter { $0 != "oh" && $0 != "zero" }, hasZero = rest.count < words.count - split || rest[0].hasPrefix("0")
            guard let minute = number(rest).flatMap(Int.init), (hasZero ? 1...9 : 10...59).contains(minute) else { continue }
            return check(hour, minute, isLate)
        }
        return number(words).flatMap(Int.init).flatMap { check($0, 0, isLate) }
    }

    private static func check(_ hour: Int?, _ minute: Int?, _ isLate: Bool?) -> Time? {
        guard let hour, let minute, (0...24).contains(hour), (0...59).contains(minute) else { return nil }
        return Time(hour: hour, minute: minute, isLate: isLate)
    }

    /// The way the field writes times. Nobody says that they mean two in the afternoon, so without a word about it, it is during the day.
    private static func written(_ time: Time, like value: String) -> String {
        let old = clock(value), minute = (time.minute < 10 ? "0" : "") + String(time.minute), isLate = time.isLate ?? (time.hour == 12 || (1..<7).contains(time.hour))
        let short = time.hour % 12 == 0 ? 12 : time.hour % 12, long = time.hour > 12 ? time.hour % 24 : isLate ? short % 12 + 12 : short % 12
        if let old, old.half.isEmpty {
            let hour = long < 10 && value.contains(/(^|\D)0\d:/) ? "0\(long)" : String(long)
            return "\(hour):\(minute)"
        }
        let half = time.hour > 12 || time.hour == 0 ? long >= 12 : isLate
        if old == nil, time.isLate == nil { return "\(time.hour):\(minute)" }
        let sign = old?.half ?? "AM", late = sign.first == "a" || sign.first == "p"
        return "\(short):\(minute) " + (late ? (half ? "pm" : "am") : half ? "PM" : "AM")
    }

    // MARK: addresses

    private static let signs = ["dot": ".", "slash": "/", "at": "@", "dash": "-", "hyphen": "-", "underscore": "_", "colon": ":", "tilde": "~"]
    /// How web addresses end, and files. A file name can have spaces before its dot, an address can't.
    private static let ends: Set = ["com", "org", "net", "edu", "gov", "info", "app", "dev", "shop", "blog", "online", "site", "store", "news", "tech", "wiki", "cloud"]
    private static let files: Set = ["pdf", "txt", "rtf", "md", "doc", "docx", "odt", "xls", "xlsx", "ods", "csv", "ppt", "pptx", "pages", "numbers", "key", "epub", "jpg", "jpeg", "png", "gif", "heic", "webp", "svg", "psd",
                                     "mp3", "m4a", "wav", "aiff", "flac", "mp4", "mov", "avi", "mkv", "zip", "gz", "tar", "dmg", "pkg", "iso", "html", "css", "js", "ts", "json", "xml", "yaml", "py", "rb", "sh", "swift"]

    private static func address(_ words: [String], _ plain: [String]) -> String? {
        // "Forward slash" is one sign.
        let all = plain.indices.filter { plain[$0] != "forward" || $0 + 1 == plain.count || plain[$0 + 1] != "slash" }, words = all.map { words[$0] }, plain = all.map { plain[$0] }
        let dots = plain.indices.filter { plain[$0] == "dot" && $0 > 0 && $0 + 1 < plain.count }
        if let last = dots.last {
            // It is a word like any other in "polka dot dress" and "the orange dot on my screen". So what comes after it has to be an end, or a number behind
            // another one, and then nothing may follow but the next sign.
            // "Where the red dot is" doesn't end like "about dot me".
            let end = plain[last + 1], isNumber = plain[last - 1].last?.isNumber ?? false && end.allSatisfy(\.isNumber), isCountry = end.count == 2 && (last == 1 || signs[plain[last - 2]] != nil || !Names.common.contains(end))
            guard isNumber || isCountry || ends.contains(end) || files.contains(end), last + 2 == plain.count || signs[plain[last + 2]] != nil else { return nil }
        } else if !(plain.first == "slash" && plain.count > 1) {
            // "example.com slash news" is how the hearing writes it.
            guard plain.indices.dropLast(2).contains(where: { plain[$0].contains(".") && plain[$0 + 1] == "slash" }) else { return nil }
        }
        let isWeb = dots.contains { !files.contains(plain[$0 + 1]) && (ends.contains(plain[$0 + 1]) || plain[$0 + 1].count == 2) }
        var out = "", isOpen = false
        for (i, word) in words.enumerated() {
            let word = word.trimming("?!"), sign = signs[plain[i]].flatMap { plain[i] == "at" && !(isWeb && i > 0 && dots.contains { $0 > i }) ? nil : $0 }
            if let sign { (out, isOpen) = (out + sign, false) } else { (out, isOpen) = (out + (isOpen && !isWeb ? " " : "") + word, true) }
        }
        return out
    }

    // MARK: running text

    private static let marks: [([String], String)] = [
        (["question", "mark"], "?"), (["exclamation", "mark"], "!"), (["exclamation", "point"], "!"), (["full", "stop"], "."), (["new", "line"], "\n"), (["new", "paragraph"], "\n\n"),
        (["comma"], ","), (["period"], "."), (["semicolon"], ";"), (["colon"], ":"),
        (["close", "quote"], "\""), (["end", "quote"], "\""), (["in", "quotes"], "\""),
    ]
    /// "The trial period" and "a comma" are about the thing and not the sign.
    private static let meansTheThing: Set = ["the", "a", "an", "this", "that", "my", "your", "his", "her", "our", "their", "each", "every", "no", "time", "trial", "grace", "first", "second", "third", "last", "next", "long", "short"]

    private static func mark(_ words: [String], at i: Int) -> ([String], String)? {
        guard i > 0, i < words.count, let (phrase, sign) = marks.first(where: { words[i...].starts(with: $0.0) }) else { return nil }
        // "Is it this question mark" ends with it, and "a new line of shoes" has no sign.
        let before = phrase.count > 1 ? ["a", "an", "the", "my", "your", "our", "their"] : meansTheThing
        return before.contains(words[i - 1]) ? nil : (phrase, sign)
    }

    private static let markEndings = Set(marks.compactMap { $0.0.last })

    static func namesMark(_ words: [String]) -> Bool {
        words.contains(where: markEndings.contains) && marks.contains { Safety.contains(words, $0.0) }
    }

    /// The model may have stopped at the last word, just before the sign that goes with it.
    private static func withMarks(_ text: String, in request: String) -> String? {
        let words = request.split(whereSeparator: \.isWhitespace).map(String.init)
        let plain = words.map { $0.lowercased().trimming(",.;:!?") }
        guard plain.contains(where: markEndings.contains), let place = Speech.places(of: text, in: words).last else { return nil }
        let open = plain[..<place.lowerBound].suffix(2) == ["open", "quote"]
        var end = place.upperBound
        while let (phrase, _) = mark(plain, at: end) { end += phrase.count }
        let after = words[place.upperBound..<end].map { " " + $0 }
        return (open ? "open quote " : "") + text + after.joined()
    }

    /// Signs that were said out loud become signs: "see you soon exclamation mark".
    public static func prose(_ said: String) -> String {
        let words = said.split(separator: " ").map(String.init), plain = words.map { $0.lowercased().trimming(",.;:!?") }
        var out = "", i = 0, isStart = false
        while i < words.count {
            if plain[i...].starts(with: ["open", "quote"]) {
                out += out.isEmpty ? "\"" : " \""
                i += 2
                continue
            }
            if let (phrase, sign) = mark(plain, at: i) {
                // The hearing puts commas around such words. One in front of a new line was meant.
                let trim = sign.first == "\n" ? " " : sign == "\"" ? ", " : ",.;: "
                out = String(out.trimmingSuffix { trim.contains($0) })
                if phrase == ["in", "quotes"], !out.hasPrefix("\"") { out = "\"" + out }
                if sign.first == "\n" || !out.hasSuffix(sign) { out += sign }
                (i, isStart) = (i + phrase.count, ".?!\n".contains(sign.last!))
                continue
            }
            if !out.isEmpty, out.last != "\n", plain[..<i].suffix(2) != ["open", "quote"] { out += " " }
            out += isStart ? words[i].prefix(1).uppercased() + words[i].dropFirst() : words[i]
            (i, isStart) = (i + 1, false)
        }
        return out
    }
}
