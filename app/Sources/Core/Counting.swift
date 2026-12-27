/// "Open the third one": plain code counts, and the model reads which one that is.
extension Speech {
    /// A place in a list: "third", counted from 0, or from the end when it is negative, and what they call the things in it.
    struct Rank: Equatable, Sendable {
        var words: String, index: Int, thing = "one"
        /// "The last one" is where the list ends, and "the bottom one" only where the window does.
        var isFromTheEnd: Bool { index < 0 && !words.hasSuffix("bottom") }
    }

    private static let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
    private static let pointers: Set = ["the", "very", "this", "that", "my", "your", "his", "her", "their", "our"]
    /// What whole lists are made of. "The third email" is the third row, and "the third folder" isn't when there are files in between.
    static let listed: Set = ["one", "row", "item", "entry", "result", "hit", "email", "mail", "message", "note", "reminder", "task", "event", "song", "track", "contact", "chat", "conversation"]
    /// "The top link" is a place in a list too, and "the top menu" isn't.
    private static let others: Set = ["file", "folder", "document", "video", "photo", "picture", "image", "story", "article", "headline", "link", "playlist", "album", "post", "comment", "product", "option", "tab", "button"]
    /// The last one of these stands at the end. "The last email" is the newest for most people, wherever it stands.
    private static let undated: Set = ["one", "row", "item", "entry", "result", "hit", "song", "track", "reminder", "task", "contact", "folder", "playlist", "album", "product", "option", "choice", "answer", "tab", "link", "button"]
    /// What comes after these is to be written or looked up: "write the second one is better".
    private static let dictating: Set = ["type", "write", "say", "enter", "search", "text", "tell", "google", "ask"]
    /// After "the first" these mean something else than a thing in a list.
    private static let unlisted: Set = ["of", "time", "times", "thing", "things", "name", "names", "bit", "part", "half", "step", "place", "way", "second", "minute", "hour", "day", "morning", "night", "week", "weekend",
                                        "month", "year", "page", "pages", "line", "lines", "paragraph", "sentence", "word", "words", "letter", "letters", "digit", "number", "column", "chapter", "few", "couple", "class", "floor"]
    /// These begin what comes after a thing: "put the third in the trash". With any other word the thing isn't over yet: "the first swim club invoice".
    private static let goingOn: Set = ["and", "then", "or", "but", "please", "in", "on", "to", "into", "onto", "for", "from", "now", "too", "as", "again", "instead", "up", "down", "off", "out", "away", "here", "there", "is", "has"]
    private static let placing: Set = ["put", "place", "move", "add", "insert", "drop", "stick", "keep", "leave", "pin", "want", "have", "make"]
    /// "Move it to the third" is about a day. After these, a place in a list has to say what it is a place of: "to the third one".
    private static let dating: Set = ["to", "on", "until", "till", "by", "since", "from", "for", "before", "after"]
    /// "The first one from Dale" is the first of those from Dale. Only the model can tell which ones that are.
    private static let limits: Set = ["of", "about", "with", "without", "by", "called", "named", "that", "thats", "which", "who", "whose", "where", "when", "i", "ive", "you", "he", "she", "we", "they", "it", "before", "after"]

    /// Every place in a list that these words name.
    static func ranks(in said: String) -> [Rank] { placed(in: said).map(\.rank) }

    /// The same, each with the parts of the sentence before it: "open trips" for the third one in "open trips and then the third one".
    fileprivate static func placed(in said: String) -> [(rank: Rank, before: [String])] {
        let sentence = Sentence(said.split(separator: " ").map(String.init)), all = sentence.plains
        return all.indices.compactMap { start in
            rank(at: start, in: sentence).map { ($0, Array(all[..<(all[..<start].lastIndex { ["and", "then"].contains($0) } ?? 0)])) }
        }
    }

    /// The same in words, for looking at the rule by itself.
    public static func places(in said: String) -> [String] { ranks(in: said).map { "the \($0.words) \($0.thing) (\($0.index))" } }

