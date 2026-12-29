import AVFoundation
import CoreAudio
@testable import Ears
import Foundation
import Synchronization
import Testing

@Suite struct EchoTests {
    private static func blocks(_ n: Int, _ value: Float) -> [Float] {
        [Float](repeating: value, count: n * 160)
    }

    private static func syllables(_ count: Int) -> [Float] {
        Array(repeating: blocks(8, 0.003) + blocks(12, 0.09), count: count).flatMap { $0 }
    }

    private final class Program: AudioHardwareProcess, @unchecked Sendable {
        let nameOfBundle: String?, number: pid_t, inputs: [UInt32], outputs: [UInt32]
        var stopped = false
        init(_ bundle: String? = nil, pid: pid_t = -1, inputs: [UInt32] = [], outputs: [UInt32] = []) {
            (nameOfBundle, number, self.inputs, self.outputs) = (bundle, pid, inputs, outputs)
            super.init(id: kAudioObjectUnknown)
        }
        override var pid: pid_t { number }
        override var bundleID: String? { nameOfBundle }
        override var isRunningInput: Bool { !inputs.isEmpty }
        override var isRunningOutput: Bool { !stopped && !outputs.isEmpty }
        override func propertyData(address: AudioObjectPropertyAddress, qualifier: Data? = nil) throws -> Data {
            #expect(address.mSelector == kAudioProcessPropertyDevices)
            let devices = address.mScope == kAudioObjectPropertyScopeInput ? inputs : outputs
            return devices.withUnsafeBytes { Data($0) }
        }
    }

    // The same queue as the microphone, including the callbacks for a change of output.
    private final class Devices: Microphone.Devices, @unchecked Sendable {
        var id: UInt32
        var backup: UInt32?
        var inputs: [UInt32] = []
        var speakers = Output(id: 2, running: true)
        var taken: UInt32?
        var programs: [Program]?
        var processReads = 0
        var fails = false
        var plainRate = Sound.rate
        var clock = ContinuousClock.now
        var opens: [UInt32?] = [], closed = 0
        weak var current: Microphone?
        var ring: Microphone.Ring?
        var plain: Microphone.Ring?
        var plainChanges: UnsafeMutableRawPointer?
        var watching: UnsafeMutableRawPointer?
        var inputChanges: UnsafeMutableRawPointer?
        var opening: (() -> Void)?
        var starts = 0
        var stopping: (() -> Void)?
        var stoppingPlain: (() -> Void)?
        var disposing: (() -> Void)?
        let lines = Mutex<[String]>([])
        let levels = Mutex<[Float]>([])
        let gaps = Mutex(0)
        let ready = Mutex(0)

        init(_ id: UInt32 = 1) { self.id = id }

        func microphone() -> Microphone {
            let mic = Microphone(devices: self, now: { self.clock }) { news in
                if case .echo(let line) = news { self.lines.withLock { $0.append(line) } }
            }
            current = mic
            return mic
        }

        func input(watching listener: inout Microphone.Listener) throws -> UInt32 {
            inputChanges = listener.context
            return id
        }
        func kind(_ input: UInt32) -> Ears.InputKind { backup != nil && input == id ? .usb : .builtIn }
        func rate(_ input: UInt32) -> Double? { plainRate }
        func builtIn() -> UInt32? { backup }
        func output(watching listener: inout Microphone.Listener, routeOnly: Bool) -> Output? {
            watching = listener.context
            return speakers.running || routeOnly ? speakers : nil
        }
        func running(_ device: UInt32) -> Bool? { device == speakers.id ? speakers.running : true }
        var processes: [AudioHardwareProcess] {
            processReads += 1
            return programs ?? [Program(inputs: taken.map { [$0] } ?? [], outputs: [speakers.id])]
        }

        func open(_ input: UInt32, removing output: UInt32?, into ring: Microphone.Ring, alongside other: Microphone.Ring?, watching listener: inout Microphone.Listener) throws -> Microphone.Capture {
            if output == nil { #expect(self.ring === other) }
            inputs.append(input)
            opens.append(output)
            if output != nil {
                opening?()
                if fails { throw NSError(domain: NSOSStatusErrorDomain, code: -10875) }
            } else { plain = ring; plainChanges = listener.context }
            self.ring = ring
            return Microphone.Capture(rate: output == nil ? plainRate : Sound.rate, start: {
                if output != nil { self.starts += 1 }
            }, stop: {
                if output != nil { self.stopping?() } else { self.stoppingPlain?() }
            }) {
                if output != nil { self.disposing?() }
                self.closed += 1
                if self.plain === ring { self.plain = nil }
                if self.ring === ring { self.ring = self.plain }
            }
        }

        func notify(_ context: UnsafeMutableRawPointer?) {
            var address = AudioObjectPropertyAddress()
            _ = Microphone.Listener.changed(0, 1, &address, context)
        }

        func change(_ update: (inout Output) -> Void) {
            Microphone.queue.sync {
                update(&speakers)
                notify(watching)
            }
            Microphone.queue.sync {}
        }

        func playDuringSpeech() {
            var speech = Sound()
            speech.add(EchoTests.blocks(12, 0.09))
            current?.heard(speech)
            let before = opened
            change { $0.running = true }
            #expect(opened == before)
            speech.add(EchoTests.blocks(60, 0))
            current?.heard(speech)
            advance(600)
        }

        func send(_ samples: [Float]) {
            Microphone.queue.sync {
                var data = samples
                data.withUnsafeMutableBufferPointer { buffer in
                    for i in stride(from: 0, to: buffer.count, by: 160) {
                        let part = UnsafeMutableBufferPointer(rebasing: buffer[i..<min(i + 160, buffer.count)])
                        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(part, numberOfChannels: 1))
                        ring?.write(&list)
                        current?.read()
                    }
                }
            }
        }

