// The words the whole app is written in: what is on screen, what was heard, and what to do about it.

/// A rectangle on screen, in points from the top left corner of the main display.
public struct Box: Hashable, Sendable, Codable {
    public var x, y, width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        (self.x, self.y, self.width, self.height) = (x, y, width, height)
    }

    public var middle: (x: Double, y: Double) { (x + width / 2, y + height / 2) }
    public func holds(_ point: (x: Double, y: Double)) -> Bool { point.x >= x && point.x <= x + width && point.y >= y && point.y <= y + height }
    public static let none = Box(x: 0, y: 0, width: 0, height: 0)

    public func union(_ other: Box) -> Box {
        let (x, y) = (min(x, other.x), min(y, other.y))
        return Box(x: x, y: y, width: max(self.x + width, other.x + other.width) - x, height: max(self.y + height, other.y + other.height) - y)
    }
    /// Whether it is the same place, but for a point or two.
    public func isClose(to other: Box) -> Bool { max(abs(x - other.x), abs(y - other.y), abs(x + width - other.x - other.width), abs(y + height - other.y - other.height)) <= 2 }
}

/// Where a control sits, in the order the model gets to see them. Toolbars and sidebars change least, so they come before the content.
public enum Part: Int, Sendable, Codable, Comparable {
    case dialog, menu, toolbar, tabs, sidebar, content, menuBar
    public static func < (a: Part, b: Part) -> Bool { a.rawValue < b.rawValue }
}

/// Something a person could press, fill in or choose.
public struct Control: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        case button, link, field, checkbox, slider, menu, tab, row, option, command, app
    }

    public private(set) var id: Int
    public var kind: Kind
    public var name: String
    public var value: String
    public var box: Box
    public var part: Part
    /// A password field. What is in it is never read, and what the app fills in shows as dots.
    public var isSecret: Bool
    /// False while it is grayed out.
    public var isEnabled = true
    /// The row, tab or choice somebody is on.
    public var isChosen = false
    /// False when it is scrolled out of sight.
    public var isSeen = true
    /// The heading it comes after, or the group it is in. For a command it is the menu.
    public var under = ""
    /// The short text right before it, or what else its row says. Together with the heading it tells two controls with one name apart.
    public var near = ""
    /// The line of a list or a table on a web page it is in, or 0.
    public var row = 0
    /// For a row, the number of the list it is in. A window can have several of them next to each other.
    /// On a web page, links that are the title of something have one too: the list it is in, or a number below 0 that all headings of the same style share.
    public var list = 0
    /// How far a slider goes.
    public var scale: Scale?
    /// A field for whole texts, such as a document or a message. New words go in at the cursor, and what is there stays.
    public var isText = false
    /// The name of something in a list, while it is being changed right there. Return makes it count.
    public var isInPlace = false
    /// A button or a switch that belongs to one row of a list, and so is about that row.
    public var isInRow = false
    /// A menu comes up when it is pressed. Many buttons in toolbars do that, not only the ones that show what is chosen.
    public var opensMenu = false
    /// A row that other things are in, like a folder. A double click shows them.
    public var holds = false
    /// On a web page, or in an app that is made like one. A click opens a row there, and nothing is ever only selected.
    public var isWeb = false
    /// A field to look something up with, whatever it is called: "What do you need?"
    public var isSearch = false
    /// A link to another page. When that doesn't come up, the click got lost.
    public var leadsOn = false
    package var isCurrentPage = false
    /// A link that leads nowhere. The page itself does something when it is clicked, so it is as good as a button.
    public var isActing = false
    /// A link that leads to something inside another site. The "Facebook" at the bottom of a shop is what the shop has there, and not Facebook itself.
    public var isAbroad = false
    /// What it calls itself, when that is something else than its name here. Empty when it has no name and is called by a text next to it,
    /// or by what kind of thing it is.
    public var own: String?

    public init(id: Int, kind: Kind, name: String, value: String = "", box: Box = .none, part: Part = .content, isSecret: Bool = false) {
        (self.id, self.kind, self.name, self.value, self.box, self.part, self.isSecret) = (id, kind, name, value, box, part, isSecret)
    }

    /// The same in every way, under another number.
    public init(id: Int, like other: Control) {
        self = other
        self.id = id
    }

    /// The same control seen again, even if its value, its place or a count in its name has changed since.
    public func isSame(as other: Control) -> Bool {
        id == other.id && kind == other.kind && (Names.areSame(name, other.name) || kind == .command && Names.general(name) == Names.general(other.name))
    }

    /// Whether it is still in the line of a list that it was in. A list uses its buttons again for other lines, and then only what is written there is different.
    /// The heading above says nothing about that, because it is gone as soon as somebody scrolls.
    func isInSameLine(as other: Control) -> Bool { row == 0 && !isInRow || Names.areSame(near, other.near) }

    /// What is written in these only counts once Return is pressed: something to look up, a new name in a list, and a number in a bar, like the size of the text.
    public var needsReturn: Bool { looksUp || isInPlace || kind == .field && part == .toolbar && !isWeb && value.contains(where: \.isNumber) }

    /// Fields that look something up. Return is safe there, and usually needed. An address opens a page in the bar of a browser. In a form it is one more
    /// thing to fill in, and Return would send the form.
    public var looksUp: Bool {
        kind == .field && (isSearch || Speech.plain(name).contains { ["search", "find", "filter", "ask"].contains($0) || part == .toolbar && ["address", "url"].contains($0) })
    }
}