    /// What stands before "at the bottom", when that says where in a list it is: "the one at the very bottom", "the song right at the top".
    private static func thing(at end: Int, in all: [String]) -> String? {
        guard ["bottom", "top", "end"].contains(all[end]) else { return nil }
        let before = Array(all[..<end].reversed().drop { $0 == "very" })
        // "Put the photo at the top" says where it goes, and not which one.
        guard before.starts(with: ["the", "at"]), !before.contains(where: placing.contains) else { return nil }
        let rest = Array(before.dropFirst(2).drop { ["right", "all", "way", "down", "up"].contains($0) })
        guard rest.count > 1, pointers.contains(rest[1]), listed.contains(rest[0]) || others.contains(rest[0]) else { return nil }
        return rest[0]
    }

    private static func rank(at start: Int, in sentence: Sentence) -> Rank? {
        let all = sentence.plains
        // "Search for shoes and open the second one": there it is over with the next verb.
        let clause = all[..<start].indices.last { ["and", "then"].contains(all[$0]) && $0 + 1 < start && orders.contains(all[$0 + 1]) } ?? 0
        guard !all[clause..<start].contains(where: dictating.contains) else { return nil }
        var next = start + 1  // The word after everything that has been read.
        func isOver() -> Bool { next >= all.count || sentence.mark(after: next - 1) != nil }
        func goesOn(_ words: String...) -> Bool { !isOver() && all[next...].starts(with: words) }
        func number(_ word: String) -> Int? { Int(Names.numbers[word] ?? word) }

        var rank: Rank, isPointed = start > 0 && pointers.contains(all[start - 1])
        if let order = order(at: start, in: all) {
            rank = Rank(words: all[start..<(start + order.count)].joined(separator: " "), index: order.index)
            next += order.count - 1
        } else if all[start] == "number", !isOver(), let index = number(all[next]), index > 0 {
            (rank, isPointed) = (Rank(words: "number \(index)", index: index - 1), true)
            next += 1
        } else if next == all.count - 1, !isOver(), Control.Kind(rawValue: all[start]) != nil, let index = number(all[next]), index > 0 {
            return Rank(words: "number \(index)", index: index - 1, thing: all[start])
        } else if let thing = thing(at: start, in: all) {
            // "The one at the very bottom" is the bottom one, unless it is the bottom of something else than a list.
            guard !goesOn("of") || [["the", "list"], ["the", "screen"], ["the", "window"], ["it"]].contains(where: { all[(next + 1)...].starts(with: $0) }) else { return nil }
            return Rank(words: all[start] == "end" ? "last" : all[start], index: all[start] == "top" ? 0 : -1, thing: thing)
        } else if ["bottom", "top"].contains(all[start]) {
            guard all[..<start].last(where: { $0 != "to" }).flatMap(ordinal) == nil else { return nil }
            rank = Rank(words: all[start], index: all[start] == "top" ? 0 : -1)
        } else { return nil }

        let isNamed = !isOver() && !goingOn.contains(all[next])
        if isNamed {
            rank.thing = all[next] == "ones" ? "one" : all[next]  // "That last one's an ad."
            next += 1
            guard rank.thing == "one" || !unlisted.contains(rank.thing) && number(rank.thing) == nil && (isOver() || goingOn.contains(all[next])) else { return nil }
        }
        guard isPointed || isNamed && rank.thing == "one" else { return nil }
        // "The 3rd" is a day too, unless it says what of. "Click on the third" isn't.
        let isClicked = start > 2 && all[start - 2] == "on" && ["click", "tap", "press"].contains(all[start - 3])
        if !isNamed, ordinal(all[start]) != nil, all[start].first?.isNumber == true || start > 1 && dating.contains(all[start - 2]) && !isClicked { return nil }
        if ["top", "bottom"].contains(all[start]) { guard isNamed, listed.contains(rank.thing) || others.contains(rank.thing) else { return nil } }
        if rank.words.hasSuffix("last"), !undated.contains(rank.thing) { return nil }
        guard !isOver() else { return rank }
        for end in ["bottom", "end"] where goesOn("from", "the", end) { return Rank(words: rank.words + " from the " + end, index: -rank.index - 1, thing: rank.thing) }
        if goesOn("from") { return [["the", "top"], ["the", "list"], ["the", "left"], ["here"]].contains { all[(next + 1)...].starts(with: $0) } ? rank : nil }
        return limits.contains(all[next]) ? nil : rank
    }

