import Core
import FluidAudio
import Foundation
import Synchronization
import Testing
@testable import Ears

@Suite struct EarsTests {
    /// A motor and the rush of air around it. Both are loud enough for a peak alone to count as speech.
    private func fan(_ seconds: Double) -> [Float] {
        var seed: UInt32 = 1
        return (0..<Int(seconds * Sound.rate)).map { i in
            seed = seed &* 1664525 &+ 1013904223
            let hiss = Float(seed) / Float(UInt32.max) - 0.5
            return 0.018 * sin(Float(i) * 0.047) + 0.012 * hiss
        }
    }

    @Test func aFanDoesNotKeepThemTalking() {
        var sound = Sound()
        sound.add(fan(0.6))
        sound.add([Float](repeating: 0.09, count: 4800))
        sound.add(fan(0.8))
        #expect(abs((sound.voice ?? 0) - 0.9) < 0.04)
        sound.add([Float](repeating: 0.08, count: 1600))
        #expect(sound.voice == sound.now)
    }

    @Test func aLongWordDoesNotBecomeTheNoiseOfTheRoom() {
        var sound = Sound()
        sound.add(fan(0.6))
        sound.add((0..<16000).map { 0.1 * sin(Float($0) * 0.08) })
        #expect(sound.voice == sound.now)
        sound.add(fan(0.4))
        #expect(abs((sound.voice ?? 0) - 1.6) < 0.04)
    }

    /// Two syllables with a softer ending. A brief dip in the fan between them says little about the room.
    @Test(arguments: [Float(0), 0.15, 0.5, 1.3]) func quietAfterTheLastSyllable(noise: Float) {
        var sound = Sound(), heard = Ears.Hearing()
        let fan = fan(2)
        var pauses: [Double] = []
        for block in 0..<200 {
            let volume: Float = (40..<65).contains(block) ? 0.1 : (75..<110).contains(block) ? 0.055 : 0
            sound.add((0..<160).map { i in
                let at = block * 160 + i
                return volume * sin(Float(at) * 0.08) + (block == 70 ? 0 : noise * fan[at])
            })
            if block == 99 { _ = heard.hear([Word("Show", 0.4, 0.65)], at: sound.now, voice: sound.voice!) }
            if block == 123 { _ = heard.hear([Word("Show", 0.4, 0.65), Word("all", 0.75, 1.1)], at: sound.now, voice: sound.voice!) }
            if !heard.pauses(in: sound, asked: 1.24).isEmpty { pauses.append(sound.now) }
        }
        #expect(abs((sound.voice ?? 0) - 1.1) < 0.02)
        #expect(pauses.count == 2 && abs(pauses[0] - 1.4) < 0.02 && abs(pauses[1] - 1.7) < 0.02)
    }

    /// Below two seconds, the library believes Parakeet when it hears nothing in clear speech.
    @Test func shortSoundIsFilledUpWithSilence() {
        let short = [Float](repeating: 0.2, count: 9600), long = [Float](repeating: 0.2, count: 40000)
        #expect(Ears.filled(short) == short + [Float](repeating: 0, count: 22400))
        #expect(Ears.filled(long) == long)
        #expect(Ears.filled([]).count == 32000)
    }

    @Test func aSingleKnockIsNotSpeech() {
        var sound = Sound()
        sound.add([Float](repeating: 0, count: 8000) + [Float](repeating: 0.3, count: 320))
        #expect(sound.voice == nil)
    }

    /// A blank doesn't take back the request or make the next hearing start from scratch.
    @Test func whatWasHeardSurvivesAGap() {
        var heard = Ears.Hearing()
        let start = [Word("Open", 0.08, 0.32), Word("the", 0.32, 0.48)], all = start + [Word("list", 0.56, 0.88)]
        #expect(heard.hear(start, at: 0.6, voice: 0.6) == nil)
        #expect(heard.hear(all, at: 0.8, voice: 0.8) == start)
        #expect(heard.hear([], at: 1, voice: 1) == nil)
        #expect(heard.hear(all, at: 1.2, voice: 1.2) == all)
        #expect(heard.hear(start, at: 1.4, voice: 1.2) == nil)
        #expect(heard.hear([all[2]], at: 1.6, voice: 1.2) == nil)
        // Losing the first word and adding one at the end leaves just as many words.
        #expect(heard.hear([all[1], all[2], Word("now", 0.9, 1.1)], at: 1.7, voice: 1.2) == nil)
        #expect(heard.hear([], after: start, at: 1.8, voice: 1.2, isLast: true) == nil)
        #expect(heard.guess == all)
        #expect(heard.hear(all, at: 2, voice: 2) == all)
    }