/// How a slider's value is shown to the model and read back. People say "volume to thirty", whether the slider counts to 100 or to 1.
public struct Scale: Sendable, Hashable {
    public var low, high: Double

    public init(low: Double, high: Double) { (self.low, self.high) = (low, high) }

    /// Every number somebody could mean, from the lowest to the highest. On a long scale only about a hundred of them.
    public var numbers: [Int] {
        guard !isPercent, abs(low) < 1e9, abs(high) < 1e9 else { return Array(0...100) }
        let first = Int(low.rounded(.up)), last = max(first, Int(high.rounded(.down)))
        return last - first <= 200 ? Array(first...last) : Array(stride(from: first, to: last, by: max(1, (last - first) / 100))) + [last]
    }

    private var isPercent: Bool { high - low <= 1 || !low.isFinite || !high.isFinite }
    /// Empty for what is too big for a number, or none at all. An app can answer anything.
    public func shown(_ value: Double) -> String { Int(exactly: (isPercent ? (value - low) / max(high - low, .ulpOfOne) * 100 : value).rounded()).map(String.init) ?? "" }

    public func value(_ shown: String) -> Double? {
        guard let number = Double(shown.filter { $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return min(high, max(low, isPercent ? low + number / 100 * (high - low) : number))
    }
}

/// Written into every event the app sends, so it can tell them from the person's own.
public let ourMark: Int64 = 0x4C43_5548

/// One reading of the window in front.
public struct Screen: Sendable, Equatable {
    /// Goes up when controls come, go or change names. A new value alone doesn't count, or a clock would keep the app from ever acting.
    public var version: Int
    public var app: String
    public var bundle: String
    public var window: String
    /// The address of the web page in front. It never leaves the app, not even for the log.
    public var address = ""
    /// Whose page that is, the way somebody can check it.
    public var site: String? { Safety.site(of: address) }
    /// Tells two windows apart even when they share a title.
    public var windowID: Int
    public var controls: [Control]
    /// The commands in the app's menu bar.
    public var commands: [Control]
    /// The controls of the window behind an open dialog or panel. They can't be used until that is closed.
    public var behind: [Control] = []
    /// The control that has the keyboard, when it is on the list. If it isn't, `isFocusElsewhere` says that the app at least knows what has it.
    public var focus: Int?
    public var isFocusElsewhere = false
    /// The text that is selected in that control. Nil when it doesn't say.
    public var selected: String?
    /// Everything an open dialog says, for judging what its buttons do. Empty when there is none.
    public var dialog: String
    /// The button that Return presses in an open dialog, when the app says which one that is.
    public var mainButton: Int?
    /// All of the text in the field with the keyboard, with its line breaks. The control itself only has the start of it. Nil when nothing is missing there.
    public var text: String?
    /// Where the cursor is in that text, or what of it is selected. Counted in UTF-16, the way macOS does. Nil when the app doesn't say.
    public var cursor: Range<Int>?
    /// Only the part of that text in sight is known. A word processor that hands over every paragraph on its own says nothing about the others.
    public var isTextPartial = false
    /// What the app's own Undo would take back now, in its words: "Undo Typing". Nil when it can't take anything back.
    public var undo: String?
    /// A fingerprint of the texts that are no controls, like the display of a calculator. Nobody reads them. They only tell whether a step did anything.
    public var texts = 0
    /// The app runs what is written in it, like Terminal.
    public var isShell = false
    /// Something is still being read, or still on its way: the window and the menus of an app that is just starting, or what is out of sight in a new
    /// window. What isn't on the list may turn up in a moment.
    public var isPartial = false
    /// The page in it is still on its way, or the one before is gone and nothing has come yet. Then it is partial as well.
    public var isLoading = false
    /// Whether the menus were read a moment after the last change in the window. Finder takes over half a second to gray out what can't be used any more, and
    /// until then half of what they say is about how it was before.
    public var hasFreshCommands = false

    public init(version: Int, app: String = "", bundle: String = "", window: String = "", windowID: Int = 0, controls: [Control] = [],
                commands: [Control] = [], focus: Int? = nil, dialog: String = "") {
        (self.version, self.app, self.bundle, self.window, self.windowID) = (version, app, bundle, window, windowID)
        (self.controls, self.commands, self.focus, self.dialog) = (controls, commands, focus, dialog)
    }

    public func control(_ id: Int) -> Control? { controls.first { $0.id == id } ?? commands.first { $0.id == id } }

    /// The rows somebody has selected, which is what "delete" and "send" are about.
    public var selection: [Control] { controls.filter { $0.kind == .row && $0.isChosen } }

    private var field: Control? { focus.flatMap { id in controls.first { $0.id == id && $0.kind == .field } } }
    var hasFieldInFocus: Bool { field != nil }
    /// All that is written in a field, as far as anybody knows.
    public func text(in field: Control) -> String { field.id == focus ? text ?? field.value : field.value }
    /// The text somebody works in: a document, a message, a note. Nil when there is nothing in it yet.
    public var writing: String? { field.flatMap { $0.isText ? text(in: $0) : nil }.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 } }
    /// Where they have put the cursor. When it is in front of everything, the app has only just opened the text, and nobody has put it anywhere.
    public var placedCursor: Int? { hasSelectedText ? nil : cursor.flatMap { $0.upperBound > 0 ? $0.upperBound : nil } }
    /// Whether some of the text in the field with the keyboard is selected, and whether that is everything.
    public var hasSelectedText: Bool { selected?.contains { !$0.isWhitespace } ?? false }
    public var isAllSelected: Bool { hasSelectedText && field.map { Page.line(text ?? $0.value, .max) == Page.line(selected ?? "", .max) } ?? false }

    /// Whether something lies in front of the window, so that what it offers may be out of reach.
    package var isCovered: Bool { !behind.isEmpty || !dialog.isEmpty || controls.contains { $0.part == .dialog } }
    package var hasBox: Bool { isCovered || controls.contains { $0.part == .menu } }

    /// Whether there is nothing new to choose from, in sight, out of sight or in the menus. A new value or something gray doesn't count.
    func offersTheSame(as other: Screen) -> Bool {
        func areSame(_ a: [Control], _ b: [Control]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { $0.isSame(as: $1) } }
        return version == other.version && areSame(commands, other.commands) && areSame(behind, other.behind)
            && areSame(controls.filter { !$0.isSeen }, other.controls.filter { !$0.isSeen })
    }

    /// Whether the keyboard is still in the same place.
    func hasSameFocus(as other: Screen) -> Bool {
        guard focus == other.focus, isFocusElsewhere == other.isFocusElsewhere else { return false }
        guard let focus else { return true }
        guard let here = control(focus), let there = other.control(focus) else { return false }
        return here.isSame(as: there) && here.isInSameLine(as: there)
    }

    /// A window can reuse the same numbers for another conversation or row while a card is open.
    package func hasSameTarget(as before: Screen, for step: Step) -> Bool {
        bundle == before.bundle && windowID == before.windowID && address == before.address && dialog == before.dialog
            && (!step.action.usesKeyboard || before.hasSameFocus(as: self))
            && before.selection.elementsEqual(selection) { $0.isSame(as: $1) && $0.isInSameLine(as: $1) }
    }

    /// Whether nothing that can be seen is different.
    public func looksLike(_ other: Screen) -> Bool {
        bundle == other.bundle && windowID == other.windowID && dialog == other.dialog && focus == other.focus && selected == other.selected
            && controls.filter(\.isSeen) == other.controls.filter(\.isSeen)
    }

    /// Whether the texts are the same too. A clock is enough to make this false.
    public func showsTheSame(as other: Screen) -> Bool { texts == other.texts && looksLike(other) }

    /// Whether the same things are there, with the same in them and the same ones selected. Apps bring their labels up to date bit by bit, and what is gray.
    /// A row that is called something else is no label. Somebody has given it a new name.
    func holdsTheSame(as other: Screen) -> Bool {
        let (mine, theirs) = (controls.filter(\.isSeen), other.controls.filter(\.isSeen))
        return bundle == other.bundle && windowID == other.windowID && dialog == other.dialog && focus == other.focus && selected == other.selected && text == other.text
            && mine.count == theirs.count && zip(mine, theirs).allSatisfy { $0.id == $1.id && $0.value == $1.value && $0.isChosen == $1.isChosen && ($0.kind != .row || $0.isSame(as: $1)) }
    }

    /// Whether the same is written in this field. The list of controls only has the first 200 letters of a long text.
    func hasSameText(in field: Int, as other: Screen) -> Bool {
        control(field)?.value == other.control(field)?.value && (focus != field || other.focus != field || text == other.text)
    }

    /// What is different from an earlier look, without any names or texts. For the log.
    package func differences(from old: Screen) -> String {
        let before = Dictionary((old.controls + old.commands).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), now = controls + commands, ids = Set(now.map(\.id))
        let both = now.compactMap { one in before[one.id].map { ($0, one) } }
        func count(_ isOther: (Control, Control) -> Bool) -> Int { both.count(where: isOther) }
        let counts = [("came", now.count { before[$0.id] == nil }), ("went", before.keys.count { !ids.contains($0) }), ("name", count { $0.name != $1.name }), ("value", count { $0.value != $1.value }),
                      ("place", count { $0.box != $1.box }), ("gray", count { $0.isEnabled != $1.isEnabled }), ("chosen", count { $0.isChosen != $1.isChosen }), ("in sight", count { $0.isSeen != $1.isSeen })]
        let rest = [("keyboard", !hasSameFocus(as: old)), ("selected text", selected != old.selected), ("window", windowID != old.windowID), ("title", window != old.window),
                    ("texts", texts != old.texts), ("undo", undo != old.undo), ("dialog", dialog != old.dialog), ("more to come", isPartial != old.isPartial), ("loading", isLoading != old.isLoading),
                    ("fresh menus", hasFreshCommands != old.hasFreshCommands)]
        return (counts.filter { $0.1 > 0 }.map { "\($0.0) \($0.1)" } + rest.filter(\.1).map(\.0)).joined(separator: ", ")
    }
}

/// One word, with the moment it started and ended in seconds since the microphone opened.
public struct Word: Hashable, Sendable {
    public var text: String
    public var start, end: Double

