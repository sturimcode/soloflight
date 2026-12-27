@preconcurrency import AVFoundation
import CoreAudio
import Synchronization

/// Takes sound from the microphone in pieces of about 10 ms, at 16,000 samples a second.
final class Microphone: @unchecked Sendable {
    /// Sound on its way from the audio thread, which may never wait for anything.
    final class Ring: Sendable {
        private static let size = 1 << 17
        nonisolated(unsafe) private let store = UnsafeMutablePointer<Float>.allocate(capacity: size)
        private let written = Atomic<Int>(0), taken = Atomic<Int>(0)
        private let first = Atomic<UInt64>(0)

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
                        store[index] = (j < count ? store[index] : 0) + (sample.isFinite ? sample : 0) + (second.isFinite ? second : 0)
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
            let end = written.load(ordering: .acquiring), start = taken.load(ordering: .relaxed)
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

        mutating func watch(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) throws -> AudioObjectPropertyAddress {
            var address = AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectAddPropertyListener(object, &address, Self.changed, context) == noErr else { throw CocoaError(.featureUnsupported) }
            watches.append((object, address))
            return address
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

    /// Everything below is only used on this queue.
    static let queue = DispatchQueue(label: "microphone", qos: .userInteractive)
    private var sources: [Source] = []
    private var changes: Listener?
    private var first: FirstSound?
    private var silent: Ears.InputKind?
    private var timer: DispatchSourceTimer?
    private var out: AsyncStream<[Float]>.Continuation?
    private var wait = Wait()
    private let tell: @Sendable (Ears.News) -> Void

    init(tell: @escaping @Sendable (Ears.News) -> Void) { self.tell = tell }

    /// Asks the person the first time.
    static func isAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .audio)
        default: false
        }
    }

    /// Everything from now until `stop`. Ends sooner when there is no microphone, or when it goes away and no other one takes its place.
    func start() -> AsyncStream<[Float]> {
        let (stream, out) = AsyncStream<[Float]>.makeStream()
        Self.queue.async { [self] in
            self.out = out
            wait = Wait()
            connect()
        }
        return stream
    }

    /// A headset that has just been put on can take a moment before it gives any sound.
    private func connect() {
        guard let out, sources.isEmpty else { return }
        do {
            // Watch before reading. A change of default matters even after the built-in input has taken over.
            changes = Listener { [weak self] in self?.changed() }
            let system = AudioObjectID(kAudioObjectSystemObject)
            var source = try changes!.watch(system, kAudioHardwarePropertyDefaultInputDevice)
            var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
            guard AudioObjectGetPropertyData(system, &source, 0, nil, &size, &device) == noErr, device != kAudioObjectUnknown else { throw CocoaError(.featureUnsupported) }
            let chosen = try open(device)
            sources = [chosen]
            let began = chosen.wait.began
            first = FirstSound(chosen: device, began: began)
            let timer = DispatchSource.makeTimerSource(queue: Self.queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
            timer.setEventHandler { [weak self] in
                guard let self, first?.began == began else { return }
                read(out)
            }
            timer.resume()
            self.timer = timer
        } catch {
            letGo()
            guard .now < wait.until else { return out.finish() }
            Self.queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.connect() }
        }
    }

    private func changed() {
        letGo()
        out?.yield([])  // Until there is sound again nobody is heard.
        wait = Wait()
        connect()
    }

    private func open(_ device: AudioDeviceID, alongside chosen: Ring? = nil) throws -> Source {
        let ring = Ring()
        var listener = Listener { [weak self] in self?.changed() }
        var id: AudioDeviceIOProcID?
        func close() {
            if let id {
                AudioDeviceStop(device, id)
                AudioDeviceDestroyIOProcID(device, id)
            }
            listener.remove()
        }
        var opened = false
        defer { if !opened { close() } }
        _ = try listener.watch(device, kAudioDevicePropertyDeviceIsAlive)
        _ = try listener.watch(device, kAudioDevicePropertyNominalSampleRate)
        var size: UInt32 = 0

        // The first two channels can belong to different streams. Check the format the callback gets for each one.
        var inputs = try listener.watch(device, kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput)
        guard AudioObjectGetPropertyDataSize(device, &inputs, 0, nil, &size) == noErr, size > 0 else { throw CocoaError(.featureUnsupported) }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.stride)
        guard AudioObjectGetPropertyData(device, &inputs, 0, nil, &size, &streams) == noErr else { throw CocoaError(.featureUnsupported) }
        var rate = 0.0
        for stream in streams.prefix(2) {
            var input = try listener.watch(stream, kAudioStreamPropertyVirtualFormat)
            var format = AudioStreamBasicDescription()
            size = UInt32(MemoryLayout.size(ofValue: format))
            guard AudioObjectGetPropertyData(stream, &input, 0, nil, &size, &format) == noErr, format.mSampleRate > 0, format.mChannelsPerFrame > 0,
                  format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32,
                  rate == 0 || rate == format.mSampleRate else { throw CocoaError(.featureUnsupported) }
            rate = format.mSampleRate
            if format.mChannelsPerFrame > 1 { break }
        }

        // A nil queue lets the audio thread write straight into the ring.
        guard AudioDeviceCreateIOProcIDWithBlock(&id, device, nil, ring.receive) == noErr, let id else { throw CocoaError(.featureUnsupported) }
        Self.disableOutputs(on: device, for: id)
        if let chosen { chosen.compare(); ring.compare() }
        guard AudioDeviceStart(device, id) == noErr else { throw CocoaError(.featureUnsupported) }
        let started = ContinuousClock.now
        if chosen == nil { tell(.started(asked: wait.began, at: started)) }
        guard let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let wanted = AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1),
              let converter = AVAudioConverter(from: mono, to: wanted) else { throw CocoaError(.featureUnsupported) }
        opened = true
        return Source(device: device, ring: ring, converter: converter, mono: mono, wanted: wanted, wait: Wait(from: started), close: close)
    }

    private func read(_ out: AsyncStream<[Float]>.Continuation) {
        guard var first else { return }
        if sources.count == 2, sources[1].ring.firstSound < sources[0].ring.firstSound { sources.swapAt(0, 1) }
        var i = 0
        while i < sources.count {
            if let piece = sources[i].take() {
                if let sound = first.take(piece, from: sources[i].device) {
                    out.yield(sound)
                    if self.first?.winner == nil {
                        self.first = first
                        report(first)
                        if sources.count == 2 { sources.remove(at: 1 - i).close() }
                    }
                    return
                }
            } else if .now >= sources[i].wait.until {
                // A device can go away without saying so. The other one can still give sound.
                sources.remove(at: i).close()
                continue
            }
            i += 1
        }
        guard !sources.isEmpty else {
            letGo()
            return out.finish()
        }
        guard first.winner == nil else { return }
        let chosen = first.chosen, now = ContinuousClock.now
        if let device = first.fallback(at: now, {
            silent = Self.kind(of: chosen)
            return silent == .builtIn ? nil : Self.builtIn()
        }), let other = try? open(device, alongside: sources[0].ring) {
            sources.append(other)
        }
        if first.warn(at: now) { tell(.noSound(Self.name(of: chosen))) }
        self.first = first
    }

    // Even after the warning either input can win. Only the outcome or the end tells us which.
    private func report(_ first: FirstSound) {
        guard let silent else { return }
        tell(.silent(silent, after: (.now - first.began) / .seconds(1), builtIn: first.winner != nil && first.winner != first.chosen))
        self.silent = nil
    }

    private static func kind(of device: AudioDeviceID) -> Ears.InputKind {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var transport: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr else { return .other }
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .bluetooth
        case kAudioDeviceTransportTypeUSB: return .usb
        case kAudioDeviceTransportTypeBuiltIn: return .builtIn
        case kAudioDeviceTransportTypeVirtual: return .virtual
        default: return .other
        }
    }

    private static func builtIn() -> AudioDeviceID? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return nil }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.stride)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return nil }
        var inputs = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        return devices.first { kind(of: $0) == .builtIn && AudioObjectGetPropertyDataSize($0, &inputs, 0, nil, &size) == noErr && size > 0 }
    }

    private static func name(of device: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: name))
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    /// A headset can be a speaker too. Turn off its outputs for this callback alone. Even where that isn't supported the system supplies zeroed buffers.
    private static func disableOutputs(on device: AudioDeviceID, for id: AudioDeviceIOProcID) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return }
        address.mSelector = kAudioDevicePropertyIOProcStreamUsage
        let usage = unusedOutputs(Int(size) / MemoryLayout<AudioStreamID>.stride, for: id)
        usage.withUnsafeBytes { _ = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32($0.count), $0.baseAddress!) }
    }

    /// The structure has room for one switch. All other streams need a switch of their own after it.
    static func unusedOutputs(_ count: Int, for id: AudioDeviceIOProcID) -> Data {
        let usage = AudioHardwareIOProcStreamUsage(mIOProc: unsafeBitCast(id, to: UnsafeMutableRawPointer.self), mNumberStreams: UInt32(count), mStreamIsOn: 0)
        var data = Data(count: MemoryLayout.size(ofValue: usage) + (count - 1) * MemoryLayout<UInt32>.size)
        data.withUnsafeMutableBytes { $0.storeBytes(of: usage, as: AudioHardwareIOProcStreamUsage.self) }
        return data
    }

    private func letGo() {
        timer?.cancel()
        timer = nil
        if let first { report(first) }
        first = nil
        for source in sources { source.close() }
        sources = []
        changes?.remove()
        changes = nil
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
        Self.queue.sync {
            letGo()
            out?.finish()
            out = nil
        }
    }
}
