import AppKit
import Core
import SwiftUI

/// Draws cards into a picture, to look at them without a window on screen.
@MainActor package func picture(of questions: [Question], isTyping: Bool = false, isDark: Bool = false) -> CGImage? {
    let notes = [Wording.trouble(.grayedOut, at: Control(id: 0, kind: .button, name: "Send")), Wording.trouble(.notUnderstood)].map(Bubble.Content.note)
    let cards = questions.map { .question(Wording.question($0, isTyping: isTyping)) } + notes
    return picture(of: Sheet(columns: (0..<3).map { column in cards.indices.filter { $0 % 3 == column } }) { CardView(content: cards[$0]) { _ in } }, on: isDark ? 0.2 : 0.95, isDark: isDark)
}

/// The card with an answer. `background` is what lies behind it, from black to white, and `scale` how much larger than usual somebody wants to read.
@MainActor package func pictureOfAnswers(on background: Double, isDark: Bool = false, scale: CGFloat = 1) -> CGImage? { picture(of: answers(scale), on: background, isDark: isDark) }

/// Everything it can look like: while it reads, while it writes, a short answer, none, none but a way on, a long title, six sentences, and more than fits.
@MainActor private func answers(_ scale: CGFloat) -> some View {
    let pool = "Eastfield Pool", ferries = "Island Ferries"
    let summary = "Eastfield Pool is open every day, from 6:30 in the morning until 9 in the evening on most weekdays. On Fridays it closes at 7, and on weekends it's open from 8 to 6. The last people are let in 45 minutes before that. A single swim costs six dollars, and a card for ten costs fifty. The swimming club has lanes one to three on Tuesday evenings. On the first Sunday of the month everybody swims for free."
    let strike = "The strike began on March 3, after the crews had asked for a ninth person on every boat.\n\nThe company said that eight had always been enough, and pointed to the new engines. For eleven days nothing sailed, and the island got its bread by helicopter.\n\n"
    let all: [(String, String, Bool, String?)] = [
        (pool, "", false, nil), (ferries, "The last boat ", false, nil), (ferries, "The last boat leaves at 22:15.", true, nil), (pool, "It doesn't say.", true, nil),
        (ferries, "It doesn't say.", true, "when does the last boat leave"),
        ("Why the ferries stood still for eleven days, and what has to happen before they sail again - The Harbour Courier", "The crews wanted a ninth person on every boat. The company gave in after eleven days, and the first ferry left on \"calm water\" at noon.", true, nil),
        (pool, summary, true, nil), ("The Harbour Courier", strike + summary, true, nil)]
    let cards = all.map { title, text, isWhole, lookUp in
        let model = Answer.Model(scale: scale), place = Answer.Place(box: CGRect(x: 0, y: 0, width: Look.answer.width * scale, height: Look.answer.height * scale))
        for (text, isWhole) in [("", false), (text, isWhole)] { model.write(text, about: title, isWhole: isWhole, lookUp: lookUp, at: place) }
        return AnswerCard(model: model, shown: model.letters, height: model.height)
    }
    return Sheet(columns: [[0, 1, 2, 3, 4, 5], [6, 7]]) { cards[$0] }
}

@MainActor private func picture(of sheet: some View, on background: Double, isDark: Bool) -> CGImage? {
    let renderer = ImageRenderer(content: sheet.background(Color(white: background)).environment(\.colorScheme, isDark ? .dark : .light))
    renderer.scale = 2
    var image: CGImage?
    NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance { image = renderer.cgImage }
    return image
}

private struct Sheet<Item: View>: View {
    let columns: [[Int]]
    @ViewBuilder let item: (Int) -> Item

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            ForEach(columns, id: \.self) { column in VStack(spacing: 28) { ForEach(column, id: \.self) { item($0) } } }
        }
        .padding(36)
    }
}
