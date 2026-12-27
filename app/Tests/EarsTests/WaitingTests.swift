import Core
import FluidAudio
import Foundation
import Synchronization
import Testing
@testable import Ears

@Suite struct WaitingTests {
    private static let word = TokenTiming(token: " Show", tokenId: 0, startTime: 0.08, endTime: 0.24, confidence: 1)

    @Test func onlyTheFirstHearingIsTimedEachTimeTheyTalk() async {
        let times = Mutex<[Double]>([])
        let calls = Mutex(0)
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { _ in
            calls.withLock { $0 += 1 }
            return []
        }) { news in
            if case .firstHearing(let seconds) = news { times.withLock { $0.append(seconds) } }
        }
        for start in [0.0, 10.0] {
            let sound = AsyncStream<[Float]> { play in
                for _ in 0..<4 { play.yield([Float](repeating: 0.2, count: 6400)) }
                play.finish()
            }
            await ears.listen(to: sound, from: start, waits: true)
        }
        #expect(calls.withLock { $0 } > 2)
        let seconds = times.withLock { $0 }
        #expect(seconds.count == 2 && seconds.allSatisfy { $0 > 0 })
    }

    /// While the answer takes a long time, the old words stay but the sound after them needn't.
    @Test(arguments: [false, true]) func aLongWaitDoesNotMakeTheNextHearingLong(markMoves: Bool) async {
        let sizes = Mutex<[Int]>([])
        let shown = Mutex<[[String]]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            sizes.withLock { $0.append(samples.count) }
            guard samples.first == 0.2 else { return [] }
            // The model can put a period at the very end of every hearing.
            let end = Double(samples.count) / Sound.rate
            let mark = TokenTiming(token: ".", tokenId: 1, startTime: end - 0.08, endTime: end, confidence: 1)
            return markMoves ? [Self.word, mark] : [Self.word]
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0.append(words.map(\.text)) } }
        }
        let sound = AsyncStream<[Float]> { play in
            play.yield([Float](repeating: 0.2, count: 6400))
            for _ in 0..<110 {
                play.yield([Float](repeating: 0, count: 3200))
                play.yield([Float](repeating: 0.1, count: 3200))
            }
            play.finish()
        }
        await ears.listen(to: sound, waits: true)
        let lengths = sizes.withLock { $0 }
        #expect(lengths.count > 100)
        #expect((lengths.max() ?? 0) <= Int(Ears.longest * Sound.rate))
        #expect((lengths.last ?? 0) <= Int(4 * Sound.rate))
        let expected = markMoves ? "Show." : "Show"
        #expect(shown.withLock { !$0.isEmpty && $0.allSatisfy { $0 == [expected] } })
    }

    /// A slow start can leave several hearings' worth of sound. A word at the very edge needs both halves.
    @Test(arguments: [false, true]) func unheardSoundSurvivesACut(firstWordHeard: Bool) async {
        let sizes = Mutex<[Int]>([])
        let shown = Mutex<[Word]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            sizes.withLock { $0.append(samples.count) }
            #expect(samples.count <= 15 * 16000)
            let tokens: [(Float, String)] = [(0.2, " Show"), (0.3, " them"), (0.4, " all")]
            return tokens.compactMap { value, word in
                guard let index = samples.firstIndex(of: value), index + 3200 <= samples.count, samples[index + 3199] == value else { return nil }
                let start = Double(index) / Sound.rate
                return TokenTiming(token: word, tokenId: 0, startTime: start, endTime: start + 0.2, confidence: 1)
            }
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words } }
        }
        let sound = AsyncStream<[Float]> { play in
            var all = [Float](repeating: 0, count: 26 * 16000)
            for (index, value) in [(1600, Float(0.2)), (191200, 0.3), (400000, 0.4)] {
                all.replaceSubrange(index..<(index + 3200), with: repeatElement(value, count: 3200))
            }
            if firstWordHeard {
                play.yield(Array(all.prefix(12800)))
                play.yield(Array(all.dropFirst(12800)))
            } else { play.yield(all) }
            for _ in 0..<5 { play.yield([Float](repeating: 0, count: 4000)) }
            play.finish()
        }
        await ears.listen(to: sound, waits: true)
        // A known word can go in front of the next stretch. A guess still needs the original sound.
        let lengths = sizes.withLock(\.self).dropFirst(firstWordHeard ? 1 : 0), limit = 12 * 16000
        let second = firstWordHeard ? limit + 6400 : 15 * 16000
        #expect(Array(lengths.prefix(2)) == [limit, second])
        #expect(shown.withLock { $0.map(\.text) } == ["Show", "them", "all"])
        #expect(shown.withLock { $0.map(\.start) } == [0.1, 11.95, 25])
    }

    /// A period or the last letter can move to the end of each hearing while the model catches up.
    @Test(arguments: [".", "s"]) func aLateEndingDoesNotKeepTheNextWordOutOfReach(ending: String) async {
        let shown = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            var words: [TokenTiming] = []
            if samples.first == 0.2 {
                words.append(Self.word)
                let end = Double(samples.firstIndex(of: 0.3) ?? samples.count) / Sound.rate
                words.append(TokenTiming(token: ending, tokenId: 1, startTime: end - 0.08, endTime: end, confidence: 1))
            }
            if let index = samples.firstIndex(of: 0.3) {
                let start = Double(index) / Sound.rate
                words.append(TokenTiming(token: " more", tokenId: 2, startTime: start, endTime: start + 0.24, confidence: 1))
            }
            return words
        }) { news in
            if case .words(let words, _) = news { shown.withLock { $0 = words.map(\.text) } }
        }
        let pieces = AsyncStream<[Float]> { play in
            let first = [Float](repeating: 0.2, count: 4800) + [Float](repeating: 0, count: 18 * 16000)
            play.yield(first + [Float](repeating: 0.3, count: 4800))
            for _ in 0..<6 { play.yield([Float](repeating: 0, count: 4000)) }
            play.finish()
        }
        await ears.listen(to: pieces, waits: true)
        #expect(shown.withLock(\.self) == ["Show" + ending, "more"])
    }

    /// A second sentence can be waiting at the far end of the sound that came in before the model woke.
    @Test func aBacklogIsNotAPause() async {
        let news = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            var words = samples.first == 0.2 ? [Self.word] : []
            guard let index = samples.firstIndex(of: 0.3) else { return words }
            let start = Double(index) / Sound.rate
            words.append(TokenTiming(token: " more", tokenId: 1, startTime: start, endTime: start + 0.2, confidence: 1))
            return words
        }) { event in
            switch event {
            case .words(let words, _): news.withLock { $0.append(words.last?.text ?? "") }
            case .quiet(let seconds) where seconds > 0: news.withLock { $0.append("pause") }
            default: break
            }
        }
        let sound = AsyncStream<[Float]> { play in
            var all = [Float](repeating: 0.2, count: 6400)
            for _ in 0..<64 {
                all += [Float](repeating: 0, count: 3200)
                all += [Float](repeating: 0.1, count: 3200)
            }
            play.yield(all + [Float](repeating: 0.3, count: 3200))
            for _ in 0..<10 { play.yield([Float](repeating: 0, count: 4000)) }
            play.finish()
        }
        await ears.listen(to: sound, waits: true)
        let events = news.withLock(\.self)
        #expect(events.prefix { $0 != "pause" }.last == "more")
        #expect(events.contains("pause"))
    }

    /// No new piece of sound arrives between finishing one hearing and being due for the next.
    @Test func aSlowHearingReportsThePauseWhenItFinishes() async {
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        let (calls, call) = AsyncStream<AsyncStream<Void>.Continuation>.makeStream()
        let (events, report) = AsyncStream<String>.makeStream()
        let pauses = Mutex<[Double]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { _ in
            let (wait, go) = AsyncStream<Void>.makeStream()
            call.yield(go)
            for await _ in wait {}
            return [Self.word]
        }) { news in
            switch news {
            case .level: report.yield("sound")
            case .quiet(let seconds): pauses.withLock { $0.append(seconds) }
            case .words: report.yield("heard")
            default: break
            }
        }
        let listening = Task { await ears.listen(to: sound) }
        var next = events.makeAsyncIterator(), engine = calls.makeAsyncIterator()
        play.yield([Float](repeating: 0.1, count: 4000) + [Float](repeating: 0, count: 2400))
        _ = await next.next()
        for i in 0..<9 {
            if i > 0 {
                play.yield([0])
                _ = await next.next()
            }
            let go = await engine.next()
            play.yield([Float](repeating: 0, count: 3200) + [Float](repeating: 0.1, count: 3200))
            #expect(await next.next() == "sound")
            go?.finish()
            #expect(await next.next() == "heard")
        }
        play.finish()
        await listening.value
        #expect(pauses.withLock { $0.contains(0.3) })
    }

    @Test func oneHearingCanGiveBackTheWholePauseWhenTheSoundStops() {
        var sound = Sound(), heard = Ears.Hearing()
        let words = [Word("Show", 0.08, 0.24)]
        sound.add([Float](repeating: 0.1, count: 6400))
        _ = heard.hear(words, at: 0.4, voice: 0.4)
        sound.add([Float](repeating: 0, count: 51200))
        _ = heard.hear(words, at: 0.6, voice: 0.4)
        #expect(heard.pauses(in: sound, asked: 0.6) == Ears.marks)
        for _ in 0..<5 {
            sound.add([Float](repeating: 0.1, count: 3200))
            #expect(heard.pauses(in: sound, asked: sound.now) == [0])
            _ = heard.hear(words, at: sound.now, voice: sound.voice!)
            let asked = sound.now
            #expect(heard.pauses(in: sound, asked: asked).isEmpty)
            sound.add([Float](repeating: 0, count: 4640))
            #expect(heard.pauses(in: sound, asked: asked).isEmpty)
            sound.add([Float](repeating: 0, count: 160))
            #expect(heard.pauses(in: sound, asked: asked) == [3])
        }
    }

    @Test func playCanBeOnlyTheFirstWord() throws {
        var sound = Sound(), heard = Ears.Hearing(), brain = Brain()
        let play = Control(id: 1, kind: .button, name: "Play")
        _ = brain.handle(.screen(Screen(version: 1, controls: [play]), after: nil))
        let first = [Word("play", 0.08, 0.32)]
        sound.add([Float](repeating: 0.1, count: 6400))
        _ = heard.hear(first, at: 0.4, voice: 0.4)
        sound.add([Float](repeating: 0, count: 18240))
        let firstResult = heard.hear(first, at: 0.6, voice: 0.4)
        let words = try #require(firstResult)
        let effects = brain.handle(.heard(words, at: 0.6))
        let ask = try #require(effects.compactMap { if case .ask(let ask) = $0 { ask } else { nil } }.first)
        _ = brain.handle(.picked(Pick(ask, .press(1), sure: 1, name: play.name)))
        let initial = heard.pauses(in: sound, asked: 0.6)
        #expect(initial == [Gate.pause, Gate.patience])
        for mark in initial { #expect(brain.handle(.quiet(mark)).isEmpty) }

        // The model has heard just the first forty milliseconds of the next word.
        sound.add([Float](repeating: 0.1, count: 640))
        let cut = sound.now
        #expect(heard.pauses(in: sound, asked: cut) == [0])
        _ = brain.handle(.quiet(0))
        sound.add([Float](repeating: 0.1, count: 1600))
        #expect(sound.voice == sound.now && sound.began >= cut)
        let secondResult = heard.hear(first, at: cut, voice: cut)
        let unchanged = try #require(secondResult)
        _ = brain.handle(.heard(unchanged, at: cut))
        let resumed = heard.pauses(in: sound, asked: cut)
        let actions = resumed.flatMap { brain.handle(.quiet($0)) }.compactMap {
            if case .perform(let step) = $0 { step.action } else { nil }
        }
        #expect(resumed.isEmpty && actions.isEmpty)
    }

    /// They have already begun to say "no, wait" when the model still hears only the old words.
    @Test func theFirstPartOfAWordDoesNotGiveBackThePause() {
        var sound = Sound(), heard = Ears.Hearing()
        let first = [Word("Show", 0.08, 0.24)]
        sound.add([Float](repeating: 0.1, count: 6400))
        sound.add([Float](repeating: 0, count: 51200))
        _ = heard.hear(first, at: 0.6, voice: 0.4)
        #expect(heard.pauses(in: sound, asked: 0.6) == Ears.marks)
        sound.add([Float](repeating: 0.015, count: 1600))
        #expect(heard.pauses(in: sound, asked: 3.7) == [0])
        for _ in 0..<3 {
            sound.add([Float](repeating: 0.015, count: 3200))
            _ = heard.hear(first, at: sound.now, voice: sound.now)
            #expect(heard.pauses(in: sound, asked: sound.now).isEmpty)
        }
        // Time at the microphone alone cannot make an earlier hearing long enough.
        sound.add([Float](repeating: 0.1, count: 3200))
        #expect(heard.pauses(in: sound, asked: 4.3).isEmpty)
        #expect(heard.pauses(in: sound, asked: 4.5).isEmpty)
        let no = first + [Word("no", 3.65, 4.2)]
        #expect(heard.hear(no, at: 4.5, voice: 4.5) == first)
        #expect(heard.pauses(in: sound, asked: 4.5).isEmpty)
        sound.add([Float](repeating: 0, count: 6400))
        #expect(heard.hear(no, at: 4.9, voice: 4.5) == no)
        #expect(heard.pauses(in: sound, asked: 4.9) == [0.3])
    }

    @Test func loudTypingDoesNotKeepStartingTheWaitOver() {
        var sound = Sound(), heard = Ears.Hearing()
        let words = [Word("Show", 0.08, 0.24)]
        sound.add([Float](repeating: 0.1, count: 6400))
        sound.add([Float](repeating: 0, count: 51200))
        _ = heard.hear(words, at: 3.6, voice: 0.4)
        #expect(heard.pauses(in: sound, asked: 3.6) == Ears.marks)
        sound.add([Float](repeating: 0.1, count: 1600))
        var asked = 3.6
        #expect(heard.pauses(in: sound, asked: asked) == [0])
        for i in 0..<100 {
            sound.add([Float](repeating: 0.1, count: i == 0 ? 3200 : 160))
            if heard.isDue(in: sound, asked: asked) {
                asked = sound.now
                _ = heard.hear(words, at: asked, voice: sound.voice!)
            }
            if heard.pauses(in: sound, asked: asked) == [3] {
                #expect(asked == 4.4)  // Half a second after the first hearing at 3.9.
                return
            }
        }
        Issue.record("The typing held up the request")
    }

    @Test func aWordInTheInterruptionStartsItsOwnPause() {
        var sound = Sound(), heard = Ears.Hearing()
        let first = [Word("Show", 0.08, 0.24)]
        sound.add([Float](repeating: 0.1, count: 6400))
        _ = heard.hear(first, at: 0.4, voice: 0.4)
        sound.add([Float](repeating: 0, count: 51200))
        _ = heard.hear(first, at: 0.6, voice: 0.4)
        #expect(heard.pauses(in: sound, asked: 0.6) == Ears.marks)
        // Even a soft word may be the start of a correction. The hearing already under way won't include it.
        sound.add([Float](repeating: 0.015, count: 3200))
        #expect(heard.pauses(in: sound, asked: 3.6) == [0])
        _ = heard.hear(first, at: 3.6, voice: 0.4)
        #expect(heard.pauses(in: sound, asked: 3.8).isEmpty)
        let more = first + [Word("more", 3.61, 3.78)]
        #expect(heard.hear(more, at: 3.8, voice: 3.8) == first)
        #expect(heard.pauses(in: sound, asked: 3.8).isEmpty)
        sound.add([Float](repeating: 0, count: 5600))
        #expect(heard.hear(more, at: 4.01, voice: 3.8) == more)
        #expect(heard.pauses(in: sound, asked: 4.01) == [0.3])
    }

    /// More sound comes in during the check. The answer can go ahead when the first check finishes, but not during the second.
    @Test func aSlowCheckDoesNotVouchForTheSoundAfterIt() {
        var sound = Sound(), heard = Ears.Hearing()
        let words = [Word("Show", 0.08, 0.24)]
        sound.add([Float](repeating: 0.1, count: 6400))
        _ = heard.hear(words, at: 0.4, voice: 0.4)
        sound.add([Float](repeating: 0, count: 51200))
        _ = heard.hear(words, at: 0.6, voice: 0.4)
        #expect(heard.pauses(in: sound, asked: 0.6) == Ears.marks)
        sound.add([Float](repeating: 0.1, count: 3200))
        #expect(heard.pauses(in: sound, asked: 3.8) == [0])
        sound.add([Float](repeating: 0.1, count: 11200))
        sound.add([Float](repeating: 0.1, count: 4800))
        _ = heard.hear(words, at: 4.5, voice: 4.5)
        #expect(heard.pauses(in: sound, asked: 4.5) == [3])
        #expect(heard.pauses(in: sound, asked: 4.8) == [0])
        _ = heard.hear(words + [Word("more", 4.55, 4.75)], at: 4.8, voice: 4.8)
        #expect(heard.pauses(in: sound, asked: 4.8).isEmpty)
    }

    /// All times are from the shortcut. The model finishes just as the room gets loud again.
    @Test func theRequestThatWaitedThroughTheTyping() throws {
        var brain = Brain(), sound = Sound(), heard = Ears.Hearing()
        var effects: [Brain.Effect] = [], steps: [Action] = []
        func send(_ event: Brain.Event) {
            for effect in brain.handle(event) {
                effects.append(effect)
                if case .perform(let step) = effect { steps.append(step.action) }
            }
        }
        func until(_ time: Double, _ level: Float = 0) {
            sound.add([Float](repeating: level, count: Int((time * Sound.rate).rounded()) - sound.samples.count))
        }
        func pause(_ asked: Double) -> [Double] {
            let marks = heard.pauses(in: sound, asked: asked)
            for mark in marks { send(.quiet(mark)) }
            return marks
        }
        let said = [Word("Open", 1.56, 1.92), Word("my", 1.94, 2.11), Word("X.", 2.16, 2.48)]
        func hear(_ at: Double, voice: Double) {
            if let words = heard.hear(said, at: at, voice: voice) { send(.heard(words, at: at)) }
        }
        send(.screen(Screen(version: 1, windowID: 1), after: nil))
        until(1.5)
        until(2.49, 0.1)
        _ = heard.hear(said, at: 2.4, voice: 2.4)
        until(2.6)
        hear(2.6, voice: 2.49)
        guard case .ask(let ask) = try #require(effects.last) else { Issue.record("Missing first question"); return }
        until(2.8)
        hear(2.8, voice: 2.49)
        #expect(pause(2.8) == [0.3])
        until(3.1)
        #expect(pause(2.8) == [0.6])
        until(6.5)
        #expect(pause(2.8) == [1.2, 3])
        until(8.4)  // The model is ready.
        until(16)   // It has read the menus and window.
        until(17.9)
        send(.picked(Pick(ask, .askWhich, sure: 0.1)))
        guard case .ask(let elsewhere) = try #require(effects.last) else { Issue.record("Missing question about other windows"); return }
        #expect(elsewhere.seeks)
        until(22.9)  // The list of other windows arrives.
        until(23.5)
        until(23.6, 0.1)
        #expect(pause(23.6) == [0])
        let web = Action.go(.web("X"))
        send(.picked(Pick(elsewhere, web, sure: 0.71, name: "web: X")))
        let before = effects.count
        send(.screen(Screen(version: 2, windowID: 2), after: nil))
        #expect(effects.count == before)
        #expect(steps.isEmpty)
        var asked = 23.6
        for time in [25.0, 27.1, 30.4, 32.8, 35.0, 38.1, 41.4, 44.6] {
            until(time - 0.1)
            until(time, 0.1)
            _ = pause(asked)
            hear(asked, voice: asked)
            _ = pause(asked)
            #expect(steps == [web])
            asked = time
        }
    }
}
