import Core
import Foundation
import Synchronization
import Testing
@testable import Picker

/// Stands in for the language model, so that the rules around it can be tested without 3 GB of it. It reads everything word for word, and a test tells it
/// what it would say to which question. How the answers are searched and added up is the real code.
final class Pretend: Model, @unchecked Sendable {
    /// How likely each answer is for a question with these words in it. The first entry that fits counts. Words in front of " ... " have to come up somewhere
    /// in all it has read before that. An answer doesn't have to be there at all, just like the real one can think of something that isn't on the screen.
    var says: KeyValuePairs<String, KeyValuePairs<String, Double>> = [:]
    /// What it writes when it is free to, and how sure it is of that.
    var writes: KeyValuePairs<String, (String, Double)> = [:]
    /// Every question so far, and the copy it was asked on. Those that no test has told it about are in `unknown` too.
    private(set) var asked: [(text: String, on: Int)] = [], unknown: [String] = []
    /// Everything it had read when the last one was asked, without the instructions.
    private(set) var basis = ""
    /// How many tokens were read on each copy.
    /// How many copies there are. The one for the question about where something is comes right before the last.
    static let count = 16, aside = count - 2
    private(set) var read = [Int](repeating: 0, count: Pretend.count)
    /// How often it was to be loaded, and how often that worked.
    private(set) var tries = 0, loads = 0, renewals = 0, mostUsed = 0
    /// How many letters it was given to take apart.
    private(set) var letters = 0
    /// What the last text it was to write must not begin with.
    private(set) var unwanted = ""
    /// Something that happens while it reads this, besides the instructions, and something that happens the next time it reads anything at all. Both run on
    /// the picker's own thread, so what they send is there before anything else is looked at.
    var meanwhile: ((String) -> Void)?
    var once: (() -> Void)?
    /// The file is gone, there is no memory to start over, and the next question finds no room.
    var isGone = false, cannotRenew = false, isFull = false
    private var isDown = false
    /// The copy that every question is read on.
    private static let guess = Picker.Part.allCases.count

    private struct Cell { let id: Int, token: Int32 }
    private var copies = [[Cell]](repeating: [], count: Pretend.count), origin = [Int](repeating: 0, count: Pretend.count), users: [Int] = [], used = 0, room = 0
    private var words = Pretend.lesson.words, last = (copy: 0, count: 0), start = (copy: 0, count: 0)
    private var end: [Int32] { tokens("<|im_end|>", marks: true) }

    init() { super.init(copies: Self.count) }

    func load(_ count: Int, _ room: ((String) -> Int) -> Int) throws {
        tries += 1
        guard !isGone else { throw Failure.noFile }
        loads += 1
        for copy in copies.indices { forget(copy) }
        (isDown, self.room) = (false, room { tokens($0, marks: true).count })
    }

    // MARK: reading

    /// Every word has a number. One is a word with the space or the sign right in front of it, or a single sign.
    private struct Words: Sendable {
        var all: [String] = [], numbers: [String: Int32] = [:]
        mutating func cut(_ text: String, marks: Bool) -> [Int32] {
            var out: [Int32] = [], left = Substring(text)
            while let first = left.first {
                let isSign = !first.isLetter && !first.isNumber && !first.isNewline, space = first == " " || isSign && left.dropFirst().first?.isLetter ?? false ? 1 : 0
                let rest = left.dropFirst(space), word = rest.prefix { $0.isLetter || $0.isNumber }
                let mark = marks && first == "<" ? ["<|im_start|>", "<|im_end|>"].first(where: left.hasPrefix) : nil
                let next = String(left.prefix(mark?.count ?? space + max(word.count, rest.isEmpty ? 0 : 1)))
                if numbers[next] == nil {
                    numbers[next] = Int32(all.count)
                    all.append(next)
                }
                out.append(numbers[next]!)
                left = left.dropFirst(next.count)
            }
            return out
        }
    }
    /// The instructions are long and always the same, so they are only cut up once for all tests.
    private static let lesson = {
        var words = Words()
        return (tokens: words.cut(Lesson.text, marks: true), words: words)
    }()

    override func tokens(_ text: String, marks: Bool = false) -> [Int32] {
        letters += text.utf8.count
        return text == Lesson.text ? Self.lesson.tokens : words.cut(text, marks: marks)
    }

    private func text(_ cells: some Sequence<Cell>) -> String { cells.map { words.all[Int($0.token)] }.joined() }

    /// Copies share what they have in common, like in the real memory.
    override func branch(from: Int, to: Int) {
        forget(to)
        (copies[to], origin[to]) = (copies[from], from)
        for cell in copies[to] { users[cell.id] += 1 }
    }

    override func forget(_ copy: Int) {
        for cell in copies[copy] {
            users[cell.id] -= 1
            if users[cell.id] == 0 { used -= 1 }
        }
        copies[copy] = []
    }

    private func add(_ tokens: [Int32], to copy: Int) throws {
        guard !isDown else { throw Failure.broken }
        guard used + tokens.count <= room, !(isFull && copy == Self.guess) else {
            isFull = false
            throw Failure.tooLong
        }
        for token in tokens {
            copies[copy].append(Cell(id: users.count, token: token))
            users.append(1)
        }
        used += tokens.count
        read[copy] += tokens.count
        mostUsed = max(mostUsed, used)
    }

