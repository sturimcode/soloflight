import AppKit
import AVFoundation
import Core
import Supply

/// What the first window says about the download and the models, in as few words as possible.
@MainActor enum Words {
    static let field = "Then press Return. The text field is at the bottom of your screen."
    static let listening = "It\u{2019}s listening. You\u{2019}ll see what it hears at the bottom of your screen."
    /// After ten seconds without a word. That can be the microphone, or somebody who is still reading.
    static let quiet = "Nothing heard so far. If you\u{2019}ve said it, check the microphone in System Settings under Sound, or click the orb to type instead."

    /// Below the sentence to type, and below the one to say. It only says that it's listening while it is.
    static func lamp(_ practice: Practice, isToType: Bool, microphone: AVAuthorizationStatus, speech: Readiness.Model, in seconds: Double?) -> String {
        if practice.isDone { return practice.lesson.after }
        if practice.isOver { return "It has stopped. You can try it again, or skip this." }
        if practice.isOpen, !practice.isTyping { return practice.isListening ? (practice.isQuiet ? quiet : listening) : "" }
        if isToType { return "\(field)\nYou\u{2019}ll get to talk to it in a minute." }
        if practice.isOpen { return field }
        return microphone == .notDetermined ? "macOS asks for the microphone first.\nThe sound of your voice is never saved." : Self.speech(speech, in: seconds)
    }

    // MARK: Numbers

    static func size(_ bytes: Int64) -> String { bytes < 950_000_000 ? "\(max(1, bytes / 1_000_000)) MB" : "\(gigabytes(bytes)) GB" }
    private static func gigabytes(_ bytes: Int64) -> String { String(format: "%.1f", Double(bytes) / 1e9) }

    /// The way people say it. Nobody wants to watch seconds jump around.
    static func time(_ seconds: Double) -> String {
        switch seconds {
        case ..<8: "a few seconds"
        case ..<55: "\(Int((seconds / 10).rounded(.up)) * 10) seconds"
        case ..<90: "1 minute"
        case ..<3300: "\(Int((seconds / 60).rounded(.up))) minutes"
        case ..<5400: "1 hour"
        default: "\(Int((seconds / 3600).rounded(.up))) hours"
        }
    }
    private static func about(_ seconds: Double) -> String { (seconds < 8 ? "" : "about ") + time(seconds) }

    // MARK: The download

    static func share(_ state: Supply.State) -> Double {
        switch state {
        case .complete: 1
        case .missing: 0
        case .fetching(let done, let all, _), .waiting(let done, let all), .checking(let done, let all), .paused(let done, let all), .failed(_, let done, let all): all > 0 ? Double(done) / Double(all) : 0
        }
    }

    /// The quiet line that is on every page. Nil when there is nothing to say.
    static func line(_ state: Supply.State) -> (share: Double?, text: String, canRetry: Bool)? {
        let share = share(state)
        return switch state {
        case .complete, .missing: nil
        case .fetching(let done, let all, let seconds): (share, "\(gigabytes(done)) of \(size(all))\(seconds.map { ", \(time($0)) left" } ?? "")", false)
        case .waiting: (share, "Waiting for a connection. It goes on by itself.", false)
        case .checking: (share, "Checking the files", false)
        case .paused(let done, let all): (share, "\(gigabytes(done)) of \(size(all))", false)
        case .failed(let problem, _, _): (nil, short(problem), true)
        }
    }

    private static func short(_ problem: Supply.Problem) -> String {
        switch problem {
        case .noSpace(let needed, let free): "Needs \(size(needed - free)) more space on this Mac"
        case .damaged: "A file arrived damaged"
        case .refused(0): "The download doesn\u{2019}t start"
        case .refused: "The server isn\u{2019}t sending the files right now"
        case .cannotWrite: "Can\u{2019}t save the files on this Mac"
        }
    }

    // MARK: About