        // The plain audio callback runs even while opening the other input ties up the microphone queue.
        func record(_ count: Int, _ value: Float, channels: Int) {
            guard let plain else { Issue.record("Lost the plain microphone before clean sound arrived"); return }
            var data = [Float](repeating: 0, count: count * Int(plainRate / 100) * channels)
            for i in stride(from: 0, to: data.count, by: channels) { data[i] = value }
            data.withUnsafeMutableBufferPointer { buffer in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(buffer, numberOfChannels: channels))
                plain.write(&list)
            }
        }

        func advance(_ ms: Int) { Microphone.queue.sync { clock += .milliseconds(ms); current?.read() } }
        var opened: [UInt32?] { Microphone.queue.sync { opens } }
        func stop(_ mic: Microphone) {
            Microphone.queue.sync {}
            mic.stop()
            Microphone.queue.sync {}
        }

        func waitForOpen(_ count: Int) async -> Bool {
            for _ in 0..<200 {
                if opened.count >= count { return true }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return false
        }

        func listen(engine: @escaping Ears.Engine = { _ in [] }, _ test: () async -> Void) async {
            let mic = microphone()
            let ears = Ears(folder: URL(filePath: "/nowhere"), engine: engine) { news in
                if case .level(let level) = news { self.levels.withLock { $0.append(level) } }
                if case .open(true) = news { self.ready.withLock { $0 += 1 } }
                if case .open(false) = news { self.gaps.withLock { $0 += 1 } }
            }
            await ears.close(1)
            let listening = Task { await ears.open(1, from: 0, microphone: mic) { true } }
            let opened = await waitForOpen(1)
            #expect(opened)
            await test()
            await ears.finish(1)
            await listening.value
            Microphone.queue.sync {}
        }

        func feed(_ samples: [Float]) async {
            let through = levels.withLock { $0.count } + samples.count / 160
            send(samples)
            for _ in 0..<200 {
                if levels.withLock({ $0.count >= through }) { return }
                try? await Task.sleep(for: .milliseconds(5))
            }
            Issue.record("Some microphone samples never reached Ears")
        }
    }

