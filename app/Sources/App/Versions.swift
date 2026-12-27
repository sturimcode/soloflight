import Foundation
import Supply

/// Whether there is a newer version. The app can't go online, so the small second program asks, and only for people who have said yes.
@MainActor @Observable final class Versions {
    /// Kept in the app's own settings file.
    struct Memory: Codable, Equatable {
        /// Nil until they have answered the question, or used the switch in Settings.
        var isWanted: Bool?
        /// `answered` is when the website was there the last time, whatever it said.
        var setupEnded: Date?, answered: Date?, newest: String?
    }

    /// Where the newest one is. It opens in their browser.
    static let page = URL(string: "https://soloflight.dev/#get")!

    let own: Version?
    private var memory: Memory { didSet { save(memory) } }
    private let now: () -> Date, ask: () async -> Version.Answer, save: (Memory) -> Void

    init(own: Version? = .own, _ memory: Memory, now: @escaping () -> Date = { .now }, ask: @escaping () async -> Version.Answer = Version.newest, save: @escaping (Memory) -> Void) {
        (self.own, self.memory, self.now, self.ask, self.save) = (own, memory, now, ask, save)
    }

    convenience init() {
        let key = "versions", kept = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
        self.init(kept ?? Memory()) { UserDefaults.standard.set(try? JSONEncoder().encode($0), forKey: key) }
    }

    var isWanted: Bool {
        get { memory.isWanted == true }
        set { memory.isWanted = newValue }
    }

    /// The one they can get. Whoever doesn't want to hear about new versions sees nothing of it.
    var newer: Version? {
        guard isWanted, let own, let newest = memory.newest.flatMap(Version.init), newest > own else { return nil }
        return newest
    }

    /// The app asks about it once, when they have had it for a day. Before that they have other things to find out.
    var mayAsk: Bool { memory.isWanted == nil && (memory.setupEnded.map(hours) ?? 0) >= 20 }
    func setupIsOver() { if memory.setupEnded == nil { memory.setupEnded = now() } }

    /// Once a day, and never without a yes. When it couldn't reach anybody, it tries again an hour later. `question` asks for that, or says nil when this isn't the moment. Many Macs only sleep at night, so it can't wait until somebody opens the app again.
    func lookIfDue(_ question: () async -> Bool? = { nil }) async {
        if mayAsk, let answer = await question() { isWanted = answer }
        if isWanted, (memory.answered.map(hours) ?? 24) >= 24 { await look() }
    }

    /// Right now. Nil when there is no answer.
    @discardableResult func look() async -> Version? {
        let answer = await ask()
        if answer != .nobody { memory.answered = now() }
        guard case .version(let newest) = answer else { return nil }
        memory.newest = newest.description
        return newest
    }

    /// A date in the future is from a clock that was wrong, so it counts as well.
    private func hours(since date: Date) -> Double { abs(now().timeIntervalSince(date)) / 3600 }
}
