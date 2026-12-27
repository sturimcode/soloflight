import Core
import Foundation

/// What was heard and done, for finding out why something went wrong. The last requests stay in memory until the app quits, so that somebody can report one of them. A file
/// is only written while the person has that turned on. None of it ever leaves the Mac by itself.
///
/// A password field may only show up halfway through a request, so until the request is over the file just says how many words there were.
struct Diary {
    typealias Line = Report.Line

    private let start = ContinuousClock.now
    private var file: LogFile?
    /// The lines since the last request was over.
    private var page: [Report.Entry] = []
    /// The requests on this page. Several can follow each other without a moment of rest in between.
    private var begun: [Begun] = []
    private struct Begun { let line: Int, request: Int, screen: Report.Entry?, when = ContinuousClock.now; var app: String, words: String, isUnderWay = false }
    /// The last few requests, the newest one first.
    private(set) var recent: [Report.Request] = []
    static let keeps = 5
    /// Whoever leaves the television on would fill the memory with one request that never ends.
    static let most = 5000
    private var passwords = Passwords()
    private(set) var last: Screen?
    private var lastScreen: Report.Entry?

    init() {}
    init?(_ url: URL) {
        write(to: url)
        if file == nil { return nil }
    }

    /// Starts or ends the file. Whatever is going on just then stays without words.
    mutating func write(to url: URL?) {
        turnPage(isOver: false)
        file = url.flatMap(LogFile.init)
        if file != nil { open() }
    }

    /// The times are counted from when the app was opened, so every file begins with what time it was.
    private mutating func open() {
        file?.write([Report.Entry(at: time, line: "opened \(.plain(Date.now.formatted(.iso8601)))")])
        file?.turnPage()
    }

    private var time: Double { (.now - start) / .seconds(1) }

    /// A `story` is the same for somebody who has never seen the log.
    mutating func write(_ line: Line, story: Line? = nil) {
        if page.isEmpty, file?.goesOnInANewOne() ?? false { open() }
        let entry = Report.Entry(at: time, line: line, story: story)
        page.append(entry)
        file?.write([entry.hidden])
        if page.count == Self.most { turnPage(isOver: false) }
    }

    /// What the model found likely. That can be pieces of what they said, so it is hidden like everything they say.
    mutating func write(_ weighed: [(name: String, chance: Double)], here: Double) {
        model("model weighs \(weighed.map { "\(.guess($0.name, kind(of: $0.name))) \(Self.share($0.chance))" }.joined(separator: ", ")), here \(Self.share(here))")
    }

    /// What it thinks is left of the request. Those are their words as well.
    mutating func write(left rest: String?, nothing: Double) { model("model says \(rest.map { "\(.made($0)) is left" } ?? "nothing is left"), nothing \(Self.share(nothing))") }

    private struct Passwords {
        var onScreen: Bool?
        var during = false, inEars = false, mayComeLate = false
        var hideNext = false
        var firstHearing = false, until: Double?
        var microphone: (start: ContinuousClock.Instant, offset: Double)?

        mutating func screen(_ screen: Screen) {
            let has = screen.controls.contains(where: \.isSecret) || screen.behind.contains(where: \.isSecret)
            if has {
                during = true
                if onScreen != true { firstHearing = true }
            } else if onScreen == true, let microphone {
                // The ears can be several hearings behind when the field disappears.
                let now = microphone.offset + (ContinuousClock.now - microphone.start) / .seconds(1)
                until = max(until ?? 0, now)
                firstHearing = false
            }
            onScreen = has
        }

        mutating func heard(_ words: [Word], at time: Double) {
            // Without a hearing while the field was there, the first one afterwards can still be from then.
            if onScreen == true || firstHearing {
                until = max(until ?? 0, time)
                firstHearing = false
            }
            if let until { inEars = words.contains { $0.start <= until + 0.3 } }
            input()
        }

        mutating func input() {
            if hideNext || onScreen == true || inEars { during = true }
            hideNext = false
        }

