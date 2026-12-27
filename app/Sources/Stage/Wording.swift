import Core
import Foundation

/// Every sentence the app says. Short enough for the pill, and about what the person can do next.
enum Wording {
    /// Right beside the `control` it is about there is no need to say which one, and more room for what they can do now.
    static func trouble(_ trouble: Trouble, at control: Control? = nil, on site: String? = nil, isTyping: Bool = false) -> String {
        if let control {
            let isField = control.kind == .field, name = Page.plain(control.name)
            switch trouble {
            case .grayedOut: return "This is grayed out right now"
            case .notFound, .notUnderstood:
                if !control.isEnabled { return Self.trouble(.grayedOut, at: control) }
                // The words to select, the place to write or the choice they want isn't there. In an empty field there is nothing to look for, so that is about words to write.
                if trouble == .notFound, isField && !control.value.isEmpty || control.kind == .menu { return "I can\u{2019}t find that in here" }
                let say = isTyping ? "type" : "say"
                return "I\u{2019}m not sure. " + (isField ? "\(capital(say)) \u{201C}write\u{201D} and what goes in here" : "If you mean this, \(say) \(name.count > 24 ? "its name" : quoted(name))")
            case .doneAlready where ["on", "off"].contains(control.value): return "This is \(control.value) already"
            case .cannotUndo: return "I can\u{2019}t undo this one"
            case .tooManySteps: return "I got stuck here. Tell me the next step"
            case .didNotWork: return isField ? "That didn\u{2019}t go in. Click here and try again" : "This didn\u{2019}t react. Try clicking it yourself"
            case .covered: return "Something is covering this. Close that first"
            case .halfTyped: return "Only part of it got typed, so check it"
            case .nowhereToType: return "Click in here first, then tell me again"
            default: break
            }
        }
        return switch trouble {
        case .notFound: "I can\u{2019}t find that here"
        case .notUnderstood: "I don\u{2019}t know what to do with that"
        case .doneAlready: "That\u{2019}s done already"
        case .cannotAnswer: "I can\u{2019}t read any text in this window"
        case .cannotUndo: "I can\u{2019}t undo that one"
        case .tooManySteps: "I got stuck. Tell me the next step"
        case .cannotGoOn: "I got this far. Tell me what comes next"
        case .grayedOut: "That\u{2019}s grayed out right now"
        case .didNotWork: "That didn\u{2019}t work. Try it once more"
        case .covered: "Something is covering that"
        case .halfTyped: "Only part of that got typed"
        case .nowhereToType: "Say which field to type in"
        case .unknownKey: "I don\u{2019}t know that key"
        // It may have got here by itself, and a copy of a site looks like the real one. The end of its name is what counts.
        case .signIn: site.map { "Sign in to \($0.count > 22 ? "\u{2026}" + $0.suffix(21) : $0), and I\u{2019}ll go on" } ?? "Sign in, and I\u{2019}ll go on from there"
        case .noAccessibility: "macOS hasn\u{2019}t allowed that yet"
        case .noMicrophone: "Allow the microphone in Settings first"
        case .notYet: "Try \u{201C}Turn on the lamp\u{201D}"
        case .noModel: "A model file is missing"
        case .noMemory: "Not enough memory. Close an app and try again"
        case .micBusy: "I can\u{2019}t get sound from the microphone"
        }
    }

    /// How long it takes to notice and read that, in seconds.
    static func time(for text: String) -> Double { max(3.2, 1 + 0.35 * Double(text.split(separator: " ").count)) }

    static let theirTurn = "Waiting for you to sign in"
    static let speech = "Getting the speech model ready"

    static func detail(_ wait: WaitingFor) -> String? {
        switch wait {
        case .speech(let afterUpdate): afterUpdate ? "Once after a macOS update, about a minute" : "You can already talk or type"
        case .action: "Loading the action model"
        case .instructions: "Reading its instructions, once after an update"
        case .reading(let app): "Reading \(app)"
        case .windows: "Looking at your other windows"
        case .decision: "Deciding what to do"
        case .quiet: "Waiting for a quiet moment"
        case .app(let app): "Waiting for \(app)"
        case .answer: nil
        }
    }