    public init(_ text: String, _ start: Double, _ end: Double) { (self.text, self.start, self.end) = (text, start, end) }
}

public enum Action: Hashable, Sendable {
    public enum Way: String, Sendable, CaseIterable { case up, down, top, bottom }
    public enum Move: String, Sendable, CaseIterable { case left, right, close }

    case press(Int), double(Int), set(Int, String)
    case key(String), type(String), scroll(Way), window(Move), open(app: String)
    /// Selects these words in the text somebody works in.
    case select(String)
    /// Presses these keys of a calculator, one after another.
    case keys([Int])
    /// Gets to something that isn't in front of them.
    case go(Door)
    /// Undo the last step, because it wasn't what they wanted after all.
    case takeBack
    /// Nothing is left to do, or nothing was asked for.
    case finished
    /// Several things fit equally well, or they want to know something.
    case askWhich, answer

    public var control: Int? {
        switch self {
        case .press(let id), .double(let id), .set(let id, _): id
        case .keys(let ids): ids.last
        default: nil
        }
    }

    public var doesSomething: Bool { ![.finished, .askWhich, .answer].contains(self) }

    /// The door it goes through.
    package var door: Door? { if case .go(let door) = self { door } else { nil } }

    /// Whether it leaves the window in front for something else.
    public var leaves: Bool { switch self { case .go, .open: true; default: false } }

