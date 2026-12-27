/// What to write when somebody says what to tell a person. In "ask June if she can bring the salad" there are no words that June could get as they are. What goes to her is
/// "Can you bring the salad?".
public enum Message {
    private static let task = """
        Somebody tells their Mac what to write to somebody. You write what goes into the message, and nothing else. Keep to their own words. Whoever gets the message \
        is "you" in it, also when they say he, she, they or the name. Leave out what they only say to the Mac, and add nothing: no greeting, no name, no thanks.
        """

    private static let examples = [
        ("tell Lena that the train is late and I'll be there around nine", "The train is late and I'll be there around nine"),
        ("ask Omar if he can bring the big cooler on Sunday", "Can you bring the big cooler on Sunday?"),
        ("let her know that her package is at the front desk", "Your package is at the front desk"),
        ("write thanks, that helps a lot", "Thanks, that helps a lot"),
        ("open the chat with Sam and ask him what time his flight lands, then send it", "What time does your flight land?"),
        ("say I'll tell him tomorrow", "I'll tell him tomorrow"),
        ("um, tell Dale he left his umbrella here, it's the green one", "You left your umbrella here, it's the green one"),
        ("reply that Friday is fine but not before ten", "Friday is fine but not before ten"),
        ("can you ask Dana whether the shop still has my jacket and what it costs", "Does the shop still have my jacket, and what does it cost?"),
        ("remind them in the group that the meeting starts at two", "Remember, the meeting starts at two"),
        ("I'm stuck at work, tell Nora I won't make it to dinner and that she should start without me", "I won't make it to dinner, start without me"),
        ("go to Harborlink and tell Priya on there that we took the early ferry because the late one was full", "We took the early ferry because the late one was full"),
        ("ask Lena to send me the address again", "Can you send me the address again?"),
        ("tell them the train is at five, no wait, six, and close the chat after that", "The train is at six"),
        ("text Lena to tell her mom that dinner is ready", "Tell your mom that dinner is ready"),
        ("say in the chat that the boxes are here, but don't send it yet", "The boxes are here"),
        ("let him know his order is here and he can expect a call from me", "Your order is here and you can expect a call from me"),
        ("write I can't find the tickets, did you take them? I looked in the drawer and in the car", "I can't find the tickets, did you take them? I looked in the drawer and in the car"),
    ]

    /// All of it, with the marks of the chat format.
    public static let lesson = "<|im_start|>system\n\(task)\(Lesson.ends)\n" + examples.map { Lesson.asks + question($0) + Lesson.answers + $1 + Lesson.ends + "\n" }.joined()

    public static func question(_ said: String) -> String { "They say: \"\(said)\"" }

    /// Whether they say what somebody should be told or asked: "tell June I'm late", "let them know", "write Theo that it works". Not when they dictate word for word:
    /// "write I'll tell him tomorrow".
    public static func isMeant(in said: String) -> Bool { !telling(Speech.plain(said)).isEmpty }

    /// Whether what somebody should be told goes into this field. In a new mail the name comes first, and that goes into "To". `said` can also be dictated word for word.
    /// That may just as well be a line for a document, and only in a message everything they say belongs in there.
    public static func goes(into field: Control, on screen: Screen, _ said: String) -> Bool {
        guard !field.looksUp, !field.isSecret, !field.isInPlace else { return false }
        let words = Set(Speech.plain(field.name)), isBox = !words.isDisjoint(with: boxes)
        guard isMeant(in: said) else { return isBox && field.value.isEmpty }
        // Whatever a chat calls it, the only place to write there is the one. A form has more of them, and in "set the place to Harbor Hall and tell June" the first is for something else.
        return isBox || field.isText || words.isDisjoint(with: others) && !screen.controls.contains { $0.id != field.id && $0.kind == .field && !$0.looksUp }
    }
    /// What fields are called that a message goes into, and those around them.
    private static let boxes: Set = ["message", "messages", "reply", "comment", "comments", "chat", "review", "answer", "post", "response", "feedback", "body", "imessage"]
    private static let others: Set = ["to", "cc", "bcc", "from", "recipient", "recipients", "subject", "title", "name", "email", "mail", "address", "phone", "telephone", "number", "date"]

    /// Whether they want more than one thing told: "tell June yes and ask Theo about Friday". In "tell June to ask Theo about Friday" all of it is for June.
    public static func isSeveral(in said: String) -> Bool {
        let words = Speech.plain(said)
        return telling(words).dropFirst().contains { words[$0 - 1] != "to" || $0 > 1 && ["and", "then"].contains(words[$0 - 2]) }
    }

    /// What isn't there yet of a message, when they have gone on talking after its beginning was written.
    public static func rest(of message: String, after wrote: [String]) -> String {
        wrote.reduce(message) { left, old in
            guard let place = Passage.find(old, in: left), Speech.plain(String(left[..<place.lowerBound])).isEmpty else { return left }
            return String(left[place.upperBound...]).trimming(" ")
        }
    }

