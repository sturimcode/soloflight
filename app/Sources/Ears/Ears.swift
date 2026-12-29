import Core
import FluidAudio
import Foundation

typealias MicrophoneStream = AsyncStream<([Float], Bool)>

protocol SoundSource: AnyObject, Sendable {
    func start() -> MicrophoneStream
    func stop()
    func waitForStop() async
    /// What was heard so far, and until when the words have been dealt with.
    func heard(_ sound: Sound, through used: Double)
}

/// Listens, turns speech into words, and says how long it has been quiet.
///
/// Five times a second it hears the last stretch again, because Parakeet often corrects a word once it
/// knows what comes after. While somebody is talking, a word only counts when it was heard twice in a row.
public actor Ears {
    public enum InputKind: String, Sendable { case bluetooth, usb, builtIn = "built-in", virtual, other }

    public enum News: Sendable {
        case ready
        case started(asked: ContinuousClock.Instant, at: ContinuousClock.Instant)
        case noSound(String?)
        case silent(InputKind, after: Double, builtIn: Bool)
        case echo(String)
        case firstHearing(Double)
        /// Whether sound is coming in. A headset can take a few seconds to switch on, and nobody hears what is said before.
        case open(Bool)
        /// Everything heard lately, and the moment the hearing ended.
        case words([Word], at: Double)
        /// Nobody has said anything for this many seconds. 0 means somebody is talking again.
        case quiet(Double)
        /// 0 to 1, a hundred times a second.
        case level(Float)
        /// `finish` was called and everything has been heard.
        case over
        case trouble(Trouble)
    }

    /// How often to hear again, how long to go on after the voice stops, and when to cut a long sentence.
    static let every = 0.2, after = 0.6, longest = 12.0
    /// How much to hear again of what was said before.
    static let again = 2.0
    /// Some short sounds come back from Parakeet without a single word, even though somebody is clearly talking, most of all when the sound ends in the middle of a word.
    /// FluidAudio notices that and asks again in other ways, but only for sounds of two seconds or more. Silence at the end takes no extra time, since the model always gets fifteen seconds.
    static let shortest = 2.0
    static let marks = [0.3, 0.6, 1.2, 3.0]
    private static let rest = 0.1

    private let folder: URL
    private let tell: @Sendable (News) -> Void
    typealias Engine = @Sendable ([Float]) async throws -> [TokenTiming]
    private var engine: Engine?
    private var loading: Task<AsrManager, any Error>?
    private var microphone: (any SoundSource)?
    private var wasAllowed = false

    private var sound = Sound()
    private var heard = Hearing()
    /// Words from sound that was dropped during a long sentence or a long wait.
    private var kept: [Word] = []
    /// With only the noise of the room to go on, the model makes words of it. Let it hear the end of the sentence too.
    private var before: [Float] = []
    private var hearing: Task<Void, Never>?
    private var isFirst = true
    private var asked = 0.0
    private(set) var used = 0.0
    /// Goes up every time listening starts, so a late hearing from before is ignored.
    private var turn = 0
    private var isLast = false, isListening = false
    /// The newest wish for the microphone to open or close. An older one can still come in after it, or be waiting for permission.
    private var wish = 0
    /// The newest wish that nothing more will be said for.
    private var finished = 0

    public init(folder: URL, tell: @escaping @Sendable (News) -> Void) { (self.folder, self.tell) = (folder, tell) }

    init(folder: URL, engine: @escaping Engine, tell: @escaping @Sendable (News) -> Void) { (self.folder, self.engine, self.tell) = (folder, engine, tell) }

    /// Loads the speech model. The first time on a new Mac takes longest.
    @discardableResult public func wake() async -> Bool {
        // Loading the model must leave the ears free to open the microphone.
        let work = loading ?? Task.detached(priority: .userInitiated) { [folder] in
            let new = AsrManager(models: try AsrModels.loadLocal(from: folder, version: .v3))
            var state = TdtDecoderState.make()
            _ = try await new.transcribe([Float](repeating: 0, count: 16000), decoderState: &state, language: .english)  // The first run is slow.
            return new
        }
        loading = work
        do {
            let model = try await work.value
            engine = { samples in
                var state = TdtDecoderState.make()
                return try await model.transcribe(samples, decoderState: &state, language: .english).tokenTimings ?? []
            }
            tell(.ready)
        } catch {
            loading = nil
            tell(.trouble(.noModel))
        }
        return engine != nil
    }

    /// Opens the microphone and listens until `close` or `finish`. Comes after a `close` with the same number, and does nothing when there is a newer one.
    /// `sound` plays a recording instead.
    public func open(_ wish: Int, from time: Double = 0, sound: AsyncStream<[Float]>? = nil, previouslyAllowed: Bool = false) async {
        await open(wish, from: time, sound: sound, microphone: nil, previouslyAllowed: previouslyAllowed, check: Microphone.isAllowed)
    }

    func open(_ wish: Int, from time: Double, sound: AsyncStream<[Float]>? = nil, microphone input: (any SoundSource)?, previouslyAllowed: Bool = false, check: @Sendable () async -> Bool) async {
        guard microphone == nil, wish == self.wish else { return }
        guard wish != finished else { return tell(.over) }  // They let go before it was open.
        if let sound { return await listen(to: sound, from: time) }
        let new = input ?? Microphone(tell: tell)
        microphone = new
        defer { if microphone === new { microphone = nil } }
        // The stream keeps the first sound to itself until the new answer comes back.
        let pieces = previouslyAllowed || wasAllowed ? new.start() : nil
        let isAllowed = await check()
        guard wish == self.wish, wish != finished, microphone === new else { return }
        wasAllowed = isAllowed
        guard isAllowed else {
            if pieces != nil { new.stop(); await new.waitForStop() }
            return tell(.trouble(.noMicrophone))
        }
        await listen(to: pieces ?? new.start(), from: time)
        if microphone === new, !isLast { new.stop() }
        await new.waitForStop()
        // Nobody closed it, so there is no microphone, or it went away.
        if wish == self.wish, !isLast { tell(.trouble(.micBusy)) }
    }

    /// Every start and every stop has a number of its own, and the newest one counts.
    public func close(_ wish: Int) async {
        guard wish > self.wish else { return }
        self.wish = wish
        // A hearing that is still going on is about something nobody wants any more.
        (turn, isListening) = (turn + 1, false)
        let closing = microphone
        closing?.stop()
        endEcho()
        microphone = nil
        tell(.level(0))
        await closing?.waitForStop()
    }

    /// Nothing more will be said. Hears what is left right away instead of waiting for a silence.
    public func finish(_ wish: Int) {
        guard wish >= self.wish, wish > finished else { return }
        finished = wish
        guard wish == self.wish else { return }
        isLast = true
        microphone?.stop()
        if !isListening { tell(.over) }
    }

    /// Words from before this moment have been dealt with.
    public func forget(before time: Double, for wish: Int) { if wish == self.wish { used = max(used, time) } }

    /// Listens to sound from anywhere, as long as it comes at 16,000 samples a second. Recordings go through here too.
    public func listen(to pieces: AsyncStream<[Float]>, from time: Double = 0, waits: Bool = false) async {
        await listen(to: pieces.map { ($0, false) }, from: time, waits: waits)
    }

    private func listen(to pieces: some AsyncSequence<([Float], Bool), Never>, from time: Double, waits: Bool = false) async {
        turn += 1
        let turn = turn
        (isListening, isFirst) = (true, true)
        defer { if turn == self.turn { isListening = false; endEcho() } }
        (sound, heard, kept, before, asked, used, hearing, isLast) = (Sound(from: time), Hearing(), [], [], time, time, nil, false)
        var isOpen = false
        for await (piece, clean) in pieces {
            guard turn == self.turn else { return }
            if piece.isEmpty {
                if isOpen || microphone != nil { tell(.open(false)) }
                endEcho()
                isOpen = false
                continue
            }
            if !isOpen { isOpen = true; tell(.open(true)) }
            sound.add(piece, clean: clean)
            if !clean { microphone?.heard(sound, through: used) }
            tell(.level(sound.level))
            tidy()
            if hearing == nil, engine != nil, heard.isDue(in: sound, asked: asked) { hearAgain() }
            pauses()
            if waits { await hearing?.value }  // Tests don't play recordings in real time.
        }
        await hearing?.value
        guard isLast, turn == self.turn else { return }
        if engine == nil, sound.voice != nil { await wake() }
        guard turn == self.turn else { return }
        tidy()
        while engine != nil, let voice = sound.voice, voice > sound.start, asked < sound.now {
            hearAgain()
            await hearing?.value
            guard turn == self.turn, heard.through >= asked else { break }
            tidy()
        }
        guard turn == self.turn else { return }
        // The last hearing may have finished just before they let go, with no more sound to hear.
        if heard.through == sound.now, let words = heard.pending { tell(.words(words, at: sound.now)) }
        heard.finish(at: sound.now)
        tell(.quiet(1.2))
        tell(.over)
    }

    // MARK: Hearing

    private func endEcho() {
        if let line = sound.endEcho() { tell(.echo(line)) }
    }

    private func pauses() {
        for pause in heard.pauses(in: sound, asked: asked) { tell(.quiet(pause)) }
    }

    private func hearAgain() {
        guard let engine else { return }
        // There may already be several hearings' worth when the model wakes. Take the oldest first.
        let start = sound.start, turn = turn
        // If the cut had to wait for a word, use the room left in this hearing to hear what follows it too.
        let limit = asked - start >= Self.longest - Self.every ? ASRConstants.maxModelSamples - before.count : Int(Self.longest * Sound.rate)
        let hasMore = sound.samples.count > limit
        let end = hasMore ? start + Double(limit) / Sound.rate : sound.now
        let extra = Double(before.count) / Sound.rate
        let samples = Self.filled(before + sound.samples.prefix(limit)), voice = min(sound.voice ?? end, end)
        asked = end
        hearing = Task {
            // The Mac may fall asleep in the middle of it, for example. What was said is still there, so hear it once more.
            var result: [TokenTiming]?
            let began = isFirst ? ContinuousClock.now : nil
            for _ in 0..<3 where result == nil && turn == self.turn {
                result = try? await engine(samples)
            }
            guard turn == self.turn else { return }
            if let began {
                isFirst = false
                tell(.firstHearing((.now - began) / .seconds(1)))
            }
            hearing = nil
            guard let result else {
                // An already full hearing would retry the very same sound forever.
                if hasMore || end >= voice + Self.after { heard.finish(at: end) }
                return tell(.trouble(.didNotWork))
            }
            let first = start - extra, wasFull = hasMore && heard.through == end
            let found = Self.words(result, in: end - first, voice: voice - first, from: first)
            if let words = heard.hear(found, after: kept, from: extra > 0 ? start : nil, at: end, voice: voice, isLast: isLast && end == sound.now) { tell(.words(words, at: end)) }
            // If two hearings of all that fits disagree, stand by the words that counted. Otherwise the rest can wait forever.
            if wasFull { heard.finish(at: end) }
            // The next hearing may already be due by the time another piece comes in. A cut in a backlog says nothing about a pause.
            if !hasMore { pauses() }
        }
    }

    static func filled(_ samples: [Float]) -> [Float] { samples + [Float](repeating: 0, count: max(0, Int(shortest * Sound.rate) - samples.count)) }

    /// Parakeet makes something up when it hears nothing: "Undo that" became "Undo that's a little bit more than". What begins after the voice has stopped only counts when it is sure of that.
    /// And the library goes on after the end of the sound, up to ten pieces of words that all get the time of the last bit. Of those, only the end of a word can be real.
    /// A period or a question mark belongs to the sentence before.
    static func words(_ pieces: [TokenTiming], in length: Double, voice: Double, from start: Double) -> [Word] {
        let frame = ASRConstants.secondsPerEncoderFrame, last = ((length / frame - 0.001).rounded(.up) - 2) * frame - 0.001  // It takes one off the time of every piece.
        let punctuation = ".,?!:;…"
        let end = pieces.firstIndex { piece in
            guard !piece.token.allSatisfy(punctuation.contains) else { return false }
            return piece.confidence < 0.5 ? piece.startTime >= min(voice, last) : piece.startTime >= last && isWordBoundary(piece.token)
        } ?? pieces.count
        // A period can move to the end of every hearing. That mustn't make the word fill the whole hearing.
        var spoken: Double?
        let heard = pieces[..<end].map { piece in
            guard piece.token.allSatisfy(punctuation.contains) else { spoken = piece.endTime; return piece }
            // With real questions the model was always at least 0.75 sure of the question mark.
            let mark = piece.token == "?" && piece.confidence < 0.7 ? "." : piece.token
            let until = spoken ?? piece.endTime
            return TokenTiming(token: mark, tokenId: piece.tokenId, startTime: min(piece.startTime, until), endTime: until, confidence: piece.confidence)
        }
        return buildWordTimings(from: heard).prefix { $0.startTime < length }.map { Word($0.word, start + $0.startTime, start + min(length, $0.endTime)) }
    }

    private static func plain(_ word: Word) -> String { word.text.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// What was heard the same way twice in a row, from the start. Marks don't matter, because they move around until the sentence is over.
    static func agreed(_ new: [Word], _ before: [Word]) -> [Word] { zip(new, before).prefix { plain($0) == plain($1) }.map(\.0) }

    /// Once the sound has been cut, it begins with a few words that are known already. What is new comes after the last of those, however much its time has moved.
    static func joined(_ kept: [Word], _ found: [Word], from first: Int = 0) -> [Word] {
        guard first < found.endIndex else { return kept }
        guard let last = kept.last else { return first == 0 ? found : Array(found[first...]) }
        func away(_ i: Int) -> Double { abs(found[i].start - last.start) }
        // The vote already matched the word up to the edge. A closer repeat on the far side is new.
        if first > 0, away(first - 1) < 0.4, plain(found[first - 1]) == plain(last) { return kept + found[first...] }
        let known = found.indices.filter { away($0) < 0.4 && plain(found[$0]) == plain(last) }.min { away($0) < away($1) }
        let next = known.map { $0 + 1 } ?? found[first...].drop { ($0.start + $0.end) / 2 < last.end }.startIndex
        return kept + found[max(first, next)...]
    }

    // Even 0.45 + 0.12 lands just past the sample at 0.57.
    private static func time(_ seconds: Double, after start: Double) -> Double {
        ((start + seconds) * Sound.rate).rounded() / Sound.rate
    }

    private struct Consensus {
        let voice, through: Double
        let cut: Double?
        var readings: [(words: ArraySlice<Word>, text: [String], cost: Double)] = []
        var outvoted: [Word]?

        /// Only the first stretch was heard by everyone. Keep any later words from the newest hearing, which also wins ties.
        mutating func add(_ latest: [Word], after kept: [Word]) -> [Word]? {
            // The same word can move up to 0.3 seconds between hearings.
            let limit = time(0.3, after: through)
            let shared = latest.dropFirst(kept.count).prefix { $0.start < limit }, text = shared.map(plain)
            var cost = 0.0
            for i in readings.indices {
                let difference = Core.Hearing.difference(readings[i].text, text)
                readings[i].cost += difference
                cost += difference
            }
            readings.append((shared, text, cost))
            let best = readings.indices.reversed().min { readings[$0].cost < readings[$1].cost }!
            guard best != readings.count - 1 else { return nil }
            return joined(kept + readings[best].words, latest, from: shared.endIndex)
        }
    }

    /// What has been heard so far, and which pauses the brain already knows about.
    struct Hearing {
        private var words: [Word] = []
        private var consensus: Consensus?
        /// Also the last half word, until it has been heard twice.
        private(set) var guess: [Word] = []
        /// A second hearing can confirm even an empty one.
        private var correction: [Word]?
        var needsAnother: Bool { correction != nil }
        var pending: [Word]? { !needsAnother && guess != words ? guess : nil }
        var unsettled: Word? { pending?.dropFirst(repeated).first }
        private var repeated = 0
        private(set) var through = 0.0
        private var lastNew = 0.0, mark = 0.0
        /// When a pause we told the brain about began, and the first sound that might have ended it.
        private var quietFrom: Double?, checking: Double?, lastVoice = 0.0
        /// The model often needs most of a second before the first new word shows up.
        private var checkUntil: Double? { checking.map { $0 + 0.7 } }

        func isDue(in sound: Sound, asked: Double) -> Bool {
            guard let voice = sound.voice else { return false }
            if !needsAnother, voice <= sound.start || sound.now - sound.start < 0.4 || asked >= voice + after { return false }
            // The last word is only complete a moment after the voice stops, and then every bit of time counts.
            if sound.now - voice >= 0.14, asked < time(0.12, after: voice) { return true }
            if let checkUntil, asked < checkUntil, sound.now >= checkUntil { return true }
            return sound.now - asked >= every
        }

        /// When there is no more sound to check, the last words we trusted stand.
        mutating func finish(at end: Double) { (through, correction, guess) = (end, nil, words) }

        mutating func cut() { consensus = nil }

        mutating func hear(_ found: [Word], after kept: [Word] = [], from start: Double? = nil, at end: Double, voice: Double, isLast: Bool = false) -> [Word]? {
            let lastChance = isLast || needsAnother && through >= voice + after
            through = end
            let latest: [Word]
            if let start {
                // Even the same word is new after the saved sound. Its first frame may straddle the cut.
                let fresh = found.drop { $0.start <= start - ASRConstants.secondsPerEncoderFrame || $0.end <= start }
                latest = kept + fresh.map { Word($0.text, max(start, $0.start), $0.end) }
            } else { latest = joined(kept, found) }
            let quiet = end >= time(0.12, after: voice), cut = start ?? kept.last?.end
            if !quiet || consensus?.voice != voice || consensus?.cut != cut {
                consensus = quiet ? Consensus(voice: voice, through: end, cut: cut) : nil
            }
            let previous = consensus?.outvoted, best = consensus?.add(latest, after: kept)
            let all = best ?? latest
            var same = agreed(all, guess)
            let changed = same.count != guess.count || same.count != all.count
            consensus?.outvoted = best == nil ? nil : latest
            if quiet, best != nil || changed, all.elementsEqual(words, by: { plain($0) == plain($1) }) {
                correction = nil
                guess = words
                return nil
            }
            // Choosing an older hearing can't make a word count as heard twice.
            var actual = best == nil && previous == nil ? same.count : agreed(latest, previous ?? guess).count
            // A half word can still change. Losing words heard several times or changing an earlier one takes a second hearing.
            let known = words.prefix(repeated).prefix { $0.start < voice }
            let earlier = known.prefix { $0.end <= min(voice, end - 2 * every) }
            if all.count < known.count || same.count < earlier.count,
               latest.count < known.count || actual < earlier.count {
                // Selecting the same older hearing twice isn't a second hearing of a correction.
                guard let correction = correction ?? previous, latest.elementsEqual(correction, by: { plain($0) == plain($1) }) else {
                    // A word heard just once can go at once, even if we still need to check the ones before it.
                    let lost = all.count < words.count && words.count > repeated
                    if lost {
                        words = Array(words.prefix(repeated))
                        guess = words
                    }
                    if lastChance { finish(at: end) } else { self.correction = latest }
                    return lost ? words : nil
                }
                same = all
                actual = all.count
            }
            correction = nil

            // Even a word that hasn't counted twice yet means that they might still be talking.
            if changed {
                lastNew = max(all.last?.end ?? end, end - every)
                (quietFrom, checking) = (nil, nil)
            }
            (guess, repeated) = (all, min(same.count, actual))
            let new = isLast || quiet ? all : same
            guard !new.isEmpty || all.isEmpty && !words.isEmpty else { return nil }
            // A mark can move to the very end of every hearing. Once a pause has counted, even a capital would make the brain forget it.
            if quietFrom != nil, new.elementsEqual(words, by: { plain($0) == plain($1) }) {
                // Keep the time too. Otherwise a period can drag the last word past the cut that dropped its sound.
                guess = words
                return words
            }
            words = new
            return new
        }

        /// When quieter voices carry on in the room, give the last word another hearing. With loud music it takes longer to be sure.
        mutating func pauses(in sound: Sound, asked: Double) -> [Double] {
            guard let voice = sound.voice else { return [] }
            // Even a soft sound can be the start of a correction.
            if mark > 0, voice > max(lastVoice, through) || words.count != guess.count || quietFrom == nil && sound.now - voice < 0.1 {
                if quietFrom != nil { checking = voice }
                mark = 0
                return [0]
            }
            guard !needsAnother, !words.isEmpty, words.count == guess.count else { return [] }
            if let checking, let checkUntil {
                guard through >= asked, through >= checkUntil || sound.stopped >= checking && through >= sound.stopped else { return [] }
            }
            // We know at once when the room goes quiet. We only know the words haven't changed as far as the model has heard.
            let quiet = sound.now - voice, still = through - max(lastNew, sound.began)
            let background = min(through - (sound.near ?? voice), still - every)
            let silence = max(quiet, background, still - after, quietFrom.map { sound.now - $0 } ?? 0)
            // A hearing in progress may still bring the last word. Never act on just the part that was heard twice.
            guard through >= time(0.12, after: voice) || through >= asked && (quietFrom != nil || silence > quiet) else { return [] }
            var pauses: [Double] = []
            for next in marks where next > mark && silence >= next {
                quietFrom = sound.now - silence
                lastVoice = checking == nil ? voice : through
                mark = next
                pauses.append(next)
            }
            // Give back the pause just once. Anything that came in during that check still needs a hearing of its own.
            if checking != nil, mark > 0 {
                checking = nil
                return [mark]
            }
            return pauses
        }
    }

    /// Lets go of sound that is no longer needed, so the next request starts clean.
    private func tidy() {
        guard hearing == nil, !heard.needsAnother else { return }
        let now = sound.now
        guard let voice = sound.voice else { return sound.drop(before: now - 0.6) }
        let guess = heard.guess, unsettled = heard.unsettled
        if unsettled == nil, now - voice > 0.3, asked >= (guess.isEmpty ? voice + Self.after : Self.time(0.12, after: voice)), guess.allSatisfy({ $0.end <= used + 0.1 }) {
            let cut = max(now - 0.6, voice)
            remember(guess.last, before: cut)
            sound.drop(before: cut)
            (heard, kept) = (Hearing(), [])
            return
        }
        // While a hearing was going on, more sound may have come in. Only silence can be dropped unheard.
        let through = heard.through >= voice + Self.after ? now : heard.through
        let start: Double
        if unsettled == nil, through - (guess.last?.end ?? sound.start) >= 2, through - sound.start >= 2 + Self.every {
            // The words still belong to this request. Keep a little sound too, in case another word has just begun.
            start = through - 2
        } else if through - sound.start >= Self.longest - Self.every {
            // Words still in the overlap can change, even when they have been heard twice.
            let cut = max(through - 6, guess.last { $0.end < through - 4 }?.end ?? through - 4)
            let first = guess.last { $0.end <= cut && $0.start < cut - 1.2 }?.start ?? cut - 1.3
            start = max(cut - 2, first - 0.1)
        } else { return }
        // Saving a guess as a known word would count it on the next hearing even if nothing came back.
        if let unsettled, unsettled.start < start { return }
        // A stray last letter can put the end of a word many seconds after its start. Never go all the way back for it.
        var cut = start
        if let word = guess.first(where: { $0.end > start }), word.start > start - Self.again { cut = min(cut, word.start) }
        let known = guess.prefix { $0.start < cut }
        // A word can still be sounding after its reported end. Keep the two stretches together until the cut is clear of it.
        if let word = known.last, cut < word.end + Self.after {
            guard word.start >= sound.start || cut >= sound.start + Self.after else { return }
            cut = min(cut, word.end + Self.rest)
        }
        kept = Array(known)
        remember(kept.last, before: cut)
        sound.drop(before: cut)
        heard.cut()
    }

    private func remember(_ word: Word?, before cut: Double) {
        guard let word, word.start >= sound.start else { return }
        before = sound.part(endingAt: min(cut, word.end + Self.rest), seconds: Self.again)
    }
}