    static func percent(_ share: Double) -> String { "\(min(99, Int(share * 100))) percent" }

    /// Where it goes, and with which words: nobody should wonder what is being typed into their browser.
    static func door(_ door: Door) -> String {
        switch door {
        case .window(let open): short(open.title)
        case .web(let words): "On the web: \(short(words))"
        case .files(let words): "In your files: \(short(words))"
        }
    }

    // MARK: Questions

    static func question(_ question: Question, isTyping: Bool, holdsKeys: Bool = false, asksAlways: Bool = false) -> Bubble.Question {
        let say = isTyping ? "Type" : holdsKeys ? "Hold the keys and say" : "Say"
        func answer(_ yes: String) -> String { "\(say) \u{201C}\(isTyping ? "yes" : yes)\u{201D} or \u{201C}no\u{201D}." }
        switch question {
        case .sure(let step, let field):
            var about = step.about.isEmpty ? [] : ["Selected: \(list(step.about))."]
            if let field { about = ["What you wrote in \(quoted(field.name)) may be lost."] }
            if case .key(let key) = step.action, ["return", "space"].contains(key) {
                about = [step.focus.flatMap { $0.kind == .field ? nil : "That presses \(quoted($0.name))." } ?? "It may send what you wrote."]
            }
            let hint = (about + [answer(Safety.yes(to: step))]).joined(separator: "\n")
            if case .set(_, let value) = step.action { return Bubble.Question(text: "Turn \(quoted(called(step))) \(value)?", hint: hint, choices: ["Turn it \(value)"]) }
            if case .instead(let old) = step.place.spot {
                let new: String = switch step.action { case .type(let words), .set(_, let words): words; default: "" }
                return Bubble.Question(text: "Write \(quoted(new)) instead of \(quoted(old))?", hint: answer("yes"), choices: ["Yes"])
            }
            if case .go(.web(let words)) = step.action {
                let hint = "I\u{2019}m offline, so I\u{2019}ll type it into your browser." + (asksAlways ? "" : " After this I only ask if the words aren\u{2019}t yours.")
                return Bubble.Question(text: "Look up \(quoted(words)) on the web?", hint: "\(hint)\n\(answer("yes"))", choices: ["Yes"])
            }
            if case .key(let key) = step.action { return Bubble.Question(text: "Press \(capital(key))?", hint: hint, choices: ["Press it"]) }
            return Bubble.Question(text: "Press \(quoted(called(step)))?", hint: hint, choices: [short(step.control?.name ?? "Press it", 22)])
        case .which(let options, let goal):
            let titles = titles(of: options), reason = goal.map { "\(quoted(title(of: $0))) can\u{2019}t be used yet." }, choose = "\(say) its name or its number."
            if let first = options.first, first.place != nil {
                let words: String = switch first.action { case .type(let words), .set(_, let words): words; default: "" }
                guard options.count == 1 else { return Bubble.Question(text: "Where does \(quoted(words)) go?", hint: "\(say) where, or its number.", choices: titles) }
                return Bubble.Question(text: "Write \(quoted(words)) \(curly(first.called))?", hint: answer("yes"), choices: ["Yes"])
            }
            if let goal, !options.isEmpty, options.allSatisfy(\.selects) {
                // What to do is clear, and only what to do it to isn't.
                guard options.count == 1 else { return Bubble.Question(text: "\(quoted(title(of: goal))) for which one?", hint: choose, choices: titles) }
                return Bubble.Question(text: "\(quoted(title(of: goal))) for \(options[0].action == .key("select all") ? "all of the text" : quoted(titles[0]))?", hint: answer("yes"), choices: ["Yes"])
            }
            guard options.count == 1, let only = options.first else {
                return Bubble.Question(text: goal == nil ? "Which one?" : "What first?", hint: reason ?? choose, choices: titles)
            }
            if let reason { return Bubble.Question(text: "\(order(only)) first?", hint: "\(reason)\n\(answer("yes"))", choices: ["Yes"]) }
            return Bubble.Question(text: "Did you mean \(quoted(titles[0]))?", hint: isTyping ? "Press Return for yes, or type it another way." : "\(say) \u{201C}yes\u{201D}, or say it another way.", choices: ["Yes"])
        }
    }

