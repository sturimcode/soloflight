/// Takes the names out of what was written down about one request. The same thing is called the same everywhere in it: "Row A (4 words, "trip")" is a row whose name has
/// four words, and they have said one of them themselves.
///
/// It doesn't look for names. Only what is known to be nobody's stays: their own words, and what stands on buttons and in menus everywhere. So what nobody has thought of
/// is taken out as well.
struct Mask {
    private let keepsNames: Bool
    /// The words they have said themselves, those of them that say something in alphabetical order, and what they or their Mac are called.
    private let own: [String], isOwn: Set<String>, me: Set<String>
    /// What was only the beginning of something they said.
    private let begun: Set<String>
    private let front: Set<String>, saysNumbers: Bool
    /// What there is on their screen, by its name in small letters: what kind of thing it is, as far as any line says so, and the whole name.
    private var things: [String: (label: String, name: String)] = [:]
    /// What stands in for each of them, and how many there are of each kind.
    private var given: [String: String] = [:], count: [String: Int] = [:]
    private var told: Set<String> = [], done: [Report.Line.Piece: String] = [:]

    init(_ lines: [Report.Line], keepsNames: Bool = false, besides names: [String] = []) {
        self.keepsNames = keepsNames
        let me = Set(names.flatMap(Speech.plain)).filter { $0.count > 2 && !Self.usual.contains($0) && !Self.macs.contains($0) && !Names.common.contains($0) }
        let pieces = lines.flatMap(\.pieces)
        // Every hearing begins like the one before it, and the first digits of a phone number don't look like one yet. So only what became of it counts.
        var said: [String: String] = [:]
        for case .said(let text) in pieces { said[Self.bare(text)] = text }
        let all = said.keys.sorted(), begun = Set(zip(all, all.dropFirst()).filter { $1.hasPrefix($0) }.map(\.0))
        let own = Set(said.filter { !begun.contains($0.key) }.values.flatMap { Speech.plain(Self.scrub($0, me: me)) })
        // Whoever says "seven" may see a 7.
        (self.me, self.begun, self.own, isOwn) = (me, begun, own.subtracting(Names.common).sorted(), own.union(own.compactMap { Names.numbers[$0] }))
        saysNumbers = !own.isDisjoint(with: Self.numbers)
        front = Set(pieces.compactMap { if case .app(let app) = $0 { app } else { nil } })
        for piece in Set(pieces) {
            switch piece {
            case .name(let name, let kind?), .guess(let name, let kind?): things[Self.key(Page.plain(name))] = (Self.label(kind), Page.plain(name))
            case .guess(let name, nil) where name.hasPrefix("window: "): things[Self.key(String(name.dropFirst(8)))] = ("Window", String(name.dropFirst(8)))
            default: break
            }
        }
    }

    mutating func text(_ line: Report.Line) -> String {
        line.pieces.map { piece in
            // Most of it comes up again and again.
            let text = done[piece] ?? masked(piece)
            done[piece] = text
            return switch piece { case .said, .made: quoted(text); default: text }
        }.joined()
    }

    private mutating func masked(_ piece: Report.Line.Piece) -> String {
        switch piece {
        case .plain(let text): text
        case .app(let app): scrub(app)
        case .said(let text): theirs(text)
        case .made(let text): keepsNames ? scrub(text) : theirs(text)
        case .name(let name, let kind), .guess(let name, let kind): keepsNames ? "\"\(scrub(name))\"" : called(name, kind)
        case .hidden(let count): "\(count) words"
        }
    }

    /// What somebody dictates comes up again and again on its way into a field. All of it stands in the first box anyway.
    private mutating func quoted(_ text: String) -> String {
        let most = text.count > 80 && !told.insert(text).inserted ? 40 : 300
        return text.count <= most ? "\"\(text)\"" : "\"\(Page.opening(text, most))\" (\(Self.words(text)))"
    }

    // MARK: their words