    /// Whether this says nothing that they haven't said. Little words may be others, because whoever is "he" to them is "you" in the message. And what is only for the Mac
    /// isn't in there: "tell June".
    public static func isTheirs(_ message: String, said: String) -> Bool {
        let heard = Speech.plain(said), words = Speech.plain(message), all = Set(heard).union(heard.compactMap { Names.numbers[$0] }), told = telling(heard)
        // What they dictate is taken word for word.
        if told.isEmpty { return !words.isEmpty && heard.count >= words.count && (0...(heard.count - words.count)).contains { heard[$0...].starts(with: words) } }
        guard !words.isEmpty, !isTurned(words, heard[(told[0] + 1)...]), told.first.map({ i in !zip(words, words.dropFirst()).contains { $0 == heard[i] && $1 == heard[i + 1] } }) ?? true else { return false }
        return words.allSatisfy { word in
            all.contains(word) || little.contains(word) || Names.numbers[word].map(all.contains) ?? false || !word.contains(where: \.isNumber) && heard.contains { Names.areAlike($0, word) }
        }
    }

    /// Whether it says the opposite, or only half of it: "I can come" for "tell her I can't come", and "Friday is fine" without "but not before ten". Every "not" of theirs has to be in
    /// there, and no other one.
    private static func isTurned(_ words: [String], _ heard: ArraySlice<String>) -> Bool {
        /// What every "not" is about: the next word that says something by itself. "Don't forget the key" is what somebody is reminded of.
        func nots(_ all: [String]) -> [String] {
            all.indices.compactMap { i in
                guard turning.contains(all[i]) || all[i] == "no" && i > 0 && having.contains(all[i - 1]) else { return nil }
                let after = all[(i + 1)...]
                return after.first { !Names.common.contains($0) } == "forget" ? nil : after.first { !little.contains($0) } ?? after.first ?? all[i]
            }
        }
        // "But don't send it yet" is for the Mac.
        let theirs = nots(Array(heard)).filter { about in !onTheMac.contains(about) || words.contains { Names.areAlike($0, about) } }
        return nots(words).count != theirs.count || words.contains("no") && !heard.contains("no")
    }
    private static let turning: Set = ["not", "never", "cannot", "cant", "dont", "doesnt", "didnt", "isnt", "arent", "wasnt", "werent", "wont", "couldnt", "shouldnt", "wouldnt", "havent", "hasnt", "hadnt", "mustnt",
                                       "neednt", "aint", "nobody", "nothing", "none", "neither", "nor", "without", "hardly", "barely"]
    /// In front of these a "no" is a "not any", and not the beginning of an answer: "we have no milk".
    private static let having: Set = ["have", "has", "had", "having", "is", "are", "was", "were", "theres", "got", "get", "with", "see", "need", "needs", "want", "wants", "make", "makes", "made", "in", "at", "by"]
    private static let onTheMac: Set = ["send", "post", "submit", "press", "hit", "click", "close", "delete", "open"]

    /// Where they begin to say what somebody should be told. There is always a word after it.
    private static func telling(_ words: [String]) -> [Int] {
        var out: [Int] = []
        for i in words.indices.dropLast() {
            let next = words[i + 1], rest = words[(i + 1)...], before = i > 0 ? words[i - 1] : nil
            switch words[i] {
            case "tell", "ask", "remind", "inform", "warn", "thank", "invite", "wish": if !["me", "you", "us"].contains(next) { out.append(i) }
            // Both are things as well: "make the text bigger", "open the first message".
            case "text", "message", "email", "mail": if rest.count > 1, before.map(ahead.contains) ?? true { out.append(i) }
            case "let": if rest.prefix(5).contains("know") { out.append(i) }
            case "find": if next == "out" { out.append(i) }
            case "check": if ["with", "if", "whether"].contains(next) { out.append(i) }
            case "see": if ["if", "whether"].contains(next) { out.append(i) }
            case "write", "say", "answer", "reply", "respond", "type", "put", "send", "add", "mention", "explain":
                if rest.prefix(4).contains(where: ["that", "whether", "if"].contains) { out.append(i) } else if out.isEmpty, ["write", "say", "answer", "reply", "respond", "type", "put"].contains(words[i]) { return [] }
            default: break
            }
        }
        return out
    }
    private static let ahead: Set = ["and", "then", "please", "to", "you", "just", "also", "now", "so", "go", "should", "can", "could", "quickly", "um", "uh", "ok", "okay", "hey"]

    /// What a sentence may need when it is turned around. Nothing in here says anything by itself.
    private static let little = Names.common.union([
        "you", "your", "yours", "youre", "youve", "youll", "youd", "yourself", "i", "im", "ive", "ill", "id", "me", "my", "mine", "we", "us", "our", "ours", "weve", "were", "well", "am", "been", "being", "shall", "should",
        "may", "might", "must", "any", "some", "all", "dont", "doesnt", "didnt", "isnt", "arent", "wasnt", "werent", "wont", "cant", "couldnt", "shouldnt", "wouldnt", "havent", "hasnt", "how", "why", "remember", "forget",
        "go", "goes", "going", "went", "gone", "come", "comes", "came", "get", "gets", "got", "let", "lets", "theyre", "thats", "these", "those", "into", "until", "while", "because",
    ])
}