    /// "The last one", "the third from the end".
    static func countsFromTheEnd(_ said: String) -> Bool { ranks(in: said).contains(where: \.isFromTheEnd) }

    /// The place that begins with this word, and how many words say it: "second", "last" or "second to last". A negative one is counted from the end.
    static func order(at start: Int, in all: [String]) -> (index: Int, count: Int)? {
        guard let index = ordinal(all[start]) else {
            // "Second to last" is one place, and not two.
            return all[start] == "last" && all[..<start].last { $0 != "to" }.flatMap(ordinal) == nil ? (-1, 1) : nil
        }
        return [["to", "last"], ["last"]].first { all[(start + 1)...].starts(with: $0) }.map { (-index - 1, 1 + $0.count) } ?? (index, 1)
    }

    static func ordinal(_ word: String) -> Int? {
        ordinals.firstIndex(of: word) ?? (["st", "nd", "rd", "th"].contains(word.suffix(2)) ? Int(word.dropLast(2)).flatMap { $0 > 0 ? $0 - 1 : nil } : nil)
    }
}

/// Something they count to, and which row or tab that is.
public struct Counted: Hashable, Sendable {
    public var words: String, name: String
    /// Nil when it has been dealt with and isn't there any more.
    public var control: Int?
    /// It is a line or a sentence of the text, and whether it still is.
    public var isText = false, isStillThere = true

    /// The third one is still the same one when its name says 44% and no longer 43%.
    public static func == (a: Counted, b: Counted) -> Bool { a.words == b.words && a.control == b.control && (a.control != nil || a.name == b.name) && a.isStillThere == b.isStillThere }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(words)
        hasher.combine(control)
    }
}

extension Page {
    /// Everything they count to. `done` is what has been done for this request: how the window looked before each step, and the names of what it dealt with.
    ///
    /// Once a step has dealt with the third one, that one is it, whatever list comes next. Until then it is the third one of the list they see now,
    /// as in "open my trips and then the third one".
    ///
    /// People name things in the order they want them. So in "open the first playlist and play the first song", no step is about the song before there was one
    /// for the playlist, and none is about both.
    public static func counted(in said: String, on screen: Screen, after done: [(screen: Screen, used: [String])] = []) -> [Counted] {
        var open = done[...]
        return Speech.placed(in: said).compactMap { rank, before in
            /// Whoever says "open Trips and then the third one" didn't count to Trips, even if it was the third one.
            func isCalled(_ name: String) -> Bool { let words = Speech.plain(name); return !words.isEmpty && Safety.contains(before, words) }
            let words = rank.words.hasPrefix("number") ? rank.words : "the \(rank.words) \(rank.thing)"
            for i in open.indices {
                guard let one = place(of: rank, on: done[i].screen, from: done[0].screen, used: done[..<i].flatMap(\.used)), done[i].used.contains(one.name), !isCalled(one.name) else { continue }
                open = done[(i + 1)...]
                return Counted(words: words, name: one.name, control: screen.controls.contains { $0.id == one.id } ? one.id : nil)
            }
            for i in open.indices {
                guard let one = done[i].screen.controls.first(where: { $0.name == done[i].used.first }), isMeant(one, by: rank, in: said) else { continue }
                open = done[(i + 1)...]
                return Counted(words: words, name: one.name, control: screen.controls.contains { $0.id == one.id } ? one.id : nil)
            }
            open = []
            return place(of: rank, on: screen, from: done.first?.screen ?? screen, used: done.flatMap(\.used)).map { Counted(words: words, name: $0.name, control: $0.id) }
        } + lines(in: said, on: screen, before: done.first?.screen ?? screen)
    }