    /// Whether it goes to whatever has the keyboard.
    var usesKeyboard: Bool {
        switch self {
        case .type, .key, .select: true
        default: false
        }
    }

    /// Switching the same control twice counts twice even when the second press would turn it back off.
    public func repeats(_ other: Action) -> Bool {
        if self == other { return true }
        guard let id = control, id == other.control else { return false }
        switch (self, other) {
        case (.set(_, let a), .set(_, let b)): return a.lowercased() == b.lowercased() || ["on", "off"].contains(a.lowercased()) && ["on", "off"].contains(b.lowercased())
        case (.set(_, let value), _), (_, .set(_, let value)): return ["on", "off"].contains(value.lowercased())
        // Two sums, and only the last key is the same.
        case (.keys, .keys): return false
        default: return true
        }
    }
}

/// The one question the model gets: what is the next thing to use?
public struct Ask: Sendable, Equatable {
    /// Which request this belongs to. Answers to an older one are ignored.
    public var request: Int
    /// Everything they said for it so far, and what they count to in it.
    public var said: String, counted: [Counted]
    /// What has been done for it, and what was asked for before it.
    public var done: [String], before: [Earlier]
    /// What isn't to be done once more, and what it was all done with that isn't on the screen any more. Whoever still wants one of those has it already.
    public var over: [Step] = [], gone: [String] = []
    /// What is only called the same as one of those, and is still to be done.
    public var came: Set<Int> = []
    /// The fields that hold what was written in them for this request. Nothing else goes there.
    public var filled: Set<Int> = []
    /// What it has written into the text that has the keyboard. There is always room for more in there, but nobody wants the same words twice.
    public var wrote: [String] = []
    /// The command that the last step has selected something for. So what it is for is settled.
    @Apart public var ready: Action?
    /// The button that a box is waiting for. This request has brought it up and filled it in, and nothing in it counts before that. Or the one that works out
    /// the sum they have asked for.
    public var confirm: Int?
    /// The request before this one, when something is selected and their words don't say what to do with it. They may lean on it: "and the receipt too".
    @Apart public var leansOn: Earlier?
    /// What they want may not be here at all, so where is it?
    public var seeks = false
    /// Every way it has taken to somewhere else: the doors, and the apps it has opened.
    public var ways: [Action] = []
    /// The last step has brought up the field that has the keyboard now, so something is to be written in there.
    public var isToWrite = false
    /// They went on speaking after the step. Those words still need an answer.
    package var hasAnotherWish = false
    /// Every word that came from them, when `said` is what the model made of it. It may put a request in other words, but never what they dictate.
    public var own: String?
    /// The whole request, when `said` is only what is left of it.
    public var whole: String?
    /// Whether the last step can be undone.
    public var canTakeBack: Bool
    /// What they chose when the app asked which one. Then the model only has to say how.
    public var chosen: String?
    /// What they said no to.
    public var besides: [Step]
    /// Typed words are copied as they are. Spoken ones still have to be written down.
    public var isTyped: Bool
    /// Which look at the screen it is about.
    public var look: Int