        mutating func finish(_ isOver: Bool) -> Bool {
            let show = isOver && onScreen == false && !during && !inEars
            if during || inEars || onScreen == true { mayComeLate = true }
            if isOver { during = false }
            return show
        }
    }

    mutating func newSound(from offset: Double, since start: ContinuousClock.Instant) {
        passwords.microphone = (start, offset)
        (passwords.until, passwords.inEars, passwords.firstHearing) = (nil, false, passwords.onScreen == true)
    }

    /// The model can finish an older request during a new one. Its guesses have no request number.
    private mutating func model(_ line: Line, for request: Int? = nil) {
        if let request {
            guard request == begun.last?.request else { return write(line.hidden) }
            passwords.mayComeLate = false
        }
        write(passwords.mayComeLate ? line.hidden : line)
    }

    /// There may have been a password field.
    mutating func hide() { passwords.during = true; passwords.hideNext = begun.isEmpty; passwords.firstHearing = true }

    /// The app was called up, and nothing from before counts any more.
    mutating func startOver() {
        turnPage()
        passwords = Passwords(mayComeLate: passwords.mayComeLate)
    }

    /// Nothing is left to do. Now it is known whether any of this was about a password, and if not, the words are filled in. If it isn't over they stay out for good.
    mutating func turnPage(isOver: Bool = true) {
        let isShown = passwords.finish(isOver)
        if !isShown { page = page.map(\.hidden) }
        file?.turnPage(isShown ? page : nil)
        for (one, end) in zip(begun, begun.dropFirst().map(\.line) + [page.count]) {
            let words: Line = "\(.said(one.words))", lines = page[one.line..<end]
            if recent.first?.id == one.request {
                recent[0].entries = Array((recent[0].entries + lines).suffix(Self.most))
                recent[0].words = isShown ? words : words.hidden
            } else { recent = [Report.Request(id: one.request, app: one.app, when: one.when, words: isShown ? words : words.hidden, entries: [one.screen].compactMap(\.self) + lines)] + recent.prefix(Self.keeps - 1) }
        }
        (page, begun) = ([], [])
    }

    /// What the app shows for this request. They will know it by that.
    mutating func shows(_ words: String, for request: Int) { if !words.isEmpty, begun.last?.request == request { begun[begun.count - 1].words = words } }

    mutating func write(_ event: Brain.Event) {
        switch event {
        case .screen(let screen, let step):
            let news = last.map { screen.differences(from: $0) } ?? ""
            last = screen
            passwords.screen(screen)
            // Whoever is quick has said it before the app has looked.
            if let n = begun.indices.last, !begun[n].isUnderWay { begun[n].app = screen.app }
            write("screen \(screen.version) \(.app(screen.app)), \(screen.controls.count) controls, \(screen.commands.count) commands\(screen.isPartial ? ", more to come" : "")\(screen.isLoading ? ", loading" : "")\(step == nil ? "" : ", settled")\(screen.dialog.isEmpty ? "" : ", dialog")\(news.isEmpty ? "" : " (\(.plain(news)))")")
            lastScreen = page.last
        case .heard(let all, let at):
            passwords.heard(all, at: at)
            write("heard \(Self.share(at)) \(.said(all.map(\.text).joined(separator: " ")))")
        case .typed(let text): passwords.input(); write("typed \(.said(text))")
        case .lookUp(let text): passwords.input(); write("look up \(.said(text))")
        case .unanswered(let ask): model("no answer to \(.made(ask.said))", for: ask.request)
        case .picked(let pick):
            model("answer \(name(pick.name, pick.action))\(Self.text(pick.action)) \(Self.share(pick.sure)) to \(.made(pick.ask.said))\(pick.goal.map { ", on the way to \(.name($0.name, $0.control?.kind))" } ?? "")", for: pick.ask.request)
        case .quiet(let seconds): write("quiet \(.plain("\(seconds)"))")
        case .acted(_, let outcome): write("outcome \(.plain("\(outcome)"))")
        case .entered, .held, .letGo, .chose, .refused, .helpless: write("\(.plain("\(event)"))")
        }
    }

