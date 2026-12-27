// What somebody can send us when the app did the wrong thing.

/// One request as a form that they can read, change and send themselves.
public struct Report: Sendable, Equatable {
    /// One thing they wanted, with everything that was written down about it.
    public struct Request: Sendable, Identifiable {
        public let id: Int, app: String, when: ContinuousClock.Instant
        /// What they wanted, the way the app showed it.
        public var words: Line
        public var entries: [Entry]

        public init(id: Int, app: String, when: ContinuousClock.Instant = .now, words: Line, entries: [Entry]) { (self.id, self.app, self.when, self.words, self.entries) = (id, app, when, words, entries) }
        /// How it goes in a list. Without their words it is only known how many there were.
        public var title: String {
            switch words.pieces.first {
            case .said(let text)?: text
            case .hidden(let count)?: "\(count) word\(count == 1 ? "" : "s")"
            default: ""
            }
        }
        public var isHidden: Bool { if case .hidden? = words.pieces.first { true } else { false } }
    }

    /// One line of the log, in pieces that say whose they are. What people say and what things of theirs are called can only get in as just that, because anything else
    /// doesn't compile. So nobody has to look for it in a finished text.
    public struct Line: Hashable, Sendable, ExpressibleByStringInterpolation {
        public enum Piece: Hashable, Sendable {
            /// What the app says by itself. There is nothing of theirs in it.
            case plain(String)
            /// What was heard or typed, and what was made of it. That can have words in it that only stand in their window.
            case said(String), made(String)
            /// What something is called, and what kind of thing it is, if anybody knows. A guess can be made of their words, and so can what is to be selected.
            case name(String, Control.Kind?), guess(String, Control.Kind?)
            /// The app in front.
            case app(String)
            /// This many words were here.
            case hidden(Int)
        }

        public struct StringInterpolation: StringInterpolationProtocol {
            fileprivate var pieces: [Piece] = []
            public init(literalCapacity: Int, interpolationCount: Int) {}
            public mutating func appendLiteral(_ text: String) { if !text.isEmpty { pieces.append(.plain(text)) } }
            public mutating func appendInterpolation(_ piece: Piece) { pieces.append(piece) }
            public mutating func appendInterpolation(_ line: Line) { pieces += line.pieces }
            public mutating func appendInterpolation(_ count: Int) { pieces.append(.plain("\(count)")) }
        }

        var pieces: [Piece]
        public init(stringLiteral text: String) { pieces = [.plain(text)] }
        public init(stringInterpolation new: StringInterpolation) { pieces = new.pieces }

        /// The way it stands in the log.
        public var text: String {
            pieces.map { piece in
                switch piece {
                case .plain(let text), .app(let text): text
                case .said(let text), .made(let text), .name(let text, _), .guess(let text, _): "\"\(text)\""
                case .hidden(let count): "\(count) words"
                }
            }.joined()
        }

        /// The same without their words, for good.
        public var hidden: Line {
            var out = self
            out.pieces = pieces.map { piece in
                switch piece {
                case .said(let text), .made(let text), .guess(let text, _): .hidden(text.split(separator: " ").count)
                case .plain, .name, .app, .hidden: piece
                }
            }
            return out
        }

        /// What kind of line it is: "heard", "do", "outcome".
        fileprivate var head: Substring { if case .plain(let text)? = pieces.first { text.split(separator: " ").first ?? "" } else { "" } }
    }

    public struct Entry: Sendable {
        /// Seconds since the app was opened.
        public let at: Double
        public var line: Line
        /// The same in the words of somebody who has never seen the log. Nil when they wouldn't miss it.
        public var story: Line?

        public init(at: Double, line: Line, story: Line? = nil) { (self.at, self.line, self.story) = (at, line, story) }
        public var hidden: Entry { Entry(at: at, line: line.hidden, story: story?.hidden) }
    }

    public var said = "", happened = "", expected = "", versions = "", mac = "", lines = ""
    /// Made of what stands in the first box, so whoever changes that changes this as well.
    public var title: String { Page.line(said, 60) }

    /// Nothing but what is known about their Mac, for what has nothing to do with a request.
    public init(versions: String, mac: String) { (self.versions, self.mac) = (versions, mac) }

    /// `names` are what they and their Mac are called. Those never get in, not even when all the other names stay.
    public init(about request: Request, keepsNames: Bool = false, besides names: [String] = [], versions: String = "", mac: String = "") {
        self.init(versions: versions, mac: mac)
        // What was wrong shows at the beginning or at the end. More than that nobody reads, and GitHub only takes 65536 letters.
        let all = Self.folded(request.entries), left = max(0, all.count - Self.first - 1000), entries = left > 0 ? Array(all.prefix(Self.first) + all.suffix(1000)) : all
        let start = (entries.first { !["screen", "start"].contains($0.line.head) } ?? entries.first)?.at ?? 0
        var mask = Mask(entries.flatMap { [$0.line, $0.story].compactMap(\.self) } + [request.words], keepsNames: keepsNames, besides: names)
        said = request.isHidden ? "\(request.title), hidden because there was a password field" : Page.line(mask.theirs(request.title), 8000)
        let app = mask.text("\(.app(request.app))"), steps = entries.compactMap(\.story).map { "- " + mask.text($0) }
        happened = steps.isEmpty ? "In \(app), it did nothing." : "In \(app):\n" + Self.shortened(steps, 8000)
        lines = Self.shortened(entries.map { "\(Self.time($0.at - start))  \(mask.text($0.line))" }, 30_000, besides: left)
    }
    private static let first = 30

