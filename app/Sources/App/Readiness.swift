import AppKit
import AVFoundation
import Core
import CoreAudio
import Eyes
import Supply

/// What the app needs before it can work.
@MainActor @Observable final class Readiness {
    nonisolated static func prepareSound(read: (AudioObjectID, UnsafePointer<AudioObjectPropertyAddress>, UInt32, UnsafeRawPointer?, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus = AudioObjectGetPropertyData) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        _ = read(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
    }

    /// How far a model is. While it is `away` some of its files are still missing.
    enum Model { case away, here, loading, ready, broken }

    /// What macOS allows at the moment. Every answer comes from another program, and on a busy Mac that takes long enough to make the film in the window stutter. So whoever asks all the time does it away
    /// from the main thread.
    struct Allowed: Sendable {
        var microphone = AVCaptureDevice.authorizationStatus(for: .audio), canPress = Eyes.allowed, isPartial = Permission.isPartial
        @concurrent static func now() async -> Allowed { Allowed() }
    }

    private(set) var microphone: AVAuthorizationStatus { didSet { if canHear { readyToTalk() } } }
    private(set) var canPress: Bool
    /// Since macOS 27.3 people can let it into single apps, which isn't enough.
    private(set) var isPartial: Bool
    var speech = Model.away { didSet { if canHear { readyToTalk() } } }
    var picking = Model.away
    /// Why the picking model won't start.
    var trouble: Trouble?
    /// The person was sent to System Settings and hasn't allowed it yet.
    private(set) var isWaiting = false
    /// They have had time to find the switch. If it is on, it belongs to a copy with another signature, and macOS doesn't count it for this one.
    private(set) var isStuck = false

    /// Permission and a working model can arrive in either order, even long after someone chose to type.
    private let readyToTalk: () -> Void

    init(readyToTalk: @escaping () -> Void = {}) {
        self.readyToTalk = readyToTalk
        let now = Allowed()
        (microphone, canPress, isPartial) = (now.microphone, now.canPress, now.isPartial)
    }

    /// macOS has said no to the microphone, and only the person can change that.
    var isDeaf: Bool { microphone == .denied || microphone == .restricted }
    var canHear: Bool { microphone == .authorized && speech == .ready }

    /// Only the shortcut doubles as a way to type. The talking lesson and an explicit request to turn the microphone on still need it.
    func shortcutTypes(onlyTypes: Bool, isTrying: Bool, check: () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .audio) }) -> Bool {
        shortcutTypes(onlyTypes: onlyTypes, isTrying: isTrying, now: microphone == .authorized || isTrying ? microphone : check())
    }

    func shortcutTypes(onlyTypes: Bool, isTrying: Bool, now: AVAuthorizationStatus) -> Bool {
        guard !isTrying else { return false }
        if microphone != now { microphone = now }
        return isDeaf || onlyTypes && !canHear
    }

    /// Typing doesn't need the microphone or the speech model.
    func canStart(typing: Bool) -> Bool { canPress && ![.away, .broken].contains(picking) && (typing || microphone == .authorized && ![.away, .broken].contains(speech)) }
    /// With everything loaded, so that the first request doesn't have to wait.
    func isReady(typing: Bool) -> Bool { canPress && picking == .ready && (typing || canHear) }

    /// Nobody tells us when somebody flips a switch or a file arrives, so this has to be asked again and again.
    func look(at supply: Supply, _ now: Allowed = Allowed()) {
        if now.microphone != microphone { microphone = now.microphone }
        if now.canPress != canPress { (canPress, isWaiting, isStuck) = (now.canPress, false, false) }
        if now.isPartial != isPartial { isPartial = now.isPartial }
        for (model, path) in [(Manifest.Model.speech, \Readiness.speech), (.picking, \Readiness.picking)] {
            let isHere = supply.has(model)
            if isHere == (self[keyPath: path] == .away) { self[keyPath: path] = isHere ? .here : .away }
        }
    }

    func tryAgain() {
        for path in [\Readiness.speech, \Readiness.picking] where self[keyPath: path] == .broken { self[keyPath: path] = .here }
    }

    /// Comes back once they have answered.
    func askForMicrophone() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    }

    /// macOS has a window of its own for this, but since 27.3 it no longer shows it, and before that it was one more to click through.
    func allowPressing() {
        guard !Eyes.allowed else { return }
        Permission.reach()
        Permission.open("Privacy_Accessibility")
        guard !isWaiting else { return }
        isWaiting = true
        Task {
            try? await Task.sleep(for: .seconds(20))
            isStuck = isWaiting
        }
    }
}