    @Test(arguments: 0...5) func onlyFreeInputsAndAudibleSpeakers(which: Int) {
        let devices = Devices(), mic = devices.microphone()
        switch which {
        case 1: devices.speakers.running = false
        case 2: devices.speakers.onEars = true
        case 3: devices.speakers.muted = true
        case 4: devices.speakers.volume = 0
        case 5: devices.taken = devices.id
        default: break
        }
        _ = mic.start()
        devices.stop(mic)
        #expect(devices.opens == [which == 0 ? 2 : nil])
        #expect(devices.closed == 1)
        if which == 1 { #expect(devices.processReads == 0) }
    }

    @Test func headphonesAndHeadsets() {
        #expect(Output.onEars(source: 0x6864706e))
        #expect(Output.onEars(source: kAudioStreamTerminalTypeHeadphones))
        #expect(Output.onEars(terminals: [kAudioStreamTerminalTypeHeadphones]))
        #expect(Output.onEars(hasInput: true))
        #expect(!Output.onEars(terminals: [kAudioStreamTerminalTypeSpeaker]))
        #expect(!Output.onEars(source: 0x6973706b, hasInput: true))
        #expect(!Output.onEars(hasInput: true, terminals: [0x301, 0x201]))
        #expect(!Output.onEars(hasInput: true, terminals: [0x405]))
        #expect(Output.onEars(terminals: [0x302]))
        #expect(Output.onEars(terminals: [0x402]))
        #expect(!Output.onEars(hasInput: true, terminals: [kAudioStreamTerminalTypeSpeaker, kAudioStreamTerminalTypeMicrophone]))
    }

    @Test(arguments: ["opening", "silence", "render"]) func aFailedPairIsRememberedAcrossSessions(failure: String) {
        let devices = Devices(failure == "opening" ? 10 : failure == "silence" ? 11 : 12)
        devices.fails = failure == "opening"
        let mic = devices.microphone()
        _ = mic.start()
        if !devices.fails {
            if failure == "silence" { devices.send(Self.blocks(20, 0)) }
            else { Microphone.queue.sync { devices.ring?.renderStatus.store(-10874, ordering: .relaxed) } }
            devices.advance(1499)
            #expect(devices.opened == [2])
            devices.advance(1)
        }
        devices.stop(mic)
        #expect(devices.opens == [2, nil])
        #expect(devices.closed == (devices.fails ? 1 : 2))
        let reason = devices.lines.withLock { $0.first }
        #expect(reason?.contains(failure == "opening" ? "-10875" : failure == "silence" ? "1.5 s" : "-10874") == true)
        devices.fails = false
        let next = devices.microphone()
        _ = next.start()
        devices.stop(next)
        devices.speakers.id = 3
        let another = devices.microphone()
        _ = another.start()
        devices.stop(another)
        #expect(devices.opens == [2, nil, nil, 3])
    }

    @Test(arguments: [false, true], [false, true]) func aSlowOpeningStillGetsTheFullWaitForSound(switching: Bool, silent: Bool) {
        let devices = Devices((switching ? 90 : 92) + (silent ? 1 : 0)), mic = devices.microphone()
        devices.speakers.running = !switching
        devices.opening = { [unowned devices] in devices.clock += .milliseconds(3200) }
        _ = mic.start()
        if switching {
            devices.send(Self.blocks(1, 0.001))
            devices.playDuringSpeech()
        }
        let opened: [UInt32?] = switching ? [nil, 2] : [2]
        devices.advance(0)
        devices.advance(1499)
        #expect(devices.opened == opened)
        #expect(devices.lines.withLock { $0.isEmpty })
        if !silent { devices.send(Self.blocks(1, 0.12)) }
        devices.advance(1)
        devices.stop(mic)
        #expect(devices.lines.withLock { $0.first?.contains(silent ? "no sound in 1.5 s" : "first sound after 4699 ms") == true })
        let next = devices.microphone()
        _ = next.start()
        devices.stop(next)
        #expect(devices.opens.last == .some(silent ? nil : 2))
    }

    @Test(arguments: 0...3) func switchesInSilenceAndStaysUntilClosed(which: Int) {
        let devices = Devices(), mic = devices.microphone()
        switch which {
        case 0: devices.speakers.running = false
        case 1: devices.speakers.muted = true
        case 2: devices.speakers.volume = 0
        default: devices.speakers.onEars = true
        }
        _ = mic.start()
        let output: UInt32 = which == 3 ? 3 : 2
        devices.change { $0 = Output(id: output, running: true) }
        #expect(devices.opened == [nil, output])
        #expect(devices.lines.withLock { $0.isEmpty })
        devices.advance(80)
        devices.send(Self.blocks(1, 0.001))
        devices.change { $0.running = false }
        devices.stop(mic)
        #expect(devices.opens == [nil, output] && devices.closed == 2)
        #expect(devices.lines.withLock { $0 } == ["switched to echo removal, first sound after 80 ms"])
    }

    @Test func heySiriCanComeAndGoWithoutInterruptingCleanSound() async {
        let devices = Devices(73)
        let listener = Program("com.apple.CoreSpeech", inputs: [73, 0])
        let movie = Program(outputs: [2])
        await devices.listen {
            for listening in [true, false, true, true, true, false] {
                Microphone.queue.sync { devices.programs = listening ? [listener, movie] : [movie] }
                devices.advance(500)
                await devices.feed(Self.blocks(50, 0.003))
            }
        }
        #expect(devices.opens == [2] && devices.closed == 1)
        #expect(devices.gaps.withLock { $0 } == 0)
        #expect(devices.levels.withLock { $0.count == 301 && $0.allSatisfy { $0 == 0 } })
    }

    @Test func coreSpeechHoldingTheOutputOpenIsNotPlayback() {
        let devices = Devices(94), mic = devices.microphone()
        let listener = Program("com.apple.CoreSpeech", inputs: [94, 0], outputs: [0, 2])
        devices.programs = [listener]
        _ = mic.start()
        devices.send(Self.blocks(10, 0.002))
        devices.advance(500)
        devices.advance(500)
        #expect(devices.opened == [nil])
        Microphone.queue.sync { devices.programs = [listener, Program("com.apple.callservice", outputs: [2])] }
        devices.advance(500)
        devices.stop(mic)
        #expect(devices.opens == [nil, 2])
    }

    @Test(arguments: ["com.apple.callservice", "example.recorder", nil]) func anotherRecorderStartsWithoutAnOutputChange(bundle: String?) async {
        let devices = Devices(73)
        let listener = Program("com.apple.CoreSpeech", inputs: [73, 0])
        let movie = Program(outputs: [2])
        let recorder = Program(bundle, inputs: [9, 73])
        await devices.listen {
            await devices.feed(Self.blocks(15, 0.002))
            Microphone.queue.sync { devices.programs = [listener, movie] }
            devices.advance(500)
            Microphone.queue.sync { devices.programs = [listener, movie, recorder] }
            devices.advance(499)
            #expect(devices.opened == [2])
            devices.advance(1)
            #expect(devices.opened == [2, nil])
            Microphone.queue.sync { devices.programs = [movie, recorder] }
            await devices.feed(Self.blocks(5, 0.011))
            #expect(devices.levels.withLock { ($0.last ?? 0) > 0 })
            devices.change { $0.volume = 0.75 }
            for _ in 0..<5 { devices.advance(500) }
            #expect(devices.opened == [2, nil])
        }
        #expect(devices.closed == 2)
        #expect(devices.gaps.withLock { $0 } == 1)
    }

    @Test func aFinishedAlertLeavesTheDeviceRunningUntilAnotherProgramPlays() async {
        let devices = Devices(84)
        let alert = Program(outputs: [2])
        alert.stopped = true
        devices.programs = [alert]
        await devices.listen {
            #expect(devices.opened == [nil])
            await devices.feed(Self.blocks(8, 0.001))
            Microphone.queue.sync {
                devices.programs = [Program(pid: getpid(), outputs: [2]), Program(inputs: [2], outputs: [19])]
            }
            devices.advance(500)
            #expect(devices.opened == [nil])
            Microphone.queue.sync { devices.programs = [Program(outputs: [19, 2])] }
            devices.advance(500)
            #expect(devices.opened == [nil, 2])
            await devices.feed(Self.blocks(5, 0.001))
            Microphone.queue.sync { devices.programs = [] }
            devices.advance(500)
            #expect(devices.opened == [nil, 2])
        }
        #expect(devices.gaps.withLock { $0 } == 1)
    }

    enum Before { case silence, talking, acted }

    @Test(arguments: [Before.silence, .talking, .acted], [1, 5]) func theNarratorCannotStartTheWaitForAPause(before: Before, blocksPerRead: Int) async {
        // Somebody says "Click Play", and the app presses it 0.3 s after the last word.
        let alreadyTalking = before == .talking, used = before == .acted ? 0.18 : 0
        let devices = Devices(95), mic = devices.microphone()
        devices.programs = []
        devices.opening = { [unowned devices] in
            if devices.plain != nil { devices.record(40, 0.16, channels: 1) }
        }
        let stream = mic.start()
        var sound = Sound()
        let request = Self.blocks(20, 0.08) + Self.blocks(before == .acted ? 30 : 70, alreadyTalking ? 0.08 : 0)
        devices.send(request)
        sound.add(request)
        mic.heard(sound, through: 0)
        devices.advance(500)
        if before == .acted {
            mic.heard(sound, through: used)
            devices.advance(10)
        }

        // The device is still running after an alert. The narrator starts just after a check.
        Microphone.queue.sync { devices.programs = [Program(outputs: [2])] }
        let narrator = Self.blocks(blocksPerRead, 0.14)
        for _ in 0..<(50 / blocksPerRead) {
            Microphone.queue.sync {
                guard devices.plain != nil else { return }
                devices.record(blocksPerRead, 0.14, channels: 1)
                sound.add(narrator)
                mic.heard(sound, through: used)
                devices.clock += .milliseconds(10 * blocksPerRead)
                mic.read()
            }
        }
        if alreadyTalking {
            #expect(devices.opened == [nil])
            devices.send(Self.blocks(350, 0.14))
            devices.advance(3499)
            #expect(devices.opened == [nil])
            devices.advance(1)
        }
        #expect(devices.opened == [nil, 2])
        devices.send(Self.blocks(1, 0.05))
        devices.stop(mic)
        var plain: [Float] = [], clean: [Float] = [], gaps = 0
        for await (piece, filtered) in stream {
            if piece.isEmpty { gaps += 1 }
            else if filtered { clean += piece }
            else { plain += piece }
        }
        let extra = alreadyTalking ? Self.blocks(400, 0.14) + Self.blocks(40, 0.16) : []
        #expect(plain == request + extra)
        #expect(gaps == (alreadyTalking ? 0 : 1))
        #expect(clean == Self.blocks(1, 0.05))
    }

    @Test func speechCanBeginWhileTheSpeakersAreStillRunningAfterAnAlert() async {
        let devices = Devices(96)
        devices.programs = []
        await devices.listen {
            await devices.feed(Self.blocks(10, 0.001))
            devices.advance(500)
            await devices.feed(Self.blocks(12, 0.08))
            await devices.feed(Self.blocks(8, 0.08))
            Microphone.queue.sync { devices.programs = [Program(outputs: [2])] }
            devices.advance(500)
            #expect(devices.opened == [nil])
            await devices.feed(Self.blocks(30, 0.14) + Self.blocks(60, 0))
            devices.advance(900)
            #expect(devices.opened == [nil, 2])
        }
        #expect(devices.gaps.withLock { $0 } == 0)
    }

    @Test func anAlertEndsBeforeThePauseButTheSpeakersStayOn() async {
        let devices = Devices(85)
        devices.speakers.running = false
        await devices.listen {
            await devices.feed(Self.blocks(20, 0.09))
            devices.change { $0.running = true }
            #expect(devices.opened == [nil])
            Microphone.queue.sync { devices.programs = [] }
            await devices.feed(Self.blocks(18, 0.08) + Self.blocks(65, 0))
            devices.advance(830)
            #expect(devices.opened == [nil])
        }
    }

    @Test(arguments: [false, true]) func recordingEndsWhileTheMovieKeepsPlaying(alreadyRecording: Bool) async {
        let devices = Devices(alreadyRecording ? 71 : 72)
        if alreadyRecording { devices.taken = devices.id }
        await devices.listen {
            if !alreadyRecording {
                await devices.feed(Self.blocks(4, 0.002))
                Microphone.queue.sync { devices.taken = devices.id }
                devices.advance(500)
            }
            await devices.feed(Self.blocks(9, 0.001))
            devices.advance(1000)
            let before: [UInt32?] = alreadyRecording ? [nil] : [2, nil]
            #expect(devices.opened == before)
            Microphone.queue.sync { devices.taken = nil }
            devices.advance(500)
            #expect(devices.opened == before + [2])
            await devices.feed(Self.blocks(60, 0.011))
            #expect(devices.levels.withLock { $0.last } == 0)
        }
    }

    @Test(arguments: [false, true]) func theOrbAndRecognitionWaitForCleanSound(silentDock: Bool) async {
        let devices = Devices(73)
        devices.backup = 74
        let heard = Mutex<[Float]>([])
        devices.opening = { [unowned devices] in
            devices.record(52, 0.14, channels: 1)
        }
        await devices.listen(engine: { samples in
            heard.withLock { $0 = samples }
            return []
        }) {
            if silentDock {
                devices.advance(499)
                #expect(Microphone.queue.sync { devices.inputs } == [73])
                devices.advance(1)
                #expect(Microphone.queue.sync { devices.inputs } == [73, 74])
            }
            devices.send(Self.blocks(1, 0.19))
            #expect(Microphone.queue.sync { devices.inputs } == (silentDock ? [73, 74, 74] : [73, 73]))
            devices.send(Self.blocks(20, 0))
            #expect(devices.ready.withLock { $0 } == 0)
            await devices.feed(Self.blocks(20, 0.08))
        }
        #expect(devices.ready.withLock { $0 } == 1)
        #expect(devices.levels.withLock { $0.count } == 21)
        let clean = heard.withLock { $0 == Ears.filled(Self.blocks(20, 0.08)) }
        #expect(clean)
    }

    @Test func timeSpentRecordingElsewhereIsNotTimeWaitingForAPause() async {
        let devices = Devices(77)
        devices.taken = devices.id
        await devices.listen {
            await devices.feed(Self.blocks(5, 0.001))
            await devices.feed(Self.blocks(20, 0.08))
            devices.advance(500)
            devices.advance(2500)
            Microphone.queue.sync { devices.taken = nil }
            devices.advance(500)
            devices.advance(500)
            #expect(devices.opened == [nil])
            await devices.feed(Self.blocks(60, 0))
            devices.advance(600)
            #expect(devices.opened == [nil, 2])
        }
    }

    @Test func playbackBeforeTheFirstCallbackCannotStartListening() async {
        let devices = Devices(81), mic = devices.microphone()
        devices.speakers.running = false
        devices.opening = { [unowned devices] in devices.record(25, 0.13, channels: 1) }
        let stream = mic.start()
        devices.change { $0.running = true }
        devices.send(Self.blocks(5, 0) + Self.blocks(1, 0.05))
        devices.stop(mic)
        var samples: [Float] = []
        for await (piece, clean) in stream {
            #expect(clean)
            samples += piece
        }
        #expect(samples.count == 160 && samples.first == 0.05)
    }

    @Test(arguments: [1, 3], [16000.0, 48000, 96000]) func aRunningInputKeepsItsRateAndGainDuringSetup(channels: Int, rate: Double) async throws {
        let devices = Devices(65), mic = devices.microphone()
        devices.speakers.running = false
        devices.plainRate = rate
        devices.opening = { [unowned devices] in
            devices.record(7, 0.07, channels: channels)
            devices.record(52, 0.008, channels: 3)
        }
        let stream = mic.start()
        Microphone.queue.sync { devices.record(1, 0.07, channels: channels); mic.read() }
        devices.playDuringSpeech()
        devices.send(Self.blocks(1, 0.1))
        devices.stop(mic)
        var plain: [Float] = [], clean: [Float] = []
        for await (piece, processed) in stream {
            if processed { clean += piece } else { plain += piece }
        }
        // Compare with uninterrupted capture at the same rate, including the converter's own filtering.
        let from = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let to = try #require(AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1))
        let converter = try #require(AVAudioConverter(from: from, to: to))
        let after: Float = 0.008 * (channels == 1 ? powf(10, 25 / 20) : 1)
        let expected = (0..<60).flatMap { i in
            Microphone.convert([Float](repeating: i < 8 ? 0.07 : after, count: Int(rate / 100)), converter, from, to) ?? []
        }
        #expect(plain.count == expected.count)
        let intact = zip(plain, expected).allSatisfy { abs($0 - $1) < 0.000001 }
        #expect(intact)
        #expect(clean == Self.blocks(1, 0.1))
    }

    @Test(arguments: [false, true]) func headphonesRestoreQuietSpeech(newDevice: Bool) async {
        let devices = Devices()
        await devices.listen {
            await devices.feed(Self.blocks(25, 0.011))
            #expect(devices.levels.withLock { $0.last } == 0)
            devices.change { $0 = Output(id: newDevice ? 8 : 2, running: false, onEars: true) }
            #expect(devices.opened == [2, nil])
            await devices.feed(Self.blocks(25, 0.011))
            #expect(devices.levels.withLock { ($0.last ?? 0) > 0 })
        }
    }

    @Test(arguments: [false, true]) func newSpeakersGetTheirOwnPlaybackCheck(playing: Bool) {
        let devices = Devices(80), mic = devices.microphone()
        _ = mic.start()
        devices.send(Self.blocks(8, 0.05))
        devices.change { $0.running = false }
        #expect(devices.opened == [2])
        devices.change { $0.running = true }
        devices.change { $0 = Output(id: 18, running: playing) }
        #expect(devices.opened == [2, playing ? 18 : nil])
        if !playing { devices.change { $0.running = true } }
        devices.stop(mic)
        #expect(devices.opens.last == 18)
        #expect(devices.closed == devices.opens.count)
    }

    @Test func changingSpeakersBeforeCleanSoundKeepsTheWorkingInput() async {
        let devices = Devices(83), mic = devices.microphone()
        devices.speakers.running = false
        let stream = mic.start()
        devices.send(Self.blocks(3, 0.02))
        devices.playDuringSpeech()
        devices.send(Self.blocks(7, 0))
        Microphone.queue.sync { devices.record(7, 0.05, channels: 1) }
        devices.change { $0.id = 23 }
        #expect(devices.opened == [nil, 2, 23])
        #expect(Microphone.queue.sync { devices.closed } == 1)
        devices.send(Self.blocks(5, 0.09))
        devices.stop(mic)
        var plain: [Float] = [], clean: [Float] = []
        for await (piece, processed) in stream {
            if processed { clean += piece } else { plain += piece }
        }
        let complete = plain == Self.blocks(3, 0.02) + Self.blocks(7, 0.05) && clean == Self.blocks(5, 0.09)
        #expect(complete && devices.closed == 3)
    }

    @Test func aPauseCanSwitchBeforeTheDeadline() async {
        let devices = Devices()
        devices.speakers.running = false
        await devices.listen {
            await devices.feed(Self.blocks(25, 0.08))
            devices.change { $0.running = true }
            #expect(devices.opened == [nil])
            await devices.feed(Self.blocks(59, 0))
            devices.advance(590)
            #expect(devices.opened == [nil])
            await devices.feed(Self.blocks(1, 0))
            devices.advance(10)
            #expect(devices.opened == [nil, 2])
        }
    }

    @Test(arguments: [false, true]) func aFanDoesNotHideThePause(playingAfterPause: Bool) async {
        let devices = Devices(), room = EarsTests()
        devices.speakers.running = false
        await devices.listen {
            await devices.feed(room.fan(0.6) + Self.blocks(30, 0.09))
            if !playingAfterPause { devices.change { $0.running = true } }
            #expect(devices.opened == [nil])
            await devices.feed(room.fan(0.8))
            devices.advance(800)
            if playingAfterPause { devices.change { $0.running = true } }
            #expect(devices.opened == [nil, 2])
        }
    }

    @Test func aSingleClickDoesNotStartASentence() async {
        let devices = Devices()
        devices.speakers.running = false
        await devices.listen {
            await devices.feed(Self.blocks(1, 0.1) + Self.blocks(2, 0.001))
            devices.change { $0.running = true }
            #expect(devices.opened == [nil, 2])
        }
    }

    @Test func theOldInputCoversTheWholeSwitchExceptForTheHardwareGap() async {
        let devices = Devices()
        devices.speakers.running = false
        let last = Mutex<[Float]>([])
        devices.opening = { [unowned devices] in
            devices.record(12, 0.11, channels: 1)
            devices.clock += .milliseconds(120 + 290)
            devices.notify(devices.plainChanges)
            devices.record(47, 0.15 / powf(10, 25 / 20), channels: 3)
            devices.clock += .milliseconds(470)
        }
        await devices.listen(engine: { samples in
            last.withLock { $0 = samples }
            return []
        }) {
            await devices.feed(Self.blocks(30, 0.12))
            devices.change { $0.running = true }
            await devices.feed(Self.syllables(17) + Self.blocks(10, 0.09))
            devices.advance(3499)
            #expect(devices.opened == [nil])
            devices.advance(1)
            #expect(devices.opened == [nil, 2])
            devices.send(Self.blocks(3, 0))
            Microphone.queue.sync {
                #expect(devices.closed == 0)
                devices.record(6, 0.17 / powf(10, 25 / 20), channels: 3)
            }
            devices.send(Self.blocks(25, 0.22))
            #expect(Microphone.queue.sync { devices.plain == nil && devices.closed == 1 })
        }
        let expected = Self.blocks(12, 0.11) + Self.blocks(47, 0.15) + Self.blocks(6, 0.17) + Self.blocks(25, 0.22)
        let suffix = last.withLock { Array($0.drop(while: { $0 != 0.11 })) }
        #expect(suffix.count == expected.count)
        let intact = zip(suffix, expected).allSatisfy { abs($0 - $1) < 0.000001 }
        #expect(intact)
        #expect(devices.gaps.withLock { $0 } == 0)
        #expect(devices.opens == [nil, 2] && devices.closed == 2)
    }

    @Test(arguments: [false, true]) func dictationContinuesThroughAFailedSwitch(fails: Bool) async {
        let devices = Devices(fails ? 28 : 29), mic = devices.microphone()
        devices.speakers.running = false
        devices.fails = fails
        let gain = powf(10, 25 / 20)
        devices.opening = { [unowned devices] in
            devices.record(9, 0.11, channels: 1)
            devices.record(50, 0.12 / gain, channels: 3)
            devices.notify(devices.plainChanges)
        }
        devices.disposing = { [unowned devices] in
            devices.record(33, 0.13 / gain, channels: 3)
            devices.record(7, 0.14, channels: 1)
            devices.notify(devices.plainChanges)
        }
        let stream = mic.start()
        var speech = Sound()
        speech.add(Self.blocks(20, 0.09))
        devices.send(speech.samples)
        mic.heard(speech)
        devices.change { $0.running = true }
        devices.send(Self.blocks(350, 0.10))
        devices.advance(3500)
        if !fails {
            devices.send(Self.blocks(40, 0))
            Microphone.queue.sync { devices.record(91, 0.15 / gain, channels: 3) }
            devices.advance(1500)
        }
        devices.send(Self.blocks(4, 0) + Self.blocks(14, 0.16))
        devices.stop(mic)
        var received: [Float] = []
        for await (piece, clean) in stream {
            #expect(!clean && !piece.isEmpty)
            received += piece
        }
        var expected = speech.samples + Self.blocks(350, 0.10) + Self.blocks(9, 0.11) + Self.blocks(50, 0.12)
        if !fails { expected += Self.blocks(91, 0.15) + Self.blocks(33, 0.13) + Self.blocks(7, 0.14) }
        expected += Self.blocks(4, 0) + Self.blocks(14, 0.16)
        #expect(received.count == expected.count)
        let intact = zip(received, expected).allSatisfy { abs($0 - $1) < 0.000001 }
        #expect(intact)
        #expect(devices.opens == [nil, 2])
        #expect(devices.closed == (fails ? 1 : 2))
        #expect(devices.lines.withLock { $0.count == 1 && $0[0].contains("failed") })
    }

    @Test func aNewRateNeedsANewConverterAfterAFailedSwitch() {
        let devices = Devices(82), mic = devices.microphone()
        devices.speakers.running = false
        _ = mic.start()
        devices.send(Self.blocks(5, 0.04))
        devices.playDuringSpeech()
        Microphone.queue.sync {
            devices.plainRate = 48000
            devices.notify(devices.plainChanges)
        }
        devices.advance(1500)
        devices.stop(mic)
        #expect(devices.opens == [nil, 2, nil])
        #expect(devices.closed == 3)
    }

    @Test(arguments: [false, true]) func noGapForAnAlertOrABusyInput(busy: Bool) async {
        let devices = Devices(busy ? 44 : 45)
        devices.speakers.running = false
        await devices.listen {
            await devices.feed(Self.blocks(30, 0.12))
            devices.change { $0.running = true }
            if busy { Microphone.queue.sync { devices.taken = devices.id } }
            await devices.feed(Self.syllables(15))
            devices.advance(3000)
            #expect(devices.opened == [nil])
            if !busy { devices.change { $0.running = false } }
            await devices.feed(Self.blocks(40, 0.08) + Self.blocks(70, 0))
            devices.advance(1100)
            #expect(devices.opened == [nil])
        }
        #expect(devices.gaps.withLock { $0 } == 0)
        #expect(devices.levels.withLock { $0.count } == 441)
    }

    @Test func playbackKeepsTheInputThatActuallyGaveSound() {
        let devices = Devices(37), mic = devices.microphone()
        devices.speakers.running = false
        devices.backup = 49
        _ = mic.start()
        devices.advance(650)
        devices.send(Self.blocks(3, 0.001))
        Microphone.queue.sync { devices.taken = 37 }
        devices.playDuringSpeech()
        #expect(Microphone.queue.sync { devices.inputs } == [37, 49, 49])
        devices.advance(1500)
        #expect(Microphone.queue.sync { devices.inputs } == [37, 49, 49])
        Microphone.queue.sync {
            devices.id = 63
            devices.notify(devices.inputChanges)
        }
        Microphone.queue.sync {}
        devices.stop(mic)
        #expect(devices.inputs.last == 63)
    }

    @Test func theLastWordIsHeardWhileTheUnitIsBeingDisposed() async {
        let devices = Devices(51)
        let events = Mutex<[String]>([])
        let heard = DispatchSemaphore(value: 0)
        devices.disposing = {
            _ = heard.wait(timeout: .now() + 1)
            events.withLock { $0.append("disposed") }
        }
        await devices.listen(engine: { samples in
            events.withLock { $0.append("heard") }
            heard.signal()
            return []
        }) {
            await devices.feed(Self.blocks(23, 0.08))
            #expect(events.withLock { $0.isEmpty })
        }
        #expect(events.withLock { $0 } == ["heard", "disposed"])
    }

    @Test func releaseKeepsTheLastSyllableBeforeSetupReturns() async {
        let devices = Devices(75)
        devices.speakers.running = false
        let (recorded, ready) = AsyncStream<Bool>.makeStream()
        let resume = DispatchSemaphore(value: 0)
        let hearing = Mutex<[Float]>([])
        devices.opening = { [unowned devices] in
            devices.record(8, 0.06, channels: 1)
            devices.record(14, 0.008, channels: 3)
            ready.yield(true)
            let result = resume.wait(timeout: .now() + 2)
            #expect(result == .success)
        }
        await devices.listen(engine: { samples in
            hearing.withLock { $0 = samples }
            resume.signal()
            return []
        }) {
            await devices.feed(Self.blocks(6, 0.04))
            devices.change { $0.running = true }
            Microphone.queue.async {
                devices.clock += .milliseconds(3500)
                devices.current?.read()
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { ready.finish() }
            var writes = recorded.makeAsyncIterator()
            guard await writes.next() != nil else { Issue.record("Setup never began"); return }
            for _ in 0..<100 {
                if devices.levels.withLock({ $0.count > 6 }) { break }
                try? await Task.sleep(for: .milliseconds(5))
            }
            #expect(devices.levels.withLock { $0.count > 6 })
            devices.record(2, 0.012, channels: 3)
        }
        let gain = powf(10, 25 / 20)
        let expected = Self.blocks(6, 0.04) + Self.blocks(8, 0.06) + Self.blocks(14, 0.008 * gain) + Self.blocks(2, 0.012 * gain)
        let got = hearing.withLock { Array($0.prefix(expected.count)) }
        let intact = got.count == expected.count && zip(got, expected).allSatisfy { abs($0 - $1) < 0.000001 }
        #expect(intact)
    }

    @Test func releaseKeepsTheFirstCleanSoundWhilePlainIsStopping() async {
        let devices = Devices(78), mic = devices.microphone()
        devices.speakers.running = false
        let (stopping, signal) = AsyncStream<Bool>.makeStream()
        let resume = DispatchSemaphore(value: 0)
        devices.stoppingPlain = {
            signal.yield(true)
            let result = resume.wait(timeout: .now() + 1)
            #expect(result == .success)
        }
        let pieces = mic.start()
        devices.change { $0.running = true }
        DispatchQueue.global().async { devices.send(Self.blocks(1, 0.21)) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { signal.finish() }
        var events = stopping.makeAsyncIterator()
        let entered = await events.next()
        mic.stop()
        var last: [Float] = []
        for await (piece, clean) in pieces where clean { last += piece }
        resume.signal()
        Microphone.queue.sync {}
        #expect(entered == true)
        #expect(last == Self.blocks(1, 0.21))
    }

    @Test(arguments: [false, true]) func escapeWaitsForCaptureToStopButNotDisposal(released: Bool) async {
        let devices = Devices(76), mic = devices.microphone()
        let events = Mutex<[String]>([])
        let closed = DispatchSemaphore(value: 0)
        devices.stopping = {
            _ = closed.wait(timeout: .now() + 0.05)
            events.withLock { $0.append("stopped") }
        }
        devices.disposing = {
            _ = closed.wait(timeout: .now() + 1)
            events.withLock { $0.append("disposed") }
        }
        let ears = Ears(folder: URL(filePath: "/nowhere")) { _ in }
        await ears.close(1)
        let listening = Task { await ears.open(1, from: 0, microphone: mic) { true } }
        let opened = await devices.waitForOpen(1)
        #expect(opened)
        if released {
            await ears.finish(1)
            await listening.value
        }
        await ears.close(2)
        events.withLock { $0.append("closed") }
        closed.signal()
        await listening.value
        Microphone.queue.sync {}
        #expect(events.withLock { $0 } == ["stopped", "closed", "disposed"])
    }

    @Test(arguments: [false, true]) func stopWhileOpeningAndOpenAgain(switching: Bool) async {
        let devices = Devices(switching ? 55 : 56), mic = devices.microphone()
        let (began, signal) = AsyncStream<Bool>.makeStream()
        let resume = DispatchSemaphore(value: 0)
        devices.speakers.running = !switching
        devices.opening = { [unowned devices] in
            if switching { devices.record(35, 0.19, channels: 1) }
            signal.yield(true)
            let result = resume.wait(timeout: .now() + 1)
            #expect(result == .success)
            devices.opening = { [unowned devices] in
                #expect(devices.closed == (switching ? 2 : 1))
            }
        }
        let pieces = mic.start()
        if switching {
            Microphone.queue.async {
                devices.speakers.running = true
                var address = AudioObjectPropertyAddress()
                _ = Microphone.Listener.changed(0, 1, &address, devices.watching)
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { signal.finish() }
        var starts = began.makeAsyncIterator()
        let entered = await starts.next()
        mic.stop()
        await mic.waitForStop()
        var received = 0
        for await _ in pieces { received += 1 }
        #expect(entered == true && received == 0)
        let next = devices.microphone()
        _ = next.start()
        resume.signal()
        devices.stop(next)
        #expect(devices.opens == (switching ? [nil, 2, 2] : [2, 2]))
        #expect(devices.starts == 1)
        #expect(devices.closed == devices.opens.count)
        #expect(devices.ring == nil && devices.plain == nil)
    }

    @Test func stoppedWhileStillWaitingForThePreviousDisposal() {
        let devices = Devices(66), mic = devices.microphone()
        let resume = DispatchSemaphore(value: 0)
        devices.disposing = { [unowned devices] in
            _ = resume.wait(timeout: .now() + 1)
            devices.disposing = nil
        }
        _ = mic.start()
        #expect(devices.opened == [2])
        mic.stop()
        let missed = devices.microphone(), next = devices.microphone()
        _ = missed.start()
        missed.stop()
        _ = next.start()
        resume.signal()
        devices.stop(next)
        #expect(devices.opens == [2, 2])
        #expect(devices.closed == 2)
    }

    @Test(arguments: [false, true]) func onlyThePersonReachesTheModelAndTheOrb(person: Bool) async {
        let devices = Devices(), mic = devices.microphone()
        let levels = Mutex<[Float]>([])
        let first = Mutex<[Float]?>(nil)
        let ears = Ears(folder: URL(filePath: "/nowhere"), engine: { samples in
            first.withLock { if $0 == nil { $0 = samples } }
            return []
        }) { news in
            if case .level(let level) = news { levels.withLock { $0.append(level) } }
        }
        await ears.close(1)
        let listening = Task { await ears.open(1, from: 0, microphone: mic) { true } }
        let opened = await devices.waitForOpen(1)
        devices.advance(760)
        devices.send(Self.blocks(120, 0.011))
        for _ in 0..<200 {
            if levels.withLock({ $0.count == 121 }) { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(opened && levels.withLock { $0.count == 121 && $0.allSatisfy { $0 == 0 } })
        #expect(devices.lines.withLock { $0.first } == "echo removal on, first sound after 760 ms")
        if person {
            let word = Self.blocks(25, 0.005) + Self.blocks(10, 0.025)
            devices.send(word)
            for _ in 0..<200 {
                if first.withLock({ $0 != nil }) { break }
                try? await Task.sleep(for: .milliseconds(5))
            }
            let hearing = first.withLock { $0 ?? [] }
            let intact = hearing == Ears.filled(Self.blocks(16, 0) + Self.blocks(10, 0.011) + word)
            #expect(intact)
            #expect(levels.withLock { ($0.last ?? 0) > 0 })
        }
        await ears.finish(1)
        await listening.value
        #expect(first.withLock { $0 != nil } == person)
    }

    @Test func aSoftBeginningComesBackInTheSameHearing() {
        let quiet = Self.blocks(60, 0.011), soft = Self.blocks(25, 0.005)
        let voice = Self.blocks(10, 0.014), tail = Self.blocks(41, 0.002)
        var clean = Sound(), plain = Sound()
        for piece in [quiet, soft, Array(voice.dropLast())] {
            clean.add(piece, clean: true)
            plain.add(piece)
        }
        #expect(clean.voice == nil && clean.near == nil && clean.level == 0)
        #expect(clean.samples.allSatisfy { $0 == 0 })
        clean.add([voice.last!], clean: true)
        #expect(clean.samples.suffix(soft.count + voice.count).elementsEqual(soft + voice))
        #expect(clean.voice == clean.now && clean.near == clean.now && clean.level > 0)
        clean.add(tail, clean: true)
        #expect(clean.samples == Self.blocks(50, 0) + Self.blocks(10, 0.011) + soft + voice + Self.blocks(40, 0.002) + Self.blocks(1, 0))
        let summary = clean.endEcho()
        #expect(summary == "echo removal held back 0.51 s, loudest -39.2 dBFS")
        plain.add([voice.last!] + tail)
        #expect(plain.samples == quiet + soft + voice + tail)
        #expect(plain.voice != nil && plain.near != nil)
    }

    @Test func tenOfTheLastTwentyBlocksMustBeLoudOnAverage() {
        let loud = Self.blocks(1, 0.013)
        var quiet = Self.blocks(1, 0.001)
        quiet[0] = 0.1
        var sound = Sound(from: 5)
        for _ in 0..<9 { sound.add(loud + quiet, clean: true) }
        sound.add(quiet + quiet + loud, clean: true)
        #expect(sound.voice == nil && sound.samples.allSatisfy { $0 == 0 })
        sound.add(loud, clean: true)
        #expect(sound.voice == sound.now && sound.near == sound.now)
        #expect(sound.samples.starts(with: loud + quiet))
    }

    @Test func unevenPiecesGiveTheSameVoiceAndKeepTheEnd() {
        let quiet = Self.blocks(80, 0.005)
        let first = Self.blocks(20, 0.1), second = Self.blocks(15, 0.021)
        let last = [Float](repeating: 0.008, count: 63)
        let input = quiet + first + quiet + second + last
        var all = Sound(), pieces = Sound()
        all.add(input, clean: true)
        for i in stride(from: 0, to: input.count, by: 147) {
            pieces.add(Array(input[i..<min(i + 147, input.count)]), clean: true)
        }
        #expect(pieces.now == all.now && pieces.samples == all.samples)
        #expect(pieces.samples.suffix(last.count).elementsEqual(last))
        #expect(pieces.voice == all.voice && pieces.near == all.near && pieces.level == all.level)
    }
}
