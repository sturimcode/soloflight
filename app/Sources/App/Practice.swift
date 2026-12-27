import Stage
import SwiftUI

/// A lamp to try the app on, so the first thing anyone says to it can't do any harm.
@MainActor @Observable final class Practice {
    enum Light: String, CaseIterable {
        case amber = "Amber", green = "Green", blue = "Blue"
        var color: Color {
            switch self {
            case .amber: Color(red: 1, green: 0.70, blue: 0.36)
            case .green: Color(red: 0.48, green: 0.89, blue: 0.48)
            case .blue: Color(red: 0.44, green: 0.70, blue: 1)
            }
        }
    }

    /// One sentence to say, and what it shows about the app.
    struct Lesson {
        let phrase: String, parts: [LampPanel.Part], after: String
        let begins: @MainActor (Practice) -> Void, isDone: @MainActor (Practice) -> Bool
    }

    /// The two in the first window, one to type and one to say. They also work before the large model is here.
    static let toType = Lesson(phrase: "Turn on the lamp", parts: [.lamp], after: "It found the switch and pressed it.\nIt works the same way in your other apps.",
                               begins: { ($0.isOn, $0.light, $0.brightness) = (false, .amber, 60) }, isDone: { $0.isOn })
    static let toSay = Lesson(phrase: "Turn off the lamp", parts: [.lamp], after: "You can talk to it like this in any app.",
                              begins: { ($0.isOn, $0.light, $0.brightness) = (true, .amber, 60) }, isDone: { !$0.isOn })

    /// A single step, two steps in one sentence, writing, and changing your mind.
    static let lessons = [
        toType,
        Lesson(phrase: "Make it green and set the brightness to 90", parts: [.lamp, .color, .brightness], after: "You can put several things into one sentence.",
               begins: { ($0.isOn, $0.light, $0.brightness) = (true, .amber, 40) }, isDone: { $0.light == .green && $0.brightness > 85 }),
        Lesson(phrase: "Write dinner at seven in the note", parts: [.lamp, .note], after: "It writes into the text fields of your other apps, too.",
               begins: { ($0.isOn, $0.light, $0.note) = (true, .amber, "") }, isDone: { $0.note.lowercased().contains("seven") || $0.note.contains("7") }),
        Lesson(phrase: "Make it blue. No, amber.", parts: [.lamp, .color], after: "You can change your mind halfway through.",
               begins: { ($0.isOn, $0.light) = (true, .green) }, isDone: { $0.light == .amber }),
    ]

    var isOn = false
    var light = Light.amber
    var brightness = 60.0
    var note = ""
    private(set) var lesson = toType
    private(set) var number = 0
    /// How many words of the sentence have been heard.
    private(set) var heard = 0
    /// Something has been heard, even if it was something else.
    private(set) var isHeard = false
    private(set) var isDone = false
    var isTyping = false
    /// The orb is there, and it listens or waits for what they type.
    var isOpen = false
    var isListening = false
    /// It has been listening for a while, and nobody has said a word.
    var isQuiet = false
    /// It stopped before anything was done.
    var isOver = false

    var isLast: Bool { number == Self.lessons.count - 1 }

    func begin(_ number: Int) {
        self.number = number
        begin(Self.lessons[number])
    }

    func begin(_ lesson: Lesson) {
        (self.lesson, heard, isHeard, isDone, isQuiet, isOver) = (lesson, 0, false, false, false, false)
        lesson.begins(self)
    }

    func hear(_ words: String) {
        guard !isDone else { return }
        if !words.isEmpty { (isHeard, isQuiet) = (true, false) }
        heard = Self.count(lesson.phrase, in: words)
    }

    /// Called after the app has done something. Clicking the controls by hand doesn't count.
    func look() { if lesson.isDone(self) { isDone = true } }

    /// How many words of a sentence somebody has said so far, whatever else they say in between.
    static func count(_ phrase: String, in heard: String) -> Int {
        func words(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        var said = words(heard)[...], count = 0
        for word in words(phrase) {
            guard let at = said.firstIndex(of: word) else { break }
            said = said[(at + 1)...]
            count += 1
        }
        return count
    }
}

/// All the sentences, one after the other, for whoever wants to see more of what it can do.
struct PracticeView: View {
    let practice: Practice
    let again: () -> Void, next: () -> Void, close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        TryPage(practice: practice, text: text, button: practice.isLast ? "Done" : "Next", next: practice.isLast ? close : next, again: again)
            .animation(isCalm ? nil : .easeInOut(duration: 0.25), value: practice.number)
    }

    private var text: String {
        if practice.isDone { return practice.lesson.after }
        if practice.isOver { return "It has stopped. You can try it again, or skip this one." }
        if practice.isOpen, !practice.isTyping, !practice.isListening { return "" }
        return practice.isTyping ? Words.field : practice.isQuiet ? Words.quiet : Words.listening
    }
}

/// A shortcut drawn as the keys to press, because few people know what the symbols in menus mean.
struct ShortcutView: View {
    let combo: Keys.Combo
    var size: CGFloat = 12.5
    /// The keys light up while somebody presses them.
    var isPressed = false

    var body: some View {
        HStack(spacing: size * 0.32) {
            ForEach(combo.caps, id: \.self) { cap in
                Text(cap)
                    .font(.system(size: size, weight: .medium))
                    .padding(.horizontal, size * 0.64)
                    .frame(minWidth: size * 2.1, minHeight: size * 1.92)
                    .foregroundStyle(isPressed ? AnyShapeStyle(Color(red: 0.04, green: 0.20, blue: 0.16)) : AnyShapeStyle(.primary))
                    .background(isPressed ? AnyShapeStyle(LinearGradient(colors: [Tint.warm, Tint.rich], startPoint: .topTrailing, endPoint: .bottomLeading)) : AnyShapeStyle(Color(nsColor: .controlBackgroundColor)), in: .rect(cornerRadius: size * 0.48))
                    .overlay { RoundedRectangle(cornerRadius: size * 0.48).strokeBorder(Color.primary.opacity(0.2), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.14), radius: 0, y: 1)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(combo.caps.joined(separator: ", "))
    }
}
