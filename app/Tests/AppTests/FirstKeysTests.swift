import AppKit
import Carbon.HIToolbox
import Core
import CoreGraphics
import Eyes
import Hands
import Session
import Synchronization
import Testing
@testable import App

/// These events never leave the test.
@MainActor @Suite struct FirstKeysTests {
    private func key(_ code: Int, _ flags: CGEventFlags = [], up: Bool = false, repeats: Bool = false, from pid: Int64 = 0, to target: pid_t = 0) -> CGEvent {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: !up)!
        event.flags = flags
        event.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
        event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(target))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: repeats ? 1 : 0)
        return event
    }

    private let talk: CGEventFlags = [.maskControl, .maskAlternate]

    /// Their left hand is still on the shortcut when their right hand begins to type.
    @Test func theFirstLettersCanComeEvenBeforeSpaceIsUp() {
        let combo = Keys.Combo(code: UInt32(kVK_Space), flags: UInt(talk.rawValue))
        var keys = FirstKeys(shortcuts: [combo], held: talk)
        #expect(keys.take(key(kVK_Space, talk, repeats: true)) == .pass)
        #expect(keys.take(key(kVK_ANSI_A, talk)) == .open)
        #expect(keys.take(key(kVK_Space, talk, up: true)) == .pass)
        #expect(keys.take(key(kVK_ANSI_A, talk, up: true)) == .keep)
        #expect(keys.take(key(kVK_Control, .maskAlternate), as: .flagsChanged) == .pass)
        #expect(keys.take(key(kVK_ANSI_B, [.maskAlternate, .maskShift])) == .keep)
        #expect(keys.take(key(kVK_Option, .maskShift), as: .flagsChanged) == .pass)
        #expect(keys.take(key(kVK_ANSI_B, .maskShift, up: true)) == .keep)
        let events = keys.next()
        #expect(events.map { Int($0.getIntegerValueField(.keyboardEventKeycode)) } == [kVK_ANSI_A, kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_B])
        #expect(events.map(\.flags) == [[], [], .maskShift, .maskShift])
        #expect(keys.next().isEmpty && !keys.isOver)
        #expect(keys.take(key(kVK_ANSI_C, to: getpid())) == .pass && keys.isOver)
    }

    @Test func theFieldGetsTheSameKeyAsIfTheyHadLetGo() throws {
        var keys = FirstKeys(held: talk)
        let sides = CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK | NX_DEVICELALTKEYMASK))
        let held = talk.union(sides)
        let release = key(kVK_Space, held, up: true)
        #expect(keys.take(release) == .pass && release.flags == held)
        #expect(keys.take(key(kVK_ANSI_A, held)) == .open)
        let first = try #require(keys.next().first)
        let given = try #require(NSEvent(cgEvent: first)), plain = try #require(NSEvent(cgEvent: key(kVK_ANSI_A)))
        #expect(given.modifierFlags == plain.modifierFlags)
        #expect(given.characters == plain.characters)
    }

    @Test func onlyTheShortcutLosesItsLeftAndRightFlags() {
        let initial: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate]
        let right = CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK | NX_DEVICERCTLKEYMASK | NX_DEVICERALTKEYMASK))
        let shift = CGEventFlags.maskShift.union(CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK)))
        var keys = FirstKeys(held: initial)
        #expect(keys.take(key(kVK_Control, from: 12), as: .flagsChanged) == .pass)
        let pressed = key(kVK_Shift, initial.union(right).union(shift))
        #expect(keys.take(pressed, as: .flagsChanged) == .pass && pressed.flags == initial.union(right).union(shift))
        #expect(keys.take(key(kVK_ANSI_A, pressed.flags)) == .open)
        #expect(keys.next().first?.flags == shift)
    }

    @Test func releasingOneModifierLetsThemUseItAgain() {
        var keys = FirstKeys(held: talk)
        #expect(keys.take(key(kVK_Space, .maskControl, up: true)) == .pass)
        #expect(keys.take(key(kVK_Option, talk), as: .flagsChanged) == .pass)
        #expect(keys.take(key(kVK_ANSI_E, talk)) == .open)
        #expect(keys.next().first?.flags == .maskAlternate)  // The accent is theirs.

        for flag in [CGEventFlags.maskControl, .maskCommand] {
            let held = flag.union(.maskShift), code = flag == .maskCommand ? kVK_Command : kVK_Control
            var again = FirstKeys(held: held)
            #expect(again.take(key(code, .maskShift), as: .flagsChanged) == .pass)
            #expect(again.take(key(code, held), as: .flagsChanged) == .pass)
            let copy = key(kVK_ANSI_C, held)
            #expect(again.take(copy) == .pass && again.isOver && copy.flags == held)
        }
    }

    @Test func theFieldCanBeReadyBeforeTheShortcutIsUp() {
        var keys = FirstKeys(held: talk)
        #expect(keys.take(key(kVK_ANSI_A, talk)) == .open)
        #expect(keys.next().count == 1 && keys.next().isEmpty)
        let second = key(kVK_ANSI_B, talk, to: getpid())
        #expect(keys.take(second) == .pass && second.flags.isEmpty && keys.isOver)
        #expect(keys.take(key(kVK_Option), as: .flagsChanged) == .pass && keys.isOver)
        let accent = key(kVK_ANSI_E, .maskAlternate)
        #expect(keys.take(accent) == .pass && accent.flags == .maskAlternate)
    }

    @Test func theFirstOfVoiceAndKeyboardWins() {
        var voice = FirstKeys(), typing = FirstKeys()
        voice.heard("")
        voice.heard("turn")
        voice.heard("")
        #expect(voice.take(key(kVK_ANSI_A)) == .pass && voice.isOver)
        typing.heard("")
        #expect(typing.take(key(kVK_ANSI_A)) == .open)
        typing.heard("turn")
        #expect(typing.take(key(kVK_ANSI_B)) == .keep)
        #expect(typing.next().count == 2 && typing.next().isEmpty && !typing.isOver)
        #expect(typing.take(key(kVK_ANSI_C, to: getpid())) == .pass && typing.isOver)
    }

    /// The second half comes while the field is dealing with the first. Even the two presses of the same key are different events.
    @Test func aFastStartArrivesOnceInOrder() {
        var keys = FirstKeys()
        let first = [key(kVK_ANSI_E, .maskAlternate), key(kVK_ANSI_E, up: true), key(kVK_ANSI_E), key(kVK_ANSI_S), key(kVK_ANSI_E, up: true)]
        let rest = [key(kVK_ANSI_S, repeats: true), key(kVK_ANSI_S, up: true), key(kVK_Space), key(kVK_Delete), key(kVK_Return)]
        #expect(first.map { keys.take($0) } == [.open, .keep, .keep, .keep, .keep])
        let one = keys.next()
        #expect(rest.map { keys.take($0) } == Array(repeating: .keep, count: rest.count))
        let all = one + keys.next()
        #expect(all.count == first.count + rest.count && zip(all, first + rest).allSatisfy { $0 === $1 })
        #expect(keys.next().isEmpty && !keys.isOver)
        #expect(keys.take(key(kVK_ANSI_Z, to: getpid())) == .pass && keys.isOver)
    }

    /// The field has already taken "hello the". The window server still sends the next letter to the other app.
    @Test func theLastTwoLettersReachTheFieldInOrder() {
        let other = getpid() + 1, now = ContinuousClock.now
        var keys = FirstKeys(at: now)
        #expect(keys.take(key(kVK_ANSI_E, to: other), at: now) == .open)
        #expect(keys.next().count == 1 && keys.next().isEmpty)
        let r = key(kVK_ANSI_R, to: other), e = key(kVK_ANSI_E, to: getpid())
        #expect(keys.take(r, at: now + .milliseconds(60)) == .open)
        #expect(keys.take(e, at: now + .milliseconds(76)) == .keep)
        let last = keys.next()
        #expect(last.count == 2 && last.first === r && last.last === e)
        // Even a key for our app has to wait while the field is dealing with that batch.
        let space = key(kVK_Space, to: getpid())
        #expect(keys.take(space, at: now + .milliseconds(92)) == .keep)
        #expect(keys.next().first === space && keys.next().isEmpty)
        let next = key(kVK_ANSI_A, to: getpid())
        #expect(keys.take(next, at: now + .milliseconds(108)) == .pass && keys.isOver)
        #expect(keys.next().isEmpty)
    }

    @Test func aHeldLetterCanRepeatAfterTheFieldIsReady() {
        let other = getpid() + 1
        var keys = FirstKeys()
        keys.open()
        #expect(keys.take(key(kVK_ANSI_A, to: other)) == .keep)
        #expect(keys.next().count == 1 && keys.next().isEmpty)
        let again = key(kVK_ANSI_A, repeats: true, to: other), release = key(kVK_ANSI_A, up: true, to: other)
        #expect(keys.take(again) == .open)
        #expect(keys.next().first === again && keys.next().isEmpty)
        #expect(keys.take(release) == .open)
        #expect(keys.next().first === release && keys.next().isEmpty)
        #expect(keys.take(key(kVK_ANSI_B, to: getpid())) == .pass && keys.isOver)
    }

    @Test func anotherBatchDoesNotGiveTheWatchMoreTime() {
        let now = ContinuousClock.now, other = getpid() + 1
        for start in [0, 9] {
            var keys = FirstKeys(at: now)
            keys.open(at: now + .seconds(start))
            #expect(keys.next().isEmpty)
            let end = now + .seconds(start == 0 ? 2 : 10)
            #expect(keys.take(key(kVK_ANSI_A, to: other), at: end - .milliseconds(1)) == .open)
            #expect(keys.next().count == 1 && keys.next().isEmpty)
            #expect(keys.take(key(kVK_ANSI_B, to: other), at: end) == .pass && keys.isOver)
        }
    }

    @Test(arguments: [false, true]) func theWatchCanEndWhileTheFieldStillHasALetterToTake(inFirstBatch: Bool) {
        let now = ContinuousClock.now, other = getpid() + 1
        for click in [true, false] {
            var keys = FirstKeys(at: now)
            #expect(keys.take(key(kVK_ANSI_A, to: other), at: now) == .open)
            #expect(keys.take(key(kVK_ANSI_A, up: true, to: other), at: now) == .keep)
            #expect(keys.next().count == 2)
            if !inFirstBatch { #expect(keys.next().isEmpty) }
            let letter = key(kVK_ANSI_R, to: other), release = key(kVK_ANSI_R, up: true, to: other)
            #expect(keys.take(letter, at: now + .milliseconds(1900)) == (inFirstBatch ? .keep : .open))
            #expect(keys.take(release, at: now + .milliseconds(1980)) == .keep)
            if click { #expect(keys.take(key(0), as: .leftMouseDown, at: now + .milliseconds(1990)) == .pass) }
            let next = now + .milliseconds(click ? 1999 : 2000)
            #expect(keys.take(key(kVK_ANSI_E, to: other), at: next) == .pass && keys.isOver)
            let last = keys.next()
            #expect(last.count == 2 && last.first === letter && last.last === release)
            #expect(keys.next().isEmpty && keys.isOver)
        }
    }

    @Test func aHeldLetterDoesNotFollowThemToAnotherApp() {
        let other = getpid() + 1
        var keys = FirstKeys(front: other)
        #expect(keys.take(key(kVK_ANSI_A, to: other)) == .open)
        #expect(keys.next().count == 1 && keys.next().isEmpty)
        keys.activated(other + 1)
        #expect(keys.take(key(kVK_ANSI_B, to: other + 1)) == .pass)
        #expect(keys.take(key(kVK_ANSI_A, repeats: true, to: other + 1)) == .keep)
        #expect(keys.take(key(kVK_ANSI_A, up: true, to: other + 1)) == .keep && keys.isOver)
        #expect(keys.next().isEmpty)
    }

    @Test func theOtherKeysStillWork() {
        var keys = FirstKeys()
        for code in [kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space, kVK_Tab, kVK_Delete, kVK_ForwardDelete, kVK_Escape, kVK_LeftArrow, kVK_UpArrow, kVK_F1, kVK_F20, kVK_Home, kVK_JIS_Kana] {
            #expect(keys.take(key(code)) == .pass && keys.take(key(code, up: true)) == .pass)
        }
        #expect(keys.take(key(kVK_ANSI_A, repeats: true)) == .pass)
        #expect(keys.take(key(kVK_ANSI_A, .maskShift)) == .open)
        #expect(keys.take(key(kVK_Space, up: true)) == .pass)  // The shortcut, released a little late.
        #expect(keys.take(key(kVK_ANSI_A, .maskControl, up: true)) == .keep)
        #expect(keys.take(key(kVK_Escape)) == .pass)
    }

    @Test(arguments: [kVK_ISO_Section, kVK_JIS_Yen, kVK_JIS_Underscore, kVK_JIS_KeypadComma, kVK_ANSI_Grave, kVK_ANSI_1, kVK_ANSI_Keypad9])
    func theLayoutDoesNotHaveToGiveACharacter(code: Int) {
        var keys = FirstKeys()
        #expect(keys.take(key(code)) == .open)
    }

    @Test func aClickOrShortcutLeavesTheKeyboardWhereItWas() {
        let clicks = [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown].map { type in
            let click = CGEvent(source: nil)!
            click.type = type
            click.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
            return click
        }
        for event in clicks + [key(kVK_ANSI_C, .maskCommand), key(kVK_LeftArrow, [.maskShift, .maskControl])] {
            var keys = FirstKeys()
            #expect(keys.take(event) == .pass && keys.isOver)
            #expect(keys.take(key(kVK_ANSI_A)) == .pass)
        }
    }

    @Test func aProgramCannotStartOrEndIt() {
        var keys = FirstKeys()
        let ours = key(kVK_ANSI_O)
        ours.setIntegerValueField(.eventSourceUserData, value: ourMark)
        #expect(keys.take(ours) == .pass && keys.take(key(kVK_ANSI_T, from: 12)) == .pass)
        #expect(keys.take(key(kVK_ANSI_C, .maskCommand, from: 12)) == .pass)
        #expect(keys.take(key(kVK_ANSI_C, from: 12), as: .leftMouseDown) == .pass)
        #expect(keys.take(key(kVK_ANSI_A)) == .open)
        #expect(keys.take(key(kVK_ANSI_A, up: true, from: 12)) == .pass)
        #expect(keys.take(key(kVK_ANSI_A, up: true)) == .keep)
        #expect(keys.next().count == 2)
    }

    @Test func theWatchEndsAfterTenSecondsEvenIfTheFieldOpenedLate() {
        let now = ContinuousClock.now
        var early = FirstKeys(at: now), late = FirstKeys(at: now)
        #expect(early.take(key(kVK_ANSI_A), at: now + .milliseconds(9998)) == .open)
        #expect(early.take(key(kVK_ANSI_B), at: now + .milliseconds(9999)) == .keep)
        #expect(early.take(key(kVK_ANSI_C), at: now + .seconds(10)) == .pass && early.isOver)
        #expect(early.next().count == 2 && early.next().isEmpty && early.isOver)
        #expect(late.take(key(kVK_ANSI_A), at: now + .seconds(10)) == .pass && late.isOver)
    }

    @Test func onlyAnotherAppComingToTheFrontEndsTheWatch() {
        var keys = FirstKeys(front: 42)
        keys.activated(42)
        #expect(keys.take(key(kVK_ANSI_A)) == .open)
        keys.activated(42)
        #expect(keys.next().count == 1)
        keys.activated(43)
        #expect(keys.take(key(kVK_ANSI_B)) == .pass)

        var waiting = FirstKeys(front: 42)
        waiting.activated(43)
        #expect(waiting.isOver && waiting.take(key(kVK_ANSI_A)) == .pass)
    }

    @Test func lettingGoOfAHeldShortcutEndsTheWatch() {
        var keys = FirstKeys()
        keys.end()
        #expect(keys.isOver && keys.take(key(kVK_ANSI_T)) == .pass)
        let combo = Keys.Combo(code: UInt32(kVK_ANSI_T), flags: UInt(CGEventFlags.maskAlternate.rawValue))
        var custom = FirstKeys(shortcuts: [combo])
        #expect(custom.take(key(kVK_ANSI_T, .maskAlternate)) == .pass && custom.isOver)
    }

    @Test func goingStraightToTheFieldStillKeepsEarlyLetters() {
        var keys = FirstKeys()
        keys.open()
        #expect(keys.take(key(kVK_ANSI_A)) == .keep)
        #expect(keys.next().count == 1 && keys.next().isEmpty && !keys.isOver)
        #expect(keys.take(key(kVK_ANSI_B, to: getpid())) == .pass && keys.isOver)
    }

    @Test func anInterruptionDoesNotLoseOrStartAnything() {
        var keys = FirstKeys()
        let notice = CGEvent(source: nil)!
        #expect(keys.take(notice, as: .tapDisabledByTimeout) == .resume)
        #expect(keys.take(key(kVK_ANSI_A)) == .open)
        #expect(keys.take(notice, as: .tapDisabledByUserInput) == .resume)
        #expect(keys.take(key(kVK_ANSI_A, up: true)) == .keep)
        #expect(keys.next().map(\.type) == [.keyDown, .keyUp])
        #expect(keys.next().isEmpty && keys.take(notice, as: .tapDisabledByTimeout) == .resume)
        #expect(keys.take(key(kVK_ANSI_B, to: getpid())) == .pass && keys.isOver)
        #expect(keys.take(notice, as: .tapDisabledByTimeout) == .pass)
    }

    @Test func closingBeforeTheFieldArrivesKeepsTheReleaseOutOfTheOtherApp() {
        var keys = FirstKeys()
        #expect(keys.take(key(kVK_ANSI_A)) == .open)
        keys.cancel()
        #expect(keys.next().isEmpty && keys.take(key(kVK_ANSI_B)) == .pass)
        #expect(keys.take(key(kVK_ANSI_A, repeats: true)) == .keep)
        #expect(keys.take(key(kVK_ANSI_A, up: true)) == .keep && keys.isOver)
        #expect(keys.next().isEmpty)
    }

    /// The first session ended by itself. They pressed Esc in the second before the news arrived.
    @Test func anEarlierEndCannotHideAnOpenMicrophone() {
        var endings = Conductor.Endings()
        endings.stop(2)
        endings.ended(1)
        #expect(endings.isWaiting)
        endings.ended(2)
        #expect(!endings.isWaiting)
    }

    @Test func thePressIncludesTimeWaitingForTheMainThread() {
        let now = ContinuousClock.now
        #expect(Keys.press(at: 10, current: 10.25, now: now) == now - .milliseconds(250))
    }

    @Test func ordersGoInOrderWhileTheMainThreadIsBusy() {
        let eyes = Eyes(), nowhere = URL(filePath: "/nowhere")
        let session = Session(speech: nowhere, model: nowhere, eyes: eyes, hands: Hands(eyes: eyes)) { _ in }
        let orders = AsyncStream<@Sendable (Session) async -> Void>.makeStream()
        let seen = Mutex<[Int]>([])
        let done = DispatchGroup()
        done.enter()
        Conductor.follow(orders.stream, with: session)
        orders.continuation.yield { _ in
            try? await Task.sleep(for: .milliseconds(20))
            seen.withLock { $0.append(1) }
        }
        orders.continuation.yield { _ in
            seen.withLock { $0.append(2) }
            done.leave()
        }
        orders.continuation.finish()
        #expect(done.wait(timeout: .now() + 2) == .success)
        #expect(seen.withLock { $0 } == [1, 2])
    }

    @Test func closingTheOrbEndsTheWatchEvenWithALetterDown() {
        var keys = FirstKeys()
        #expect(keys.take(key(kVK_ANSI_A)) == .open)
        keys.stop()
        #expect(keys.isOver && keys.left() == .zero)
        #expect(keys.next().isEmpty)
    }

    @Test func aFieldThatNeverAppearsCannotKeepTheKeyboard() {
        let now = ContinuousClock.now
        var keys = FirstKeys(at: now)
        #expect(keys.take(key(kVK_ANSI_A), at: now) == .open)
        #expect(keys.take(key(kVK_ANSI_B), at: now + .milliseconds(1999)) == .keep)
        #expect(keys.take(key(kVK_ANSI_C), at: now + .seconds(2)) == .pass)
        #expect(keys.isOver && keys.next().isEmpty)
        var direct = FirstKeys(at: now)
        direct.open(at: now)
        #expect(direct.left(at: now) == .seconds(2))
    }
}