    /// What to call each of several things. Menu commands go by their own name, unless two have the same.
    static func titles(of options: [Option]) -> [String] {
        let all = options.map(title)
        return zip(options, all).map { option, title in all.count { $0 == title } > 1 ? (option.place == nil ? Page.plain(option.name) : capital(curly(option.called))) : title }
    }

    private static func title(of option: Option) -> String {
        if let place = option.place { return capital(curly(place == .cursor ? option.called : place.short)) }
        guard let control = option.control else { return order(option) }
        // A row can be named after everything in it. The card itself cuts off what is too long.
        return control.kind == .command ? control.name : short(Page.plain(option.name), 60)
    }

    /// "Press Return", "Select “Budget”": the thing as something to do.
    private static func order(_ option: Option) -> String {
        switch option.action {
        case .open(let app): "Open \(app)"
        case .go(.web(let words)): "Look up \(quoted(words)) on the web"
        case .go(.files(let words)): "Look for \(quoted(words)) in your files"
        case .go(.window(let open)): "Go to \(quoted(open.title))"
        case .key("select all"): "All of the text"
        case .key(let key): "Press \(capital(key))"
        case .type: "Type it here"
        case .select(let words): short(words, 60)
        case .scroll(.up), .scroll(.down): option.action == .scroll(.up) ? "Scroll up" : "Scroll down"
        case .scroll(let way): "Scroll to the \(way.rawValue)"
        case .takeBack: "Undo the last step"
        case .window(let move): move == .close ? "Close the window" : "Move the window \(move.rawValue)"
        // What has just gone from the window still has its name.
        case .answer: "Answer from this window"
        case .press, .double, .set, .keys, .finished, .askWhich: "\(option.control?.kind == .row ? "Select" : "Press") \(quoted(option.control == nil ? Page.plain(option.name) : title(of: option)))"
        }
    }

    // MARK: Answers

    static let reading = "Reading\u{2026}", noTitle = "This window", copy = "Copy", copied = "Copied", close = "Close (Esc)", lookUp = "Look it up"
    /// For VoiceOver, which doesn't see the title above it.
    static func reading(_ title: String) -> String { title.isEmpty ? "Reading this window" : "Reading \(quoted(title))" }
    /// Nor the button below it.
    static func offering(after answer: String) -> String { "\(answer) \(lookUp), button." }

    // MARK: Names

    /// A menu command is called by its own name. Everything else also says which one of several it is.
    private static func called(_ step: Step) -> String {
        guard let control = step.control else { return step.name }
        return control.kind == .command || step.name.isEmpty ? control.name : step.name
    }

    /// `instead of "rope"` with the quotation marks of a printed text.
    private static func curly(_ name: String) -> String {
        guard let first = name.firstIndex(of: "\""), let last = name.lastIndex(of: "\""), first < last else { return name }
        return name[..<first] + "\u{201C}" + name[name.index(after: first)..<last] + "\u{201D}"
    }

    private static func quoted(_ name: String) -> String { "\u{201C}\(short(name))\u{201D}" }
    private static func capital(_ word: String) -> String { word.prefix(1).uppercased() + word.dropFirst() }

    /// “Packing for Lisbon” and 2 more
    private static func list(_ names: [String]) -> String { quoted(names.first ?? "") + (names.count > 1 ? " and \(names.count - 1) more" : "") }

    /// A row in a list can be named after everything in it, so only the first part is shown.
    static func short(_ name: String, _ most: Int = 34) -> String {
        let name = name.count > 24 ? name.split(separator: ", ", maxSplits: 1).first.map(String.init) ?? name : name
        return name.count > most ? name.prefix(most - 1).trimmingCharacters(in: .whitespaces) + "\u{2026}" : name
    }
}
