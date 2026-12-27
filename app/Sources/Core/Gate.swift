/// Decides when an answer is good enough to act on, while the person may still be talking.
public enum Gate {
    /// Silence that is enough, silence that is enough when the sentence could well go on, and silence after which even a lone "play" was everything.
    public static let pause = 0.3, patience = 0.6, doubt = 1.2
    /// How likely the best of the choices has to be before the app asks which one it is. Below this a question only gets in the way.
    package static let worthAsking = 0.3
    /// From here on it counts as sure. Some things need that much, because being wrong would lead them away from what they are looking at.
    package static let surely = 0.85
    /// Of 416 finished and 68 unfinished requests scored after a right step, 196 and none reached 0.5 for "nothing". In between only the window can tell, and below 0.05
    /// another wish is likely enough to ask about.
    package static let nothingLeft = 0.5, surelyLeft = 0.05
    /// After this much silence, words that led to nothing are forgotten.
    public static let forget = 3.0
    /// The note needs time to be read even when the words are forgotten or the shortcut has been released.
    public static let noteFor = 4.0

    enum Verdict { case wait, act, ask }

    /// How sure the model has to be. More when something is changed than when something is only shown. What can't be taken back is asked about anyway.
    public static func enough(_ risk: Risk) -> Double { risk == .waits ? 0.65 : 0.55 }

    /// Silence only says that they are done talking. It never makes up for being unsure.
    static func isOver(_ words: String, silence: Double, sure: Double = 0) -> Bool {
        // They have taken all of it back.
        if words.isEmpty { return silence >= pause }
        if Speech.isUnfinished(words) {
            guard silence >= doubt, sure >= surely else { return false }
            // "Shelf A" can end here. "Delete a", "delete the" and a hesitation still need an object.
            let all = Speech.plain(words)
            if all.last == "a" { return all.dropLast().last.map { !Speech.wishes.contains($0) } == true }
            return ["from", "with", "at", "by", "to", "of", "is"].contains(all.last ?? "")
        }
        return silence >= (Speech.isLikelyAStart(words) ? doubt : Speech.mayGoOn(words) ? patience : pause)
    }

    /// A good choice can come at the first pause. To say that nothing fits, give them time to finish the question or say what to do.
    static func canSayNothingFits(_ words: String, silence: Double) -> Bool {
        if silence >= forget { return true }
        guard silence >= doubt, !Speech.isLikelyAStart(words), !Speech.mayGoOn(words) else { return false }
        let start = Speech.plain(words).drop { Speech.filler.contains($0) || Speech.isHum($0) }
        return Speech.isOneQuestion(words) || Speech.startsWish(start) && !Speech.dictates(words)
    }

    /// `said` is what the answer is about and `words` is what they have said by now. `finished` means they pressed Return, so there is nothing to wait for.
    static func verdict(_ sure: Double, _ risk: Risk, about said: String, words: String, silence: Double, finished: Bool) -> Verdict {
        let isSure = sure >= enough(risk)
        guard said == words else {
            // "Open Safari and": the first part is over, whatever comes now.
            return isSure && risk == .free && Speech.isNextStep(from: said, to: words) ? .act : .wait
        }
        if finished { return isSure ? .act : .ask }
        guard isOver(words, silence: silence, sure: sure) else { return .wait }
        return isSure ? .act : silence >= patience ? .ask : .wait
    }
}