    /// Writing two words as one can shorten every hearing from here on.
    @Test func aShorterReadingCountsTheSecondTime() {
        var heard = Ears.Hearing()
        let first = [Word("open", 0, 0.2), Word("note", 0.2, 0.4), Word("pad", 0.4, 0.6)]
        let together = [first[0], Word("notepad", 0.2, 0.6)]
        _ = heard.hear(first, at: 0.6, voice: 0.6)
        _ = heard.hear(first, at: 0.8, voice: 0.8)
        #expect(heard.hear(together, at: 1.2, voice: 0.8) == nil)
        let final = [Word("Open", 0, 0.2), Word("notepad.", 0.2, 0.7)]
        #expect(heard.hear(final, at: 1.4, voice: 0.8) == final)
        #expect(heard.hear([], at: 1.6, voice: 0.8) == nil)
        #expect(heard.hear([], at: 1.8, voice: 0.8) == [])
        #expect(heard.guess.isEmpty)
    }

    @Test func aWordHeardOnlyOnceCanGoAwayAtOnce() {
        var heard = Ears.Hearing()
        let word = [Word("Yeah.", 0.1, 0.3)]
        #expect(heard.hear(word, at: 0.5, voice: 0.3) == word)
        #expect(heard.hear([], at: 0.7, voice: 0.3) == [])
        #expect(heard.guess.isEmpty)
        #expect(heard.hear(word, at: 1, voice: 1) == nil)
    }