    /// Without what only repeats itself: every pause, where it would have pointed, and what they had said or typed so far when nothing came of it before the next word.
    private static func folded(_ entries: [Entry]) -> [Entry] {
        var next: Substring = "", out: [Entry] = []
        for entry in entries.reversed() {
            let head = entry.line.head, isMore = ["heard", "typed"].contains(next)
            guard !["point", "read"].contains(head), !["quiet", "ask"].contains(head) || !isMore && next != head, !["heard", "typed"].contains(head) || next != head else { continue }
            out.append(entry)
            next = head
        }
        return out.reversed()
    }

    /// The first ones, and as many of the last ones as there is `room` for. `left` is how many are missing between them already.
    private static func shortened(_ lines: [String], _ room: Int, besides left: Int = 0) -> String {
        var room = room, last = lines.endIndex
        while last > (left > 0 ? first : 0), room > lines[last - 1].count { (room, last) = (room - lines[last - 1].count - 1, last - 1) }
        let left = left + max(0, last - first)
        return (lines[..<min(last, first)] + (left > 0 ? ["(\(left) more)"] : []) + lines[last...]).joined(separator: "\n")
    }

    private static func time(_ seconds: Double) -> String {
        let all = Int((seconds.magnitude * 100).rounded()), rest = all % 100, text = "\(seconds < 0 && all > 0 ? "-" : "")\(all / 100).\(rest < 10 ? "0" : "")\(rest)"
        return String(repeating: " ", count: max(0, 7 - text.count)) + text
    }
}

public extension Sequence<Report.Line> {
    func joined(separator: Report.Line) -> Report.Line { reduce(nil) { all, line in all.map { "\($0)\(separator)\(line)" } ?? line } ?? "" }
}

// MARK: sending it

extension Report {
    /// The boxes of the form, in the order they stand there. `wrong.yml` has the same ones.
    package var fields: [(id: String, name: String, text: String)] {
        [("said", "What you said or typed", said), ("happened", "What it did", happened), ("expected", "What should have happened", expected), ("versions", "App and macOS", versions), ("mac", "Your Mac", mac), ("lines", "Technical lines", lines)]
    }

    /// All of it in one text, for sending it some other way.
    public var text: String { Self.text(fields.map { ($0.name, $0.text) }) }
    private static func text(_ parts: [(name: String, text: String)]) -> String { parts.map { "\($0.name)\n\($0.text.isEmpty ? "(nothing)" : $0.text)" }.joined(separator: "\n\n") + "\n" }

    public static let home = "https://github.com/sturimcode/soloflight"
    /// GitHub turns down addresses that are too long, and doesn't say where that begins. Its own command line tool stops before 8192 letters.
    public static let longest = 8000

    /// The address that opens the form with all of this in it. What makes it too long is left out and comes back as `rest`, for pasting it into the last box.
    public func link(most: Int = Report.longest) -> (address: String, rest: String?) {
        var fields = fields, moved: Set<String> = []
        for id in ["lines", "happened", "expected", "said", ""] {
            let address = Self.address([("title", title)] + fields.map { ($0.id, $0.text) })
            // Whoever has to sign in first is sent there with all of this address inside another one, and there it is longer still.
            if "\(Self.home)/login?return_to=".utf8.count + Self.escaped(address).utf8.count < most || id.isEmpty {
                let rest = self.fields.filter { moved.contains($0.id) }
                return (address, rest.isEmpty ? nil : rest.count == 1 ? lines : Self.text(rest.map { ($0.name, $0.text) }))
            }
            moved.insert(id)
            fields = fields.map { $0.id == id ? ($0.id, $0.name, id == "lines" ? Self.pasteHere : "It was too long for the link. It\u{2019}s in the last box.") : $0 }
        }
        preconditionFailure("The last one always fits")
    }
    static let pasteHere = "Please paste here (Command-V). This was too long for the link, so it\u{2019}s on your clipboard."

    /// All the forms, for what has nothing to do with a request, like a crash.
    public static let forms = "\(home)/issues/new/choose"

    private static func address(_ fields: [(id: String, text: String)]) -> String {
        "\(home)/issues/new?template=wrong.yml" + fields.filter { !$0.text.isEmpty }.map { "&\($0.id)=\(escaped($0.text))" }.joined()
    }

    static func escaped(_ text: String) -> String {
        var out: [UInt8] = []
        for byte in text.utf8 {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D, 0x2E, 0x5F, 0x7E: out.append(byte)
            case 0x20: out.append(0x2B)
            default: out += [0x25] + [byte >> 4, byte & 15].map { $0 < 10 ? 0x30 + $0 : 0x37 + $0 }
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