    /// Whether this must be the one they count to, though it isn't clear how. A list isn't always one that can be told from everything else on a page. But when
    /// that is all they want, there is no other reason to open an entry of one. Without this the next page has a first one again, and so on.
    static func isMeant(_ control: Control, by rank: Speech.Rank, in said: String) -> Bool { !Speech.couldHoldMore(said) && isUnnamed(control, in: said) }

    /// Whether it stands in some list, and nothing they say is about it.
    package static func isUnnamed(_ control: Control, in said: String) -> Bool {
        [.row, .link, .option, .tab].contains(control.kind) && Names.rest(of: said, besides: control.name) == Names.rest(of: said, besides: "")
    }

    /// The one they count to, when there is only one. "The one below the third one" is another one.
    package static func only(_ counted: [Counted], in said: String) -> Int? {
        let words = Set(Speech.plain(said))
        return Speech.ranks(in: said).count == 1 && counted.count == 1 && words.isDisjoint(with: ["under", "below", "above", "over", "after", "before", "following", "previous", "beside", "between", "near"]) ? counted[0].control : nil
    }

    /// The second line stays the one that was second when they spoke, also after the first one is gone.
    private static func lines(in said: String, on screen: Screen, before: Screen) -> [Counted] {
        guard let now = screen.writing, let old = before.writing else { return [] }
        return Speech.lines(in: said, of: old, at: before.cursor?.lowerBound).map { Counted(words: $0.words, name: $0.name, isText: true, isStillThere: Passage.find($0.name, in: now) != nil) }
    }

    /// `start` is the window as it was when the request began, and `used` are the rows that have been dealt with since: after "delete the first one",
    /// the second one still is the one that was second then.
    private static func place(of rank: Speech.Rank, on screen: Screen, from start: Screen, used: [String]) -> Control? {
        /// Takes each of these out once, because several rows can have the same name.
        func without(_ names: [String], _ others: [String]) -> [String] {
            others.reduce(into: names) { names, other in if let i = names.firstIndex(of: other) { names.remove(at: i) } }
        }
        let now = list(of: rank.thing, on: screen), before = list(of: rank.thing, on: start), gone = without(before.map(\.name), now.map(\.name))
        let all = !gone.isEmpty && without(gone, used).isEmpty ? before : now, index = rank.index < 0 ? all.count + rank.index : rank.index
        guard all.indices.contains(index), let control = now.first(where: { $0.isSame(as: all[index]) }) ?? now.first(where: { $0.name == all[index].name }) else { return nil }
        // The last one of a list that goes on out of sight isn't the last one that can be seen. The same goes for the second to last one.
        if rank.isFromTheEnd, let end = all.last, screen.controls.contains(where: { !$0.isSeen && $0.kind == end.kind && $0.part == end.part && $0.list == end.list && $0.box.y >= end.box.y }) { return nil }
        return control
    }

    /// What they say, and right before it what they count to, what they talk about in a text that is too long to be on the page, commands they may mean that
    /// weren't in the menus before, and menus that there was no room for.
    public func words(_ said: String, _ counted: [Counted] = [], menus: [String] = [], on screen: Screen) -> String {
        let further = screen.isShell ? [] : screen.writing.map { Passage.further(in: $0, cursor: screen.placedCursor, said: said) } ?? [], news = news(for: said, on: screen)
        let more = further.isEmpty ? "" : "\nIt also says: " + further.map { Page.line(String(screen.writing![$0]), 200) }.joined(separator: " / ")
        return menus.map { "\n" + menu($0, on: screen) }.joined() + (news.isEmpty ? "" : "\nNew in the menus: " + news.joined(separator: " | ")) + more + counted.map { one in
            if one.isText { return "\nIn the text, \(one.words) \(one.isStillThere ? "is" : "was") \"\(Self.line(one.name, 50))\"." }
            let name = one.control.flatMap { names[$0] }
            return "\nIn the list, \(one.words) \(name == nil ? "was" : "is") \"\(name ?? Self.line(one.name, Self.longest))\"."
        }.joined() + Self.words(said)
    }

