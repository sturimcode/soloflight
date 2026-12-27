/// The keys of a calculator. A sum is entered in one go.
public struct Keypad: Sendable {
    private var keys: [Character: Control] = [:]
    /// What to press so that a new sum doesn't go on from what stands there. "Clear" often takes back only the last number, and turns into "All Clear".
    private let clears: [Control]
    /// Everything that takes away some of what stands there.
    private let wipes: [Control]

    private static let signs: [Character: Set<String>] = [
        "+": ["add", "plus"], "-": ["subtract", "minus"], "*": ["multiply", "multiply by", "times"], "/": ["divide", "divide by", "divided by"],
        "%": ["percent"], ".": ["point", "decimal", "decimal point"], "=": ["equals"],
    ]
    private static let same: [Character: Character] = ["\u{D7}": "*", "x": "*", "\u{B7}": "*", "\u{F7}": "/", ":": "/", "\u{2212}": "-", "\u{2013}": "-"]

    /// Nil when there is no calculator in front.
    public init?(_ screen: Screen) {
        let buttons = screen.controls.filter { $0.kind == .button && $0.isEnabled }
        guard Set(buttons.lazy.map(\.name).filter { $0.count == 1 }).count >= 10 else { return nil }
        for button in buttons {
            let words = Speech.plain(button.name).joined(separator: " ")
            let sign = button.name.count == 1 ? button.name.first.map { Self.same[$0] ?? $0 } : Self.signs.first { $0.value.contains(words) }?.key
            guard let sign, sign.isASCII, sign.isNumber || Self.signs[sign] != nil, keys[sign] == nil else { continue }
            keys[sign] = button
        }
        func key(_ names: Set<String>) -> Control? { buttons.first { names.contains(Speech.plain($0.name).joined(separator: " ")) } }
        clears = key(["all clear", "ac", "clear all"]).map { [$0] } ?? key(["clear", "c"]).map { [$0, $0] } ?? []
        wipes = buttons.filter { ["all clear", "ac", "clear all", "clear", "c", "clear entry", "ce", "delete", "backspace"].contains(Speech.plain($0.name).joined(separator: " ")) }
        guard "0123456789+-*/=".allSatisfy({ keys[$0] != nil }) else { return nil }
    }

    public func has(_ control: Int) -> Bool { keys.values.contains { $0.id == control } }

    /// Whether this only makes room for the next sum. Whoever says "sorry, it was 13" wants the old one gone, and that is so once the new one is in. When they
    /// name the key, they mean it.
    public func onlyMakesRoom(_ control: Int, for said: String) -> Bool {
        wipes.first { $0.id == control }.map { key in !Speech.plain(said).contains { $0 == Speech.plain(key.name).last } } ?? false
    }

    /// What to press for a sum like "64*18%=", or for one that goes on from what stands there, like "+12=". Nil when it isn't one.
    public func presses(for sum: String) -> [Control]? {
        guard let sum = Self.tidy(sum) ?? Self.sign(sum) else { return nil }
        let isNew = sum.first!.isNumber && sum.contains { "+-*/=".contains($0) }, presses = sum.compactMap { keys[$0] }
        return presses.count == sum.count ? (isNew ? clears : []) + presses : nil
    }

    /// The way people write it: "64 × 18% =".
    public static func shown(_ sum: String) -> String {
        let signs: [Character: String] = ["+": " + ", "-": " \u{2212} ", "*": " \u{D7} ", "/": " \u{F7} ", "=": " = "]
        return (tidy(sum) ?? sign(sum) ?? "").reduce(into: "") { out, key in out += (signs[key] ?? String(key)).drop { $0 == " " && out.last == " " } }.trimming(" ")
    }

    /// What is left of a sum, as people write it, once these steps have been done. "And then double it" may come while the first part is being entered.
    public static func rest(of sum: String, after done: [String]) -> String {
        done.reduce(sum) { rest, step in
            guard step.hasPrefix("pressed \""), case let one = step.dropFirst(9).dropLast(), rest == one || one.hasSuffix("=") && rest.hasPrefix(one) else { return rest }
            return String(rest.dropFirst(one.count)).trimming(" ")
        }
    }

    /// Whether these steps entered something in a calculator, the way they are told to the model.
    public static func isUsed(in did: String) -> Bool {
        let parts = did.split(separator: "\"", omittingEmptySubsequences: false).map(String.init)
        return zip(parts, parts.dropFirst()).contains { $0.hasSuffix("pressed ") && (tidy($1) ?? sign($1)) != nil }
    }

    /// Only numbers with signs between them. Nil for anything else.
    static func tidy(_ sum: String) -> String? {
        var out = "", isPoint = false
        var letters = Array(sum.lowercased())
        // What stands in brackets at the beginning is worked out first anyway.
        if letters.first == "(", let end = letters.firstIndex(of: ")") {
            letters[end] = "="
            letters.removeFirst()
        }
        for (i, letter) in letters.enumerated() where !" $\u{20AC}\u{A3}".contains(letter) {
            // "1,440" is one number.
            if letter == ",", i + 3 < letters.count, letters[(i + 1)...(i + 3)].allSatisfy(\.isNumber) { continue }
            let sign = same[letter] ?? letter, last = out.last
            switch sign {
            case _ where sign.isASCII && sign.isNumber:
                guard last != "%", last != "=" else { return nil }
            case ".":
                guard !isPoint, last != "%" else { return nil }
                if !(last?.isNumber ?? false) { out.append("0") }
            case "%", "=":
                guard last?.isNumber ?? false || sign == "=" && last == "%" else { return nil }
            case "+", "-", "*", "/":
                guard last.map({ $0.isNumber || $0 == "%" || $0 == "=" }) ?? true else { return nil }
            default: return nil
            }
            isPoint = sign == "." || isPoint && sign.isNumber
            out.append(sign)
        }
        return out.contains(where: \.isNumber) && out.last != "." ? out : nil
    }

    /// One key on its own, like "=".
    private static func sign(_ text: String) -> String? {
        let text = text.trimming(" ")
        guard text.count == 1, let first = text.first, let sign = [same[first] ?? first].first(where: { signs[$0] != nil }) else { return nil }
        return String(sign)
    }
}
