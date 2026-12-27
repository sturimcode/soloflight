import Core
import FluidAudio
import Foundation
import Synchronization
import Testing
@testable import Ears

@Suite struct BeforeTests {
    private static func sound(_ level: Float, _ seconds: Double) -> [Float] {
        [Float](repeating: level, count: Int((seconds * Sound.rate).rounded()))
    }

    private static func token(_ text: String, _ start: Double, _ end: Double) -> TokenTiming {
        TokenTiming(token: " " + text, tokenId: 0, startTime: start, endTime: end, confidence: 1)
    }

    @Test(arguments: [3, 12]) func aGuessStillNeedsItsSound(seconds: Int) async {
        let calls = Mutex(0)
        let spoken = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            let n = calls.withLock { $0 += 1; return $0 }
            if n == 2 { #expect(samples.first == 0.1) }
            guard n == 1 else { return [] }
            return [Self.token("Next", 0.08, 0.24)]
        }) { news in
            if case .words(let words, _) = news { spoken.withLock { $0 += words.map(\.text) } }
        }
        // The model wakes up with a lot to hear. Noise at the end means it has to hear the word twice.
        let stream = AsyncStream<[Float]> { stream in
            let burst = Self.sound(0.1, 0.3)
            stream.yield(burst + Self.sound(0, Double(seconds) - 0.6) + burst)
            for _ in 0..<4 { stream.yield(Self.sound(0, 0.25)) }
            stream.finish()
        }
        await ears.listen(to: stream, waits: true)
        #expect(calls.withLock(\.self) >= 2)
        #expect(spoken.withLock { $0 }.isEmpty)
    }

    /// If two readings of all the sound that fits still disagree, they mustn't keep the rest of the request out of reach.
    @Test func aGuessCannotHoldUpTheRest() async {
        let calls = Mutex(0)
        let shown = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            if let i = samples.firstIndex(of: 0.3) {
                let start = Double(i) / Sound.rate
                return [Self.token("blue", start, start + 0.24)]
            }
            let n = calls.withLock { $0 += 1; return $0 }
            return [Self.token(n.isMultiple(of: 2) ? "for" : "four", 0.08, 0.24)]
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 += words.map(\.text) } }
        }
        let pieces = AsyncStream<[Float]> { play in
            play.yield(Self.sound(0.1, 0.3) + Self.sound(0, 18) + Self.sound(0.3, 0.3))
            for _ in 0..<6 { play.yield(Self.sound(0, 0.25)) }
            play.finish()
        }
        await ears.listen(to: pieces, waits: true)
        #expect(shown.withLock { !$0.isEmpty && $0.allSatisfy { $0 == "blue" } })
    }

    @Test func aFailedFullHearingCannotHoldUpTheRest() async {
        let shown = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            if samples.first == 0.2 { throw CocoaError(.fileReadCorruptFile) }
            guard let i = samples.firstIndex(of: 0.3) else { return [] }
            let start = Double(i) / Sound.rate
            return [Self.token("blue", start, start + 0.24)]
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words.map(\.text) } }
        }
        let pieces = AsyncStream<[Float]> { play in
            play.yield(Self.sound(0.2, 0.3) + Self.sound(0, 18) + Self.sound(0.3, 0.3))
            for _ in 0..<6 { play.yield(Self.sound(0, 0.25)) }
            play.finish()
        }
        await ears.listen(to: pieces, waits: true)
        #expect(shown.withLock(\.self) == ["blue"])
    }

    @Test func fiveMinutesWithoutAPause() async {
        let shown = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            #expect(samples.count <= ASRConstants.maxModelSamples)
            var words: [TokenTiming] = []
            for i in stride(from: 0, to: samples.count, by: 160) where samples[i] > 0 && (i == 0 || samples[i - 160] == 0) {
                let start = Double(i) / Sound.rate
                words.append(Self.token(String(Int((samples[i] * 1000).rounded())), start, start + 0.2))
            }
            return words
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words.map(\.text) } }
        }
        let pieces = AsyncStream<[Float]> { play in
            for i in 100...849 { play.yield(Self.sound(Float(i) / 1000, 0.2) + Self.sound(0, 0.2)) }
            play.yield(Self.sound(0, 0.6))
            play.finish()
        }
        await ears.listen(to: pieces, waits: true)
        let actual = shown.withLock(\.self)
        #expect(actual.count == 750)
        #expect(actual.enumerated().first { $0.element != String($0.offset + 100) }?.offset == nil)
    }

    @Test(arguments: [false, true]) func aWordCanStillChangeAcrossACut(afterCut: Bool) async {
        let shown = Mutex<[String]>([])
        let corrected = Mutex(0)
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            guard let i = samples.firstIndex(of: 0.2), let j = samples.firstIndex(of: 0.3) else { return [] }
            let start = Double(i) / Sound.rate, next = Double(j) / Sound.rate
            let changed = samples.contains(0.4)
            if changed {
                if afterCut { #expect(i < 116480) }
                corrected.withLock { $0 += 1 }
            }
            return [Self.token(changed ? "four" : "for", start, start + 0.24), Self.token("and", next, next + 0.24)]
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words.map(\.text) } }
        }
        let sound = AsyncStream<[Float]> { play in
            var first = Self.sound(0, 11)
            first.replaceSubrange(116480..<120320, with: repeatElement(0.2, count: 3840))
            first.replaceSubrange(168960..<172800, with: repeatElement(0.3, count: 3840))
            play.yield(first)
            play.yield(Self.sound(0, 0.4))
            // The first of two hearings of the correction can come just before the cut or just after it.
            if afterCut { play.yield(Self.sound(0, 0.42)) }
            play.yield(Self.sound(0.4, 0.42))
            for _ in 0..<5 { play.yield(Self.sound(0, 0.22)) }
            play.finish()
        }
        await ears.listen(to: sound, waits: true)
        #expect(corrected.withLock(\.self) >= 2)
        #expect(shown.withLock(\.self) == ["four", "and"])
    }

    @Test func theEndOfAWordIsNotAnotherWord() async {
        let last = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            var tokens: [TokenTiming] = []
            // The last syllable is still audible a quarter of a second after the model says the word ended.
            if samples.first == 0.2 {
                tokens.append(Self.token("rainbow", 0.08, 0.48))
            } else if samples.first == 0.3 {
                tokens.append(Self.token("bow", 0, 0.24))
            }
            if let i = samples.firstIndex(of: 0.4) {
                let start = Double(i) / Sound.rate
                tokens.append(Self.token("blue", start, start + 0.24))
            }
            return tokens
        }) { news in
            if case .words(let words, _) = news { last.withLock { $0 = words.map(\.text) } }
        }
        let sound = AsyncStream<[Float]> { play in
            play.yield(Self.sound(0.2, 0.48) + Self.sound(0.3, 0.24))
            for _ in 0..<8 { play.yield(Self.sound(0, 0.22)) }
            play.yield(Self.sound(0.4, 0.24))
            for _ in 0..<4 { play.yield(Self.sound(0, 0.22)) }
            play.finish()
        }
        await ears.listen(to: sound, waits: true)
        #expect(last.withLock(\.self) == ["rainbow", "blue"])
    }

    /// If a cut falls in the last syllable, the saved sound and what follows must still meet.
    @Test(arguments: [false, true]) func aCutInsideTheLastSyllable(inDictation: Bool) async {
        let shown = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            var words: [TokenTiming] = []
            if let i = samples.firstIndex(of: 0.2) {
                let start = Double(i) / Sound.rate
                words.append(Self.token("rainbow", start + 0.08, start + 0.48))
            }
            if let i = samples.firstIndex(of: 0.3) {
                #expect(samples.firstIndex(of: 0.2) == i - 10240)
            }
            if let i = samples.firstIndex(of: 0.4) {
                let start = Double(i) / Sound.rate
                words.append(Self.token("blue", start, start + 0.24))
            }
            return words
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words.map(\.text) } }
        }
        let pieces = AsyncStream<[Float]> { play in
            let word = Self.sound(0.2, 0.48) + Self.sound(0.25, 0.16) + Self.sound(0.3, 0.08)
            if inDictation {
                let first = Self.sound(0, 3.36) + word + Self.sound(0, 7.44)
                play.yield(first + Self.sound(0.4, 0.24) + Self.sound(0, 0.24))
            } else {
                play.yield(word + Self.sound(0, 0.8))
                play.yield(Self.sound(0, 1.12))
                play.yield(Self.sound(0.4, 0.24))
            }
            for _ in 0..<4 { play.yield(Self.sound(0, 0.25)) }
            play.finish()
        }
        await ears.listen(to: pieces, waits: true)
        #expect(shown.withLock(\.self) == ["rainbow", "blue"])
    }

    /// The microphone comes back late. The same word after the pause is theirs, even if the model now hears the old one differently.
    @Test(arguments: [false, true]) func nextAfterAPause(used: Bool) async throws {
        let (pieces, play) = AsyncStream<[Float]>.makeStream()
        let (gap, closed) = AsyncStream<Void>.makeStream()
        let shown = Mutex<[[Word]]>([])
        let heard = Mutex<[[Float]]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            heard.withLock { $0.append(samples) }
            guard let next = samples.firstIndex(of: 0.3) else { return [Self.token("go", 0.75, 1), Self.token("next", 2.25, 2.5)] }
            if next == 0 { return [Self.token("next", 0, 0.25)] }
            let at = Double(next) / Sound.rate
            return [Self.token("go", 0.15, 0.4), Self.token("nest", 1.76, 1.98),
                    TokenTiming(token: ".", tokenId: 0, startTime: 2.25, endTime: 2.33, confidence: 1), Self.token("next", at, at + 0.25)]
        }) { news in
            if case .open(false) = news { closed.finish() }
            if case .words(let words, _) = news { shown.withLock { $0.append(words) } }
        }
        let listening = Task { await ears.listen(to: pieces, from: 6, waits: true) }
        let first = Self.sound(0, 0.75) + Self.sound(0.1, 0.25) + Self.sound(0, 1.25)
        let last = Self.sound(0.2, 0.25) + Self.sound(0.004, 0.1)
        play.yield([])
        play.yield(first + last + Self.sound(0, 0.9))
        play.yield([])
        for await _ in gap {}
        if used { await ears.forget(before: 8.5, for: 0) }
        play.yield(Self.sound(0, 1.5))
        play.yield(Self.sound(0, 1))
        let more = Self.sound(0.3, 0.25) + Self.sound(0, 0.5)
        play.yield(more)
        play.finish()
        await listening.value
        let samples = try #require(heard.withLock { $0.last })
        let expected = first.dropFirst(9600) + last + Self.sound(0, used ? 0.6 : 2) + more
        let matches = samples.elementsEqual(expected)
        #expect(matches)
        let old = [Word("go", 6.75, 7), Word("next", 8.25, 8.5)]
        #expect(shown.withLock { $0.first } == old)
        let all: [Word] = (used ? [] : old) + [Word("next", 12, 12.25)]
        #expect(shown.withLock { $0.last } == all)

        await ears.listen(to: AsyncStream { $0.yield(more); $0.finish() }, waits: true)
        #expect(heard.withLock { $0.last?.first } == 0.3)
        #expect(shown.withLock { $0.last } == [Word("next", 0, 0.25)])
    }

    /// A cut in a long sentence can leave the last known word in the sound, or fall in a gap well after it.
    @Test(arguments: [false, true]) func aCutInDictation(inGap: Bool) async {
        let first = inGap ? 1.0 : 6.5
        let shown = Mutex<[Word]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            #expect(samples.count <= 15 * 16000)
            #expect(samples.count(where: { $0 == 0.2 }) == 4000)
            let tokens: [(Float, String)] = [(0.2, "some"), (0.3, "more"), (0.4, "words")]
            return tokens.compactMap { level, text in
                guard let i = samples.firstIndex(of: level) else { return nil }
                let at = Double(i) / Sound.rate
                return Self.token(text, at, at + 0.25)
            }
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words } }
        }
        let pieces = AsyncStream<[Float]> { play in
            var all = Self.sound(0, 14)
            for (start, level) in [(first, Float(0.2)), (11.25, 0.3), (13.25, 0.4)] {
                let i = Int(start * Sound.rate)
                all.replaceSubrange(i..<(i + 4000), with: Self.sound(level, 0.25))
            }
            play.yield(Array(all.prefix(12 * 16000)))
            play.yield(Array(all.dropFirst(12 * 16000)))
            play.yield(Self.sound(0, 0.25))
            play.finish()
        }
        await ears.listen(to: pieces, waits: true)
        #expect(shown.withLock(\.self) == [Word("some", first, first + 0.25), Word("more", 11.25, 11.5), Word("words", 13.25, 13.5)])
    }

    /// A word that the first hearing missed starts exactly where the sound was cut.
    @Test(arguments: [false, true]) func aWordOnTheCut(same: Bool) async {
        let shown = Mutex<[Word]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            let old = Self.token("next", 0, 0.25)
            guard samples.contains(0.4), let i = samples.firstIndex(of: 0.3) else { return [old] }
            #expect(samples.count(where: { $0 == 0.3 }) == 4000)
            let at = Double(i) / Sound.rate
            // The frame that begins at 0.24 also holds the start of the new word at 0.25.
            return [old, Self.token(same ? "next" : "page", same ? at : 0.24, at + 0.25)]
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words } }
        }
        let pieces = AsyncStream<[Float]> { play in
            play.yield(Self.sound(0.2, 0.25) + Self.sound(0.3, 0.25) + Self.sound(0, 1.75))
            play.yield(Self.sound(0.4, 0.25) + Self.sound(0, 0.5))
            play.finish()
        }
        await ears.listen(to: pieces, waits: true)
        #expect(shown.withLock(\.self) == [Word("next", 0, 0.25), Word(same ? "next" : "page", 0.25, 0.5)])
    }

    @Test func lettingGoIncludesTheFinalHearingInTheVote() async {
        let (pieces, play) = AsyncStream<[Float]>.makeStream()
        let (gap, closed) = AsyncStream<Void>.makeStream()
        let calls = Mutex(0), shown = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { _ in
            let n = calls.withLock { $0 += 1; return $0 }
            return [Self.token(n == 1 ? "month" : n == 2 ? "mon" : "months", 0, 0.4)]
        }) { news in
            if case .open(false) = news { closed.finish() }
            if case .words(let words, _) = news { shown.withLock { $0 = words.map(\.text) } }
        }
        await ears.close(1)
        let listening = Task { await ears.listen(to: pieces, waits: true) }
        play.yield(Self.sound(0.1, 0.4) + Self.sound(0, 0.14))
        play.yield(Self.sound(0, 0.21))
        play.yield(Self.sound(0, 0.1))
        play.yield([])
        for await _ in gap {}
        await ears.finish(1)
        play.finish()
        await listening.value
        #expect(calls.withLock(\.self) == 3 && shown.withLock(\.self) == ["month"])
    }

    /// The key can come up just after a hearing, with the last word in that hearing or still waiting to be heard.
    @Test(arguments: [4.0, 24.0]) func finishingWithNoMoreSound(last: Double) async {
        let (pieces, play) = AsyncStream<[Float]>.makeStream()
        let (gap, closed) = AsyncStream<Void>.makeStream()
        let shown = Mutex<[[Word]]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            #expect(samples.first == 0.2 && samples.count <= 15 * 16000)
            var words = [Self.token("show", 0, 0.25)]
            if let i = samples.firstIndex(of: 0.3) {
                let at = Double(i) / Sound.rate
                words.append(Self.token("more", at, at + 0.25))
            }
            return words
        }) { news in
            if case .open(false) = news { closed.finish() }
            if case .words(let words, _) = news { shown.withLock { $0.append(words) } }
        }
        await ears.close(1)
        let listening = Task { await ears.listen(to: pieces, waits: true) }
        play.yield(Self.sound(0.2, 0.25) + Self.sound(0, 0.75))
        play.yield(Self.sound(0, 3))
        play.yield(Self.sound(0, last - 4) + Self.sound(0.3, 0.25))
        play.yield([])
        for await _ in gap {}
        await ears.finish(1)
        play.finish()
        await listening.value
        #expect(shown.withLock { $0.last } == [Word("show", 0, 0.25), Word("more", last, last + 0.25)])
    }
}
