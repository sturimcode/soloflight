import AVFoundation
import CoreAudio
@testable import Ears
import Synchronization
import Testing

@Suite struct MicrophoneTests {
    private final class Input: SoundSource {
        let calls = Mutex<[String]>([])
        let pieces: [[Float]]
        init(_ pieces: [[Float]] = [[Float](repeating: 0.5, count: 1600)]) { self.pieces = pieces }
        func start() -> MicrophoneStream {
            calls.withLock { $0.append("start") }
            return AsyncStream {
                for piece in pieces { $0.yield((piece, false)) }
                $0.finish()
            }
        }
        func stop() { calls.withLock { $0.append("stop") } }
        func waitForStop() async {}
        func heard(_ sound: Sound, through used: Double) {}
    }

    @Test func aSecondStartCanOverlapPermissionButNoSoundGetsThroughANo() async {
        let events = Mutex<[String]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere")) { news in
            switch news {
            case .open(true): events.withLock { $0.append("open") }
            case .level(let level) where level > 0: events.withLock { $0.append("sound") }
            case .trouble(.noMicrophone): events.withLock { $0.append("denied") }
            default: break
            }
        }
        for (wish, yes) in [(1, true), (2, true), (3, false), (4, false)] {
            let input = Input()
            events.withLock { $0 = [] }
            await ears.close(wish)
            await ears.open(wish, from: 0, microphone: input) {
                input.calls.withLock { $0.append("check") }
                #expect(events.withLock { $0.isEmpty })
                return yes
            }
            let expected = wish == 1 ? ["check", "start", "stop"] : wish == 4 ? ["check"] : ["start", "check", "stop"]
            #expect(input.calls.withLock { $0 } == expected)
            #expect(events.withLock { $0 } == (yes ? ["open", "sound"] : ["denied"]))
        }
    }

    @Test(arguments: [false, true]) func aLatePermissionCannotReopenAStoppedMicrophone(finish: Bool) async {
        let input = Input(), sounds = Mutex(0)
        let ears = Ears(folder: URL(filePath: "/nowhere")) { item in
            if case .open(true) = item { sounds.withLock { $0 += 1 } }
        }
        await ears.close(1)
        await ears.open(1, from: 0, microphone: input, previouslyAllowed: true) {
            #expect(input.calls.withLock { $0 } == ["start"])
            if finish { await ears.finish(1) } else { await ears.close(2) }
            return true
        }
        #expect(input.calls.withLock { $0 } == ["start", "stop"])
        #expect(sounds.withLock { $0 } == 0)
    }

    @Test func aKnownYesCannotStartAnOldOrFinishedMicrophone() async {
        let input = Input()
        let ears = Ears(folder: URL(filePath: "/nowhere")) { _ in }
        await ears.close(2)
        await ears.open(1, from: 0, microphone: input, previouslyAllowed: true) { true }
        await ears.finish(2)
        await ears.open(2, from: 0, microphone: input, previouslyAllowed: true) { true }
        #expect(input.calls.withLock { $0.isEmpty })
    }

    @Test func aHeadsetGetsTimeToSwitchOn() {
        let now = ContinuousClock.now
        var wait = Microphone.Wait(from: now), other = Microphone.Wait(from: now + .milliseconds(500))
        #expect(wait.until == now + .seconds(8))
        #expect(other.until == now + .milliseconds(8500))
        other.heard(at: now + .seconds(1))
        #expect(other.until == now + .seconds(4) && wait.until == now + .seconds(8))
        wait.heard(at: now + .seconds(6))
        #expect(wait.until == now + .seconds(9))
        wait.heard(at: now + .seconds(8))
        #expect(wait.until == now + .seconds(11))
    }

    @Test(arguments: [0, 400]) func aQuickStartNeverLooksForAnotherDevice(delay: Int) {
        let now = ContinuousClock.now
        var first = FirstSound(chosen: 1, began: now)
        var checks = 0
        func find() -> UInt32? { checks += 1; return 2 }
        if delay > 0 { #expect(first.take([0, 0], from: 1) == nil) }
        #expect(first.fallback(at: now + .milliseconds(delay), find) == nil)
        let words: [Float] = [0, 0.00003, 0]
        #expect(first.take(words, from: 1) == words)
        #expect(first.take([], from: 1) == nil)
        #expect(first.take([0, 0], from: 1) == [0, 0])
        #expect(first.fallback(at: now + .seconds(1), find) == nil && checks == 0)
        #expect(first.warn(at: now + .seconds(3)) == false)
    }

    @Test(arguments: [false, true]) func eitherMicrophoneCanGiveTheFirstSound(builtIn: Bool) {
        let now = ContinuousClock.now
        var first = FirstSound(chosen: 1, began: now)
        #expect(first.take([0, 0], from: 1) == nil)
        #expect(first.fallback(at: now + .milliseconds(499)) { 2 } == nil)
        #expect(first.fallback(at: now + .milliseconds(500)) { 2 } == 2)
        #expect(first.fallback(at: now + .milliseconds(510)) { 2 } == nil)
        for device: UInt32 in [1, 2] { #expect(first.take([0, 0], from: device) == nil) }
        let winner: UInt32 = builtIn ? 2 : 1
        let words: [Float] = [0, 0.1, -0.5, 0.2]
        #expect(first.take(words, from: winner) == words)
        #expect(first.winner == winner)
        #expect(first.take([1], from: builtIn ? 1 : 2) == nil)
        #expect(first.take([0], from: winner) == [0])
        #expect(first.warn(at: now + .seconds(3)) == false)
    }

    @Test func itOnlyListensOnceThereIsSound() {
        let now = ContinuousClock.now
        var first = FirstSound(chosen: 1, began: now)
        // Even a device that never called back gets a second chance alongside the built-in one.
        #expect(first.fallback(at: now + .milliseconds(500)) { 2 } == 2)
        #expect(first.warn(at: now + .milliseconds(2499)) == false)
        #expect(first.warn(at: now + .milliseconds(2500)) == true)
        #expect(first.warn(at: now + .seconds(14)) == false)
        #expect(first.take([0, 0], from: 1) == nil)
        #expect(first.take([0, 0], from: 2) == nil)
        #expect(first.winner == nil)
        #expect(first.take([0, 1], from: 2) == [0, 1])
        #expect(first.take([0], from: 2) == [0])
    }

    @Test(arguments: [nil, UInt32(1)]) func noSecondMicrophoneIsAvailable(builtIn: UInt32?) {
        let now = ContinuousClock.now
        var first = FirstSound(chosen: 1, began: now)
        #expect(first.fallback(at: now + .milliseconds(500)) { builtIn } == nil)
        #expect(first.fallback(at: now + .seconds(1)) { 2 } == nil)
        #expect(first.warn(at: now + .milliseconds(2500)) == true)
        #expect(first.take([0], from: 1) == nil)
        #expect(first.take([1], from: 1) == [1])
    }

    @Test func aChangeStartsTheWaitOver() {
        let now = ContinuousClock.now, change = now + .seconds(10)
        var first = FirstSound(chosen: 1, began: now)
        #expect(first.take([1], from: 1) == [1])
        first = FirstSound(chosen: 3, began: change)
        #expect(first.take([1], from: 1) == nil)
        #expect(first.take([0], from: 3) == nil)
        #expect(first.fallback(at: change) { 2 } == nil)
        #expect(first.fallback(at: change + .milliseconds(500)) { 2 } == 2)
        #expect(first.warn(at: change + .seconds(2)) == false)
        #expect(first.warn(at: change + .milliseconds(2500)) == true)
        #expect(first.take([1], from: 3) == [1])
    }

    @Test func aChangeClearsTheWarningEvenBeforeTheFirstSound() async {
        let changes = Mutex<[Bool]>([])
        let ears = Ears(folder: URL(filePath: "/nowhere")) { news in
            if case .open(let open) = news { changes.withLock { $0.append(open) } }
        }
        await ears.close(1)
        await ears.open(1, from: 0, microphone: Input([[], [1], [], [1]])) { true }
        #expect(changes.withLock { $0 } == [false, true, false, true])
    }

    @Test(arguments: [false, true]) func theOrderOfTwoCallbacksSurvivesOneReadOfBothRings(alreadyAwake: Bool) {
        let chosen = Microphone.Ring(), other = Microphone.Ring()
        func write(_ sample: Float, to ring: Microphone.Ring) {
            var samples = [sample]
            samples.withUnsafeMutableBufferPointer { data in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(data, numberOfChannels: 1))
                ring.write(&list)
            }
        }
        write(0, to: chosen)
        write(.nan, to: chosen)
        if alreadyAwake { write(0.5, to: chosen) }
        chosen.compare()
        other.compare()
        write(0.25, to: other)
        if !alreadyAwake { write(0.5, to: chosen) }
        write(0.75, to: other)
        #expect((chosen.firstSound < other.firstSound) == alreadyAwake)
        let received = other.take(), original = chosen.take()
        #expect(received == [0.25, 0.75])
        #expect(original == [0, 0, 0.5])
    }

    /// The old device can call while its listener is being removed, or even once the new one has taken over.
    @Test func aLateChangeCannotReachTheNextMicrophone() {
        let changes = Mutex<[Int]>([])
        let first = Microphone.Listener { changes.withLock { $0.append(1) } }
        func change(_ listener: Microphone.Listener) {
            var address = AudioObjectPropertyAddress()
            _ = Microphone.Listener.changed(0, 1, &address, listener.context)
        }
        change(first)
        Microphone.queue.sync {
            change(first)
            first.remove()
        }
        let next = Microphone.Listener { changes.withLock { $0.append(2) } }
        change(first)
        change(next)
        Microphone.queue.sync { next.remove() }
        #expect(changes.withLock { $0 } == [1, 2])
    }

    /// The callback can finish writing even after its owner lets go. Nothing keeps the ring once the callback is gone.
    @Test func aLastCallOwnsItsSound() {
        var owner: Microphone.Ring? = Microphone.Ring()
        weak let ring = owner
        var receive = owner?.receive
        owner = nil
        var sample: [Float] = [0.25]
        sample.withUnsafeMutableBufferPointer { data in
            var input = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(data, numberOfChannels: 1))
            var output = AudioBufferList()
            var now = AudioTimeStamp(), start = AudioTimeStamp(), end = AudioTimeStamp()
            receive?(&now, &input, &start, &output, &end)
        }
        #expect(ring?.take() == [0.25])
        receive = nil
        #expect(ring == nil)
    }

    @Test(arguments: [1, 2, 7]) func everyOutputIsOff(count: Int) {
        let proc: AudioDeviceIOProc = { _, _, _, _, _, _, _ in noErr }
        let bytes = Microphone.unusedOutputs(count, for: proc)
        bytes.withUnsafeBytes { data in
            let usage = data.loadUnaligned(as: AudioHardwareIOProcStreamUsage.self)
            #expect(usage.mIOProc == unsafeBitCast(proc, to: UnsafeMutableRawPointer.self))
            #expect(usage.mNumberStreams == count)
            let start = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!
            #expect(data.count == start + count * MemoryLayout<UInt32>.size)
            #expect(data[start...].allSatisfy { $0 == 0 })
        }
    }

    /// Someone whose microphone is in the second input of an audio interface has silence in the first one, and in the third there is music.
    @Test func hearsTheFirstTwoInputs() {
        let ring = Microphone.Ring(), sound: [Float] = [0.1, -0.2, 0.3, -0.4]
        let list = AudioBufferList.allocate(maximumBuffers: 3)
        defer { free(list.unsafeMutablePointer) }
        for (n, samples) in [[Float](repeating: 0, count: sound.count), sound, [Float](repeating: 0.7, count: sound.count)].enumerated() {
            let store = UnsafeMutableBufferPointer<Float>.allocate(capacity: sound.count)
            _ = store.initialize(from: samples)
            list[n] = AudioBuffer(store, numberOfChannels: 1)
        }
        defer { for buffer in list { free(buffer.mData) } }
        ring.write(list.unsafePointer)
        #expect(ring.take() == sound)
        #expect(ring.take().isEmpty)
    }

    /// A device can put all its channels in one buffer, one frame at a time.
    @Test func theFirstTwoInputsCanBeSideBySide() {
        let ring = Microphone.Ring()
        var samples: [Float] = [0.25, 0.5, 1, -0.5, 0.25, 1]
        samples.withUnsafeMutableBufferPointer { data in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(data, numberOfChannels: 3))
            ring.write(&list)
            ring.write(&list)
        }
        #expect(ring.take() == [0.75, -0.25, 0.75, -0.25])
    }

    @Test func noSoundWhileAnInputIsMissing() {
        let ring = Microphone.Ring()
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 512, mData: nil))
        ring.write(&list)
        #expect(ring.take().isEmpty)
    }

    /// A slow reader must get whole frames in order, even when the writer gets all the way around the ring.
    @Test func unreadSoundStaysPut() {
        let ring = Microphone.Ring()
        var samples = (0...131072).map { Float($0) }
        samples.withUnsafeMutableBufferPointer { data in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(data, numberOfChannels: 1))
            ring.write(&list)
            #expect(ring.take().elementsEqual(data.dropLast()))
            list.mBuffers.mDataByteSize = 8
            ring.write(&list)
        }
        #expect(ring.take() == [0, 1])
    }

    /// The speech model wants 16,000 samples a second, in one piece, whatever the microphone gives.
    @Test(arguments: [8000.0, 16000, 24000, 44100, 48000, 96000]) func everyRateBecomesTheSame(rate: Double) throws {
        let from = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)), to = try #require(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let converter = try #require(AVAudioConverter(from: from, to: to)), size = Int(rate / 100)
        let wave = (0..<Int(rate) * 2).map { Float(sin(2 * .pi * 440 * Double($0) / rate)) * 0.5 }
        let heard = stride(from: 0, to: wave.count, by: size).flatMap { Microphone.convert(Array(wave[$0..<min($0 + size, wave.count)]), converter, from, to) ?? [] }
        #expect(abs(heard.count - 32000) < 160)
        // From one sample to the next this tone never moves further than 0.087. A gap or a click between two pieces would.
        #expect(zip(heard, heard.dropFirst()).allSatisfy { abs($0 - $1) < 0.1 })
        #expect(heard.max()! > 0.45)
    }
}

extension MicrophoneTests {
    @Test func aBadChannelCannotSilenceTheOtherInput() {
        let ring = Microphone.Ring()
        var samples: [Float] = [.nan, 0.5, 0.25, .infinity]
        samples.withUnsafeMutableBufferPointer { data in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(data, numberOfChannels: 2))
            ring.write(&list)
        }
        let sound = ring.take()
        #expect(sound == [0.5, 0.25])
    }

    @Test func invalidSamplesCannotWinTheMicrophone() {
        let start = ContinuousClock.now
        var first = FirstSound(chosen: 1, began: start)
        let other = first.fallback(at: start + .milliseconds(500)) { 2 }
        let broken = first.take([0, .nan, .infinity, -.infinity], from: 1)
        let sound = first.take([0, 0.1], from: 2)
        #expect(other == 2 && broken == nil && sound == [0, 0.1] && first.winner == 2)
    }
}
