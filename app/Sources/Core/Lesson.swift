/// What the model reads before anything else: what it is asked to do, the menu commands nearly every app has, and the worked examples.
/// All of it is the same on every Mac, so it is read once and then kept on disk.
public enum Lesson {
    static let task = """
        You work someone's Mac for them. You see everything the app in front offers, hear what they want, and reply with the one thing to use next.

        What you can reply:
        - the name of something in the window, exactly as it is written there
        - a menu command, as Menu > Command
        - open and the name of an app, when they need a different app: open Mail. Whatever is about the whole Mac is in System Settings
        - type, to write their words where the keyboard is
        - only select some of the text, when they want it marked and nothing else done with it
        - key Return, key Escape, key Space, key Delete, key Up, key Down, key Left or key Right
        - scroll down, scroll up, scroll to the top or scroll to the bottom
        - take back the last step, when that wasn't what they wanted after all
        - all done, when nothing of what they want is left to do
        - ask which one, when several things fit equally well
        - just a question, when they want to know something and nothing has to be opened to see it, or nothing here would show it
        - nothing, when they aren't asking for anything, or are talking to somebody else

        People describe what they want instead of naming things, so think of what gets them there. When they ask for several things, do them in the order they said them. \
        When something takes several steps, choose the first one that hasn't been done. When words have to go somewhere, that is the field for them, not the button after it. \
        When they say how much, that is the slider or the field, not a button for a little more or less.
        """

    // Qwen's chat format. Names from the screen and words from the person are read as plain text, so they can't imitate these marks.
    public static let asks = "<|im_start|>user", ends = "<|im_end|>"
    public static let answers = "<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
    /// Between an answer and the next question about it.
    public static let again = "\(ends)\n\(asks)\n"

    /// The question after the model named something that can't be used right now. The name goes in front of it.
    public static func instead(_ hurdle: Page.Hurdle) -> String {
        switch hurdle {
        case .gray: "is gray, so it can't be used yet. What has to be done first? Mostly something in front has to be closed, or something has to be selected."
        case .behind: "is behind what is in front. What has to be done first?"
        case .chosen: "is selected already. What else is left to do?"
        }
    }

    /// What still has to be known about something that was picked: on or off, how far, which words, or whether to open it.
    public enum Detail: Equatable, Sendable { case onOff(String), number(String, [Int]), words, opening }

    public static func detail(of target: Page.Target?, on screen: Screen, said: String = "") -> Detail? {
        if target == .type { return .words }
        guard case .control(let id) = target, let control = screen.control(id) else { return nil }
        switch control.kind {
        // "A bit bigger" says how far to go from the number that is there, like it does for a slider.
        case .field: return Speech.saysHowMuchMore(said) ? number(in: control) ?? .words : .words
        case .checkbox: return .onOff(control.value.isEmpty ? "off" : control.value)
        case .slider: return .number(control.value.isEmpty ? "0" : control.value, (control.scale ?? Scale(low: 0, high: 100)).numbers)
        // A place in a sidebar opens with one click, and only selecting it isn't a thing there.
        case .row: return control.part == .sidebar ? nil : .opening
        default: return nil
        }
    }

    /// How far a field can go that holds a whole number, like the size of a font or the width of a picture. Nil for every other field.
    static func number(in field: Control) -> Detail? {
        guard !field.isText, !field.isSecret, !field.looksUp, let shown = field.value.wholeMatch(of: /\s*(\d{1,3}(?:,\d{3})?|\d{1,5})(?:[.,]0{1,2})?\s*[^\d\s]{0,10}\s*/),
              let now = Int(shown.1.filter(\.isNumber)), now > 0 else { return nil }
        // Up to four times as much, in steps that get bigger with the number, and what half and double come to. With millions there would be thousands of steps.
        let step = [500, 100, 50, 10, 5].first { now >= $0 * 20 } ?? 1
        return .number(field.value, Set(stride(from: step, through: max(now * 4, 40), by: step)).union([now / 2, now, now * 2, now * 3].filter { $0 > 0 }).sorted())
    }

    /// How sure it is about a number. Nobody who says "a bit bigger" minds whether that is 30 or 32, as long as it goes up. With a number of their own, that one is meant.
    public static func chance(of number: String, among all: [(name: String, chance: Double)], now: String, said: String) -> Double {
        let own = all.first { $0.name == number }?.chance ?? 0
        guard !Speech.saysNumber(said), let now = Double(now.filter { $0.isNumber || $0 == "." }), let aim = Double(number), aim != now else { return own }
        return all.reduce(0) { sum, other in sum + (Double(other.name).map { ($0 - now) * (aim - now) > 0 } ?? false ? other.chance : 0) }
    }

