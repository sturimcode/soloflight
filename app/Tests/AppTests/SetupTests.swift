import AppKit
import AVFoundation
import Core
import CoreAudio
import Supply
import SwiftUI
import Testing
@testable import App

@MainActor @Suite struct SetupTests {
    @Test func theLampWaitsForRealSoundBeforeAskingThemToSpeak() {
        let practice = Practice()
        practice.begin(Practice.toSay)
        practice.isOpen = true
        func line() -> String { Words.lamp(practice, isToType: false, microphone: .authorized, speech: .ready, in: nil) }
        #expect(line().isEmpty)
        practice.isListening = true
        #expect(line() == Words.listening)
        practice.isListening = false
        #expect(line().isEmpty)
        practice.isTyping = true
        #expect(line() == Words.field)
    }

    @Test func typingAloneEndsAsSoonAsTheyCanTalk() {
        var onlyTypes = true
        let readiness = Readiness { onlyTypes = false }
        for model in [Readiness.Model.away, .broken, .loading] {
            readiness.speech = model
            #expect(readiness.shortcutTypes(onlyTypes: onlyTypes, isTrying: false, now: .authorized))
            #expect(onlyTypes)
        }
        readiness.speech = .ready
        #expect(!onlyTypes)
        #expect(!readiness.shortcutTypes(onlyTypes: onlyTypes, isTrying: false, now: .authorized))

        // This time the model is ready before they allow the microphone.
        for status in [AVAuthorizationStatus.notDetermined, .denied, .restricted] {
            onlyTypes = true
            #expect(readiness.shortcutTypes(onlyTypes: onlyTypes, isTrying: false, now: status))
            #expect(onlyTypes)
        }
        #expect(!readiness.shortcutTypes(onlyTypes: onlyTypes, isTrying: false, now: .authorized))
        #expect(!onlyTypes)
    }

    @Test func theTalkingShortcutRespectsANoEvenWhenItCameSinceTheLastLook() {
        let readiness = Readiness()
        for microphone in [AVAuthorizationStatus.authorized, .denied, .restricted, .notDetermined] {
            #expect(readiness.shortcutTypes(onlyTypes: false, isTrying: false, now: microphone) == (microphone == .denied || microphone == .restricted))
            #expect(readiness.shortcutTypes(onlyTypes: true, isTrying: false, now: microphone))
            #expect(!readiness.shortcutTypes(onlyTypes: true, isTrying: true, now: microphone))
        }
    }

    @Test func aKnownYesDoesNotMakeTheShortcutWaitForAnotherAnswer() {
        let readiness = Readiness()
        var checks = 0
        func check() -> AVAuthorizationStatus { checks += 1; return .authorized }
        _ = readiness.shortcutTypes(onlyTypes: false, isTrying: false, now: .denied)
        #expect(!readiness.shortcutTypes(onlyTypes: false, isTrying: false, check: check))
        #expect(checks == 1)
        #expect(!readiness.shortcutTypes(onlyTypes: false, isTrying: false, check: check))
        #expect(checks == 1)
    }

    @Test func launchOnlyReadsTheDefaultInputDevice() {
        var reads = 0
        Readiness.prepareSound { system, address, _, _, size, _ in
            reads += 1
            #expect(system == kAudioObjectSystemObject)
            #expect(address.pointee.mSelector == kAudioHardwarePropertyDefaultInputDevice)
            #expect(address.pointee.mScope == kAudioObjectPropertyScopeGlobal)
            #expect(address.pointee.mElement == kAudioObjectPropertyElementMain)
            #expect(size.pointee == MemoryLayout<AudioDeviceID>.size)
            return kAudioHardwareUnspecifiedError
        }
        #expect(reads == 1)
    }

    /// The first page and the two to try it on come once each. Apart from them it is always the first thing that is missing, whatever came first.
    @Test func thePageIsWhatIsStillMissing() {
        func step(_ passed: Int, allowed: Bool = false, deaf: Bool = false, ready: Bool = false) -> Setup.Step { Setup.Step(passed: passed, isAllowed: allowed, isDeaf: deaf, isReady: ready) }
        #expect((0...3).map { step($0) } == [.hello, .type, .allow, .allow])
        // Somebody with everything in place still sees those three, and only those.
        #expect((0...3).map { step($0, allowed: true, ready: true) } == [.hello, .type, .talk, .ready])
        // The microphone is part of the page about talking, and nobody hears about the download before that.
        #expect(step(2, allowed: true) == .talk && step(2, allowed: true, deaf: true) == .talk)
        #expect(step(3, allowed: true) == .wait && step(3, allowed: true, deaf: true) == .microphone && step(3, deaf: true, ready: true) == .allow)
        // Whatever is in the settings file.
        #expect(step(-4) == .hello && step(99, allowed: true, ready: true) == .ready)
    }