    public init(request: Int, said: String, counted: [Counted] = [], done: [String] = [], before: [Earlier] = [], canTakeBack: Bool = false, chosen: String? = nil, besides: [Step] = [], isTyped: Bool = false, look: Int = 0) {
        (self.request, self.said, self.counted, self.done, self.before, self.canTakeBack, self.chosen, self.besides, self.isTyped, self.look) = (request, said, counted, done, before, canTakeBack, chosen, besides, isTyped, look)
    }

    /// Whether the request has led through a door, and this is about what they want behind it.
    public var isElsewhere: Bool { ways.contains { $0.door != nil } }

    /// Whether these are words of theirs, so that they can be typed somewhere.
    public func isTheirs(_ words: String) -> Bool { own.map { Set(Speech.plain(words)).isSubset(of: Speech.plain($0)) } ?? true }

    /// The same question, only about another look at the screen.
    func isSame(as other: Ask) -> Bool {
        var other = other
        other.look = look
        return self == other
    }
}

/// Keeps something large outside of what it belongs to. Steps, options and the brain itself are copied all the time, and the stack of a thread isn't endless.
@propertyWrapper public struct Apart<Value: Sendable>: Sendable {
    private var one: [Value]
    public init(wrappedValue: Value?) { one = wrappedValue.map { [$0] } ?? [] }
    public var wrappedValue: Value? {
        get { one.first }
        set { one = newValue.map { [$0] } ?? [] }
    }
}

extension Apart: Equatable where Value: Equatable {}
extension Apart: Hashable where Value: Hashable {}

/// The same for something that is always there.
@propertyWrapper public struct Outside<Value: Sendable>: Sendable {
    private var one: [Value]
    public init(wrappedValue: Value) { one = [wrappedValue] }
    public var wrappedValue: Value {
        get { one[0] }
        set { one = [newValue] }
    }
}

/// One of the things they could mean.
public struct Option: Sendable, Hashable {
    /// Its name in the text the model reads. No two have the same.
    public var name: String
    public var action: Action
    @Apart public var control: Control?
    /// 0 to 1.
    public var sure: Double
    /// Where in a text the words go, when that is what the question is about.
    public var place: Place?