    /// The question what a command is for. `now` is what is selected.
    public static func whatFor(_ now: String) -> String { "What has to be selected for that? Right now it is \(now)." }

    /// The question for a command that works in the folder that is open, like "New Folder". `now` is that one.
    public static func whichFolder(_ now: String) -> String { "Which folder is that for? Right now \(now) is open." }

    /// The question for what happens in a chat, a list or an album. `now` is the open one.
    public static func whichPlace(_ now: String) -> String { "Which one is that for? Right now \(now) is open." }

    /// The question for a page that they have been taken to, when what they want isn't on it.
    public static let leads = "That isn't on this page. Which one here leads to it?"

    /// The two answers about a file, a folder, a song or an email. When something else is to be done with it, it gets selected first.
    public static let opened = "opened or played", somethingElse = "something else"

    /// The answer when a field is all they want, and they are going to fill it in themselves.
    public static let noWords = "none of them"

    public static func how(_ detail: Detail) -> String {
        switch detail {
        case .onOff(let now): "It is \(now) now. On or off?"
        case .number(let now, let all): "It is at \(now) now, from \(all[0]) to \(all.last!). How far?"
        case .words: "Which of their words go there?"
        case .opening: "Do they want it opened or played, or something else done with it?"
        }
    }

    /// The question about words that go into a text. `text` is what is written there, when it isn't the one on the page.
    public static func whereTo(_ text: String? = nil) -> String { (text.map { "It says: \($0)\n" } ?? "") + "Where do these words go?" }

    /// What the model reads to say in full what they want now. It needs no window for that, only what was said and done before.
    public static func inFull(_ said: String, after earlier: Earlier) -> String {
        earlier.line + Page.words(said) + "\nSay what they want now in full, so that it can be understood without what they said before."
    }

    /// What the model reads to write a sum the way it is typed in a calculator. This comes first and is always the same, so it only has to be read once.
    public static let sums = "\nThis is about a calculator that is open. Write what they want as the keys to press, one after another. There are only numbers and + - * / % . = . End with = "
        + "unless they only want something typed. Start with a sign when it goes on from what the calculator shows. When it isn't about numbers, write \"nothing\". Examples: "
        + [("nine minus four", "9-4="), ("I bought six chairs for 45 each, what was that in total", "6*45="), ("and minus 20", "-20="), ("15 percent of 240", "240*15%="), ("just type 42", "42"),
           ("open the calculator and add 19 and 4", "19+4="), ("share 81 among three of us", "81/3="), ("how many seconds in two hours", "2*60*60="), ("make the window bigger", "nothing"),
           ("take 2 from 9 and then double what's left", "9-2=*2="), ("90 with 10 percent off", "90-10%="), ("add 3 percent to that", "+3%="),
           ("times 6", "*6="), ("press five", "5"), ("now the minus key", "-"), ("what's a third of that", "/3="), ("the average of 4, 8 and 12", "4+8+12=/3="), ("12 squared", "12*12="), ("wipe it and take 5 off 30", "30-5=")]
        .map { "\"\($0)\" is \($1)" }.joined(separator: ", ")
        + ". When they correct what was done, write the whole of it again. For example, before this they said \"12 people at 8 each\", and it was done: pressed \"12 \u{D7} 8 =\". "
        + "Then \"sorry, there were 13\" is 13*8=, \"no, at 9\" is 12*9=, \"divided, I mean\" is 12/8=, and \"now half of that\" is /2=."

    /// What comes after that.
    public static func sum(_ said: String, after earlier: Earlier?) -> String { (earlier?.line ?? "") + Page.words(said) }