    /// What people call the entries of a page. "The second picture" isn't the title of anything.
    private static let titled = Speech.listed.union(["link", "story", "article", "headline", "video", "post", "product"])
    private static let paid: Set = ["ad", "ads", "advertisement", "sponsored", "promoted"]

    /// The titles of the entries on a web page, such as results, stories or videos. They take up a good part of all links there, and on other pages nothing does.
    /// Whoever has scrolled counts from what they see.
    private static func titles(on screen: Screen, of thing: String) -> [Control] {
        let links = screen.controls.filter { $0.kind == .link && $0.part == .content && $0.isWeb && $0.box.width > 8 }
        func size(_ links: [Control]) -> Double { links.reduce(0) { $0 + $1.box.width } }
        // In a list without headings the titles stand right below each other. What starts somewhere else is about them, like who wrote it.
        let groups = Dictionary(grouping: links.filter { $0.list != 0 }) { [Double($0.list)] + ($0.list < 0 ? [] : [$0.box.x.rounded()]) }.values.filter { $0.count > 1 }.sorted { size($0) > size($1) }
        // Around the results of a search there are many other links: a preview of everything, other searches, pictures.
        guard let best = groups.first, size(best) > (best[0].list < 0 && Door.isSearch(screen) ? 0.1 : 0.25) * size(links), groups.count < 2 || size(best) > 1.3 * size(groups[1]) else { return [] }
        let entries = best.filter { !isPaid($0) }
        if thing == "video", entries.count(where: { isAbout(time: $0.name + " " + $0.near) }) * 2 < entries.count { return [] }
        // Many results only begin below everything else that a page shows first.
        return Array(entries[(entries.firstIndex(where: \.isSeen) ?? 0)...])
    }

    private static func isPaid(_ title: Control) -> Bool {
        let words = Speech.plain(title.under.replacing(title.name, with: ""))
        return !paid.isDisjoint(with: words) || title.near.split(separator: ", ").contains { paid.contains($0.lowercased()) }
    }

    /// The first thing that a search has found under this name. The ads above it don't count. A page of results has many other links on it, so they needn't be the
    /// longest list there: everything with a headline in it was found.
    static func found(_ name: String, on screen: Screen) -> Control? {
        let headlines = screen.controls.filter { $0.kind == .link && $0.part == .content && $0.isWeb && $0.list < 0 && $0.box.width > 8 && !isPaid($0) }
        // This link is followed without another decision, and a guide to a site isn't the site. A result can repeat the name before its address, and many shops have
        // a whole sentence for a title. Then the address says whose page it is.
        let site = Speech.plain(name)
        guard !site.isEmpty else { return nil }
        return (headlines + titles(on: screen, of: "result")).first { link in
            let words = link.name.split(whereSeparator: \.isWhitespace), label = words.prefix { !$0.contains("://") }.joined(separator: " ")
            let title = Speech.plain(Clues.parts(of: label).first ?? "")
            let host = words.first { $0.contains("://") }.flatMap { Safety.site(of: String($0)) }?.split(separator: ".").first
            return title == site || title == site + site || host.map(String.init) == site.joined()
        }
    }

    /// Whether a link on this page only has the name of a site on it, and leads to what somebody else has there. What a search has found, or what the page is a list of,
    /// is meant to be opened.
    public static func isOnlyNamed(_ link: Control, on screen: Screen) -> Bool { link.isAbroad && !titles(on: screen, of: "result").contains { $0.id == link.id } }

    /// "4 minutes, 39 seconds", "12:45".
    private static func isAbout(time text: String) -> Bool { text.contains(/\d+:\d\d|\d+ (minutes?|seconds?|hours?)\b/) || Speech.plain(text).contains("video") }