    public init(_ name: String, _ action: Action, control: Control? = nil, sure: Double, place: Place? = nil) { (self.name, self.action, self.control, self.sure, self.place) = (name, action, control, sure, place) }

    /// What somebody can call it who sees it on a card.
    public var called: String { place.map { $0 == .cursor ? name : $0.called } ?? Page.plain(name) }

    /// Two names can lead to the same step. Writing the same text in two places is still a choice.
    package static func merged(_ options: [Option]) -> [Option] {
        guard options.count > 1 else { return options }
        var out: [Option] = []
        for one in options {
            if let i = out.firstIndex(where: { $0.action == one.action && $0.place == one.place }) {
                let sum = out[i].sure + one.sure
                if one.sure > out[i].sure { out[i] = one }
                out[i].sure = sum
            } else { out.append(one) }
        }
        return out.sorted { $0.sure > $1.sure }
    }

    /// Whether it only selects something, so that a command can work on it.
    public var selects: Bool {
        switch action {
        case .key("select all"), .select: true
        case .press: control?.kind == .row && control?.part != .sidebar
        default: false
        }
    }
}

/// The model's answer.
public struct Pick: Sendable, Equatable {
    public var ask: Ask
    public var action: Action
    /// How sure it is of all of it, from 0 to 1.
    public var sure: Double
    /// What it is about, in the words of the text the model reads.
    public var name: String
    /// What they really want, when that can't be used yet and this is only the step before it.
    @Apart public var goal: Option?
    /// Everything it could be, the likeliest first.
    public var options: [Option]
    /// How much of the choice on the page went to "nothing" and "all done".
    public var over = 0.0
    /// A check can tell when the last step settled the request before the new page was read.
    package var finishedEarly = false
    /// Where in a text the words go. Nil when nobody said anything about it.
    public var place: Place?
    /// What they want in full, when their words lean on the request before and this is what came of it.
    public var inFull: String?
    /// What of it is still to be done, when the request has led somewhere else.
    public var rest: String?
    /// The chance of "nothing" from the request and steps alone, when asked.
    package var nothing: Double?
    public var isMoreLeft: Bool { (nothing ?? 1) < Gate.surelyLeft }
    /// Something they have named shows nowhere here, so it may well be somewhere else.
    public var namesNothingHere = false
    /// It only leads to a search in this window, and something they talk about shows nowhere here. So this may be the wrong place to look for it.
    public var onlyLooks = false
    /// They ask something, and all of what they ask about shows here. So this is the place to look for the answer.
    public var isAboutThis = false
    /// How much speaks for something in this window or in the menus of its app, whatever it is. Ways to look for something don't count: "find me a plumber" makes
    /// everybody think of "Find…", wherever the plumber is.
    public var fitsHere = 0.0

    public init(_ ask: Ask, _ action: Action, sure: Double, name: String = "", goal: Option? = nil, options: [Option] = []) {
        (self.ask, self.action, self.sure, self.name, self.goal, self.options) = (ask, action, sure, name, goal, options)
    }

    /// Whether nobody knows what to do with the thing that was selected: nothing comes to mind, or nothing but that very thing, or it is only a guess.
    public func isAtALoss(on screen: Screen) -> Bool {
        !action.doesSomething || sure < Gate.enough(.free) || action.control.flatMap(screen.control).map { $0.kind == .row && $0.isChosen } ?? false
    }

    /// Whether it says what to do, and is sure enough of it.
    public func isCertain(on screen: Screen) -> Bool { (action.doesSomething || action == .answer) && sure >= Gate.enough(Safety.level(of: action, on: screen)) }

    /// Whether all of a question would go into a field that looks things up. The search of a page only knows that page, but the answer is somewhere in what comes back.
    func asksThere(on screen: Screen) -> Bool {
        guard case .set(let id, let words) = action, screen.control(id)?.looksUp ?? false, Speech.wantsToKnow(ask.said) else { return false }
        return Clues.areAll(ask.said, in: words)
    }