    /// The apps of macOS are on a volume that can't be written to, like one in a disk image.
    @Test func itKnowsThatItWasNeverMovedToApplications() {
        #expect(App.isStillPacked(URL(filePath: "/System/Applications/Calculator.app")) && App.isStillPacked(URL(filePath: "/private/var/folders/x/T/AppTranslocation/1/d/Soloflight.app")))
        #expect(!App.isStillPacked(URL(filePath: "/Applications")) && !App.isStillPacked(Bundle.main.bundleURL) && !App.isStillPacked(URL(filePath: "/Applications/Not There.app")))
    }

    @Test func wordsAreCountedInTheirOrder() {
        func count(_ heard: String) -> Int { Practice.count("Turn on the lamp", in: heard) }
        #expect(["", "Turn", "turn on", "Turn on the", "Turn on the lamp."].map(count) == [0, 1, 2, 3, 4])
        #expect(count("um, okay, turn on, uh, the lamp please") == 4 && count("the lamp") == 0 && count("turn off the lamp") == 1 && count("hello") == 0)
        #expect(Practice.count("Make it blue. No, amber.", in: "make it blue no amber") == 5)
    }

    /// The two in the first window follow each other, so the lamp is on when it is to be turned off. Both work word for word, without the large model.
    @Test func theLampIsTurnedOnByTypingAndOffByTalking() {
        let practice = Practice(), lamp = Control(id: 1, kind: .checkbox, name: "Lamp"), screen = Screen(version: 1, app: appName, window: appName, windowID: 1, controls: [lamp])
        practice.begin(Practice.toType)
        #expect(!practice.isOn && practice.lesson.phrase == "Turn on the lamp" && Names.instant(practice.lesson.phrase, on: screen) == .set(1, "on"))
        practice.isOn = true
        practice.look()
        #expect(practice.isDone)
        practice.begin(Practice.toSay)
        practice.look()
        #expect(practice.isOn && !practice.isDone && practice.heard == 0 && Names.instant("Turn off the lamp.", on: screen) == .set(1, "off"))
        practice.hear("turn off")
        #expect(practice.heard == 2)
        practice.isOn = false
        practice.look()
        #expect(practice.isDone)
    }

    /// Every sentence can be done, none is done before anybody has said it, and doing the wrong thing doesn't count.
    @Test func everySentenceEndsWhenItIsDone() {
        let practice = Practice()
        func does(_ number: Int, _ change: (Practice) -> Void) -> Bool {
            practice.begin(number)
            practice.look()
            #expect(!practice.isDone, "\(practice.lesson.phrase)")
            change(practice)
            practice.look()
            return practice.isDone
        }
        #expect(does(0) { $0.isOn = true } && does(1) { ($0.light, $0.brightness) = (.green, 90) } && does(2) { $0.note = "dinner at 7" } && does(3) { $0.light = .amber })
        #expect(!does(0) { $0.light = .blue } && !does(1) { $0.light = .green } && !does(1) { $0.brightness = 90 } && !does(2) { $0.note = "dinner" } && !does(3) { $0.light = .blue })
        #expect(Practice.lessons.count == 4 && practice.isLast)
    }

    @Test func whatWasHeardLightsUpUntilItIsDone() {
        let practice = Practice()
        practice.begin(0)
        practice.isQuiet = true
        practice.hear("turn on")
        #expect(practice.heard == 2 && practice.isHeard && !practice.isQuiet)
        practice.isOn = true
        practice.look()
        practice.hear("")
        #expect(practice.isDone && practice.heard == 2)
        practice.begin(1)
        #expect(practice.heard == 0 && !practice.isHeard && !practice.isDone)
        // Something else was said, so the microphone works.
        practice.hear("hello there")
        #expect(practice.heard == 0 && practice.isHeard)
    }

