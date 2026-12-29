import CoreAudio
import Foundation

struct Output {
    var id: AudioDeviceID, running: Bool
    var onEars = false, muted = false
    var volume: Float?

    var audible: Bool { running && !onEars && !muted && (volume ?? 1) > 0 }

    static func onEars(source: UInt32? = nil, hasInput: Bool = false, terminals: [UInt32] = []) -> Bool {
        // Real devices give the codes of USB audio here, the constants stand for older ones.
        let onEars: Set<UInt32> = [0x6864706e, kAudioStreamTerminalTypeHeadphones, 0x302, 0x303, 0x401, 0x402] // 'hdpn' or 'hdph', headphones, glasses, handset, headset
        let speakers: Set<UInt32> = [0x6973706b, kAudioStreamTerminalTypeSpeaker, 0x301, 0x304, 0x305, 0x306, 0x403, 0x404, 0x405] // 'ispk', speakers of every kind, speakerphones
        let kinds = terminals + (source.map { [$0] } ?? [])
        if kinds.contains(where: onEars.contains) { return true }
        // An input of its own only counts for a device that doesn't say what it is. macOS gives the Mac's speakers one for as long as the voice unit runs.
        return hasInput && !kinds.contains(where: speakers.contains)
    }
}

extension Microphone {
    struct Capture {
        let rate: Double
        let start: () throws -> Void
        let stop: () -> Void
        let close: () -> Void
    }

    protocol Devices: Sendable {
        func input(watching listener: inout Listener) throws -> AudioDeviceID
        func kind(_ input: AudioDeviceID) -> Ears.InputKind
        func rate(_ input: AudioDeviceID) -> Double?
        func builtIn() -> AudioDeviceID?
        func output(watching listener: inout Listener, routeOnly: Bool) -> Output?
        func running(_ device: AudioDeviceID) -> Bool?
        var processes: [AudioHardwareProcess] { get throws }
        func open(_ input: AudioDeviceID, removing output: AudioDeviceID?, into ring: Ring, alongside other: Ring?, watching listener: inout Listener) throws -> Capture
    }

    struct Mac: Devices {
        private let system = AudioObjectID(kAudioObjectSystemObject)

        private func read<T>(_ id: UInt32, _ key: UInt32, _ value: T, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal, _ channel: UInt32 = 0) -> T? {
            var address = AudioObjectPropertyAddress(mSelector: key, mScope: scope, mElement: channel)
            var result = value, size = UInt32(MemoryLayout<T>.size)
            let status = withUnsafeMutablePointer(to: &result) { AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0) }
            return status == noErr && size == MemoryLayout<T>.size ? result : nil
        }

        func input(watching listener: inout Listener) throws -> AudioDeviceID {
            try listener.watch(system, kAudioHardwarePropertyDefaultInputDevice)
            guard let id = read(system, kAudioHardwarePropertyDefaultInputDevice, UInt32(0)), id != kAudioObjectUnknown else { throw CocoaError(.featureUnsupported) }
            return id
        }

        func kind(_ input: AudioDeviceID) -> Ears.InputKind {
            switch try? AudioHardwareDevice(id: input).transportType {
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: .bluetooth
            case kAudioDeviceTransportTypeUSB: .usb
            case kAudioDeviceTransportTypeBuiltIn: .builtIn
            case kAudioDeviceTransportTypeVirtual: .virtual
            default: .other
            }
        }

        func rate(_ input: AudioDeviceID) -> Double? { try? Microphone.format(AudioHardwareDevice(id: input)).rate }

        func builtIn() -> AudioDeviceID? {
            (try? AudioHardwareSystem.shared.devices)?.first { device in
                kind(device.id) == .builtIn && (try? device.streams.contains { (try? $0.direction) == .input }) == true
            }?.id
        }

        var processes: [AudioHardwareProcess] { get throws { try AudioHardwareSystem.shared.processes } }
        func running(_ device: AudioDeviceID) -> Bool? { read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)).map { $0 == 1 } }

        func output(watching listener: inout Listener, routeOnly: Bool) -> Output? {
            try? listener.watch(system, kAudioHardwarePropertyDefaultOutputDevice)
            guard let id = read(system, kAudioHardwarePropertyDefaultOutputDevice, UInt32(0)), id != kAudioObjectUnknown else { return nil }
            if !routeOnly { try? listener.watch(id, kAudioDevicePropertyDeviceIsRunningSomewhere) }
            guard routeOnly || running(id) == true else { return nil }
            let scope = kAudioObjectPropertyScopeOutput
            try? listener.watch(id, kAudioDevicePropertyDataSource, scope)
            let streams = (try? AudioHardwareDevice(id: id).streams) ?? []
            let source = read(id, kAudioDevicePropertyDataSource, UInt32(0), scope)
            let ears = Output.onEars(source: source, hasInput: streams.contains { (try? $0.direction) == .input }, terminals: streams.compactMap { try? $0.terminalType })
            if ears || routeOnly { return Output(id: id, running: !routeOnly, onEars: ears) }
            try? listener.watch(id, kAudioDevicePropertyMute, scope, element: kAudioObjectPropertyElementWildcard)
            try? listener.watch(id, kAudioDevicePropertyVolumeScalar, scope, element: kAudioObjectPropertyElementWildcard)
            let muted = read(id, kAudioDevicePropertyMute, UInt32(0), scope) == 1
            var result = Output(id: id, running: true, muted: muted, volume: read(id, kAudioDevicePropertyVolumeScalar, Float(0), scope))
            if result.volume == nil {
                let count = streams.reduce(UInt32(0)) { $0 + ((try? $1.virtualFormat.mChannelsPerFrame) ?? 0) }
                for channel in 1..<(count + 1) {
                    if read(id, kAudioDevicePropertyMute, UInt32(0), scope, channel) == 1 { result.volume = 0; continue }
                    result.volume = read(id, kAudioDevicePropertyVolumeScalar, Float(0), scope, channel)
                    if result.volume != 0 { break }
                }
            }
            return result
        }

        func open(_ input: AudioDeviceID, removing output: AudioDeviceID?, into ring: Ring, alongside other: Ring?, watching listener: inout Listener) throws -> Capture {
            if let output { return try VoiceInput.open(input, output, ring) }
            return try Microphone.plain(input, ring: ring, alongside: other, watching: &listener)
        }
    }
}