    override func read(_ tokens: [Int32], on copy: Int) throws {
        try add(tokens, to: copy)
        last = (copy, copies[copy].count)
        let text = text(copies[copy].suffix(tokens.count))
        if copy == Self.guess {
            asked.append((Self.question(text), origin[copy]))
            basis = self.text(copies[copy].dropFirst(lesson(of: copy)))
        }
        if copy != 0 { meanwhile?(text) }
        let now = once
        once = nil
        now?()
        guard !isDown else { throw Failure.broken }
    }

    override func readAll(_ text: [Int32], on copy: Int) throws -> [Int32] {
        start = (copy, copies[copy].count + 1)
        try add(text, to: copy)
        return text.indices.map(Int32.init)
    }

    func isEmpty(_ copy: Int) -> Bool { copies[copy].isEmpty }

    // MARK: answering

    /// The last question in a text, without the marks around it.
    static func question(_ text: String) -> String {
        let end = text.range(of: Lesson.answers, options: .backwards)?.lowerBound ?? text.endIndex
        let start = [Lesson.again, "They say:"].compactMap { text.range(of: $0, options: .backwards, range: text.startIndex..<end) }.map { text[$0].hasPrefix("They") ? $0.lowerBound : $0.upperBound }.max()
        return String(text[(start ?? text.startIndex)..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How much of a copy is instructions. Two kinds of questions have their own, on one of the copies behind the two for guesses.
    private func lesson(of copy: Int) -> Int {
        let first = copies[copy].first?.id
        return ([0] + ((Self.guess + 2)..<copies.count)).first { $0 != copy && copies[$0].first?.id == first }.map { copies[$0].count } ?? 0
    }

    /// Everything a copy has read besides the instructions, and what has been answered to its last question so far.
    private func state(_ copy: Int, _ count: Int) -> (text: String, answer: [Int32]) {
        let mark = tokens(Lesson.answers, marks: true), all = copies[copy][..<count].dropFirst(lesson(of: copy)), tokens = all.map(\.token)
        // "Left:" is a line to be finished, and has no mark after it.
        let begin = (0...max(0, tokens.count - mark.count)).last { tokens[$0...].starts(with: mark) }.map { $0 + mark.count } ?? tokens.lastIndex(of: self.tokens(":")[0])! + 1
        return (text(all.prefix(begin)), Array(tokens[begin...]))
    }

    private func fits(_ words: String, _ text: String) -> Bool {
        let parts = words.components(separatedBy: " ... "), question = Self.question(text)
        guard question.contains(parts.last!), var rest = text.range(of: question, options: .backwards).map({ text[..<$0.lowerBound] }) else { return false }
        for part in parts.dropLast() {
            guard let place = rest.range(of: part) else { return false }
            rest = rest[place.upperBound...]
        }
        return true
    }

    override func chances(at place: Int32 = -1, of tokens: [Int32]) throws -> [Double] {
        guard !isDown else { throw Failure.broken }
        let (text, sofar) = place < 0 ? state(last.copy, last.count) : state(start.copy, start.count + Int(place))
        guard let known = says.first(where: { fits($0.key, text) })?.value else {
            if sofar.isEmpty { unknown.append(Self.question(text)) }
            return tokens.map { _ in 0 }
        }
        let all = known.map { (path: self.tokens($0.key) + end, chance: $0.value) }.filter { $0.path.starts(with: sofar) }
        let sum = sofar.isEmpty ? 1 : all.reduce(0) { $0 + $1.chance }
        return tokens.map { token in sum == 0 ? 0 : all.reduce(0) { $0 + ($1.path[sofar.count] == token ? $1.chance : 0) } / sum }
    }

    override func write(on copy: Int, most: Int, until mark: String = "<|im_end|>", unless other: [(token: Int32, chance: Double)] = [],
                        hears: (String) -> Bool = { _ in true }) throws -> (text: String, chance: Double, isWhole: Bool) {
        guard !isDown else { throw Failure.broken }
        unwanted = other.map { words.all[Int($0.token)] }.joined()
        let text = state(copy, copies[copy].count).text
        guard let (new, chance) = writes.first(where: { fits($0.key, text) })?.value else {
            unknown.append(Self.question(text))
            return ("", 0, true)
        }
        var sofar = ""
        for token in tokens(new).prefix(most) {
            sofar += words.all[Int(token)]
            guard hears(sofar) else { return (sofar, chance, false) }
        }
        return (sofar, chance, tokens(new).count < most)
    }

    /// What another start can put back without reading it again.
    enum Disk { case ready, full, short, cutOff }
    var disk = Disk.ready
    override func size(of copy: Int) -> Int { 0 }  // Only the tokens themselves go into this file.
    override func store(_ copy: Int, as tokens: [Int32], to file: URL) -> Int {
        let data = copies[copy].map(\.token).withUnsafeBytes { Data($0) }
        let count = disk == .ready ? data.count : data.count / 2
        do { try data.prefix(count).write(to: file) } catch { return 0 }
        if disk == .short { return count }
        return disk == .full ? 0 : data.count
    }
    override func restore(_ copy: Int, as tokens: [Int32], from file: URL) -> Bool {
        guard (try? Data(contentsOf: file)) == tokens.withUnsafeBytes({ Data($0) }) else { return false }
        forget(copy)
        do { try add(tokens, to: copy) } catch { return false }
        read[copy] -= tokens.count
        return true
    }

    // MARK: when it breaks down

    override var isBroken: Bool { isDown }
    override func pretendBroken() { isDown = true }
    override func finish() throws { if isDown { throw Failure.broken } }
    override func renew() throws {
        renewals += 1
        for copy in copies.indices { forget(copy) }
        guard !cannotRenew else { throw Failure.noMemory }
        isDown = false
    }
}

/// A picker with a pretend model in it, and everything it has told.
final class Desk {
    let model = Pretend(), picker: Picker
    private var news: AsyncStream<Picker.News>.Iterator
    private(set) var log: [Picker.News] = []

    init(_ says: KeyValuePairs<String, KeyValuePairs<String, Double>> = [:], writes: KeyValuePairs<String, (String, Double)> = [:], apps: [String] = [], open: [Open] = [], files: [String]? = nil, text: WindowText? = nil,
         madeUp: Set<String> = [], canUse: @escaping @Sendable (Int) -> Bool? = { _ in nil }, saved: URL? = nil, installed: (@Sendable () -> [String])? = nil, others: (@Sendable () -> [Open])? = nil, isPartial: Bool = false) {
        let (news, tell) = AsyncStream<Picker.News>.makeStream()
        (picker, self.news) = (Picker(file: URL(filePath: "/nowhere/model"), saved: saved,
                                      apps: { installed?() ?? apps }, canUse: canUse, others: { (others?() ?? open, isPartial) }, files: { words in files?.filter { " \($0.lowercased())".contains(" \(words.lowercased())") } },
                                      text: { text }, isWord: { !madeUp.contains($0) }) { tell.yield($0) }, news.makeAsyncIterator())
        (model.says, model.writes) = (says, writes)
        picker.makeModel = { [model] _, copies, progress, room in
            progress(0.5)
            try model.load(copies, room)
            progress(1)
            return model
        }
    }

    /// Lets it work until there is nothing left to do, and gives everything it told meanwhile.
    @discardableResult func finish() async -> [Picker.News] {
        let start = log.count
        while let item = await news.next() {
            log.append(item)
            if case .caughtUp = item { break }
            if case .state(.failed) = item { break }
        }
        return Array(log[start...])
    }

    func read(_ screen: Screen) async {
        picker.read(screen)
        await finish()
    }

    func waitForRest() async {
        while let item = await news.next() { if case .state(.resting) = item { break } }
    }

    func waitForWindows() async {
        while let item = await news.next() {
            if case .progress(.windows(true)) = item { return }
            if case .caughtUp = item { Issue.record("No window search"); return }
        }
    }

    @discardableResult func ask(_ ask: Ask) async -> Pick? {
        picker.ask(ask)
        return await finish().compactMap(\.pick).last
    }

    private var count = 0
    private func make(_ said: String, _ change: (inout Ask) -> Void) -> Ask {
        count += 1
        var new = Ask(request: count, said: said)
        change(&new)
        return new
    }
    @discardableResult func ask(_ said: String, _ change: (inout Ask) -> Void = { _ in }) async -> Pick? { await ask(make(said, change)) }

    /// The answer to a question about what a window says, and every piece of it on the way.
    func reply(to said: String, from lines: [String], isGuess: Bool = false, hears: @escaping @Sendable (String) -> Void = { _ in }) async -> (text: String?, pieces: [String]) {
        let pieces = Mutex<[String]>([]), text = await picker.reply(to: said, from: "Harbor Guide", lines, on: "Friday, March 5, 2027", isGuess: isGuess) { piece in
            pieces.withLock { $0.append(piece) }
            hears(piece)
        }
        await finish()
        return (text, pieces.withLock(\.self))
    }

    /// A question about a window that nobody has read yet. Both come in while the model is still being loaded.
    @discardableResult func ask(_ said: String, on screen: Screen, _ change: (inout Ask) -> Void = { _ in }) async -> Pick? {
        let new = make(said, change)
        model.once = { [picker] in
            picker.read(screen)
            picker.ask(new)
        }
        picker.wake()
        return await finish().compactMap(\.pick).last
    }
}

extension Picker.News {
    var pick: Pick? { if case .picked(let pick) = self { pick } else { nil } }
    var reason: String? { if case .noAnswer(_, let reason) = self { reason } else { nil } }
    var state: Picker.State? { if case .state(let state) = self { state } else { nil } }
    var part: Picker.Part? { if case .read(let part, _, _) = self { part } else { nil } }
    var command: String? { if case .needsNothing(let name) = self { name } else { nil } }
    var weighed: [String: Double]? { if case .weighed(let all, _) = self { Dictionary(all.map { ($0.name, $0.chance) }) { a, _ in a } } else { nil } }
}