    /// What the model reads to say what of a request is left to do. It comes on top of the instructions, like the one about sums.
    public static let rest = "\nThis is about what is left to do. They asked for something, and the steps under it have been done. Write in a few words what of it is still to be done, "
        + "or nothing when they have what they asked for. Write names in place of \"it\" and \"there\". Examples:"
        + """
            start a list called Camping and add tent and stove | pressed "Add List", wrote "Camping" | add tent and stove to the list Camping
            open the photos from Sunday | opened "Sunday" | nothing
            print two copies of this | pressed "Print…" | set the copies to two and print
            mute the TV room and then turn the kitchen speaker down | switched "TV room" off | turn the kitchen speaker down
            go to the weather page | pressed "Weather" | nothing
            print two copies of this | pressed "Print…", wrote "2" in "Copies:" | press Print
            make the title red | selected "Summer" | make the title red
            find the word harbor in here | pressed "Find…", wrote "harbor" in "Search" | nothing
            make the title red and bold | selected "Summer", pressed "Bold" | make the title Summer red
            close this and quit the app | pressed "Close" | quit the app
            I can hardly hear anything | set "Volume" to "80" | nothing
            open the one with the lighthouse and make it my wallpaper | opened "lighthouse.jpg" | make lighthouse.jpg the wallpaper
            throw this away | pressed "Move to Trash" | nothing
            call the new folder Taxes and move the letter in there | pressed "New Folder" | call the new folder Taxes and move the letter into it
            switch to dark and show the sidebar again | chose "Dark" in "Appearance", pressed "Show Sidebar" | nothing
            start a list called Camping and add tent and stove | pressed "Add List", wrote "Camping", wrote "tent", wrote "stove" | nothing
            play the second song, and turn on repeat | opened "Blue Kite" | turn on repeat
            could you put the brightness at 70 for me | set "Brightness" to "70" | nothing
            when does the parade start | opened "Harbor Festival" | when does the parade start
            put that parade film on, the long one, it's on Filmbox | opened "Filmbox" | put on the long parade film
            look up who won the boat race and then close this | opened "Boat race" | who won the boat race, and then close this
            how long is the film, and after that play it | told them the answer | play the film
            let Lena know that Friday works | opened "Lena Marsh Is Friday ok for you? 9:12" | write to Lena that Friday works
            open the chat with Omar | pressed "Omar The keys are under the mat Mon" | nothing
            """.split(separator: "\n").map { line in
            let parts = line.split(separator: " | ")
            return rest(of: String(parts[0]), after: [String(parts[1])]) + " " + parts[2]
        }.joined()

    /// What comes after that. The answer goes on in the same line.
    public static func rest(of said: String, after done: [String]) -> String { Page.words(said) + "\nDone so far: " + done.joined(separator: ", ") + "\nLeft:" }
    public static let nothingLeft = " nothing"

    /// What was done, in the words the examples use.
    public static func did(_ step: Step) -> String {
        let name = "\"\(step.name)\"", dots = "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}"
        return switch step.action {
        case .press, .keys: "pressed \(name)"
        case .double: "opened \(name)"
        case .set(_, let value): switch step.control?.kind {
            case .field: "wrote \"\(step.control?.isSecret == true ? dots : Page.line(value, 200))\" in \(name)\(step.place.told)"
            case .menu: "chose \"\(value)\" in \(name)"
            default: "set \(name) to \"\(value)\""
            }
        case .type(let text): "wrote \"\(Page.line(text, 200))\"\(step.place.told)"
        case .key(let key): "pressed \(key)"
        case .select(let words): "selected \"\(Page.line(words, 80))\""
        case .scroll(.up), .scroll(.down): step.action == .scroll(.up) ? "scrolled up" : "scrolled down"
        case .scroll(let way): "scrolled to the \(way.rawValue)"
        case .window(.close): "closed the window"
        case .window(let side): "moved the window to the \(side.rawValue)"
        case .open(let app): "opened \"\(app)\""
        case .go(.web(let words)) where step.isOnlyFound: "looked up \"\(words)\" on the web"
        case .go(.files(let words)): "looked for \"\(words)\" in the Finder"
        case .go(let door): "opened \"\(Page.line(door.name, 80))\""
        case .takeBack: "took that back"
        case .answer: "told them the answer"
        case .finished, .askWhich: ""
        }
    }

    public struct Example: Sendable {
        public var screen: Screen, tries: [Try]
    }
    public struct Try: Sendable {
        public var said: String, screen: Screen
        public var done: [String] = [], before: [Earlier] = [], answer = ""
        public var on: String?, then: String?, with: String?, place: String?

        /// The window by then. It goes on from the page that has been read, the way the app does it.
        func page(since first: Page) -> Page { Page(screen, apps: [], since: first) }
    }