    /// Whoever closes the window while it loads was told that it opens again. The models get ready in between two looks, and not during one.
    @Test func itSaysOnceThatEverythingIsReady() throws {
        // As if these had been given on the command line, so that nothing is written into any settings.
        let keys = try JSONEncoder().encode(Keys.Combo.usual.talk)
        UserDefaults.standard.setVolatileDomain(["setup": 3, "talk": keys, "type": keys], forName: UserDefaults.argumentDomain)
        let readiness = Readiness(), supply = Supply(home: URL(filePath: "/nowhere"), manifest: Manifest([])), setup = Setup(Choices(), readiness, supply)
        func look() -> Bool {
            readiness.look(at: supply, Readiness.Allowed(microphone: .authorized, canPress: true, isPartial: false))
            return setup.isNewlyReady()
        }
        #expect(!look() && setup.step == .wait)
        (readiness.speech, readiness.picking) = (.loading, .loading)
        #expect(!look())
        (readiness.speech, readiness.picking) = (.ready, .ready)
        #expect(look() && setup.step == .ready)
        #expect(!look())
    }

    /// The keys are dead after a restart unless the app is open, so new people get that without asking. For everybody else the page shows what is really set.
    @Test func itOpensAtLoginForNewPeople() throws {
        let keys = try JSONEncoder().encode(Keys.Combo.usual.talk)
        func setup(isFinished: Bool) -> Setup {
            UserDefaults.standard.setVolatileDomain(["hasPracticed": isFinished, "talk": keys, "type": keys], forName: UserDefaults.argumentDomain)
            return Setup(Choices(), Readiness(), Supply(home: URL(filePath: "/nowhere"), manifest: Manifest([])))
        }
        let new = setup(isFinished: false), old = setup(isFinished: true)
        #expect(new.opensAtLogin && !new.choices.opensAtLogin && old.opensAtLogin == old.choices.opensAtLogin)
        new.opensAtLogin = false
        #expect(!new.opensAtLogin)
    }

    /// The button is never behind the Dock. Everything below the picture keeps its room.
    @Test func onSmallScreensThePictureGivesWay() {
        func height(_ screen: CGFloat?) -> CGFloat { Page<EmptyView, EmptyView>.height(on: screen) }
        #expect(height(900) == 584 && height(nil) == 584 && height(545) == 545 && height(200) == 448)
    }

    // MARK: Words

    @Test func timesAreSaidTheWayPeopleSayThem() {
        #expect([3, 12, 31, 54, 70, 91, 170, 1200, 3400, 7300].map(Words.time) == ["a few seconds", "20 seconds", "40 seconds", "60 seconds", "1 minute", "2 minutes", "3 minutes", "20 minutes", "1 hour", "3 hours"])
        #expect([0, 940_000_000, 1_250_000_000, 3_202_000_000].map(Words.size) == ["1 MB", "940 MB", "1.2 GB", "3.2 GB"])
    }

    @Test func whoeverHasTooLittleMemoryKnowsItBeforeTheDownload() {
        #expect([16, 24, 128].allSatisfy { Words.once(3_224_043_533, memory: $0) == "Downloads 3.2 GB, once" })
        #expect(Words.once(3_224_043_533, memory: 8) == "Downloads 3.2 GB, once.\nIt needs 16 GB of memory, and this Mac has 8.")
    }

    @Test func theLineSaysHowFarItIs() {
        let all: Int64 = 3_202_000_000
        func line(_ state: Supply.State) -> String? { Words.line(state)?.text }
        #expect(line(.missing) == nil && line(.complete) == nil)
        #expect(line(.fetching(done: 1_310_000_000, of: all, secondsLeft: 160)) == "1.3 of 3.2 GB, 3 minutes left" && line(.fetching(done: 0, of: all, secondsLeft: nil)) == "0.0 of 3.2 GB")
        #expect(line(.failed(.noSpace(needed: 4_200_000_000, free: 2_800_000_000), done: 0, of: all)) == "Needs 1.4 GB more space on this Mac")
        // Only what doesn't go on by itself has a button.
        #expect(Words.line(.failed(.cannotWrite, done: 0, of: all))?.canRetry == true && Words.line(.waiting(done: 5, of: all))?.canRetry == false)
        #expect(Words.share(.fetching(done: all / 2, of: all, secondsLeft: nil)) == 0.5 && Words.share(.waiting(done: 0, of: 0)) == 0)
    }

