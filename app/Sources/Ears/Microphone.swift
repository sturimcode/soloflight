@preconcurrency import AVFoundation
import CoreAudio
import Synchronization

/// Takes sound from the microphone in pieces of about 10 ms, at 16,000 samples a second.
final class Microphone: SoundSource, @unchecked Sendable {
    /// Sound on its way from the audio thread, which may never wait for anything.
    final class Ring: Sendable {
        private static let size = 1 << 17
        nonisolated(unsafe) private let store = UnsafeMutablePointer<Float>.allocate(capacity: size)
        private let written = Atomic<Int>(0), taken = Atomic<Int>(0)
        private let first = Atomic<UInt64>(0)
        let renderStatus = Atomic<OSStatus>(noErr)
        let switching = Atomic(false)
        nonisolated(unsafe) private var normalChannels = 0  // Only the audio thread writes this.

        init() { store.initialize(repeating: 0, count: Self.size) }
        deinit { store.deallocate() }

        // The system copies this block. A call still in progress when the device stops owns the ring until it returns.
        var receive: AudioDeviceIOBlock { { [self] _, list, _, _, _ in write(list) } }

        // Both devices can give sound between two reads. The first may already have sent some during the search.
        func compare() {
            first.store(.max, ordering: .relaxed)
            stamp(taken.load(ordering: .relaxed)..<written.load(ordering: .acquiring))
        }

        var firstSound: UInt64 { first.load(ordering: .relaxed) }

        private func stamp(_ frames: Range<Int>) {
            guard firstSound == .max else { return }
            for i in frames where store[i & (Self.size - 1)] != 0 {
                first.store(AudioGetCurrentHostTime(), ordering: .relaxed)
                break
            }
        }

        /// The first two inputs in one, because someone may have their microphone in the second. What comes after those is often what the Mac itself is playing.
        func write(_ list: UnsafePointer<AudioBufferList>) {
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
            // Creating the voice unit adds channels and makes the running plain input 25 dB quieter.
            var supplied = 0
            for i in 0..<buffers.count { supplied += Int(buffers[i].mNumberChannels) }
            if normalChannels == 0 || !switching.load(ordering: .acquiring) { normalChannels = supplied }
            let gain: Float = supplied > normalChannels ? 17.782794 : 1
            let at = written.load(ordering: .relaxed)
            // Never write over samples still being read, even when the other thread falls behind.
            let room = Self.size - (at - taken.load(ordering: .acquiring))
            var channels = 0, count = 0
            for i in 0..<min(2, buffers.count) {
                let buffer = buffers[i], stride = Int(buffer.mNumberChannels)
                guard stride > 0 else { continue }
                if let from = buffer.mData?.assumingMemoryBound(to: Float.self) {
                    let frames = min(room, Int(buffer.mDataByteSize) / MemoryLayout<Float>.stride / stride)
                    for j in 0..<frames {
                        let index = (at + j) & (Self.size - 1)
                        let sample = from[j * stride], second = channels == 0 && stride > 1 ? from[j * stride + 1] : 0
                        store[index] = (j < count ? store[index] : 0) + gain * ((sample.isFinite ? sample : 0) + (second.isFinite ? second : 0))
                    }
                    count = max(count, frames)
                }
                channels += stride
                if channels >= 2 { break }
            }
            stamp(at..<(at + count))
            written.store(at + count, ordering: .releasing)
        }

        func take() -> [Float] {
            let start = taken.load(ordering: .relaxed)
            // Feed the converter in small pieces even after a long wait for the voice unit.
            let end = min(written.load(ordering: .acquiring), start + (switching.load(ordering: .relaxed) ? 1024 : Self.size))
            defer { taken.store(end, ordering: .releasing) }
            return (start..<end).map { store[$0 & (Self.size - 1)] }
        }
    }

    /// A notification can still arrive after its listener was removed. Pass only a number and look it up once back on our queue.
    struct Listener {
        private static let live = Mutex((last: 0, calls: [Int: @Sendable () -> Void]()))
        private let number: Int
        private var watches: [(AudioObjectID, AudioObjectPropertyAddress)] = []
        var context: UnsafeMutableRawPointer? { UnsafeMutableRawPointer(bitPattern: number) }

        init(_ call: @escaping @Sendable () -> Void) {
            number = Self.live.withLock {
                $0.last += 1
                $0.calls[$0.last] = call
                return $0.last
            }
        }

