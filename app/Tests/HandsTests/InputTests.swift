import Core
import CoreGraphics
import Testing
@testable import Hands

@Suite struct InputTests {
    private final class Sent: @unchecked Sendable { var kinds: [CGEventType] = [] }

    @Test func aWebControlCanHaveFocusInTheWrongWindow() {
        #expect(Hands.keyboard(.field, focused: true, app: nil, sameWindow: false) == .makeMain)
        #expect(Hands.keyboard(.field, focused: true, app: false, sameWindow: false) == .makeMain)
        #expect(Hands.keyboard(.field, focused: true, app: true, sameWindow: false) == .makeMain)
        #expect(Hands.keyboard(.field, focused: true, app: false, sameWindow: true) == .no)
        #expect(Hands.keyboard(.field, focused: true, app: true, sameWindow: true) == .go)
        #expect(Hands.keyboard(.field, focused: true, app: true, sameWindow: false, moved: true) == .no)
        #expect(Hands.keyboard(.field, focused: true, app: nil, sameWindow: true, moved: true) == .no)
        #expect(Hands.keyboard(.field, focused: false, app: true, sameWindow: true, moved: true) == .go)
    }

    @Test func aCoveredClickNeedsTheExactFocusAgainJustBeforeTheKey() {
        #expect(Hands.keyboard(.click, focused: true, app: nil, sameWindow: false) == .makeMain)
        #expect(Hands.keyboard(.click, focused: true, app: true, sameWindow: false, restore: false) == .no)
        #expect(Hands.keyboard(.click, focused: true, app: nil, sameWindow: true) == .no)
        #expect(Hands.keyboard(.click, focused: true, app: true, sameWindow: true) == .go)
        #expect(Hands.keyboard(.click, focused: false, app: true, sameWindow: nil) == .go)
        #expect(Hands.keyboard(.click, focused: true, app: false, sameWindow: true) == .no)
        #expect(Hands.keyboard(.click, focused: true, app: nil, sameWindow: nil) == .no)
    }

    @Test func nativeFieldsAndMissingWindowInformationKeepTheirFocusRules() {
        #expect(Hands.keyboard(.native, focused: true, app: nil, sameWindow: false) == .go)
        #expect(Hands.keyboard(.native, focused: false, app: nil, sameWindow: false) == .no)
        #expect(Hands.keyboard(.field, focused: true, app: nil, sameWindow: nil) == .go)
        #expect(Hands.keyboard(.field, focused: false, app: nil, sameWindow: nil) == .no)
        #expect(Hands.keyboard(.field, focused: true, app: false, sameWindow: nil) == .no)
    }

    @Test func scrollingAPageNeedsItsWindowButNoParticularField() {
        #expect(Hands.keyboard(.page, focused: false, app: false, sameWindow: false) == .makeMain)
        #expect(Hands.keyboard(.page, focused: false, app: false, sameWindow: true) == .go)
        #expect(Hands.keyboard(.page, focused: false, app: nil, sameWindow: nil) == .go)
        #expect(Hands.keyboard(.page, focused: false, app: nil, sameWindow: nil, moved: true) == .no)
    }