    /// Whether nothing here seems to be what they mean. When it is only unclear which of the things here they mean, nobody has to look any further. Somebody who
    /// only talks to others in the room must never end up in a browser, but whoever has pressed Return or held the shortcut wanted something, and `isMeant` says so.
    public func mayBeElsewhere(on screen: Screen, isMeant: Bool) -> Bool {
        if ask.done.isEmpty, ask.chosen == nil, !action.leaves, let place = Speech.backTo(ask.said) {
            return action.control.flatMap(screen.control).map { Speech.plain($0.name).joined(separator: " ") != place } ?? true
        }
        if action == .finished { return rest != nil && namesNothingHere || isMeant && sure < Gate.enough(.waits) }
        if namesNothingHere || onlyLooks || ask.done.isEmpty && asksThere(on: screen) { return true }
        if isAboutThis { return sure < Gate.enough(.free) }
        // An app that nobody has named is a guess at where that is, like Weather for "my horoscope". There is a question of its own for that.
        if case .open(let app) = action, ask.done.isEmpty, sure < Gate.surely, !Clues.areAny(ask.said, in: app), !Names.isShort(Speech.first(of: ask.said), for: app) { return true }
        // Somebody who wants to know something may not want anything pressed at all, so then it doesn't count how much here would fit. Nor does it when nothing here
        // is likely enough to even ask them about.
        let isGuessing = (options.first?.sure ?? sure) < Gate.worthAsking
        return (fitsHere < 0.5 || isGuessing || ask.done.isEmpty && Speech.wantsToKnow(ask.said)) && (isAtALoss(on: screen) || sure < Gate.enough(Safety.level(of: action, on: screen)))
    }
}

/// One thing to do, with what is needed to check that it is still the right thing at the moment of doing it.
public struct Step: Hashable, Sendable, Identifiable {
    public let id: Int
    public var action: Action
    /// The control as it was when it was chosen.
    @Apart public var control: Control?
    /// What the model calls it.
    public var name: String
    public var bundle: String
    public var windowID: Int
    /// What was selected when the person was asked about it. If that is different by now, their yes was about something else.
    public var selection: [Int]?
    /// What had the keyboard when this was decided. Letters and keys go to whatever has it when they are sent, so by then it has to be the same.
    @Apart public var focus: Control?
    /// What it happens to: the selected rows, or what the row it is in says.
    public var about: [String] = []
    /// The first of those rows that can be seen.
    @Apart public var row: Control?
    /// Where in a text it writes.
    public var place = Place.cursor
    /// The key that starts a new line there, if there is one that is sure not to send anything.
    public var lineKey: String?
    /// Whether what it selects is about to be deleted. Then the space or the line break next to it is selected too.
    public var goes = false
    /// It has only led to a list of what was found, and not yet to what they mean.
    public var isOnlyFound = false
    /// It has opened what goes by the name of the site in that list. So it belongs to the way there, and nobody has asked for it by itself.
    public var isRestOfWay = false
    /// Nobody knows that the answer is in this window. Reading it changes nothing, so it is looked for here first, and nobody has to hear when it isn't.
    public var isTry = false
    /// They have pressed a button that says just this. So there is nothing to ask, and nothing to be learned from it for the next time.
    public var isPressed = false
    /// Whether words of theirs are looked up with it, on the web or wherever a field for that is.
    public var looksUp: Bool { switch action { case .go(.web): true; case .set: control?.looksUp ?? false; default: false } }

    /// The field it writes in.
    public var field: Int? {
        switch action {
        case .set(let id, _): control?.kind == .field ? id : nil
        case .type: focus?.id
        default: nil
        }
    }

    /// These leave a value or a selection behind. A different value would undo the first step.
    package var setsState: Bool {
        switch action {
        case .set, .type, .select, .key("select all"): true
        case .press: [.checkbox, .option, .tab, .row].contains(control?.kind)
        default: false
        }
    }

    /// Whether the app's Undo says that it is about this: "Undo Rotate" is about the button Rotate Left, and "Undo Delete Note" isn't about Share Note.
    func isNamed(in undo: String?) -> Bool {
        guard let undo, let control, [.button, .command].contains(control.kind) else { return false }
        return Speech.plain(undo).dropFirst().first.map(Speech.plain(control.name).contains) ?? false
    }

    /// Whether doing it sends letters or keys. Those go to whoever has the keyboard.
    public var needsKeyboard: Bool {
        switch action {
        case .key, .type, .scroll(.top), .scroll(.bottom): true
        case .press, .double, .set: control?.kind == .field
        // Their words are typed into the browser.
        case .go(.web): true
        default: false
        }
    }

