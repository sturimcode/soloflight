/// A window or a tab that is open already, wherever it is.
public struct Open: Hashable, Sendable {
    public typealias List = (open: [Open], isPartial: Bool)
    public var app: String, title: String
    public init(app: String, title: String) { (self.app, self.title) = (app, title) }

    /// Whether this is what they are looking at. A browser puts its own name behind the title of the page.
    package func isInFront(on screen: Screen) -> Bool { app == screen.app && [screen.window, Trail.title(of: screen)].contains(title) }
}

/// A way to something that isn't in front. It takes one step of plain code, and behind it everything is found the usual way. Nothing in here knows a single
/// website or app by name.
public enum Door: Hashable, Sendable {
    case window(Open)
    /// Their own words, typed at the top of their own browser the way they would do it. The app itself can't go online.
    case web(String)
    /// Their own words, looked for among their files.
    case files(String)

    /// The title of the window, or their words.
    public var name: String {
        switch self {
        case .window(let open): open.title
        case .web(let words), .files(let words): words
        }
    }

    /// The most of them that one request may take. Whoever hasn't got there by then is told so.
    static let most = 2

    var isWeb: Bool { if case .web = self { true } else { false } }

    /// Whether something is called like what this has opened: the name of a site at the top of its own pages, or one part of the title of a window.
    package func hasOpened(_ name: String) -> Bool {
        let mine = Speech.plain(name)
        let parts = switch self {
        case .window(let open): [open.title[...]] + open.title.split(separator: /\s+[|\-\u{2013}\u{2014}\u{B7}\u{2022}]\s+|:\s+/)
        case .web(let words): [words[...]]
        case .files: [Substring]()
        }
        return !mine.isEmpty && parts.contains { Speech.plain(String($0)) == mine }
    }

    /// Whether it has only led to a list of what was found. The Finder always lists. In a browser it depends: when they have been there before it completes the
    /// address, and otherwise their words stand in the address of the page as what was looked up.
    package func onlyFound(on screen: Screen) -> Bool {
        switch self {
        case .window: return false
        case .files: return true
        case .web(let words): return Self.asked(in: screen.address).contains(Speech.plain(words))
        }
    }

    /// Everything that a page was asked for, going by its address.
    private static func asked(in address: String) -> [[String]] {
        guard let start = address.firstIndex(of: "?") else { return [] }
        return address[address.index(after: start)...].split { "&#".contains($0) }.compactMap { part in part.firstIndex(of: "=").map { Speech.plain(readable(part[part.index(after: $0)...])) } }
    }

    /// Whether a page is there to show what was found: it was asked for some words, and they stand in its title. The one for a single letter doesn't count.
    static func isSearch(_ screen: Screen) -> Bool {
        let title = Set(Speech.plain(screen.window))
        return asked(in: screen.address).contains { $0.contains { $0.count > 2 } && title.isSuperset(of: $0) }
    }