    /// Everything up to the first real window.
    public static let text: String = {
        let usual = Page.usual.map { "\($0): \($1.joined(separator: " | "))" }.joined(separator: "\n")
        var out = "<|im_start|>system\n\(task)\n\nThe usual menu commands, which nearly every app has:\n\(usual)\n\nWhat usual commands are for:\n\(meanings)\(ends)\n"
        for one in leaning { out += asks + "\n" + inFull(one.said, after: one.earlier) + answers + one.full + ends + "\n" }
        for example in examples {
            let page = Page(example.screen, apps: [])
            var last: String?
            out += "\(asks)\n\(page.menus)\(page.visible)"
            for (i, one) in example.tries.enumerated() {
                let later = one.page(since: page), now = later.now(one.screen, since: example.screen)
                out += (i == 0 ? "" : asks) + Page.soFar(now == last ? "" : now, before: one.before, done: one.done, isFirst: i == 0) + later.words(one.said, on: one.screen) + answers + one.answer
                if let on = one.on { out += again + whatFor(later.selected(on: one.screen)) + answers + on }
                if let then = one.then { out += again + one.answer + " " + instead(later.entries[one.answer]?.hurdle ?? .gray) + answers + then }
                if let with = one.with, let detail = detail(of: later.entries[one.then ?? one.answer]?.target, on: one.screen) { out += again + how(detail) + answers + with }
                if let place = one.place { out += again + whereTo() + answers + place }
                out += ends + "\n"
                last = now
            }
        }
        return out + asks + "\n"
    }()

    // MARK: the examples

    /// Requests that came after another one. Half of them lean on it, and the others mean just what they say.
    static let leaning: [(earlier: Earlier, said: String, full: String)] = [
        (Earlier(said: "print the recipe with the lentils", did: "pressed \"Lentil soup.pdf\", pressed \"File > Print…\", pressed \"Print\""), "and I'd like the pancakes on paper as well", "print the recipe with the pancakes"),
        (Earlier(said: "mute the neighbors", did: "pressed \"Neighbors, Carla: Whose bike is that?\", pressed \"Conversation > Mute\""), "what did Omar want", "what did Omar want"),
        (Earlier(said: "the headline should be red and underlined", did: "selected \"Street fair on Sunday\", chose \"Red\" in \"Text color\", set \"Underline\" to \"on\""), "do that with the date below it", "the date below the headline should be red and underlined"),
        (Earlier(said: "pin the note with the door code", did: "pressed \"Door code, Tuesday\", pressed \"File > Pin Note\""), "now click on the one about the garage", "click on the note about the garage"),
        (Earlier(said: "download the tickets", did: "pressed \"Tickets.pdf, 2 pages\", pressed \"Download\""), "next, the map", "download the map"),
        (Earlier(said: "hide the photo with the blurry dog", did: "pressed \"IMG_2041\", pressed \"Image > Hide\""), "show me the one from the beach", "show me the photo from the beach"),
        (Earlier(said: "add Ben to the group", did: "pressed \"Add People\", wrote \"Ben\" in \"Name\", pressed \"Add\""), "oh, and Carla", "add Carla to the group"),
        (Earlier(said: "take the lamp out of my basket", did: "pressed \"Remove\" under \"Desk lamp, brass\""), "go to the chairs", "go to the chairs"),
    ]

    public static let examples: [Example] = lessons.split(separator: "\n## ").map { read(String($0.hasPrefix("## ") ? $0.dropFirst(3) : $0)) }

