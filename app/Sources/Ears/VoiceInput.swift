import AudioToolbox
import CoreAudio
import Foundation

final class VoiceInput {
    private let unit: AudioUnit
    private let ring: Microphone.Ring
    private static let capacity = 65536
    private let room = UnsafeMutablePointer<Float>.allocate(capacity: capacity)

    private init(_ unit: AudioUnit, _ ring: Microphone.Ring) { (self.unit, self.ring) = (unit, ring) }
    deinit { room.deallocate() }

    private static func check(_ status: OSStatus) throws {
        if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    static func open(_ input: AudioDeviceID, _ output: AudioDeviceID, _ ring: Microphone.Ring) throws -> Microphone.Capture {
        var kind = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_VoiceProcessingIO,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &kind) else { throw CocoaError(.featureUnsupported) }
        var made: AudioUnit?
        try check(AudioComponentInstanceNew(component, &made))
        guard let made else { throw CocoaError(.featureUnsupported) }
        let voice = VoiceInput(made, ring)
        do {
            let rate = try voice.prepare(input, output)
            return Microphone.Capture(rate: rate, start: { try check(AudioOutputUnitStart(made)) },
                                      stop: { AudioOutputUnitStop(made) }, close: voice.close)
        } catch {
            voice.close()
            throw error
        }
    }

    private func set<T>(_ property: UInt32, _ scope: UInt32, _ bus: UInt32, _ value: T) throws {
        try Self.check(withUnsafePointer(to: value) { AudioUnitSetProperty(unit, property, scope, bus, $0, UInt32(MemoryLayout<T>.size)) })
    }

    private func prepare(_ input: AudioDeviceID, _ output: AudioDeviceID) throws -> Double {
        try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1))
        try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(1))
        try set(kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 1, input)
        try set(kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, output)
        try set(kAUVoiceIOProperty_OtherAudioDuckingConfiguration, kAudioUnitScope_Global, 0,
                AUVoiceIOOtherAudioDuckingConfiguration(mEnableAdvancedDucking: true, mDuckingLevel: .min))
        var format = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try Self.check(AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &format, &size))
        format = AudioStreamBasicDescription(mSampleRate: format.mSampleRate, mFormatID: kAudioFormatLinearPCM,
                                              mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
                                              mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        try set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, format)
        try set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, format)
        let me = Unmanaged.passUnretained(self).toOpaque()
        try set(kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, AURenderCallbackStruct(inputProc: { _, flags, _, _, _, data in
            if let data {
                for buffer in UnsafeMutableAudioBufferListPointer(data) {
                    if let bytes = buffer.mData { memset(bytes, 0, Int(buffer.mDataByteSize)) }
                }
            }
            flags.pointee.insert(.unitRenderAction_OutputIsSilence)
            return noErr
        }, inputProcRefCon: me))
        try set(kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, AURenderCallbackStruct(inputProc: { me, flags, time, _, count, _ in
            let voice = Unmanaged<VoiceInput>.fromOpaque(me).takeUnretainedValue()
            guard count <= VoiceInput.capacity else {
                voice.ring.renderStatus.store(kAudioUnitErr_TooManyFramesToProcess, ordering: .relaxed)
                return kAudioUnitErr_TooManyFramesToProcess
            }
            let buffer = AudioBuffer(mNumberChannels: 1, mDataByteSize: count * 4, mData: voice.room)
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: buffer)
            let status = AudioUnitRender(voice.unit, flags, time, 1, count, &list)
            if status == noErr { voice.ring.write(&list) }
            else { voice.ring.renderStatus.store(status, ordering: .relaxed) }
            return status
        }, inputProcRefCon: me))
        try Self.check(AudioUnitInitialize(unit))
        return format.mSampleRate
    }

    private func close() {
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
    }
}