    /// Whose work is in here. The app sets the text itself, because one in HTML is made by a service of macOS that can go online, and the app is cut off from that.
    static func credits(_ text: String) -> NSAttributedString {
        guard var all = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return NSAttributedString(string: text) }
        let middle = NSMutableParagraphStyle()
        middle.alignment = .center
        all.mergeAttributes(AttributeContainer([.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: middle]))
        return NSAttributedString(all)
    }

    // MARK: New versions

    /// This is a promise, and Sources/Fetch/Newest.swift has to keep it.
    static let mayLook = (title: "Look for new versions?", text: "Once a day, a small separate program would ask soloflight.dev which version is the newest. Like any website, soloflight.dev sees your IP address. Nothing else is sent.",
                          buttons: ["Look Once a Day", "Don\u{2019}t Look"])

    static func answer(_ newest: Version?, own: Version?) -> (title: String, text: String, buttons: [String]) {
        guard let newest, let own else { return ("Can\u{2019}t look for new versions right now", "Check whether you\u{2019}re online, and try again.", ["OK"]) }
        return newest > own ? ("\(appName) \(newest) is out", "You have \(own).", ["Get It", "Later"]) : ("You have the newest version", "\(appName) \(own)", ["OK"])
    }

    /// What the first page says about the models. Whoever has less memory than they need knows it before the download.
    static func once(_ bytes: Int64, memory gigabytes: Int) -> String {
        gigabytes < 16 ? "Downloads \(size(bytes)), once.\nIt needs 16 GB of memory, and this Mac has \(gigabytes)." : "Downloads \(size(bytes)), once"
    }

    // MARK: Waiting

    /// What the last page before the end says. It only has a button when nothing goes on without a click.
    static func wait(for state: Supply.State, speech: Readiness.Model, picking: Readiness.Model, trouble: Trouble?) -> (title: String, text: String, button: String?) {
        let title = "Almost ready", stopped = "The download has stopped", closes = "You can close this window.\nIt opens again when everything is here."
        switch state {
        case .missing: return ("The models are missing", "One hears you, the other finds the right button.\nTogether they\u{2019}re 3.2 GB.", "Download")
        case .paused(let done, let all): return (stopped, "\(gigabytes(done)) of \(size(all)) are here.", "Go On")
        case .fetching(let done, let all, let seconds): return ((seconds ?? .infinity) < 240 ? title : "Still downloading", "Another \(size(all - done))\(seconds.map { ", \(about($0))" } ?? ""). \(closes)", nil)
        case .waiting(let done, let all): return ("Waiting for a connection", "Check whether you\u{2019}re online. The download goes on by itself, with \(size(all - done)) to go.", nil)
        case .checking: return (title, "It\u{2019}s checking the files.", nil)
        case .failed(let problem, _, _): return (stopped, long(problem), "Try Again")
        case .complete: break
        }
        if speech == .broken { return ("It can\u{2019}t hear you yet", "The speech model won\u{2019}t start on this Mac.", "Try Again") }
        if picking == .broken { return trouble == .noMemory ? ("Not enough memory right now", "Close a few apps and try again.", "Try Again") : ("It can\u{2019}t find buttons yet", "The model for that won\u{2019}t start on this Mac.", "Try Again") }
        return (title, "Everything is here. Getting ready takes a minute or two the first time.", nil)
    }

    private static func long(_ problem: Supply.Problem) -> String {
        switch problem {
        case .noSpace(let needed, let free): "This Mac needs \(size(needed - free)) more free space for it."
        case .damaged: "A file arrived damaged, so it has to come once more."
        case .refused(0): "It may help to open \(appName) again."
        case .refused: "The server isn\u{2019}t sending the files right now.\nTry it again in a few minutes."
        case .cannotWrite: "\(appName) can\u{2019}t save the files. Check that you\u{2019}re allowed to write in your Library folder."
        }
    }

    /// When they can talk to it. The first time, macOS takes about half a minute to prepare the model for the chip.
    static func speech(_ model: Readiness.Model, in seconds: Double?) -> String {
        switch model {
        case .away: seconds.map { "You can talk to it in about \(time(max(20, $0 + 30))),\nwhen the speech model is here." } ?? "You can talk to it once the speech model is here."
        case .here, .loading: "You can talk to it in a moment.\nThe speech model is here and getting ready."
        case .ready: "Click this window, and it starts listening."
        case .broken: "Talking doesn\u{2019}t work right now, because the speech model won\u{2019}t start."
        }
    }
}