    /// Everything before the first one on a page led up to it. The next ones only have what was on the screen when they began.
    private mutating func begin(_ request: Int, _ words: String = "") {
        guard begun.last?.request != request else { return }
        if recent.first?.id == request, recent.first?.isHidden == true { passwords.during = true }
        passwords.input()
        let line = begun.isEmpty ? 0 : page.count
        begun.append(Begun(line: line, request: request, screen: page[line...].contains { $0.at == lastScreen?.at } ? nil : lastScreen, app: last?.app ?? "", words: words))
    }

    /// `request` is the one the brain is at now. When it has just gone on to the next one, there may still be something to say about the last one.
    mutating func write(_ effect: Brain.Effect, for request: Int? = nil) {
        switch effect {
        case .ask(let ask): begin(ask.request, ask.said)
        case .perform, .question:
            if let request { begin(request) }
            if !begun.isEmpty { begun[begun.count - 1].isUnderWay = true }
        default: break
        }
        switch effect {
        case .read(let screen): write("  read \(screen.controls.count) controls")
        // What was done before may have been typing, so only how much it was.
        case .ask(let ask): write("  ask \(.made(ask.said))\(ask.done.isEmpty ? "" : " after \(ask.done.count) steps")\(ask.chosen.map { ", they chose \(.name($0, kind(of: $0)))" } ?? "")")
        case .perform(let step):
            write("  do \(name(step.name, step.action, step.control))\(Self.text(step.action))\(step.isTry ? ", if the window says it" : step.isPressed ? ", as the button says" : "")", story: step.isTry ? nil : story(step))
        case .question(.sure(let step, let field)):
            write("  question, is it all right: \(name(step.name, step.action, step.control))\(Self.text(step.action))\(field.map { ", which loses \(.name($0.name, $0.kind))" } ?? "")", story: "asked if this is all right: \(story(step))")
        case .question(.which(let options, let goal)):
            let all = options.map { ($0, name($0.name, $0.action, $0.control)) }
            write("  question, which: \(all.map { "\($1) \(Self.share($0.sure))" }.joined(separator: ", "))\(goal.map { ", on the way to \(.name($0.name, $0.control?.kind))" } ?? "")", story: "asked which one: \(all.map { "\($1)" }.joined(separator: ", "))")
        case .point(let control): write("  point \(control.map { "\(.name($0.name, $0.kind))" } ?? "nowhere")")
        case .allDone: write("  all done")
        case .note(let note): write("  note \(.plain("\(note)"))", story: "said: \(Self.words(note))")
        case .trouble(let trouble, let control):
            let place: Line? = control.map { " at \(.name($0.name, $0.kind))" }
            write("  trouble \(.plain("\(trouble)"))\(place ?? "")", story: "said: \(Self.words(trouble))\(place ?? "")")
        case .settle(let wait, _): write("  wait up to \(.plain("\(wait.seconds)")) s\(wait.forSomethingNew ? " for something new" : "")\(wait.atMost > 0 ? ", \(.plain("\(wait.atMost)")) s while the browser waits" : "")")
        case .questionGone, .end: write("  \(.plain("\(effect)"))")
        }
    }

    static func share(_ sure: Double) -> Line { "\(.plain(String(format: "%.2f", sure)))" }

    /// "grayed out" for `grayedOut`.
    static func words(_ trouble: Trouble) -> Line { "\(.plain("\(trouble)".replacing(/[A-Z]/) { " \($0.output.lowercased())" }))" }

    /// A way to somewhere else is called by what they said, and so is a question. What is to be selected is called by its own words.
    private func name(_ name: String, _ action: Action, _ control: Control? = nil) -> Line.Piece {
        switch action {
        case .go, .select: .guess(name, nil)
        case .answer: .made(name)
        case .open: .name(name, .app)
        default: .name(name, control?.kind ?? action.control.flatMap { last?.control($0)?.kind })
        }
    }