    /// Word by word, because some of them may come from their window, or have become a part of something that nobody should see. "Will" with a capital letter is somebody.
    func theirs(_ text: String) -> String {
        var out: [String] = [], gone = 0
        func end() {
            if gone > 0 { out.append(gone == 1 ? "\u{2026}" : "(\(gone) words)") }
            gone = 0
        }
        for word in scrub(text).split(separator: " ") {
            let isSmall = !word.contains(where: \.isUppercase), isKnown = Speech.plain(String(word)).allSatisfy { isOwn.contains($0) || Self.isNumber($0) || isSmall && Names.common.contains($0) || Self.usual.contains($0) }
            guard isKnown else { gone += 1; continue }
            end()
            out.append(shape(word))
        }
        end()
        return out.joined(separator: " ")
    }

    /// Digits that they haven't said are only shown as that. When they have said numbers in words, those may well be the ones.
    private func shape(_ text: some StringProtocol) -> String {
        String(text).replacing(/(\ #)?(\d+)/) { hit in
            let digits = String(hit.2), isTheirs = isOwn.contains(digits) || saysNumbers && digits.count < 5 || hit.1 != nil && digits.count < 3  // "Delete #2" is the second one on the page.
            return isTheirs ? String(hit.0) : String(hit.1 ?? "") + String(repeating: "#", count: digits.count)
        }
    }

    private func scrub(_ text: String) -> String { Self.scrub(text, isBegun: begun.contains(Self.bare(text)), me: me) }

    /// Without what nobody should hand to strangers, not even somebody who leaves the names in: addresses, where something is on the disk, long numbers, and what they
    /// are called themselves.
    static func scrub(_ text: String, isBegun: Bool = false, me: Set<String> = []) -> String {
        var text = Page.line(text, .max)
        // Hardly any name has one of these, and looking for all of them in each one takes a while.
        let words = Speech.plain(text), isSpoken = words.contains("dot")
        if isSpoken || text.contains("/") {
            text.replace(/(?i)[a-z][a-z0-9+.\-]*:\/\/[^\s"]+|[\w\-]+(?:\.[\w\-]+)+(?::\d+)?[\/?#][^\s"]+|\S+(?:\ dot\ \S+)+(?:\ slash\ \S+)+/, with: "(web address)")
            text.replace(/(?:~\/|\/\p{L}[^\s\/"]*\/)[^\s"]*(?:\ [^\s"]*\/[^\s"]*)*/, with: "(folder path)")
        }
        if text.contains("@") { text.replace(/[^\s"()<>,;]+@[^\s"()<>,;]+/, with: "(email address)") }
        if words.contains("at"), isSpoken || text.contains(".") {
            text.replace(/(?i)((?:\b\w\ ){2,})?(\S+)(?:\ (?:dot|point|period|underscore|dash|hyphen|minus|plus)\ \S+)*\ at\ (?:\S+(?:\ (?:dot|dash|hyphen|minus)\ \S+)+|[\w\-]+(?:\.[\w\-]+)+)/) { hit in
                // "Look at youtube dot com" is no address, and "n o r a at" is one.
                let last = Speech.plain(String(hit.2)).last ?? ""
                return hit.1 == nil && (usual.contains(last) || Names.common.contains(last)) ? String(hit.0) : "(email address)"
            }
        }
        // Four digits can be a year or a price, but not next to one of these.
        let most = secrets.isDisjoint(with: words) ? 5 : 2
        var out: [String] = [], number: [String] = [], digits = 0
        func end(isLast: Bool = false) {
            let isDate = number.count == 1 && number[0].contains(/^\W*\d{1,4}[\/.\-]\d{1,2}[\/.\-]\d{1,4}\W*$/)
            out += digits > (isBegun && isLast ? 2 : most) && !isDate ? ["(number)"] : number
            (number, digits) = ([], 0)
        }
        for word in text.split(separator: " ").map(String.init) {
            let plain = Speech.plain(word), count = word.count(where: \.isNumber)
            // "555 0142", "five five five", and "DE89 3704", which has letters in it as well.
            if plain.count == 1, spoken.contains(plain[0]) || Int(Names.numbers[plain[0]] ?? "x").map({ $0 < 10 }) ?? false { number.append(word); digits += 1; continue }
            if count > 5 || count > 0 && word.allSatisfy({ $0.isNumber || "+().,-/".contains($0) }) { number.append(word); digits += count; continue }
            end()
            out.append(plain.contains { word in me.contains { $0 == word || $0 + "s" == word } } ? "(your name)" : word)
        }
        end(isLast: true)
        return out.joined(separator: " ")
    }
    /// The same for "Call 555-01" and "call five five five oh one".
    private static func bare(_ text: String) -> String { Speech.plain(text).map { $0 == "oh" ? "0" : Names.numbers[$0] ?? $0 }.joined() }
    private static let spoken: Set = ["oh", "double", "triple"], secrets: Set = ["pin", "code", "codes", "passcode", "password", "cvc", "cvv"]

    // MARK: names

    private mutating func called(_ name: String, _ kind: Control.Kind?) -> String {
        let bare = Page.plain(name), start = kind == .app || kind == nil ? ["open: ", "open "].first(where: bare.hasPrefix) : nil
        if start != nil || kind == .app {
            let app = String(bare.dropFirst(start?.count ?? 0)), words = Speech.plain(app)
            return front.contains(app) || Self.apps.contains(app) || !words.isEmpty && words.allSatisfy(isOwn.contains) ? "\"\(scrub(name))\"" : (start ?? "") + standIn(app, "App")
        }
        // Ways to somewhere else. What it looks for is made of their words, but a window has a title.
        if kind == nil, let door = ["web: ", "files: "].first(where: bare.hasPrefix) { return "\"\(door)\(theirs(String(bare.dropFirst(door.count))))\"" }
        if kind == nil, let door = ["window: ", "settings: "].first(where: bare.hasPrefix) {
            let title = String(bare.dropFirst(door.count))
            return isKnown(title, isContent: true) ? "\"\(door)\(shape(title))\"" : door + standIn(title, "Text")
        }
        let isList = kind.map { [.row, .tab, .link, .option].contains($0) } ?? (things[key(bare)]?.label == "Window"), isContent = isList || kind == nil
        var out = "", from = bare.startIndex, isWhole = true, isFirst = true
        // "Delete (Trip)", "Mailbox > Move to > Trip", "Quick Look “Trip”": what comes first is the app's, and what comes after it is theirs.
        for mark in bare.ranges(of: /\ >\ |:\ |["“”„«»()]/) + [bare.endIndex..<bare.endIndex] {
            let part = bare[from..<mark.lowerBound], isCommand = out.hasSuffix(" > ")
            if isKnown(part, isContent: isFirst ? isContent : !isCommand) { out += shape(part) } else {
                guard !isFirst, !isList else { return standIn(bare, Self.label(kind)) }
                out += "\(part.first == " " ? " " : "")\(standIn(String(part), isCommand ? "Command" : "Text"))\(part.last == " " ? " " : "")"
                isWhole = false
            }
            if part.contains(where: \.isLetter) { isFirst = false }
            out += bare[mark]
            from = mark.upperBound
        }
        out += name.dropFirst(bare.count)
        return isWhole ? "\"\(out)\"" : out
    }

    /// Whether this says nothing about them. In a list, a title or a text, words like "new" and "contact" can be about anything, so there it has to be more than that.
    private func isKnown(_ name: some StringProtocol, isContent: Bool) -> Bool {
        let words = Speech.plain(String(name)).filter { !Self.isNumber($0) }
        guard !words.isEmpty else { return name.unicodeScalars.allSatisfy { $0.value < 0x2600 } }  // Signs, but no little pictures.
        if words.allSatisfy(isOwn.contains) || Self.everywhere.contains(words) { return true }
        return (words.count == 1 || !isContent) && words.allSatisfy { Self.usual.contains($0) || isOwn.contains($0) } && words.contains(where: Self.usual.contains)
    }

    private mutating func standIn(_ name: String, _ label: String) -> String {
        let key = key(name)
        if let known = given[key] { return known }
        let (label, name) = things[key] ?? (label, name), n = count[label, default: 0]
        count[label] = n + 1
        var theirs: [String] = []
        for word in Speech.plain(name) { if let said = own.first(where: { Names.areAlike($0, word) }), !theirs.contains(said) { theirs.append(said) } }
        let about = [Self.words(name)] + theirs.prefix(6).map { "\"\($0)\"" } + [Written.ending(of: name)].compactMap { $0.map(String.init) }
        let out = "\(label) \(Character(UnicodeScalar(UInt8(65 + n % 26))))\(n < 26 ? "" : "\(n / 26 + 1)") (\(about.joined(separator: ", ")))"
        given[key] = out
        return out
    }

    /// Only digits. Some names are written with signs that stand for a number as well.
    private static func isNumber(_ word: String) -> Bool { word.unicodeScalars.allSatisfy { $0.properties.generalCategory == .decimalNumber } }
    private static func key(_ name: String) -> String { Page.line(name, .max).lowercased() }
    /// Some lines cut a long name off.
    private func key(_ name: String) -> String {
        let key = Self.key(name)
        return key.last == "\u{2026}" && given[key] == nil ? things.keys.filter { $0.hasPrefix(key.dropLast()) && $0 != key }.min() ?? key : key
    }
    private static func words(_ text: String) -> String {
        let count = text.split(whereSeparator: \.isWhitespace).count { $0.contains { $0.isLetter || $0.isNumber } }
        return "\(count) word\(count == 1 ? "" : "s")"
    }
    private static func label(_ kind: Control.Kind?) -> String {
        let name = kind.map { Page.kinds[$0] ?? $0.rawValue } ?? "text"
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    // MARK: what everybody has

    /// Names of several words that are the same on every Mac.
    private static let everywhere: Set<[String]> = {
        let taught = meanings.split(separator: "\n").flatMap { ($0.split(separator: ":").first ?? "").split(separator: " / ") }.map(String.init)
        let settings = ["iCloud Drive", "Control Center", "Privacy & Security", "Lock Screen", "Screen Time", "Touch ID & Password", "Users & Groups", "Internet Accounts", "Printers & Scanners", "Desktop & Dock", "Screen Saver",
                        "Login Items & Extensions", "Date & Time", "Language & Region", "Game Center", "Wallet & Apple Pay", "Recently Deleted", "All Mail", "Up Next", "Address and search bar"]
        let pages = ["Mark as Read", "Mark as Unread", "Mark All as Read", "New Page", "Next Page", "Previous Page", "Add Page", "Page Setup", "Page Up", "Page Down", "Page Break"]
        // What this app calls a piece of a text, and the places in one.
        let places: [String] = ["the words", "the line", "the sentence", "the paragraph", "the paragraph with", "instead of", "instead of what is selected", "at the cursor", "on a new line", "on a line above", "on a line below"]
            + ["at the start", "at the end", "on a new line at the end"].flatMap { (place: String) -> [String] in [place, place + " of", place + " of the line", place + " of the text"] }
        return Set((Page.usual.flatMap(\.1) + Page.always.map(\.0) + taught + settings + pages + places).map(Speech.plain).filter { $0.count > 1 })
    }()

    /// Apps that come with macOS.
    private static let apps: Set = ["Activity Monitor", "App Store", "Automator", "Books", "Calculator", "Calendar", "Chess", "Clock", "Console", "Contacts", "Control Center", "Dictionary", "Disk Utility", "FaceTime", "Find My", "Finder",
                                    "Font Book", "Freeform", "Games", "Home", "Image Capture", "Journal", "Keychain Access", "Mail", "Maps", "Messages", "Migration Assistant", "Music", "News", "Notes", "Passwords", "Phone", "Photo Booth",
                                    "Photos", "Podcasts", "Preview", "QuickTime Player", "Reminders", "Safari", "Screenshot", "Script Editor", "Shortcuts", "Siri", "Stickies", "Stocks", "System Information", "System Settings", "TV",
                                    "Terminal", "TextEdit", "Time Machine", "Tips", "Voice Memos", "Weather"]

    /// Words that stand on buttons and in menus everywhere. Nothing in here may be about anybody: no places, days, health, money or work, and nothing that people are
    /// called, like Mark and Page.
    private static let usual = Set("""
        a about accept access accessibility account accounts action actions activate activity actual add address adjust advanced after again agree airdrop alert alerts
        align all allow always an and annotate answer any app appearance apply apps archive arrange as ascending ask at attach attachment attachments audio auto
        automatic automatically autosum back background backward bar battery bcc before below bigger block bluetooth body bold bookmark bookmarks border bottom
        brightness bring browse browser bullet bulleted button buttons by calendar call camera cancel captions capture cart category cc cell cells center change changes
        chart chat chats check checkbox checklist checkout choose clear click clipboard close closed collapse color colors column columns comment comments complete
        completed compose compress confirm connect contact contacts contents continue control controls convert cookies copy count create crop cursor custom customize
        cut dark dashboard date decline decrease default delete descending description deselect desktop details dictation disable discard disconnect display displays do
        dock document documents don't done down download downloads draft drafts drive due duplicate duration edit editing editor effects eject email emails emoji empty
        enable end enhance enter entire event events everything exit expand export favorite favorites fi file files fill filter filters find finish first fit flag
        flagged flip focus folder folders font fonts footer for format formatting forward free freeze from front full gallery general get go grid group groups guest
        guests halves header headers heading help here hide highlight history home horizontal icloud icon icons image images import in inbox incognito increase indent
        info information insert inspector instead into invert invitees italic item items join junk justify keep keyboard kind label labels language large larger last
        later layout leave left less library light like line lines list lists load location lock log login logout look looking loop lower mail mailbox mailboxes make
        manage map margins markup match maximize me media menu merge message messages microphone minimize mode modified month more mouse move music mute my name names
        navigation network never new newest next no none not note notes nothing notification notifications now number numbered numbers of off ok okay old oldest on once
        one online only open options or order other others out outgoing output overview paragraph password passwords paste path pause phone photo photos picture
        pictures pin places play playback player playlist playlists plus post preferences preview previous print printers privacy private profile proofread properties
        purchases quality quarters quick quit quote read recent recently recents record recording redo refresh reject reload remind reminder reminders remove rename
        repeat replace reply report request reset resize restart restore results resume retry return reveal revert rewind rewrite right rotate row rows ruler run save
        saved scale scroll search section security see select selected selection send sent sentence settings shape shapes share shared sheet shortcut shortcuts show
        shuffle sidebar sign size skip slide slides slideshow slower small smaller snooze sort sound spacing spam speed spelling split start status stop store
        strikethrough style styles subject submit subscribe subtitles sum summarize sync tab table tables tabs tag tags take text the then this thread threads time
        timer title to today toggle toolbar tools top trackpad trash trim turn type underline undo unflag unlock unmute unpin unread up update updates upload url use
        user version video videos view volume wallpaper watch web week wi width window windows with without word words wrap write yes you your zoom
        """.split(whereSeparator: \.isWhitespace).flatMap { Speech.plain(String($0)) })
    private static let macs: Set = ["mac", "macbook", "macs", "imac", "mini", "air", "pro", "studio", "local"]
    /// With these it takes some calculating to know which digits they mean.
    private static let numbers: Set = ["thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "half", "quarter", "noon",
                                       "midnight", "percent", "first", "second", "third", "fourth", "fifth", "once", "twice"]
}