        static let changed: AudioObjectPropertyListenerProc = { _, _, _, context in
            let number = Int(bitPattern: context)
            Microphone.queue.async {
                let call = live.withLock { $0.calls[number] }
                call?()
            }
            return noErr
        }

        mutating func watch(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, element: UInt32 = kAudioObjectPropertyElementMain) throws {
            var address = AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: element)
            guard AudioObjectAddPropertyListener(object, &address, Self.changed, context) == noErr else { throw CocoaError(.featureUnsupported) }
            watches.append((object, address))
        }

        func remove() {
            Self.live.withLock { $0.calls[number] = nil }
            for (object, var address) in watches { AudioObjectRemovePropertyListener(object, &address, Self.changed, context) }
        }
    }

    /// A headset needs longer to switch on than to give the next piece of sound.
    struct Wait {
        let began: ContinuousClock.Instant
        private(set) var until: ContinuousClock.Instant
        init(from now: ContinuousClock.Instant = .now) { (began, until) = (now, now + .seconds(8)) }
        mutating func heard(at now: ContinuousClock.Instant = .now) { until = now + .seconds(3) }
    }

    private struct Source {
        let device: AudioDeviceID
        let ring: Ring
        let converter: AVAudioConverter
        let mono: AVAudioFormat, wanted: AVAudioFormat
        var wait: Wait
        let close: () -> Void

        mutating func take() -> [Float]? {
            let samples = ring.take()
            guard !samples.isEmpty else { return nil }
            wait.heard()
            return Microphone.convert(samples, converter, mono, wanted)
        }
    }

    private struct Pair: Hashable { let input: AudioDeviceID, output: AudioDeviceID }
    private static let failed = Mutex(Set<Pair>())
    private let devices: any Devices
    private let now: @Sendable () -> ContinuousClock.Instant
    private let tell: @Sendable (Ears.News) -> Void
    private let quiet = Atomic<Bool>(true)
    private let (pieces, out) = MicrophoneStream.makeStream()
    private let cancelled = Atomic(false)
    private let capturing = DispatchGroup()

    // Keep reading during setup. Only forward an input that was already being heard.
    private let delivery = DispatchQueue(label: "plain microphone", qos: .userInteractive)
    private var previous: (source: Source, first: FirstSound)?

    private func drainPlain() {
        while let piece = previous?.source.take() {
            if previous?.first.winner != nil { out.yield((piece, false)) }
        }
    }

    func heard(_ sound: Sound, through used: Double = 0) {
        // Once the app has acted on the last words, nobody has to pause first. Words and sound don't end at exactly the same moment.
        quiet.store(sound.voice.map { sound.now >= $0 + 0.6 || used > 0 && $0 < used + 0.3 } ?? true, ordering: .relaxed)
    }

    /// Everything below is only used on this queue.
    static let queue = DispatchQueue(label: "microphone", qos: .userInteractive)
    private var sources: [Source] = []
    private var changes: Listener?, speakers: Listener?
    private var echo: (pair: Pair, began: ContinuousClock.Instant)?
    private var check: ContinuousClock.Instant?, switchBy: ContinuousClock.Instant?
    private var quietOutput: AudioDeviceID?, talked = false
    private var timer: DispatchSourceTimer?, forwarding: DispatchSourceTimer?
    private var first: FirstSound?
    private var silent: Ears.InputKind?
    private var wait = Wait()

    init(devices: any Devices = Mac(), now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }, tell: @escaping @Sendable (Ears.News) -> Void) {
        (self.devices, self.now, self.tell) = (devices, now, tell)
    }

    /// Asks the person the first time.
    static func isAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }

    /// Everything from now until `stop`. Ends sooner when there is no microphone, or when it goes away and no other one takes its place.
    func start() -> MicrophoneStream {
        Self.queue.async { [self] in
            timer = everyBlock(on: Self.queue) { [weak self] in self?.read() }
            changed()
        }
        return pieces
    }

    private func everyBlock(on queue: DispatchQueue, _ action: @escaping @Sendable () -> Void) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
        timer.setEventHandler(handler: action)
        timer.resume()
        return timer
    }

    /// A headset that has just been put on can take a moment before it gives any sound.
    private func connect(_ keep: AudioDeviceID? = nil) {
        guard !cancelled.load(ordering: .acquiring), sources.isEmpty else { return }
        do {
            if keep == nil { changes = Listener { [weak self] in self?.changed() } }
            let device = try keep ?? devices.input(watching: &changes!)
            // An external microphone must prove it works before we spend its fallback time on the voice unit.
            if keep != nil || devices.kind(device) == .builtIn { playback(opening: device) }
            guard !cancelled.load(ordering: .acquiring) else { return }
            if sources.isEmpty { sources = [try open(device)] }
            first = FirstSound(chosen: device, began: sources[0].wait.began)
        } catch {
            letGo()
            guard .now < wait.until else { return out.finish() }
            Self.queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.connect() }
        }
    }

    private var canSwitch: Bool { quiet.load(ordering: .relaxed) || switchBy.map { now() >= $0 } == true }

    private func busy(_ device: AudioDeviceID, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeInput) -> Bool {
        let input = scope == kAudioDevicePropertyScopeInput
        if devices.running(device) == false { return false }
        return (try? devices.processes.contains { process in
            guard try (input ? process.isRunningInput : process.isRunningOutput), try process.pid != getpid() else { return false }
            // CoreSpeech only listens along for "Hey Siri". Nobody hears what it records.
            if (try? process.bundleID) == "com.apple.CoreSpeech" { return false }
            let data = try process.propertyData(address: PropertyAddress(kAudioProcessPropertyDevices, scope: scope))
            return data.withUnsafeBytes { bytes in
                (0..<(bytes.count / 4)).contains { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: AudioDeviceID.self) == device }
            }
        }) ?? input
    }

    private func playback(opening: AudioDeviceID? = nil) {
        guard !cancelled.load(ordering: .acquiring), sources.count <= 1, let input = opening ?? sources.first?.device else { return }
        speakers?.remove()
        speakers = Listener { [weak self] in self?.playback() }
        let output = devices.output(watching: &speakers!, routeOnly: echo != nil)
        if let echo {
            if output?.id != echo.pair.output || output?.onEars == true { changed(input) }
            return
        }
        let wasQuiet = check == nil ? quiet.load(ordering: .relaxed) : quietOutput != nil
        (check, quietOutput) = (nil, nil)
        guard let output, output.audible else { switchBy = nil; return }
        let pair = Pair(input: input, output: output.id)
        guard !Self.failed.withLock({ $0.contains(pair) }) else { switchBy = nil; return }
        check = now() + .milliseconds(500)
        talked = !quiet.load(ordering: .relaxed)
        let playing = busy(output.id, scope: kAudioDevicePropertyScopeOutput)
        if !playing, quiet.load(ordering: .relaxed) { quietOutput = output.id }
        guard playing, !busy(input) else { switchBy = nil; return }
        if first?.winner != nil, wasQuiet { return changed(input) }
        if first?.winner != nil, !canSwitch {
            switchBy = switchBy ?? now() + .milliseconds(3500)
            return
        }
        switchBy = nil
        echo = (pair, now())
        if let first {
            let plain = sources.removeLast()
            plain.ring.switching.store(true, ordering: .releasing)
            delivery.sync { previous = (plain, first) }
            forwarding = everyBlock(on: delivery) { [weak self] in self?.drainPlain() }
            self.first = FirstSound(chosen: input, began: first.began)
        }
        do { sources = [try open(input, removing: output.id)] }
        catch { failed("status \((error as NSError).code)") }
    }

    private func failed(_ reason: String) {
        guard let echo, !cancelled.load(ordering: .acquiring) else { return }
        _ = Self.failed.withLock { $0.insert(echo.pair) }
        let status = sources.first?.ring.renderStatus.load(ordering: .relaxed) ?? noErr
        tell(.echo("echo removal failed, \(reason)" + (status == noErr ? "" : ", status \(status)")))
        (self.echo, check) = (nil, nil)
        if first != nil { changed(echo.pair.input) }
    }

    private func changed(_ keep: AudioDeviceID? = nil) {
        if keep != nil, forwarding != nil {
            sources.popLast()?.close()
            guard let (plain, selection) = endForwarding() else { return }
            plain.ring.switching.store(false, ordering: .releasing)
            (sources, first, echo) = ([plain], selection, nil)
            if devices.rate(plain.device) == plain.mono.sampleRate { return playback() }
        }
        if first != nil { out.yield(([], false)) }
        letGo(keepListeners: keep != nil)
        wait = Wait()
        connect(keep)
    }

    private func open(_ device: AudioDeviceID, removing output: AudioDeviceID? = nil, alongside chosen: Ring? = nil) throws -> Source {
        let ring = Ring()
        var listener = Listener { [weak self] in
            // Channel changes from the voice unit can arrive after disposal. The ring already handles them.
            guard let self, echo == nil, let source = sources.first(where: { $0.ring === ring }) else { return }
            if devices.rate(device) != source.mono.sampleRate { changed() }
        }
        let capture: Capture
        do { capture = try devices.open(device, removing: output, into: ring, alongside: chosen, watching: &listener) }
        catch { listener.remove(); throw error }
        let active = capturing
        var running = false
        func close() {
            if running { capture.stop() }
            active.leave()
            listener.remove()
            capture.close()
        }
        active.enter()
        defer { if !running { close() } }
        guard !cancelled.load(ordering: .acquiring) else { throw CancellationError() }
        try capture.start()
        running = true
        let started = now()
        if chosen == nil { tell(.started(asked: wait.began, at: started)) }
        guard capture.rate > 0, let mono = AVAudioFormat(standardFormatWithSampleRate: capture.rate, channels: 1),
              let wanted = AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1),
              let converter = AVAudioConverter(from: mono, to: wanted) else { close(); throw CocoaError(.featureUnsupported) }
        return Source(device: device, ring: ring, converter: converter, mono: mono, wanted: wanted, wait: Wait(from: started), close: close)
    }

    // The first two channels can belong to different streams.
    static func format(_ hardware: AudioHardwareDevice, watch: (AudioStreamID) throws -> Void = { _ in }) throws -> (rate: Double, outputs: Int) {
        let streams = try hardware.streams, inputs = try streams.filter { try $0.direction == .input }
        guard try hardware.isAlive, !inputs.isEmpty else { throw CocoaError(.featureUnsupported) }
        var rate = 0.0
        for stream in inputs.prefix(2) {
            try watch(stream.id)
            let format = try stream.virtualFormat
            guard format.mSampleRate > 0, format.mChannelsPerFrame > 0,
                  format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
                  rate == 0 || rate == format.mSampleRate else { throw CocoaError(.featureUnsupported) }
            rate = format.mSampleRate
            if format.mChannelsPerFrame > 1 { break }
        }
        return (rate, streams.count - inputs.count)
    }

    static func plain(_ device: AudioDeviceID, ring: Ring, alongside chosen: Ring?, watching listener: inout Listener) throws -> Capture {
        let hardware = AudioHardwareDevice(id: device)
        try listener.watch(device, kAudioDevicePropertyDeviceIsAlive)
        try listener.watch(device, kAudioDevicePropertyNominalSampleRate)
        try listener.watch(device, kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput)
        let (rate, outputs) = try format(hardware) { try listener.watch($0, kAudioStreamPropertyVirtualFormat) }
        // A nil queue lets the audio thread write straight into the ring.
        var id: AudioDeviceIOProcID?
        guard AudioDeviceCreateIOProcIDWithBlock(&id, device, nil, ring.receive) == noErr, let id else { throw CocoaError(.featureUnsupported) }
        // A headset can be a speaker too. Turn off its outputs for this callback alone.
        if outputs > 0 {
            let address = PropertyAddress(kAudioDevicePropertyIOProcStreamUsage, scope: kAudioDevicePropertyScopeOutput)
            try? hardware.setPropertyData(address: address, data: unusedOutputs(outputs, for: id))
        }
        if let chosen { chosen.compare(); ring.compare() }
        return Capture(rate: rate, start: { try hardware.start(IOProcID: id) }, stop: { try? hardware.stop(IOProcID: id) },
                       close: { AudioDeviceDestroyIOProcID(device, id) })
    }

    func read() {
        if switchBy != nil, canSwitch { playback() }
        // Look again as soon as they have stopped talking, so that what they asked for can't start to play in between.
        if let check, now() >= check || talked && quiet.load(ordering: .relaxed) {
            (self.check, talked) = (now() + .milliseconds(500), false)
            if let input = echo?.pair.input, busy(input) { return changed(input) }
            if echo == nil { playback() }
        }
        guard !cancelled.load(ordering: .acquiring), var first else { return }
        if sources.count == 2, sources[1].ring.firstSound < sources[0].ring.firstSound { sources.swapAt(0, 1) }
        var i = 0
        while i < sources.count {
            if let piece = sources[i].take() {
                if let sound = first.take(piece, from: sources[i].device) {
                    let selecting = self.first?.winner == nil
                    if selecting, echo == nil {
                        report(first)
                        if sources.count == 2 { sources.remove(at: 1 - i).close() }
                        playback(opening: first.winner)
                        if echo != nil { return }
                    }
                    if selecting { self.first = first }
                    // After an alert the speakers can still be running. Check before passing on a new narrator.
                    if let output = quietOutput, !quiet.load(ordering: .relaxed) || busy(output, scope: kAudioDevicePropertyScopeOutput) {
                        playback()
                        if echo != nil { return }
                    }
                    let old = forwarding == nil ? nil : endForwarding()
                    out.yield((sound, echo != nil))
                    if selecting, let echo {
                        let ms = Int((now() - echo.began) / .milliseconds(1))
                        let action = old == nil ? "echo removal on" : "switched to echo removal"
                        tell(.echo("\(action), first sound after \(ms) ms"))
                        old?.source.close()
                    }
                    return
                }
            } else if .now >= sources[i].wait.until {
                // A device can go away without saying so. The other one can still give sound.
                if echo != nil { return failed("input stopped") }
                sources.remove(at: i).close()
                continue
            }
            i += 1
        }
        if echo != nil {
            if first.winner == nil, let started = sources.first?.wait.began, now() >= started + .milliseconds(1500) { failed("no sound in 1.5 s") }
            return
        }
        guard !sources.isEmpty else { letGo(); return out.finish() }
        guard first.winner == nil else { return }
        let chosen = first.chosen, now = now()
        if let device = first.fallback(at: now, {
            silent = devices.kind(chosen)
            return silent == .builtIn ? nil : devices.builtIn()
        }), let other = try? open(device, alongside: sources[0].ring) {
            sources.append(other)
        }
        if first.warn(at: now) { tell(.noSound(try? AudioHardwareDevice(id: chosen).name)) }
        self.first = first
    }

    // Even after the warning either input can win. Only the outcome or the end tells us which.
    private func report(_ first: FirstSound) {
        guard let silent else { return }
        tell(.silent(silent, after: (.now - first.began) / .seconds(1), builtIn: first.winner != nil && first.winner != first.chosen))
        self.silent = nil
    }

    /// The structure has room for one switch. All other streams need a switch of their own after it.
    static func unusedOutputs(_ count: Int, for id: AudioDeviceIOProcID) -> Data {
        let usage = AudioHardwareIOProcStreamUsage(mIOProc: unsafeBitCast(id, to: UnsafeMutableRawPointer.self), mNumberStreams: UInt32(count), mStreamIsOn: 0)
        var data = Data(count: MemoryLayout.size(ofValue: usage) + (count - 1) * MemoryLayout<UInt32>.size)
        data.withUnsafeMutableBytes { $0.storeBytes(of: usage, as: AudioHardwareIOProcStreamUsage.self) }
        return data
    }

    private func endForwarding() -> (source: Source, first: FirstSound)? {
        forwarding?.cancel()
        forwarding = nil
        return delivery.sync {
            drainPlain()
            defer { previous = nil }
            return previous
        }
    }

    private func letGo(keepListeners: Bool = false) {
        if let first { report(first) }
        endForwarding()?.source.close()
        (first, switchBy, echo, check, quietOutput) = (nil, nil, nil, nil, nil)
        for source in sources { source.close() }
        sources = []
        if keepListeners { return }
        speakers?.remove()
        changes?.remove()
        (speakers, changes) = (nil, nil)
    }

    static func convert(_ sound: [Float], _ converter: AVAudioConverter, _ from: AVAudioFormat, _ to: AVAudioFormat) -> [Float]? {
        guard !sound.isEmpty, let input = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(sound.count)),
              let output = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(sound.count) * to.sampleRate / from.sampleRate) + 64) else { return nil }
        input.frameLength = AVAudioFrameCount(sound.count)
        sound.withUnsafeBufferPointer { input.floatChannelData![0].update(from: $0.baseAddress!, count: sound.count) }
        nonisolated(unsafe) var isGiven = false
        nonisolated(unsafe) let piece = input  // The converter asks for it right away, on this thread.
        converter.convert(to: output, error: nil) { _, status in
            defer { isGiven = true }
            status.pointee = isGiven ? .noDataNow : .haveData
            return isGiven ? nil : piece
        }
        return output.frameLength > 0 ? Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength))) : nil
    }

    func stop() {
        guard !cancelled.exchange(true, ordering: .acquiringAndReleasing) else { return }
        delivery.sync { drainPlain(); out.finish() }
        delivery.async { [self] in previous?.source.close(); previous = nil }
        Self.queue.async { [self] in timer?.cancel(); letGo() }
    }

    func waitForStop() async {
        await withCheckedContinuation { done in capturing.notify(queue: .global()) { done.resume() } }
    }
}