    @Test func theWholeHearingCountsAndThePauseIsOnTime() {
        var heard = Ears.Hearing(), sound = Sound(), shown: [Word] = []
        sound.add([Float](repeating: 0.1, count: 6400))
        let go = [Word("Go", 0, 0.1), Word("to", 0.1, 0.2)], good = [Word("Good", 0, 0.2)]
        let long = Word("harborly.", 0.2, 0.4), short = Word("harbor.", 0.2, 0.4)
        for (i, reading) in [go + [long], go + [short], go, good + [short], go + [short], good + [long]].enumerated() {
            sound.add([Float](repeating: 0, count: i == 0 ? 2240 : 1600))
            if let words = heard.hear(reading, at: sound.now, voice: 0.4) { shown = words }
            if i > 0 { #expect(shown == go + [short], "Hearing \(i + 1)") }
        }
        let pauses = heard.pauses(in: sound, asked: sound.now)
        #expect(heard.guess == shown && !heard.needsAnother && pauses == [0.3, 0.6])
    }

    @Test func aWholeWordWinsATieAndThenBeatsTwoDifferentEndings() {
        var heard = Ears.Hearing()
        let start = [Word("the", 0, 0.1), Word("whole", 0.1, 0.2)]
        let month = start + [Word("month.", 0.2, 0.4)]
        _ = heard.hear(start + [Word("mon", 0.2, 0.36)], at: 0.54, voice: 0.4)
        let second = heard.hear(month, at: 0.75, voice: 0.4)
        #expect(second == month)
        let last = heard.hear(start + [Word("months", 0.2, 0.41)], at: 0.96, voice: 0.4, isLast: true)
        #expect((last ?? second) == month && heard.guess == month && heard.pending == nil)
    }

    @Test func theLastWordCanMovePastTheEndOfTheFirstHearing() {
        var heard = Ears.Hearing()
        let first = [Word("Turn", 1.8, 2), Word("it", 2, 2.18)]
        let early = first + [Word("left.", 2.32, 2.38)], late = first + [Word("left.", 2.40, 2.56)]
        _ = heard.hear(early, at: 2.39, voice: 2.25)
        _ = heard.hear(early, at: 2.59, voice: 2.25)
        _ = heard.hear(late, at: 2.79, voice: 2.25, isLast: true)
        #expect(heard.guess.map(\.text) == ["Turn", "it", "left."])
    }

    @Test func aWordCanCrossTheEdgeEveryOtherHearing() {
        var heard = Ears.Hearing()
        for (i, first) in ["turn", "turn", "turn", "burn", "turn", "return"].enumerated() {
            let start = i.isMultiple(of: 2) ? 0.48 : 0.56
            _ = heard.hear([Word(first, 0.1, 0.35), Word("left", start, start + 0.06)], at: 0.54 + Double(i) * 0.1, voice: 0.4)
            #expect(heard.guess.map(\.text) == ["turn", "left"])
        }
    }

    @Test func aSoftWordJustAfterTheEdgeWinsATie() {
        var heard = Ears.Hearing()
        let first = [Word("dark", 0.1, 0.4)], more = first + [Word("blue", 0.55, 0.7)]
        _ = heard.hear(first, at: 0.54, voice: 0.4)
        let second = heard.hear(more, at: 0.75, voice: 0.4)
        #expect(second == more)
    }

    @Test func laterWordsBeginWhereTheWinningReadingEnds() {
        var heard = Ears.Hearing()
        let first = [Word("dark", 0.1, 0.4)], more = first + [Word("blue", 0.8, 1)]
        let now = Word("now", 1.03, 1.14)
        _ = heard.hear(first, at: 0.54, voice: 0.4)
        _ = heard.hear(more, at: 1, voice: 0.4)
        _ = heard.hear(more, at: 1.1, voice: 0.4)
        let last = heard.hear([Word("park", 0.1, 0.4), Word("blew", 0.85, 0.99), now], at: 1.2, voice: 0.4)
        #expect(last == more + [now])
    }

    @Test func aWordThatMovesPastTheAllowanceAndARealRepetition() {
        var heard = Ears.Hearing()
        let first = [Word("say", 0.1, 0.4)], once = first + [Word("go", 0.77, 0.86)]
        let later = Word("go", 0.94, 1.04)
        _ = heard.hear(first, at: 0.54, voice: 0.4)
        _ = heard.hear(once, at: 0.88, voice: 0.4)
        _ = heard.hear(once, at: 0.94, voice: 0.4)
        var twice = heard
        _ = heard.hear([Word("stay", 0.1, 0.4), later], at: 1.1, voice: 0.4)
        _ = twice.hear([Word("stay", 0.1, 0.4), once[1], later], at: 1.1, voice: 0.4)
        #expect(heard.guess == once)
        #expect(twice.guess == once + [later])
    }

    @Test(arguments: [0.67, 0.84 - 1 / Sound.rate, 0.84, 0.87]) func aSoftWordOnlyBypassesTheVoteBeyondTheAllowance(start: Double) {
        var heard = Ears.Hearing()
        let first = [Word("dark", 0.1, 0.4)], other = [Word("park", 0.1, 0.4)], more = [Word("blue", start, 0.95)]
        _ = heard.hear(first, at: 0.54, voice: 0.4)
        _ = heard.hear(first, at: 0.75, voice: 0.4)
        let added = heard.hear(other + more, at: 0.96, voice: 0.4)
        if start < 0.84 {
            #expect(added == nil && heard.guess == first)
            return
        }
        #expect(added == first + more)
        var continued = heard
        let correction = first + more + [Word("no", 0.97, 1.04), Word("wait", 1.04, 1.15)]
        let next = continued.hear(correction, at: 1.17, voice: 0.4)
        #expect(next == correction)
        let gone = heard.hear(first, at: 1.17, voice: 0.4)
        #expect(gone == first)
    }

    @Test func theFirstHearingCountsAtExactlyTwelveHundredthsOfSilence() {
        var sound = Sound(), early = Ears.Hearing(), heard = Ears.Hearing()
        let words = [Word("next", 0.1, 0.43)]
        sound.add([Float](repeating: 0.1, count: 7200))
        sound.add([Float](repeating: 0, count: 1919))
        let before = early.hear(words, at: sound.now, voice: sound.voice!)
        sound.add([0])
        let end = sound.now, onTime = heard.hear(words, at: end, voice: sound.voice!)
        #expect(before == nil && onTime == words)
        sound.add([Float](repeating: 0, count: 3040))
        let due = heard.isDue(in: sound, asked: end)
        #expect(!due)
        let pauses = heard.pauses(in: sound, asked: sound.now)
        #expect(pauses == [0.3])
    }

    @Test func anOlderWinnerDoesNotMakeTwoNewHearingsWaitForAThird() {
        var heard = Ears.Hearing()
        let red = Word("red", 0, 0.2), ball = Word("ball", 0.2, 0.4)
        _ = heard.hear([red, ball], at: 0.54, voice: 0.4)
        _ = heard.hear([red, Word("bell", 0.2, 0.4)], at: 0.75, voice: 0.4)
        let third = heard.hear([ball], at: 0.96, voice: 0.4)
        #expect(third == [red, ball])
        let fourth = heard.hear([ball], at: 1.17, voice: 0.4)
        #expect(fourth == [ball] && !heard.needsAnother)
    }

    @Test func aCorrectionHeardTwiceWhileSpeakingStillCountsTwice() {
        var heard = Ears.Hearing()
        let red = [Word("red", 0, 0.2)], blue = [Word("blue", 0, 0.2)]
        _ = heard.hear(red, at: 0.4, voice: 0.4)
        _ = heard.hear(red, at: 0.6, voice: 0.6)
        _ = heard.hear(blue, at: 0.8, voice: 0.8)
        let changed = heard.hear(blue, at: 1, voice: 1)
        let blank = heard.hear([], at: 1.2, voice: 1.2)
        #expect(changed == blue && blank == nil && heard.needsAnother && heard.guess == blue)
    }

    @Test func newSpeechAndACutEachStartAfresh() {
        var heard = Ears.Hearing()
        let first = [Word("Send", 0, 0.4)], no = first + [Word("no", 0.8, 0.92)], wait = no + [Word("wait", 1, 1.15)]
        _ = heard.hear(first, at: 0.54, voice: 0.4)
        _ = heard.hear(first, at: 0.75, voice: 0.4)
        var cut = heard
        let speaking = heard.hear(no, at: 0.92, voice: 0.92)
        let stopped = heard.hear(wait, at: 1.3, voice: 1.15)
        #expect(speaking == first && stopped == wait)
        let after = cut.hear([Word("it", 0.32, 0.4)], after: first, from: 0.3, at: 0.96, voice: 0.4)
        #expect(after == first + [Word("it", 0.32, 0.4)])
    }

    /// If the last hearing is the first to disagree, check it once more. If they still disagree, stop with the last good reading.
    @Test func aSlipAtTheEndGetsOneMoreHearing() {
        let words = [Word("Show", 0.04, 0.18), Word("all", 0.2, 0.4)]
        var heard = Ears.Hearing(), sound = Sound()
        sound.add([Float](repeating: 0.1, count: 6400))
        _ = heard.hear(words, at: 0.4, voice: 0.4)
        _ = heard.hear(words, at: 0.55, voice: 0.4)
        sound.add([Float](repeating: 0, count: 9920))
        #expect(heard.hear([], at: 1.02, voice: 0.4) == nil)
        #expect(heard.pauses(in: sound, asked: 1.02).isEmpty)
        sound.add([Float](repeating: 0, count: 3360))
        #expect(heard.isDue(in: sound, asked: 1.02))
        var confirmed = heard
        #expect(confirmed.hear([], at: 1.23, voice: 0.4) == [])
        #expect(heard.hear([words[0]], at: 1.23, voice: 0.4) == nil)
        #expect(heard.guess == words && heard.pauses(in: sound, asked: 1.23) == [0.3, 0.6])
        sound.add([Float](repeating: 0, count: 48000))
        #expect(!heard.isDue(in: sound, asked: 1.23) && !confirmed.isDue(in: sound, asked: 1.23))
        #expect(heard.pauses(in: sound, asked: 1.23) == [1.2, 3])
    }

    /// Play each sound through the same schedule with different guesses and different waits for an answer.
    @Test func everyRequestGetsItsPauses() {
        var seed: UInt64 = 7
        func next(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % count
        }
        let phrases = ["open the list", "", "open", "open the list again", "show the list", "Open the list?"]
        let readings = phrases.map { phrase in
            phrase.split(separator: " ").enumerated().map { Word(String($1), Double($0) * 0.1, Double($0 + 1) * 0.1) }
        }
        let marks = [0.3, 0.6, 1.2, 3.0]
        var withWords = 0, extra = 0
        for _ in 0..<64 {
            var sound = Sound(), pieces: [Sound] = []
            let length = 40 + next(75)
            for block in 0..<length {
                let voice = block >= length - 5 || next(4) != 0
                let volume = voice ? 0.04 + Float(next(10)) * 0.01 : 0.001
                sound.add([Float](repeating: volume, count: 160))
                pieces.append(sound)
            }
            let end = sound.now
            var quiet = 320
            while quiet > 0 {
                let blocks = min(quiet, 1 + next(8))
                quiet -= blocks
                sound.add([Float](repeating: Float(next(5)) * 0.001, count: blocks * 160))
                pieces.append(sound)
            }
            for _ in 0..<64 {
                let start = seed
                var heard = Ears.Hearing(), shown: [Word] = [], pauses: [Double] = []
                var asked = 0.0, voice = 0.0, ready: Double?, reading = readings[0]
                for piece in pieces {
                    if ready == nil, heard.isDue(in: piece, asked: asked) {
                        if asked >= end + Ears.after { extra += 1 }
                        (asked, voice, ready) = (piece.now, piece.voice!, piece.now + Double(next(26)) / 100)
                    }
                    if let at = ready, piece.now >= at {
                        if next(4) != 0 { reading = readings[next(readings.count)] }
                        if let words = heard.hear(reading, at: asked, voice: voice) { shown = words }
                        ready = nil
                    }
                    let new = heard.pauses(in: piece, asked: asked)
                    guard piece.now >= end || new.isEmpty else {
                        Issue.record("Seed \(start), pause \(new) at \(piece.now) before the voice stopped at \(end)")
                        return
                    }
                    pauses += new
                }
                if !shown.isEmpty { withWords += 1 }
                guard ready == nil, !heard.needsAnother, pauses == marks || shown.isEmpty && marks.starts(with: pauses) else {
                    Issue.record("Seed \(start), voice ended at \(end), last asked at \(asked), \(shown.count) words, pauses \(pauses)")
                    return
                }
            }
        }
        #expect(withWords > 0 && withWords < 4096 && extra > 0)
    }

    /// A newer guess can disagree from the first letter. Until the second hearing there is nothing new to tell.
    @Test func aDifferentFirstWordDoesNotEraseTheRequest() {
        var heard = Ears.Hearing()
        let first = [Word("Trap", 0.1, 0.5)], last = [Word("Trash", 0.1, 0.75)]
        _ = heard.hear(first, at: 0.5, voice: 0.5)
        #expect(heard.hear(first, at: 0.65, voice: 0.65) == first)
        #expect(heard.hear(last, at: 0.8, voice: 0.8) == nil)
        #expect(heard.hear(last, at: 1, voice: 1) == last)
    }

    /// Hearing an earlier word more clearly must not leave the ears deaf to everything after it.
    @Test func aCorrectionCanComeWithMoreWords() {
        var heard = Ears.Hearing()
        let first = [Word("Turn", 0, 0.2), Word("in", 0.2, 0.4)]
        let more = [first[0], Word("on", 0.2, 0.4), Word("the", 0.4, 0.6), Word("lamp", 0.6, 1)]
        for at in [0.4, 0.6, 0.8] { _ = heard.hear(first, at: at, voice: at) }
        #expect(heard.hear(more, at: 1, voice: 1) == nil)
        #expect(heard.hear(more, at: 1.2, voice: 1.2) == more)
    }

    @Test func theLastWordCanStillChange() {
        var heard = Ears.Hearing()
        let start = [Word("To", 0.1, 0.2)], first = start + [Word("trap", 0.3, 0.6)], last = start + [Word("trash", 0.3, 0.8)]
        _ = heard.hear(first, at: 0.6, voice: 0.6)
        #expect(heard.hear(first, at: 0.8, voice: 0.8) == first)
        #expect(heard.hear(last, at: 0.95, voice: 0.8) == last)
        let madeUp = last + [Word("more", 1.1, 1.2)]
        _ = heard.hear(madeUp, at: 1.4, voice: 0.8)
        _ = heard.hear(madeUp, at: 1.6, voice: 0.8)
        #expect(heard.hear(last, at: 1.8, voice: 0.8) == last)
    }

    /// The first pause may fall while the last hearing is still being worked out, or that hearing can be blank.
    @Test func theLastWordComesBeforeThePause() {
        var sound = Sound(), heard = Ears.Hearing()
        sound.add([Float](repeating: 0.1, count: 6400))
        let first = [Word("Show", 0, 0.2)], all = first + [Word("more", 0.24, 0.4)]
        _ = heard.hear(first, at: 0.2, voice: 0.2)
        _ = heard.hear(all, at: 0.4, voice: 0.4)
        sound.add([Float](repeating: 0, count: 5120))
        #expect(heard.pauses(in: sound, asked: 0.54).isEmpty)
        _ = heard.hear([], at: 0.54, voice: 0.4)
        #expect(heard.pauses(in: sound, asked: 0.54).isEmpty)
        #expect(heard.hear(all, at: 0.72, voice: 0.4) == all)
        #expect(heard.pauses(in: sound, asked: 0.72) == [0.3])
        sound.add([Float](repeating: 0, count: 4800))
        #expect(heard.pauses(in: sound, asked: 0.72) == [0.6])
        // They start again before another hearing is ready.
        sound.add([Float](repeating: 0, count: 6400))
        sound.add([Float](repeating: 0.1, count: 1600))
        #expect(heard.pauses(in: sound, asked: sound.now) == [0])
    }

    /// A soft last word sounds like a voice in the background until the next hearing brings it in.
    @Test func quietVoicesStillGetHeard() {
        var sound = Sound(), heard = Ears.Hearing()
        let first = [Word("Show", 0.1, 0.26)], all = first + [Word("more", 0.6, 0.78)]
        sound.add([Float](repeating: 0.1, count: 6400))
        _ = heard.hear(first, at: 0.4, voice: 0.4)
        sound.add([Float](repeating: 0.001, count: 3200))
        _ = heard.hear(first, at: 0.6, voice: 0.4)
        sound.add([Float](repeating: 0.015, count: 3040))
        #expect(heard.pauses(in: sound, asked: 0.6).isEmpty)
        sound.add([Float](repeating: 0.015, count: 160))
        #expect(heard.hear(all, at: 0.8, voice: 0.8) == first)
        #expect(heard.pauses(in: sound, asked: 0.8).isEmpty)
        sound.add([Float](repeating: 0, count: 5120))
        #expect(heard.hear(all, at: 0.94, voice: 0.8) == all)
        #expect(heard.pauses(in: sound, asked: 0.94) == [0.3])
    }

    /// The last mark can move to the end of every hearing while the sound of other voices rises and falls.
    @Test func aMarkDoesNotEndThePause() {
        var sound = Sound(), heard = Ears.Hearing(), pauses: [Double] = [], shown: [Word] = []
        for i in 1...7 {
            let volume: Float = i <= 2 ? 0.1 : i.isMultiple(of: 2) ? 0.015 : 0.001
            sound.add([Float](repeating: volume, count: 3200))
            let word = Word(i.isMultiple(of: 2) ? "Show?" : "show.", 0, sound.now)
            if let words = heard.hear([word], at: sound.now, voice: sound.voice!) {
                if !pauses.isEmpty { #expect(words == shown) }
                shown = words
            }
            pauses += heard.pauses(in: sound, asked: sound.now)
        }
        #expect(sound.voice == 1.2)
        #expect(pauses == [0.3, 0.6])
        sound.add([Float](repeating: 0.1, count: 3200))
        let more = shown + [Word("more", 1.4, 1.6)]
        _ = heard.hear(more, at: 1.6, voice: 1.6)
        #expect(heard.pauses(in: sound, asked: 1.6) == [0])
        #expect(heard.hear(more, at: 1.8, voice: 1.8) == more)
    }

    /// The last microphone can take a second to close. Whoever lets go in that time must not leave the next one on.
    @Test func whoeverLetsGoBeforeItOpensIsNotHeard() async {
        let news = Mutex<[String]>([]), ears = Ears(folder: URL(filePath: "/nowhere")) { new in news.withLock { $0.append("\(new)") } }
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        play.yield([Float](repeating: 0.5, count: 1600))
        play.finish()
        await ears.close(2)
        await ears.finish(2)
        await ears.finish(1)  // An older release can arrive last.
        news.withLock { $0 = [] }
        await ears.open(2, sound: sound)
        #expect(news.withLock { $0 } == ["over"])
    }

    @Test func lettingGoInSilenceDoesNotNeedTheModel() async {
        let (began, ready) = AsyncStream<Void>.makeStream(), news = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere")) { new in
            if case .open(true) = new { ready.finish() }
            if case .trouble = new { news.withLock { $0.append("trouble") } }
            if case .over = new { news.withLock { $0.append("over") } }
        }
        let (sound, play) = AsyncStream<[Float]>.makeStream()
        await ears.close(1)
        let listening = Task { await ears.open(1, sound: sound) }
        play.yield([Float](repeating: 0, count: 1600))
        for await _ in began {}
        await ears.finish(1)
        play.finish()
        await listening.value
        #expect(news.withLock(\.self) == ["over"])
    }

    /// What the last request used up says nothing about the first words of the next one.
    @Test func aLateCutDoesNotForgetTheNextRequest() async {
        let ears = Ears(folder: URL(filePath: "/nowhere")) { _ in }
        await ears.close(1)
        await ears.close(2)
        await ears.open(2, sound: AsyncStream { $0.finish() })
        await ears.forget(before: 9, for: 1)
        #expect(await ears.used == 0)
        await ears.forget(before: 0.6, for: 2)
        #expect(await ears.used == 0.6)
    }

    // MARK: what is made up

    private typealias Piece = (text: String, start: Double, sure: Float)

    private func words(_ pieces: [Piece], in length: Double, voice: Double) -> String {
        let all = pieces.map { TokenTiming(token: $0.text, tokenId: 0, startTime: $0.start, endTime: $0.start + 0.08, confidence: $0.sure) }
        return Ears.words(all, in: length, voice: voice, from: 0).map(\.text).joined(separator: " ")
    }

    /// Somebody said "Undo that" and nothing else. This is what the library made of the quiet after it, 0.4 and 0.8 seconds later.
    @Test func quietIsNoWords() {
        let said: [Piece] = [(" Und", 0.24, 0.79), ("o", 0.56, 1), (" that", 0.88, 0.98)]
        #expect(words(said + [("'", 1.2, 0.16), ("s", 1.28, 0.95), (" a", 1.28, 0.09), (" little", 1.36, 0.08), (" bit", 1.36, 0.74), (" more", 1.36, 0.27)], in: 1.46, voice: 1.1) == "Undo that")
        #expect(words(said + [("'", 1.68, 0.17), ("s", 1.68, 0.96), (" a", 1.76, 0.1), (" good", 1.76, 0.07), (" ide", 1.76, 0.15), ("a", 1.76, 1), (".", 1.76, 0.82)], in: 1.87, voice: 1.1) == "Undo that")
    }

    @Test func theAddedSilenceCannotStartARequest() {
        #expect(words([("Send", 1.6, 1)], in: 0.72, voice: 0.4).isEmpty)
        #expect(words([(".", 1.6, 1)], in: 0.72, voice: 0.4).isEmpty)
    }

    /// A period in the added silence must not put the question later than the answer.
    @Test func theSilenceAtTheEndDoesNotDelayAnAnswer() {
        let pieces = [TokenTiming(token: " Send", tokenId: 0, startTime: 0.16, endTime: 0.4, confidence: 1),
                      TokenTiming(token: ".", tokenId: 1, startTime: 1.76, endTime: 1.84, confidence: 1)]
        let words = Ears.words(pieces, in: 0.72, voice: 0.4, from: 0)
        var brain = Brain()
        _ = brain.handle(.screen(Screen(version: 1, controls: [Control(id: 1, kind: .button, name: "Send")]), after: nil))
        _ = brain.handle(.heard(words, at: 0.72))
        _ = brain.handle(.quiet(Gate.patience))
        #expect(brain.isAsking)
        _ = brain.handle(.heard(words + [Word("send", 1.4, 1.6), Word("it", 1.6, 1.8)], at: 1.9))
        let effects = brain.handle(.quiet(Gate.patience))
        #expect(effects.contains { if case .perform(let step) = $0 { step.action == .press(1) } else { false } })
    }

    /// The library writes the rest of a sentence down that it only expects.
    @Test func whatNobodyHasSaidYetIsNoWord() {
        #expect(words([(" Oh", 0.32, 0.9), (" no", 0.48, 0.9), ("'", 0.88, 0.18), ("m", 0.88, 0.6), (" not", 0.88, 0.21), (" sure", 0.88, 1), (".", 0.88, 0.34)], in: 0.97, voice: 0.97) == "Oh no")
        #expect(words([(" How", 0.32, 0.9), (" much", 0.48, 0.9), (" is", 0.64, 0.99), (" it", 0.64, 0.99), ("?", 0.64, 0.8)], in: 0.76, voice: 0.76) == "How much")
    }

    /// But the end of a word that it is sure of is real, and so are the mark after it and soft last letters after the end of the voice.
    @Test func theEndOfAWordStays() {
        #expect(words([(" ex", 0.8, 0.72), ("p", 0.88, 0.79), ("ens", 0.96, 0.98), ("ive", 1.04, 1), ("?", 1.04, 0.77)], in: 1.17, voice: 1.16) == "expensive?")
        #expect(words([(" this", 1.7, 1), (" Thurs", 1.92, 1), ("day", 2.08, 1), (".", 2.56, 0.6)], in: 2.7, voice: 1.93) == "this Thursday.")
    }

    /// "Turn on the lamp", said with the voice going up at the end. As a question it would only get an answer.
    @Test func aRaisedVoiceIsNoQuestion() {
        #expect(words([(" Turn", 0.3, 1), (" on", 0.5, 1), (" the", 0.6, 1), (" lamp", 0.7, 1), ("?", 1.2, 0.55)], in: 1.4, voice: 0.95) == "Turn on the lamp.")
        #expect(words([(" How", 0.3, 1), (" long", 0.5, 1), ("?", 1.2, 0.75)], in: 1.4, voice: 0.8) == "How long?")
    }

    /// "Open the trap" while somebody is in the middle of "trash". The marks move around until the sentence is over.
    @Test func whileSomebodyIsTalkingAWordCountsTheSecondTime() {
        func said(_ text: String) -> [Word] { text.split(separator: " ").enumerated().map { Word(String($0.element), Double($0.offset), Double($0.offset) + 0.5) } }
        #expect(Ears.agreed(said("Open the trap."), said("Open")) == said("Open"))
        #expect(Ears.agreed(said("Open the trash"), said("Open the trap.")) == said("Open the"))
        #expect(Ears.agreed(said("Open the trash and"), said("open the trash.")) == said("Open the trash"))
        #expect(Ears.agreed(said("Okay."), []).isEmpty && Ears.agreed([], said("Okay.")).isEmpty)
    }

    /// The sound of a long dictation is cut now and then. What is left of it begins with a few words that are known already.
    @Test func whatIsHeardAgainAfterACutCountsOnce() {
        func said(_ text: String, from start: Double) -> [Word] { text.split(separator: " ").enumerated().map { Word(String($1), start + Double($0) * 0.4, start + Double($0) * 0.4 + 0.3) } }
        func joined(_ kept: [Word], _ found: [Word]) -> String { Ears.joined(kept, found).map(\.text).joined(separator: " ") }
        let kept = said("and under the bridge and I", from: 6)
        for late in [-0.15, 0, 0.05, 0.2, 0.3] { #expect(joined(kept, said("Bridge and I promised them", from: 7.2 + late)) == "and under the bridge and I promised them", "\(late)") }
        // It can be heard in another way now, or not at all.
        #expect(joined(said("starts at eleven", from: 6), said("At 11 instead", from: 6.4)) == "starts at eleven instead" && joined(kept, said("Bridge promised them", from: 7.2 + 0.8).dropFirst().map { $0 }) == "and under the bridge and I promised them")
        // Somebody really says it twice, before the cut or after it.
        #expect(joined(said("I know that that", from: 6), said("That that is", from: 6.8)) == "I know that that is" && joined(said("I know that", from: 6), said("Know that that is", from: 6.4)) == "I know that that is")
        #expect(joined([], said("Open the list", from: 0)) == "Open the list" && joined(kept, []) == "and under the bridge and I")
    }
}

extension EarsTests {
    @Test func theSecondWordCanBeCloserThanTheFirst() {
        var heard = Ears.Hearing()
        let start = [Word("say", 0.1, 0.4)], once = start + [Word("go", 0.80, 0.86)]
        let first = Word("go", 0.65, 0.76), again = Word("go", 0.87, 1.01)
        _ = heard.hear(start, at: 0.54, voice: 0.4)
        _ = heard.hear(once, at: 0.88, voice: 0.4)
        _ = heard.hear(once, at: 0.94, voice: 0.4)
        _ = heard.hear([Word("stay", 0.1, 0.4), first, again], at: 1.1, voice: 0.4)
        #expect(heard.guess == once + [again])
    }
}