    /// Whether a menu comes up. It takes the keyboard while it is open, and then macOS gives it back to the window below only if that had it before.
    /// Otherwise nobody has it from then on, and whatever is typed is lost until somebody clicks there.
    public var opensMenu: Bool {
        switch action {
        case .press, .double, .set: control?.opensMenu ?? false
        default: false
        }
    }

    public init(id: Int, action: Action, control: Control? = nil, name: String = "", bundle: String = "", windowID: Int = 0) {
        (self.id, self.action, self.control, self.name, self.bundle, self.windowID) = (id, action, control, name, bundle, windowID)
    }
}

/// How long to wait until a step shows what it did. A page has to load and an app has to open its window.
public struct Wait: Sendable, Equatable {
    /// When nothing at all has changed after this long, nothing will.
    public var seconds: Double
    /// Whether other things have to show up. A different value or selection doesn't count then.
    public var forSomethingNew: Bool
    /// Whether a page from the web has to be there. A new tab is something new as well, but there is nothing in it yet.
    public var forAPage: Bool
    /// How long another page may take to come, as long as the browser says that it is waiting for one. Zero after a step that doesn't lead to any.
    public var atMost: Double

    public init(seconds: Double, forSomethingNew: Bool = false, forAPage: Bool = false, atMost: Double = 0) {
        (self.seconds, self.forSomethingNew, self.forAPage, self.atMost) = (seconds, forSomethingNew, forAPage, atMost)
    }
}

/// What the app asks before it does something.
public indirect enum Question: Hashable, Sendable {
    /// It can't be taken back. `loses` is the field whose text would be gone.
    case sure(Step, loses: Control? = nil)
    /// It could be any of these. `goal` is what they want, when that needs one of these first: a file to work on, or a box in front closed.
    case which([Option], goal: Option? = nil)

    /// A change of confidence or order doesn't give them a different choice.
    func repeats(_ other: Question) -> Bool {
        switch (self, other) {
        case let (.which(a, goal), .which(b, previous)):
            return goal?.action == previous?.action && a.count == b.count && a.allSatisfy { one in
                b.contains { $0.action == one.action && $0.place == one.place && $0.called == one.called }
            }
        case let (.sure(a, loss), .sure(b, previous)):
            return a.action == b.action && a.name == b.name && a.about == b.about && a.selection == b.selection && a.place == b.place && loss == previous
        default: return false
        }
    }

    /// Where the person should look: at what it is about. A key or a command in a menu is about the rows it happens to, or else a key is about what has the keyboard.
    public var control: Control? {
        switch self {
        case .sure(let step, let field): field ?? (step.control?.kind == .command ? nil : step.control) ?? step.row ?? step.focus
        case .which(let options, let goal): options.first?.control ?? goal?.control
        }
    }

    /// The one thing a no is about. Nil when it could be several.
    var only: Step? {
        switch self {
        case .sure(let step, _): step
        case .which(let options, _): options.count == 1 ? Step(id: 0, action: options[0].action, control: options[0].control, name: Page.plain(options[0].name)) : nil
        }
    }
}

public enum Outcome: Sendable, Equatable {
    case done
    /// The control is no longer what it was, so nothing was pressed or typed. It is safe to look again and start over.
    case changed
    case failed(Trouble)
}

/// Everything that can go wrong in a way the person should hear about.
public enum Trouble: Error, Sendable, Equatable {
    case notFound, notUnderstood, doneAlready, cannotAnswer, cannotUndo, tooManySteps, grayedOut, didNotWork, nowhereToType, unknownKey
    /// It has done something for them, and doesn't know how to go on from there.
    case cannotGoOn
    /// Something else lies on top of it, such as an ad over the whole page.
    case covered
    /// Something came in between while it was typing, or the field didn't take all of it.
    case halfTyped
    /// A website wants to know who they are. That is up to them, and it goes on by itself afterwards.
    case signIn
    case noAccessibility, noMicrophone, noModel, noMemory, micBusy
    /// The model that picks isn't here yet, and this one can't be done without it.
    case notYet
}

package extension Sequence {
    /// The first answer there is. Every element is asked once, and no more than needed. `lazy.compactMap { }.first` looks the same, but asks twice and
    /// counts on hearing the same thing again. Apps change and freeze at any moment, so sooner or later that would crash.
    func firstAnswer<Answer>(_ ask: (Element) throws -> Answer?) rethrows -> Answer? {
        for element in self { if let answer = try ask(element) { return answer } }
        return nil
    }
}