    /// The form is described where the examples are.
    static func read(_ text: String) -> Example {
        var lines = text.split(separator: "\n").map(String.init)
        func cells(_ line: String) -> [String] { line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimming(" ") } + ["", "", "", ""] }
        let title = cells(lines.removeFirst())
        var screen = Screen(version: 1, app: title[0], window: title[1], windowID: 1), tries: [Try] = [], names: [Int: String] = [:]
        func control(_ part: String, _ kind: String, _ cell: [String], _ id: Int) -> Control {
            let parts: [String: Part] = ["dialog": .dialog, "menu": .menu, "toolbar": .toolbar, "tabs": .tabs, "sidebar": .sidebar, "content": .content]
            var control = Control(id: id, kind: kind == "text" ? .field : Control.Kind(rawValue: kind) ?? .button, name: cell[1], value: cell[2], part: parts[part] ?? .content)
            (control.isChosen, control.isEnabled, control.isSeen, control.under) = (cell[3].contains("*"), !cell[3].contains("-"), !cell[3].contains("~"), cell[4])
            return control
        }
        for line in lines {
            if line.hasPrefix("> ") {
                if tries.isEmpty {
                    if screen.selected == "all of it" { screen.selected = screen.writing }
                    // An open box keeps the window behind it out of reach. A question of a web page leaves the browser around it usable.
                    let isWeb = ["Google Chrome", "Safari"].contains(screen.app)
                    if screen.controls.contains(where: { $0.part == .dialog }) {
                        let isBehind = { (c: Control) in c.part != .dialog && (c.part == .content || !isWeb) }
                        (screen.behind, screen.controls) = (screen.controls.filter(isBehind), screen.controls.filter { !isBehind($0) })
                    }
                    names = Page.names(of: screen.controls)
                }
                tries.append(Try(said: String(line.dropFirst(2)), screen: screen))
            } else if line.hasPrefix("= ") { tries[tries.count - 1].answer = String(line.dropFirst(2))
            } else if line.hasPrefix("on ") { tries[tries.count - 1].on = String(line.dropFirst(3))
            } else if line.hasPrefix("then ") { tries[tries.count - 1].then = String(line.dropFirst(5))
            } else if line.hasPrefix("with ") { tries[tries.count - 1].with = String(line.dropFirst(5))
            } else if line.hasPrefix("where ") { tries[tries.count - 1].place = String(line.dropFirst(6))
            } else if line.hasPrefix("done ") { tries[tries.count - 1].done.append(String(line.dropFirst(5)))
            } else {
                let cell = cells(line), words = cell[0].split(separator: " ", maxSplits: 1).map(String.init), rest = words.count > 1 ? words[1] : ""
                switch words[0] {
                case "before": tries[tries.count - 1].before.append(Earlier(said: cell[1], did: cell[2]))
                case "now": change(rest, to: cell[1], names, &tries[tries.count - 1].screen)
                case "new":
                    let what = rest.split(separator: " ", maxSplits: 1).map(String.init), id = 1000 + tries[tries.count - 1].screen.controls.count
                    tries[tries.count - 1].screen.controls.append(control(what[0], what[1], cell, id))
                    if cell[3].contains("!") { tries[tries.count - 1].screen.focus = id }
                case "dialog" where rest == "says": screen.dialog = cell[1]
                case "selected": screen.selected = cell[1]
                case "menu" where Control.Kind(rawValue: rest) == nil:
                    for item in cell[1].split(separator: ", ") {
                        var command = Control(id: screen.controls.count + screen.commands.count + 1, kind: .command, name: item.trimming(" -✓"), value: item.hasSuffix(" ✓") ? "on" : "", part: .menuBar)
                        (command.under, command.isEnabled) = (rest, !item.hasSuffix(" -"))
                        screen.commands.append(command)
                    }
                default:
                    var control = control(words[0], rest, cell, screen.controls.count + screen.commands.count + 1)
                    control.isText = rest == "text"
                    if cell[3].contains("!") { screen.focus = control.id }
                    // A stroke stands for a new line.
                    if control.isText {
                        let parts = cell[2].split(separator: " / ").joined(separator: "\n").split(separator: "^", omittingEmptySubsequences: false)
                        screen.text = parts.joined()
                        if parts.count > 1 { screen.cursor = parts[0].utf16.count..<parts[0].utf16.count }
                        control.value = Page.line(screen.text!, .max)
                    }
                    screen.controls.append(control)
                }
            }
        }
        return Example(screen: screen, tries: tries)
    }

    private static func change(_ name: String, to what: String, _ names: [Int: String], _ screen: inout Screen) {
        if name == "selected text" { return screen.selected = what == "all of it" ? screen.writing : what }
        guard let i = screen.controls.firstIndex(where: { names[$0.id] == name }) else { return assertionFailure("no \(name)") }
        switch what {
        case "gone": screen.controls.remove(at: i)
        case "selected", "not selected": screen.controls[i].isChosen = what == "selected"
        case "gray", "can be used": screen.controls[i].isEnabled = what != "gray"
        case _ where what.hasPrefix("called "): screen.controls[i].name = String(what.dropFirst(7))
        default:
            screen.controls[i].value = String(what.dropFirst(2))
            if screen.controls[i].isText { (screen.text, screen.cursor) = (screen.controls[i].value.split(separator: " / ").joined(separator: "\n"), nil) }
        }
    }
}

extension StringProtocol {
    func trimming(_ signs: String) -> String { String(trimmingSuffix { signs.contains($0) }.drop { signs.contains($0) }) }
}