    static func isOnlyList(_ control: Control, on screen: Screen) -> Bool {
        screen.controls.allSatisfy { other in
            guard other.kind == control.kind else { return true }
            guard (other.part, other.list, other.under, other.isWeb) == (control.part, control.list, control.under, control.isWeb) else { return false }
            // The model can use the widest column of links. For a press there must only be one.
            return control.kind != .link || control.list <= 0 || other.box.x.rounded() == control.box.x.rounded()
        }
    }

    /// What they count, in the order that people read. Empty when it isn't clear which list they mean: a wrong name would be worse than none.
    static func list(of thing: String, on screen: Screen) -> [Control] {
        let seen = screen.controls.filter(\.isSeen), isChoice = ["option", "choice", "answer"].contains(thing)
        // A page has no rows, only links, and they come in the order that people read.
        func titles() -> [Control] { titled.contains(thing) ? Self.titles(on: screen, of: thing) : [] }
        /// The only list in a part of the window, or the one that is called what the window is called. Empty when there are several, and nil when there is none.
        func only(_ kind: Control.Kind, in part: Part) -> [Control]? {
            let all = seen.filter { $0.kind == kind && $0.part == part }
            let lists = Dictionary(grouping: all) { kind == .row ? "\($0.list)" : part == .menu ? "" : $0.under }.values.filter { $0.count > 1 }
            let open = lists.filter { !$0[0].under.isEmpty && $0[0].under == screen.window }
            return lists.isEmpty ? nil : lists.count == 1 ? lists[0] : open.count == 1 ? open[0] : []
        }
        /// "The second folder" is the second row that says folder, and "the second email" is the second of all rows.
        func called(_ rows: [Control], unless listed: Set<String>) -> [Control] {
            if thing == "file" { return rows.filter { !Speech.plain($0.name).contains("folder") } }
            return listed.contains(thing) ? rows : rows.filter { !Set(Speech.plain($0.name + " " + $0.under)).isDisjoint(with: [thing, thing + "s"]) }
        }
        var list: [Control] = []
        if thing == "tab" {
            // Those of the browser come before those of a page in it.
            let tabs = seen.filter { $0.kind == .tab && $0.part == .tabs }
            list = tabs.filter { $0.isWeb == tabs[0].isWeb }
        } else if seen.contains(where: { $0.part == .menu }) { list = only(.option, in: .menu) ?? [] }
        else if seen.contains(where: { $0.part == .dialog }) { list = only(.row, in: .dialog).map { called($0, unless: Speech.listed) } ?? only(.option, in: .dialog) ?? [] }
        else if thing == "button", let first = seen.first(where: { $0.kind == .button }) {
            guard isOnlyList(first, on: screen) else { return [] }
            list = seen.filter { $0.kind == .button }
        } else if isChoice { list = only(.option, in: .content) ?? [] }
        else {
            list = called(only(.row, in: .content) ?? [], unless: Speech.listed)
            // At the side they only count when they say what stands there. Otherwise they mean something in the middle that isn't a list here.
            if list.isEmpty { list = called(only(.row, in: .sidebar) ?? [], unless: ["chat", "conversation"]) }
            if list.isEmpty { return titles() }
        }

        // Icons stand in several columns, and an app may list them in any order. They can have different heights, too.
        guard list.allSatisfy({ $0.box.height > 0 }) else { return list }
        var lines: [[(offset: Int, element: Control)]] = []
        for one in list.enumerated().sorted(by: { ($0.element.box.middle.y, $0.offset) < ($1.element.box.middle.y, $1.offset) }) {
            if let first = lines.last?.first, one.element.box.y < first.element.box.middle.y { lines[lines.count - 1].append(one) } else { lines.append([one]) }
        }
        return lines.flatMap { $0.sorted { ($0.element.box.x, $0.offset) < ($1.element.box.x, $1.offset) }.map(\.element) }
    }
}
