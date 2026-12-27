/// What a number is measured in. Whoever says "800 pixels" doesn't want 800 in a box that is set to inches.
public enum Units {
    /// Each line is something that can be measured, with the ways to write each of its units. A short one comes last.
    private static let kinds: [[[String]]] = [
        [["pixels", "pixel", "px"], ["inches", "inch", "in"], ["centimeters", "centimeter", "centimetres", "centimetre", "cm"], ["millimeters", "millimeter", "millimetres", "millimetre", "mm"],
         ["meters", "meter", "metres", "metre", "m"], ["feet", "foot", "ft"], ["points", "point", "pts", "pt"], ["picas", "pica", "pc"], ["percent", "%"]],
        [["milliseconds", "millisecond", "ms"], ["seconds", "second", "secs", "sec", "s"], ["minutes", "minute", "mins", "min"], ["hours", "hour", "hrs", "hr", "h"], ["days", "day", "d"],
         ["weeks", "week", "wks", "wk"], ["months", "month", "mo"], ["years", "year", "yrs", "yr"]],
        [["bytes", "byte", "b"], ["kilobytes", "kilobyte", "kb"], ["megabytes", "megabyte", "mb"], ["gigabytes", "gigabyte", "gb"], ["terabytes", "terabyte", "tb"]],
    ]
    /// These are other words when somebody says them: "put 800 in the box".
    private static let doubtful: Set = ["in", "m", "s", "h", "d", "b", "mo", "pc"]
    private static let less: Set = ["smaller", "less", "narrower", "shorter", "lower", "thinner"], more: Set = ["bigger", "larger", "more", "wider", "taller", "higher", "longer", "thicker"]
    private static let shrinks: Set = ["down", "reduce", "decrease", "shrink", "cut", "lower"], grows: Set = ["up", "increase", "grow", "enlarge", "raise", "extend"]

    /// Which unit a text is, when it is nothing else. "Pixels/inch" isn't one.
    private static func place(of text: String) -> (kind: Int, unit: Int)? {
        let word = text.lowercased().trimming(" .")
        for (i, units) in kinds.enumerated() { if let unit = units.firstIndex(where: { $0.contains(word) }) { return (i, unit) } }
        return nil
    }

    public static func areSame(_ a: String, _ b: String) -> Bool { place(of: a).flatMap { a in place(of: b).map { a == $0 } } ?? false }
    private static func areAlike(_ a: String, _ b: String) -> Bool { place(of: a).flatMap { a in place(of: b).map { a.kind == $0.kind } } ?? false }

    static func isSaid(_ word: String) -> Bool { !doubtful.contains(word) && place(of: word) != nil }

    private static func words(_ text: String) -> [String] { Speech.plain(text.replacing("%", with: " percent ")) }

    /// The unit they say with this number: "800 pixels", "ten centimeters wide", "800 by 600 pixels".
    public static func said(with number: String, in text: String) -> String? {
        let all = words(text), part = words(number)
        if part.count > 1, let last = part.last, isSaid(last) { return last }
        guard !part.isEmpty, part.count < all.count else { return nil }
        for start in 0..<(all.count - part.count) where all[start..<(start + part.count)].elementsEqual(part) {
            var rest = all[(start + part.count)...]
            if let by = rest.first, ["by", "x"].contains(by) { rest = rest.dropFirst().drop { Speech.saysNumber($0) } }
            if let next = rest.first, isSaid(next) { return next }
        }
        return nil
    }

    /// The menu that says what this field is measured in, when that has to be another unit for this number, and which.
    public static func toChange(for field: Control, _ number: String, in text: String, on screen: Screen) -> (control: Control, unit: String)? {
        guard let unit = said(with: number, in: text), share(of: field, for: number, in: text) == nil else { return nil }
        func distance(_ other: Control) -> Double { abs(other.box.middle.y - field.box.middle.y) + abs(other.box.middle.x - field.box.middle.x) / 4 }
        let menu = screen.controls.filter { $0.kind == .menu && $0.part == field.part && $0.isEnabled && areAlike($0.value, unit) }.min { distance($0) < distance($1) }
        return menu.flatMap { areSame($0.value, unit) ? nil : ($0, unit) }
    }

    /// What to write for a number that they have said. Some fields show their unit themselves, "22 pt", and take another one as well.
    static func written(_ number: String, _ unit: String?, into field: Control) -> String {
        guard let unit, let own = field.value.split(whereSeparator: \.isWhitespace).last.map({ String($0.drop { $0.isNumber || ".,-".contains($0) }) }), areAlike(own, unit), !areSame(own, unit),
              let place = place(of: unit), let short = kinds[place.kind][place.unit].last else { return number }
        return number + " " + short
    }

    /// "30 percent smaller" is about what stands there now, whatever that is measured in. Nil when they say something else.
    static func share(of field: Control, for number: String, in text: String) -> String? {
        let all = words(text), there = field.value.prefix { $0.isNumber || $0 == "." }, unit = field.value.dropFirst(there.count)
        guard let now = Double(there), unit.allSatisfy({ !$0.isNumber }), let end = all.firstIndex(of: "percent"), let first = words(number).first else { return nil }
        let start = all[..<end].lastIndex { !Speech.saysNumber($0) }.map { $0 + 1 } ?? 0
        guard start < end, all[start..<end].contains(first), let share = Written.number(Array(all[start..<end])).flatMap(Double.init) else { return nil }
        let next = end + 1 < all.count ? all[end + 1] : "", isBy = start > 0 && all[start - 1] == "by", said = Set(all)
        let isLess = less.contains(next) || isBy && !said.isDisjoint(with: shrinks.union(less)), isMore = more.contains(next) || isBy && !said.isDisjoint(with: grows.union(more))
        guard isLess != isMore, !isLess || share < 100 else { return nil }
        // As exact as what is there.
        let scale = there.contains(".") ? 100.0 : 1, new = (now * (isLess ? 100 - share : 100 + share) / 100 * scale).rounded() / scale
        guard new < 1e15 else { return nil }
        return (new == new.rounded() ? String(Int(new)) : String(new)) + unit
    }
}