    /// What the model says is only a name. Without what kind of thing it is, more of it would have to be taken out of a report than needed.
    private func kind(of name: String) -> Control.Kind? {
        if let menu = name.ranges(of: " > ").last { return last?.commands.contains { $0.under == name[..<menu.lowerBound] } ?? false ? .command : nil }
        let name = Page.plain(name)
        return last?.controls.first { $0.name == name || name.hasPrefix($0.name + " (") }?.kind
    }

    /// What the name doesn't say yet.
    private static func text(_ action: Action) -> Line {
        switch action {
        case .press: ""
        case .type(let text), .set(_, let text): " \(.made(text))"
        case .select(let text): " \(.guess(text, nil))"
        case .go(let door): switch door { case .window: " window"; case .web: " web"; case .files: " files" }
        case .open(let app): " open(app: \(.name(app, .app)))"
        // Which ones they are would give away the number.
        case .keys(let keys): " \(keys.count) keys"
        case .double, .key, .scroll, .window, .takeBack, .finished, .askWhich, .answer: " \(.plain("\(action)"))"
        }
    }

    private func story(_ step: Step) -> Line {
        let name = name(step.name, step.action, step.control)
        return switch step.action {
        case .press: "pressed \(name)"
        case .double: "double-clicked \(name)"
        case .set(_, let text): "set \(name) to \(.made(text))"
        case .type(let text): "typed \(.made(text))"
        case .select(let text): "selected \(.guess(text, nil))"
        case .open(let app): "opened \(.name(app, .app))"
        case .go(.window): "went to \(name)"
        case .go(.web(let words)): "looked on the web for \(.made(words))"
        case .go(.files(let words)): "looked among the files for \(.made(words))"
        case .keys(let keys): "pressed \(keys.count) keys of the calculator"
        case .answer: "looked for the answer in the window"
        case .key, .scroll, .window, .takeBack, .finished, .askWhich: "did \(name)"
        }
    }
}

/// The log, for whoever wants one. Nobody else may read it.
private struct LogFile {
    private let url: URL
    private var file: FileHandle
    /// Where the lines begin that don't have their words yet.
    private var top: UInt64
    private static let most = 5_000_000

    init?(_ url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        guard let file = try? FileHandle(forWritingTo: url), let end = try? file.seekToEnd() else { return nil }
        (self.url, self.file, top) = (url, file, end)
    }

    func write(_ entries: [Report.Entry]) { try? file.write(contentsOf: Data(entries.map { "\(String(format: "%9.3f", $0.at))  \($0.line.text)\n" }.joined().utf8)) }

    /// Nothing before this changes any more. With `entries`, those are written over the lines since the last time.
    mutating func turnPage(_ entries: [Report.Entry]? = nil) {
        if let entries, !entries.isEmpty, (try? file.truncate(atOffset: top)) != nil { write(entries) }
        top = (try? file.offset()) ?? top
    }

    /// When it is full, it takes the place of the older one, and that is gone. Somebody may also have thrown it away, or saved it in an editor, which puts another file in
    /// its place. Until there is a new one everything still goes into the old one, so no line is ever lost.
    mutating func goesOnInANewOne() -> Bool {
        var here = stat(), mine = stat()
        let isThere = stat(url.path, &here) == 0 && fstat(file.fileDescriptor, &mine) == 0 && here.st_ino == mine.st_ino
        guard !isThere || top > Self.most, !isThere || rename(url.path, url.olderLog.path) == 0, let new = LogFile(url) else { return false }
        self = new
        return true
    }
}

public extension URL {
    /// What this log is called once it is full and there is a new one.
    var olderLog: URL { deletingLastPathComponent().appending(path: "\(deletingPathExtension().lastPathComponent)-1.\(pathExtension)") }
}