    @Test func onlyASingleClickOnAWebControlHasAKey() {
        func key(_ kind: Control.Kind, _ role: String = "AXButton", web: Bool = true, times: Int = 1) -> Keyboard.Combo? {
            var control = Control(id: 1, kind: kind, name: "Choose")
            control.isWeb = web
            return Hands.clickKey(for: control, times: times, role: role)
        }
        #expect(key(.link, "AXLink") == Keyboard.combo(for: "return"))
        for (kind, role) in [(Control.Kind.button, "AXButton"), (.button, "AXMenuButton"), (.checkbox, "AXCheckBox"), (.checkbox, "AXButton"),
                             (.option, "AXRadioButton"), (.tab, "AXTab"), (.menu, "AXPopUpButton")] {
            #expect(key(kind, role) == Keyboard.combo(for: "space"))
        }
        #expect(key(.option, "AXMenuItem") == nil && key(.button, "AXDisclosureTriangle") == nil)
        for kind in [Control.Kind.field, .slider, .row, .command, .app] { #expect(key(kind) == nil) }
        #expect(key(.button, web: false) == nil && key(.link, "AXLink", times: 2) == nil)
    }

    @Test func aCoveredClickSendsBothEventsOnlyToTheIntendedApp() throws {
        final class Keys: @unchecked Sendable { var sent: [(CGEventType, Reach, Int64)] = [] }
        let keys = Keys(), space = try #require(Keyboard.combo(for: "space"))
        for reach in [Reach.front, .keys(17), .keys(18), .nobody] {
            let input = Input(reach) { event, to in keys.sent.append((event.type, to, event.getIntegerValueField(.keyboardEventKeycode))) }
            input.enter(input.begin())
            let sent: Void? = try? input.press(space, to: 17)
            if reach == .front || reach == .keys(17) {
                #expect(sent != nil && keys.sent.map(\.0) == [.keyDown, .keyUp])
                #expect(keys.sent.allSatisfy { $0.1 == .keys(17) && $0.2 == Int64(space.code) })
            } else {
                #expect(sent == nil && keys.sent.isEmpty)
            }
            keys.sent = []
        }
    }

    /// The mouse is moved there first, and Esc can come right after that.
    @Test func aStopWhileTheMouseIsOnItsWayMeansNoClick() throws {
        let sent = Sent(), box = Box()
        let input = Input(.front) { event, _ in
            sent.kinds.append(event.type)
            if sent.kinds.count == box.stopsAfter { box.input?.cancel() }
        }
        box.input = input
        func click(stoppingAfter count: Int, times: Int = 1) -> [CGEventType] {
            (sent.kinds, box.stopsAfter) = ([], count)
            input.enter(input.begin())
            try? input.click(CGPoint(x: 5, y: 5), times: times)
            return sent.kinds
        }
        #expect(click(stoppingAfter: 0) == [.mouseMoved, .leftMouseDown, .leftMouseUp, .mouseMoved])
        #expect(click(stoppingAfter: 1) == [.mouseMoved, .mouseMoved])
        // What is down always comes up again, but nothing more goes down.
        #expect(click(stoppingAfter: 2, times: 2) == [.mouseMoved, .leftMouseDown, .leftMouseUp, .mouseMoved])
    }

    /// An ad can push it out of the way while the mouse is still coming.
    @Test func nothingIsPressedWhereItWasAMomentAgo() throws {
        let sent = Sent(), input = Input(.front) { event, _ in sent.kinds.append(event.type) }
        input.enter(input.begin())
        #expect(try !input.click(CGPoint(x: 5, y: 5), times: 1) { sent.kinds != [.mouseMoved] } && sent.kinds == [.mouseMoved, .mouseMoved])
        #expect(try input.click(CGPoint(x: 5, y: 5), times: 1) { true } && sent.kinds.suffix(4) == [.mouseMoved, .leftMouseDown, .leftMouseUp, .mouseMoved])
    }

    private final class Box: @unchecked Sendable { var input: Input?, stopsAfter = 0 }

    /// Otherwise the Mac believes that Command is still down, and the next press is another one.
    @Test func nothingStaysHeldAfterAShortcut() throws {
        final class Keys: @unchecked Sendable { var all: [(type: CGEventType, flags: CGEventFlags)] = [] }
        let keys = Keys(), input = Input(.front) { event, _ in keys.all.append((event.type, event.flags)) }
        input.enter(input.begin())
        try input.press(Keyboard.Combo(code: 0, flags: [.maskCommand, .maskShift]))
        #expect(keys.all.map(\.type) == [.keyDown, .keyUp, .flagsChanged] && keys.all.map(\.flags) == [[.maskCommand, .maskShift], [.maskCommand, .maskShift], []])
        keys.all = []
        try input.press(Keyboard.Combo(code: 36, flags: []))
        #expect(keys.all.map(\.type) == [.keyDown, .keyUp])
    }

    /// An app that only gets our keys never had Command down, and what it can't get is an error.
    @Test func onlyWhatIsInFrontHearsThatTheKeysAreUp() throws {
        let sent = Sent(), input = Input(.keys(1)) { event, _ in sent.kinds.append(event.type) }
        input.enter(input.begin())
        try input.press(Keyboard.Combo(code: 0, flags: .maskCommand))
        #expect(sent.kinds == [.keyDown, .keyUp])
    }

    /// A step can be on its way to the hands when somebody presses Esc. It must not matter which of the two gets there first.
    @Test func nothingFromBeforeAStopIsDoneAfterIt() throws {
        let input = Input(.nobody), first = input.begin()
        input.enter(first)
        try input.go()
        input.cancel()
        #expect(throws: Trouble.didNotWork) { try input.go() }
        // The step only gets here now.
        input.enter(first)
        #expect(throws: Trouble.didNotWork) { try input.go() }
        // Not after the next start either.
        let second = input.begin()
        #expect(throws: Trouble.didNotWork) { try input.go() }
        input.enter(second)
        try input.go()
        input.enter(first)
        #expect(throws: Trouble.didNotWork) { try input.go() }
    }
}

extension InputTests {
    @Test func changingTheMainWindowNeedsAnAnswerFromTheBrowser() {
        for use in [Hands.KeyboardTarget.click, .field, .page] {
            #expect(Hands.keyboard(use, focused: true, app: true, sameWindow: nil, moved: true) == .no)
            #expect(Hands.keyboard(use, focused: true, app: true, sameWindow: true, moved: true) == .go)
        }
    }

    @Test func overlappingFieldsAreNotInterchangeable() {
        let field = CGRect(x: 10, y: 20, width: 140, height: 24)
        #expect(!Hands.replacesField(field.offsetBy(dx: 0, dy: 23), at: field))
        #expect(!Hands.replacesField(field.insetBy(dx: 20, dy: 0), at: field))
        #expect(Hands.replacesField(field, at: field))
    }

    @Test func typingInASearchBoxDoesNotGiveReturnToAButton() {
        for role in ["AXWebArea", "AXLink", "AXButton", "AXCheckBox", "AXMenuButton", "AXRadioButton", "AXTab"] {
            #expect(!Hands.acceptsLetters(role, inside: false, suggestion: true), "\(role)")
            #expect(!Hands.acceptsLetters(role, inside: true, suggestion: true), "\(role)")
        }
        // Chrome, Safari and Firefox all call a suggestion a text, and an item of a list a group.
        #expect(Hands.acceptsLetters("AXStaticText", inside: true, suggestion: false))
        for role in ["AXStaticText", "AXGroup", "AXList", "AXOutline", "AXRow", "AXTable"] {
            #expect(Hands.acceptsLetters(role, inside: false, suggestion: true))
            #expect(!Hands.acceptsLetters(role, inside: false, suggestion: false))
        }
    }
}