    /// Whatever has gone wrong, the page says what it is, and there is a button whenever it doesn't go on by itself.
    @Test func nobodyIsStuckWhileWaiting() {
        let all: Int64 = 3_202_000_000
        func button(_ state: Supply.State, speech: Readiness.Model = .ready, picking: Readiness.Model = .ready, _ trouble: Trouble? = nil) -> String? { Words.wait(for: state, speech: speech, picking: picking, trouble: trouble).button }
        for state in [Supply.State.fetching(done: 1, of: all, secondsLeft: 3), .waiting(done: 1, of: all), .checking(done: 1, of: all)] { #expect(button(state) == nil) }
        for problem in [Supply.Problem.noSpace(needed: 2, free: 1), .damaged("a"), .refused(0), .refused(404), .cannotWrite] { #expect(button(.failed(problem, done: 1, of: all)) == "Try Again") }
        #expect(button(.missing) == "Download" && button(.paused(done: 1, of: all)) == "Go On")
        #expect(button(.complete, picking: .loading) == nil && button(.complete, speech: .broken) == "Try Again" && button(.complete, picking: .broken, .noMemory) == "Try Again")
        func wait(_ seconds: Double?) -> (title: String, text: String, button: String?) { Words.wait(for: .fetching(done: 2_000_000_000, of: all, secondsLeft: seconds), speech: .ready, picking: .away, trouble: nil) }
        #expect(wait(110) == ("Almost ready", "Another 1.2 GB, about 2 minutes. You can close this window.\nIt opens again when everything is here.", nil))
        #expect(wait(900).title == "Still downloading" && wait(nil).title == "Still downloading")
    }

    /// Whatever macOS allows and however far the models are: a page without a button is only there while something goes on by itself.
    @Test func aPageWithoutAButtonGoesOnByItself() {
        let readiness = Readiness(), supply = Supply(home: URL(filePath: "/nowhere"), manifest: Manifest([])), all = [Readiness.Model.here, .loading, .ready, .broken]
        for microphone in [AVAuthorizationStatus.notDetermined, .restricted, .denied, .authorized] {
            readiness.look(at: supply, Readiness.Allowed(microphone: microphone, canPress: true, isPartial: false))
            for (speech, picking) in all.flatMap({ speech in all.map { (speech, $0) } }) {
                (readiness.speech, readiness.picking) = (speech, picking)
                for (isFinished, isTyping) in [(false, false), (false, true), (true, false), (true, true)] {
                    let step = Setup.Step(passed: 3, isFinished: isFinished, isTyping: isTyping, readiness), button = Words.wait(for: supply.state, speech: isTyping ? .ready : speech, picking: picking, trouble: nil).button
                    let goesOn = (isTyping ? [picking] : [speech, picking]).contains { [.here, .loading].contains($0) }
                    #expect(step != .wait || button != nil || goesOn, "\(microphone.rawValue) \(speech) \(picking) \(isFinished) \(isTyping)")
                }
            }
        }
    }

    @Test func whenTheyCanTalkToIt() {
        #expect(Words.speech(.away, in: 5) == "You can talk to it in about 40 seconds,\nwhen the speech model is here.")
        #expect(Words.speech(.away, in: nil) == "You can talk to it once the speech model is here.")
    }

    // MARK: Models

    @Test func theModelsAreWhereTheyArePutByTheDownload() {
        #expect(Models.speech.path == Manifest.home.appending(path: "parakeet-tdt-0.6b-v3-coreml").path)
        #expect(Models.picking.path == Manifest.home.appending(path: "qwen3.5-4b/Qwen3.5-4B-Q4_K_M.gguf").path)
    }

    // MARK: The card on System Settings

    /// It must never lie on the list that somebody is looking for our app in, as long as there is room anywhere below.
    @Test func theCardGoesBelowTheWindow() {
        let card = CGSize(width: 330, height: 82), screen = CGRect(x: 0, y: 60, width: 1512, height: 890)
        let below = Guide.place(for: card, at: CGRect(x: 400, y: 260, width: 715, height: 600), on: screen)
        #expect(below == CGPoint(x: 700, y: 168))  // In the middle of what is to the right of the sidebar.
        // Down at the edge of the screen there is no room left, so it lies on the lower edge of the window.
        #expect(Guide.place(for: card, at: CGRect(x: 400, y: 70, width: 715, height: 860), on: screen).y == 84)
        // It never leaves the screen, wherever the window is.
        for x in stride(from: -600.0, through: 1500, by: 100) {
            for y in stride(from: -300.0, through: 900, by: 100) {
                let place = Guide.place(for: card, at: CGRect(x: x, y: y, width: 715, height: 600), on: screen)
                #expect(place.x >= 8 && place.x + card.width <= 1504 && place.y >= 64)
            }
        }
    }
}