    /// "wine%20out+of" is "wine out of".
    private static func readable(_ text: Substring) -> String {
        var bytes: [UInt8] = [], rest = Array(text.utf8)[...]
        while let first = rest.first {
            if first == UInt8(ascii: "%"), rest.count > 2, let byte = UInt8(String(decoding: rest.dropFirst().prefix(2), as: UTF8.self), radix: 16) {
                bytes.append(byte)
                rest = rest.dropFirst(3)
            } else {
                bytes.append(first == UInt8(ascii: "+") ? UInt8(ascii: " ") : first)
                rest = rest.dropFirst()
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// What plain code can say about where something is, before the model is asked.
public struct Clues: Sendable, Equatable {
    /// Their words for things that show nowhere: not in the window, not in its menus and not in the name of an app.
    public private(set) var nowhere: [String] = []
    /// Those of them that are names. Nearly everybody who names something in the window uses a word that stands there.
    public private(set) var names: [String] = []
    /// What they want opened by a name that no app has: "Fernwork" in "open my Fernwork".
    public private(set) var unknown: String?
    /// The same when that is all of what they want opened, so that it may be a site. In "open the Fernwork letter" it is a letter. Many write everything in small
    /// letters, so here it can also be an ordinary word: "open amazon".
    public private(set) var site: String?
    /// Whether a link leads to another page than the one it is on, and not only to a part of this one or to something that a script does.
    package static func isPage(_ address: String, besides page: String) -> Bool {
        address.hasPrefix("http") && !page.isEmpty && address.prefix { $0 != "#" } != page.prefix { $0 != "#" }
    }

    /// Whether the address of a link is only there because a link has to have one: "#", or "javascript:void(0)".
    package static func isNowhere(_ address: String) -> Bool { address.hasSuffix("#") || address.prefix(11).lowercased() == "javascript:" }

    /// Whether a link leads to something inside another site than the page it is on. The front door of a site is no such place.
    package static func isInside(_ address: String, from page: String) -> Bool {
        func parts(_ address: String) -> (site: [Substring], path: Substring)? {
            guard let start = address.firstRange(of: "://") else { return nil }
            let rest = address[start.upperBound...], host = rest.prefix { !"/?#".contains($0) }
            return (host.split(separator: ".").suffix(2), rest.dropFirst(host.count).drop { $0 == "/" }.prefix { !"?#".contains($0) })
        }
        guard let there = parts(address), let here = parts(page), there.site.count == 2, there.site != here.site else { return false }
        return !there.path.isEmpty
    }

    /// What they want opened goes by this name, also when some of its words show here: "Hacker News" next to the "News" of somebody else.
    public private(set) var called: String?
    /// The names that show nowhere, each in one piece and as they said it: "Rowanfield School". And what their words begin with, when nothing is said about what to
    /// do with it: "sawdust corner. there's a thread about glue". It can be where all the rest of it is.
    public private(set) var named: [String] = []
    /// Those of them where they want it done: "Courtly" in "book the squash court on Courtly". In "post this on Courtly" the first thing to use is still here.
    public private(set) var hosts: Set<String> = []
    /// Two to four of their words in a row that all stand for something, the longest first: "household budget" in "where's the household budget". A file of theirs can
    /// be called that.
    public private(set) var runs: [String] = []
    /// What a file or a folder that they want opened may be called, longest first: "packing list" and "packing" in "open my packing list".
    public private(set) var opened: [String] = []
    /// All the things they talk about, and whether none of them shows here.
    public private(set) var things: [String] = []
    public private(set) var isElsewhere = false
    /// Whether one single thing here has all of that in its name.
    public private(set) var isOneHere = false
    /// The windows and tabs that have one of their words in the title, and the one they just left if they want to go back.
    public private(set) var open: [Open] = []
    /// All of what they talk about is in the title of one of those, and nothing here goes by all of it: "go back to the letter to Theo" next to a chat with Theo.
    public private(set) var isInTitle = false

    /// Every word that can be read in the window, in its menus and in the names of the apps.
    public struct Words: Sendable {
        private struct Some {
            var all: Set<String> = [], starts: [Substring: [String]] = [:]

            mutating func add(_ text: String) {
                for word in Speech.plain(text) where all.insert(word).inserted { starts[word.prefix(3), default: []].append(word) }
            }
            /// "Receipts" shows where it says "Receipt". A name has to be the same but for such an ending: a menu called "View" doesn't show "Viewtube".
            func show(_ word: String, isName: Bool) -> Bool {
                all.contains(word) || starts[word.prefix(3)]?.contains { isName ? abs($0.count - word.count) < 3 && ($0.hasPrefix(word) || word.hasPrefix($0)) : Names.areAlike($0, word) } ?? false
            }
            /// "Calandar" is nearly "Calendar".
            func nearlyShow(_ word: String) -> Bool {
                word.count > 4 && starts[word.prefix(3)]?.contains { Hearing.distance(Array($0), Array(word)) <= (min($0.count, word.count) > 7 ? 2 : 1) } ?? false
            }
        }
        /// What things are called, and what else can be read there. A letter that mentions Fernwork has nothing in it to open Fernwork with.
        private var names = Some(), rest = Some()
        /// What the window and its app are called.
        fileprivate var front = ""
        /// What single things are called.
        private var whole: Set<String> = []

        public init(_ screen: Screen, apps: [String]) {
            front = screen.app + " " + screen.window
            whole = Set((screen.controls + screen.behind + screen.commands).map(\.name) + [front, screen.dialog] + apps)
            for text in [screen.app, screen.window, screen.dialog] + apps { names.add(text) }
            for control in screen.controls {
                for text in [control.name, control.under] where !text.isEmpty { names.add(text) }
                for text in [control.value, control.near] where !text.isEmpty { rest.add(text) }
            }
            for control in screen.behind + screen.commands { names.add(control.name) }
            for menu in Set(screen.commands.map(\.under)) { names.add(menu) }
            rest.add(String((screen.text ?? "").prefix(100_000)))
        }

        /// The same with everything else that is written in the window. What they ask about often only stands in the text of a page.
        public func with(_ lines: [String]) -> Words {
            var all = self
            for line in lines { all.rest.add(line) }
            return all
        }

        func show(_ word: String, isName: Bool) -> Bool { names.show(word, isName: isName) || rest.show(word, isName: isName) }
        func call(_ word: String, isName: Bool) -> Bool { names.show(word, isName: isName) }
        func isNearlyName(_ word: String) -> Bool { names.nearlyShow(word) }
        /// Whether one of the things here has all of these words in its name.
        func callOne(_ words: Set<String>) -> Bool {
            words.allSatisfy { names.show($0, isName: false) } && whole.contains { name in
                let name = Speech.plain(name)
                return words.allSatisfy { word in name.contains { Names.areAlike($0, word) } }
            }
        }
    }

    /// `isWord` says whether a word is in the dictionary. What isn't is a name, however it is written.
    public init(_ said: String, among words: Words, apps: [String], open all: [Open] = [], previous: Open? = nil, isWord: (String) -> Bool = { _ in true }) {
        let heard = Self.request(said)
        let things = heard.map(Self.thing)
        let meant = Self.wanted(heard, isWord)
        // In "open calc", the one word is the beginning of what an app is called. Some only type "calc".
        let only = heard.count == 1 ? things[0] : meant.flatMap { $0.isSite && $0.all.count == 1 ? $0.all[0] : nil }
        let short = only.flatMap { word in
            let plain = Speech.plain(word)
            return plain.count == 1 && apps.contains { Names.begins($0, with: plain[0]) } ? word : nil
        }
        // What no dictionary knows can also be a slip of the finger, or what everybody calls one of their apps: "iMessage".
        func isHere(_ thing: String) -> Bool {
            let isCapital = thing.first?.isUppercase ?? false
            return thing == short || Speech.plain(thing).allSatisfy { words.call($0, isName: isCapital || !isWord($0)) || !isWord($0) && (words.isNearlyName($0) || Names.nicknames[$0].map { words.call($0, isName: true) } ?? false) }
        }
        // "Face Time" is FaceTime.
        let halves = zip(heard.indices, heard.indices.dropFirst()).filter { i, j in words.call((Speech.plain(heard[i]) + Speech.plain(heard[j])).joined(), isName: true) }.flatMap { [$0, $1] }
        var places: [Int] = []
        for (i, thing) in things.enumerated() where !halves.contains(i) {
            guard let thing, !Speech.plain(thing).allSatisfy({ words.show($0, isName: thing.first!.isUppercase || !isWord($0)) }), !isHere(thing), !nowhere.contains(thing) else { continue }
            nowhere.append(thing)
            // The first word of a sentence has a capital letter in any case, and "TV" and "PDF" are words like all others, unless that is what they want opened.
            let isShort = thing.count > 1 && thing.allSatisfy { $0.isUppercase || $0.isNumber }, isCapital = thing.first!.isUppercase && i > 0 && !".!?".contains(heard[i - 1].last!)
            if isShort ? meant?.name.contains(thing) ?? false : isCapital || thing.count > 3 && !isWord(thing) { names.append(thing); places.append(i) }
        }
        let pieces = Self.pieces(heard, around: places)
        named = pieces.map(\.name)
        for (name, start) in pieces {
            // "On my Courtly" is where as well. "On the Henderson contract" may be anything.
            let before = start > 1 && ["my", "our"].contains(heard[start - 1].lowercased()) ? start - 2 : start - 1
            guard before >= 0, ["on", "at", "via"].contains(heard[before].lowercased()), !heard[..<start].contains(where: { Self.pointers.contains(Speech.plain($0).first ?? "") }) else { continue }
            hosts.insert(name)
        }
        // "Search Viewtube for shanties". Whether a link or an old page is called that as well makes no difference.
        if let searched = Self.searched(heard, things), !Self.areAll(searched, in: words.front), !apps.contains(where: { Speech.plain($0) == Speech.plain(searched) }) {
            hosts.insert(searched)
            if !named.contains(searched) { named.append(searched) }
        }
        if let topic = Self.topic(of: heard, things), topic.allSatisfy({ nowhere.contains($0) }), case let name = topic.joined(separator: " "), !named.contains(where: { Arrival.isIn(name, $0) }) { named.append(name) }
        self.things = things.compactMap(\.self)
        for length in (2...4).reversed() where things.count >= length {
            for i in 0...(things.count - length) {
                let part = things[i..<(i + length)]
                if part.allSatisfy({ $0 != nil }), !heard[i..<(i + length - 1)].contains(where: { ".,;:!?".contains($0.last!) }) { runs.append(part.compactMap(\.self).joined(separator: " ")) }
            }
        }
        isElsewhere = !nowhere.isEmpty && self.things.allSatisfy(nowhere.contains)
        let wish = meant.flatMap { words.call($0.all.flatMap(Speech.plain).joined(), isName: true) ? nil : $0 }
        if let wish, !wish.all.allSatisfy(isHere) {
            for name in [wish.all + (wish.kind.map { [$0] } ?? []), wish.all, wish.name].map({ $0.joined(separator: " ") }) where !name.isEmpty && !opened.contains(name) { opened.append(name) }
            if wish.isSite { site = wish.all.joined(separator: " ") }
        }
        if let wish, wish.isSite, !wish.name.isEmpty, short == nil { called = wish.all.joined(separator: " ") }
        if let wish, !wish.name.allSatisfy(isHere) {
            unknown = wish.name.joined(separator: " ")
            for part in wish.name where !names.contains(part) && !isHere(part) { names.append(part) }
        }
        let wanted = Set(things.compactMap(\.self).flatMap(Speech.plain))
        isOneHere = !wanted.isEmpty && words.callOne(wanted)
        // The one with the most of their words comes first.
        let hits = all.map { one in
            let title = Speech.plain(one.title)
            return (one, wanted.count { word in title.contains { Names.areAlike($0, word) } })
        }
        // With only some of the words and none of the names, it is something else: the opening hours of another place.
        let called = Set(names.flatMap(Speech.plain))
        func isMeant(_ one: Open, _ count: Int) -> Bool { count * 2 >= wanted.count || called.isEmpty || !called.isDisjoint(with: Speech.plain(one.title)) }
        for (one, count) in hits.sorted(by: { $0.1 > $1.1 }) where (count > 0 && isMeant(one, count) || one == previous) && !open.contains(one) && open.count < 3 {
            open.append(one)
            if count > 0 && count == wanted.count { isInTitle = !isOneHere }
        }
    }

    /// The names around these words. What stands next to one with a capital letter belongs to it, also when that word shows here: the "School" of "Rowanfield School".
    private static func pieces(_ heard: [String], around places: [Int]) -> [(name: String, start: Int)] {
        func belongs(_ i: Int) -> Bool { heard.indices.contains(i) && (places.contains(i) || heard[i].first { $0.isLetter || $0.isNumber }?.isUppercase ?? false && i > 0 && !".!?".contains(heard[i - 1].last!) && thing(heard[i]) != nil) }
        func isEnd(_ i: Int) -> Bool { ".,;:!?".contains(heard[i].last!) }
        var out: [(name: String, start: Int)] = []
        for i in places {
            var (first, last) = (i, i)
            while belongs(first - 1), !isEnd(first - 1) { first -= 1 }
            while !isEnd(last), belongs(last + 1) { last += 1 }
            let name = heard[first...last].map { thing($0) ?? $0 }.joined(separator: " ")
            if !out.contains(where: { $0.name == name }) { out.append((name, first)) }
        }
        return out
    }
    /// Where they want something looked for: "Viewtube" in "search Viewtube for shanties".
    private static func searched(_ heard: [String], _ things: [String?]) -> String? {
        let words = heard.map { Speech.plain($0).first ?? "" }
        guard let from = words.firstIndex(of: "search"), let to = words[from...].firstIndex(of: "for") else { return nil }
        let place = things[(from + 1)..<to].drop { $0 == nil }
        return (1...3).contains(place.count) && place.allSatisfy { $0 != nil } && !words[from..<to].contains(where: pointers.contains) ? place.compactMap(\.self).joined(separator: " ") : nil
    }

    /// Whether they want to be on the site with this name, and not only see what the web says about it: "open Hacker News", "it's on Viewtube", "Viewtube, play the
    /// second one".
    package static func isPlace(_ name: String, in said: String) -> Bool {
        let heard = request(said)
        let words = heard.map { Speech.plain($0).first ?? "" }
        return Speech.places(of: name, in: heard).contains { place in
            let isName = heard[place].allSatisfy { thing($0) == nil || $0.first { $0.isLetter || $0.isNumber }?.isLowercase != true }
            let before = place.lowerBound > 0 ? words[place.lowerBound - 1] : "", verb = words[..<place.lowerBound].last { !between.contains($0) } ?? ""
            if openers.contains(verb), isName || !shows.contains(verb) && verb != "check" {
                // The whole object must be a possible site. A search for the name of a file or tab can find a page about it.
                guard let object = wanted([verb] + heard[place.lowerBound...], { _ in false }) else { return false }
                return object.isSite && areAll(object.all.joined(separator: " "), in: name)
            }
            if isName && ["on", "at", "via"].contains(before) { return true }
            if verb == "search", place.upperBound < words.count, words[place.upperBound] == "for" { return true }
            return place.lowerBound == 0 && place.upperBound < words.count && ",.;:!?".contains(heard[place.upperBound - 1].last!) && Self.isName(name)
        }
    }

    /// What stands for something that they are looking at, or have just talked about.
    private static let pointers: Set = ["this", "these", "that", "those", "it", "them", "here", "him", "her"]

    /// The one to four words before the first sign, when each of them stands for something and none of them says what to do.
    private static func topic(of heard: [String], _ things: [String?]) -> [String]? {
        guard let end = heard.firstIndex(where: { ".,;:!?-\u{2013}\u{2014}".contains($0.last!) }), end < heard.count - 1 else { return nil }
        let words = heard[...end].last!.contains { $0.isLetter || $0.isNumber } ? things[...end] : things[..<end]
        return (1...4).contains(words.count) && words.allSatisfy({ $0 != nil }) ? words.compactMap(\.self) : nil
    }

    /// Whether a file could be called that. "Jpg of the heat pump" isn't what it is called, and "jpg" alone is what half of them are.
    package static func isName(_ words: String) -> Bool {
        let all = words.split(whereSeparator: \.isWhitespace).map { thing(String($0)) }
        return !all.isEmpty && all.allSatisfy { $0 != nil } && !all.allSatisfy { endings.contains($0!.lowercased()) }
    }
    private static let endings: Set = ["jpg", "jpeg", "png", "gif", "heic", "pdf", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx", "txt", "rtf", "zip", "mp3", "mp4", "mov", "photo", "photos", "picture", "pictures", "image",
                                       "images", "video", "videos", "song", "songs", "documents", "files", "folders"]

    /// Whether everything they said that stands for something is in this name: "find my horoscope" for "horoscope".
    package static func areAll(_ said: String, in name: String) -> Bool { !things(in: said).isEmpty && hasNothingBesides(name, in: said) }
    /// Whether nothing in these words stands for anything else than what is in the others. "When does it close" gives nothing away.
    static func hasNothingBesides(_ others: String, in words: String) -> Bool {
        let others = Speech.plain(others)
        return things(in: words).allSatisfy { word in others.contains { Names.areAlike($0, word) } }
    }
    static func things(in said: String) -> [String] { said.split(whereSeparator: \.isWhitespace).compactMap { thing(String($0)) }.flatMap(Speech.plain) }

    /// Whether what they still want to see is what the window in front of them is called: "show me the sport news" on "Sport - Scores, fixtures, news". Anything to be
    /// done there says so: "print the news". A home page can have all of its sections in its title, and isn't called like any of them: "Home | News, Sport, Weather, Travel".
    static func isShown(_ rest: String, in title: String) -> Bool {
        let heard = request(rest), looks: Set = ["find", "look", "read", "view", "have", "i", "want", "id", "like", "need", "at"]
        let isKind = heard.map { kinds.contains(Speech.plain($0).first ?? "") }, words = zip(heard, isKind).filter { !$1 }.map(\.0)
        return words.filter { thing($0) == nil }.compactMap { Speech.plain($0).first }.allSatisfy { openers.contains($0) || between.contains($0) || looks.contains($0) || Speech.filler.contains($0) || Speech.joins.contains($0) }
            && areAll(words.joined(separator: " "), in: title) && parts(of: title).contains { part in
                let all = part.split(whereSeparator: \.isWhitespace).compactMap { thing(String($0)) }, known = all.filter { word in words.contains { thing($0) != nil && areAny($0, in: word) } }
                return !known.isEmpty && known.count * 2 >= all.count
            }
    }

    /// The name of the page, that of the site, and whatever else the title of a page is made of.
    static func parts(of title: String) -> [String] { title.replacing(" - ", with: "|").split { "|\u{2022}\u{B7}\u{2013}\u{2014}:/".contains($0) }.map(String.init) }

    /// Whether one of the things they said is in this name.
    package static func areAny(_ said: String, in name: String) -> Bool {
        let name = Speech.plain(name)
        return said.split(whereSeparator: \.isWhitespace).compactMap { thing(String($0)) }.flatMap(Speech.plain).contains { word in name.contains { Names.areAlike($0, word) } }
    }

    /// Whether it goes by something they said that none of the steps has used yet.
    package static func isUnused(_ name: String, in said: String, after steps: [String]) -> Bool {
        let name = Speech.plain(name), used = steps.flatMap(Speech.plain)
        return things(in: said).contains { word in name.contains { Names.areAlike($0, word) } && !used.contains { Names.areAlike($0, word) } }
    }

    /// The word without the signs around it, when it stands for something: not "open", "the" or "page".
    private static func thing(_ word: String) -> String? {
        let bare = word.drop { !$0.isLetter && !$0.isNumber }.trimmingSuffix { !$0.isLetter && !$0.isNumber }
        // "Fernwork's" is about Fernwork.
        let name = String(bare).replacing(/['\u{2019}]s$/, with: "")
        guard let first = Speech.plain(name).first, !name.isEmpty else { return nil }
        let isEmpty = Names.common.contains(first) || Speech.orders.contains(first) || Speech.empty.contains(first) || Speech.filler.contains(first) || Speech.isHum(first) || vague.contains(first)
        return isEmpty ? nil : name
    }

    /// What kind of thing it is and what to do with it says nothing about which one.
    private static let vague: Set = ["one", "ones", "folder", "file", "document", "button", "link", "tab", "window", "page", "app", "site", "website", "thing", "things", "something", "anything", "mac", "macbook", "im", "ill", "id", "ive",
                                     "how", "many", "much", "yet", "back", "out", "look", "log", "get", "pull", "mean", "whole", "need", "looking", "trying", "sorry", "meant", "actually", "wait"]

    /// What follows "open my", "go to the" and "log in to". A name ends where the words that say what it is begin, and then it is no site: "the Fernwork letter".
    private struct Wish {
        /// All of it, the name in it, and what kind of thing it is.
        var all: [String] = [], name: [String] = [], kind: String?
        var isSite = true
    }
    private static func wanted(_ heard: [String], _ isWord: (String) -> Bool) -> Wish? {
        for i in heard.indices where openers.contains(Speech.plain(heard[i]).first ?? "") {
            var wish = Wish()
            for word in heard[(i + 1)...].drop(while: { between.contains(Speech.plain($0).first ?? "") }) {
                let bare = word.drop { !$0.isLetter && !$0.isNumber }.trimmingSuffix { !$0.isLetter && !$0.isNumber }, plain = Speech.plain(word).first ?? "", isCapital = bare.first?.isUppercase ?? false
                if !isCapital, kinds.contains(plain) || links.contains(plain) {
                    (wish.isSite, wish.kind) = (false, kinds.contains(plain) ? plain : nil)
                    break
                }
                // In a name every word counts, also the first one of "New York Times".
                guard let thing = thing(word) ?? (isCapital && !["i", "im", "ill", "id", "ive"].contains(plain) ? String(bare) : nil) else { break }
                if wish.name.count == wish.all.count, isCapital || !isWord(thing) { wish.name.append(thing) }
                wish.all.append(thing)
                if ",.;:!?".contains(word.last!) { break }
            }
            guard !wish.all.isEmpty, !wish.name.isEmpty || !shows.contains(Speech.plain(heard[i]).first ?? "") else { continue }
            wish.isSite = wish.isSite && (wish.name.isEmpty || wish.name.count == wish.all.count)
            return wish
        }
        return nil
    }
    /// For matching names, "pull the ledger forward" has just the words of "open the ledger".
    private static func request(_ said: String) -> [String] {
        let heard = said.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = heard.map { Speech.plain($0).first ?? "" }
        guard let way = Speech.opening(in: words) else { return heard }
        return Array(heard[..<way.verb]) + ["open"] + heard[way.name.indices]
    }
    private static let openers: Set = ["open", "log", "sign", "check", "show", "see"]
    /// These are said about anything that can be seen. They only count in front of a name.
    private static let shows: Set = ["show", "see"]
    private static let between: Set = ["to", "me", "up", "on", "in", "into", "my", "the", "a", "an", "over", "back", "our", "out", "please", "website", "site", "page", "of", "for"]
    /// "The Fernwork folder", "the bold part" and "the chat with Theo" are no sites.
    private static let kinds: Set = ["folder", "file", "document", "button", "tab", "window", "menu", "list", "part", "section", "chapter", "paragraph", "heading", "line", "column", "row", "cell", "sheet", "slide"]
    private static let links: Set = ["top", "bottom", "end", "beginning", "middle", "next", "previous", "last", "first", "other", "with", "about", "from", "of", "by", "that", "which", "where", "who", "called"]
}
