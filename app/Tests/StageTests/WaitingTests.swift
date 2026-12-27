import AppKit
import Core
import CoreGraphics
import Testing
@testable import Stage

@MainActor @Suite struct WaitingTests {
    private func talking() -> Stage {
        _ = NSApplication.shared
        let stage = Stage(.init(stop: {}, toggleMicrophone: {}, typed: { _ in }, entered: {}, answered: { _, _ in }))
        stage.model.isOpen = true
        stage.microphone(isOn: false)
        return stage
    }

    @Test func onlySoundBringsTheDropHome() {
        let stage = talking()
        #expect(stage.model.line.text.isEmpty && !stage.orb.goal.isHome)
        #expect(stage.orb.goal.microphone == .waiting)
        stage.level(1)
        #expect(stage.orb.goal.awake == 0)
        stage.microphone(isOn: true)
        #expect(stage.orb.goal.awake == 1 && stage.orb.goal.isHome)
        #expect(stage.orb.goal.microphone == .listening)
        #expect(stage.model.line == BarModel.Line(text: "Listening"))
        for _ in 0..<200 { stage.level(0) }
        #expect(stage.orb.goal.awake == 0.4)
        stage.microphone(isOn: false)
        #expect(stage.model.line.text.isEmpty && !stage.orb.goal.isHome && stage.orb.goal.awake == 0)
        stage.microphone(isOn: true)
        #expect(stage.orb.goal.awake == 1 && stage.orb.goal.isHome)
    }

    @Test func aSlowMicrophoneExplainsTheWaitOnlyAfterASecond() async throws {
        let stage = talking()
        #expect(stage.model.line.text.isEmpty)
        let start = ContinuousClock.now
        stage.microphone(isOn: false, since: start - .milliseconds(500))
        #expect(stage.model.line.text.isEmpty)
        for _ in 0..<300 where !stage.model.isOut { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ContinuousClock.now - start >= .milliseconds(500))
        #expect(stage.model.line == BarModel.Line(text: "Turning on the microphone", breathes: true))
        #expect(stage.model.orbScale(calm: false) == 0.55 && stage.model.isOut)
        #expect(!stage.orb.goal.isHome)
        stage.noSound(from: "Input")
        stage.loading(speech: false, picking: false)
        let showsInput = stage.model.line.text == "No sound from Input"
        #expect(showsInput && stage.model.isOut)
        #expect(stage.model.orbScale(calm: false) == 0.55 && stage.orb.goal.awake == 0 && !stage.orb.goal.isHome)
        stage.microphone(isOn: true)
        #expect(stage.model.line.text == "Listening")
        #expect(stage.model.orbScale(calm: false) == 1 && stage.orb.goal.awake == 1 && stage.orb.goal.isHome)
        stage.microphone(isOn: false)
        #expect(stage.model.line.text.isEmpty)
        stage.microphone(isOn: false, since: .now - .seconds(2))
        #expect(stage.model.line.text == "Turning on the microphone")
    }

    @Test func silenceIsOnlyShownForTheCurrentMicrophone() {
        let stage = talking()
        stage.noSound(from: nil)
        #expect(stage.model.line.text == "No sound from your microphone")
        stage.microphone(isOn: false)
        #expect(stage.model.line.text.isEmpty)
        stage.noSound(from: "")
        #expect(stage.model.line.text == "No sound from your microphone")
        stage.open(.typing)
        stage.noSound(from: nil)
        #expect(stage.model.line.text == "Type what to do" && stage.model.mode == .field)
        stage.close()
    }

    @Test func aStopBeforeTheFirstSoundCannotBringThePillBack() async throws {
        let stage = talking()
        stage.microphone(isOn: false, ending: true)
        try await Task.sleep(for: .milliseconds(1100))
        #expect(!stage.model.isOut && stage.model.orbScale(calm: false) == 0.55)
    }

    @Test func soundBeforeTheOpeningFrameGrowsStraightToFullSize() {
        let stage = talking()
        stage.model.isOpen = false
        #expect(stage.model.orbScale(calm: false) == 0.35)
        stage.microphone(isOn: true)
        #expect(stage.model.orbScale(calm: false) == 0.35 && !stage.model.isOut)
        stage.model.isOpen = true
        #expect(stage.model.orbScale(calm: false) == 1 && stage.model.isOut)
    }

    @Test func theUpdateCanExplainTheWaitBeforeSoundArrives() {
        let stage = talking()
        stage.loading(speech: true, picking: false)
        stage.waits(.speech(afterUpdate: true), seconds: 60)
        #expect(stage.model.line.text == Wording.speech && stage.model.line.detail == Wording.detail(.speech(afterUpdate: true)))
        #expect(stage.model.isSmall && stage.model.isOut)
        stage.waits(nil)
    }

    @Test func aMessageDoesNotTurnTheMicrophoneOn() {
        let stage = talking()
        stage.heard("open my drafts")
        #expect(stage.model.line.text == "open my drafts" && !stage.orb.goal.isHome)
        stage.trouble(.noMicrophone)
        #expect(stage.model.line.text == Wording.trouble(.noMicrophone) && !stage.orb.goal.isHome)
        stage.microphone(isOn: true)
        #expect(stage.model.line.kind == .news && stage.orb.goal.isHome)
    }

    @Test func theOrbKeepsItsSizeWhenTheyLetGo() {
        let stage = talking()
        for calm in [false, true] {
            stage.microphone(isOn: false)
            #expect(stage.model.orbScale(calm: calm) == 0.55)
            stage.microphone(isOn: true)
            stage.heard("open my drafts")
            stage.microphone(isOn: false, ending: true)
            #expect(stage.model.orbScale(calm: calm) == 1 && stage.orb.goal.isHome)
            #expect(stage.model.line.text == "open my drafts" && stage.orb.goal.awake == 0)
            stage.heard("")
            #expect(stage.model.orbScale(calm: calm) == 1 && !stage.model.showsPill)
            stage.model.isOpen = false
            #expect(stage.model.orbScale(calm: calm) == (calm ? 1 : 0.35))
            stage.model.isOpen = true
        }
    }

    @Test func everyStepPulsesWithoutReplacingTheirWords() {
        let stage = talking(), line = "find the timetable and open it"
        stage.heard(line)
        for (i, action) in [Action.go(.web("timetable")), .press(2), .answer].enumerated() {
            let step = Step(id: i, action: action, name: "Timetable")
            stage.doing(step)
            #expect(stage.model.line.text == line)
            stage.did(step)
            #expect(stage.model.line == BarModel.Line(kind: .words, text: line))
            #expect(!stage.model.isDone && stage.model.pulses == min(2, i + 1))
            #expect(stage.orb.goal.pulses == stage.model.pulses)
        }
    }

    @Test func theMarkOutlastsTheRequestButOnlyForAMoment() async throws {
        let stage = talking()
        stage.microphone(isOn: true)
        stage.heard("open my drafts")
        stage.microphone(isOn: false, ending: true)
        let start = ContinuousClock.now
        stage.allDone()
        stage.heard("")
        stage.loading(speech: false, picking: false)
        #expect(stage.model.isDone && stage.model.line.text == "open my drafts")
        for _ in 0..<300 where stage.model.isDone { try await Task.sleep(for: .milliseconds(10)) }
        #expect(ContinuousClock.now - start >= .milliseconds(1400))
        #expect(!stage.model.isDone && stage.model.line.text.isEmpty)
    }

    @Test func finishedWordsRestUntilThereIsMoreToDo() async throws {
        let stage = talking()
        stage.microphone(isOn: true)
        stage.heard("sort")
        stage.allDone()
        #expect(stage.model.isDone)
        for _ in 0..<300 where stage.model.isDone { try await Task.sleep(for: .milliseconds(10)) }
        stage.heard("Sort.")
        #expect(!stage.model.isDone && stage.model.line.text == "Listening")
        stage.doing(Step(id: 2, action: .press(2)))
        #expect(!stage.model.isDone && stage.model.line.text == "Sort.")
    }

    @Test func anotherStepOrNewWordsImmediatelyRemoveTheMark() async throws {
        let stage = talking()
        stage.microphone(isOn: true)
        stage.heard("sort")
        stage.allDone()
        stage.doing(Step(id: 2, action: .press(2)))
        #expect(!stage.model.isDone && stage.model.line.text == "sort")
        stage.heard("latest first")
        stage.allDone()
        stage.heard("and open the first one")
        #expect(!stage.model.isDone && stage.model.line.text == "and open the first one")
        try await Task.sleep(for: .milliseconds(1500))
        #expect(stage.model.line.text == "and open the first one")
        stage.allDone()
        stage.heard("")
        stage.heard("and open the first one")
        #expect(!stage.model.isDone && stage.model.line.text == "and open the first one")
    }

    @Test func theMarkGivesWayToNews() {
        func marked() -> Stage {
            let stage = talking()
            stage.heard("open my drafts")
            stage.allDone()
            #expect(stage.model.isDone)
            return stage
        }
        let failure = marked()
        failure.trouble(.didNotWork)
        #expect(!failure.model.isDone && failure.model.line.kind == .news)
        let question = marked()
        question.ask(.sure(Step(id: 1, action: .press(1), name: "Send")))
        #expect(!question.model.isDone)
        question.askingIsOver()
        let answer = marked()
        answer.doing(Step(id: 2, action: .answer))
        #expect(!answer.model.isDone)
        let note = marked()
        note.note(.notUnderstood)
        #expect(!note.model.isDone && note.model.line.detail == Wording.trouble(.notUnderstood))
        let line = note.model.line
        note.allDone()
        #expect(!note.model.isDone && note.model.line == line)
    }

    @Test func aWaitCannotBringBackFinishedWords() async throws {
        let stage = talking(), wait = WaitingFor.app("Pineglass")
        stage.microphone(isOn: true)
        stage.heard("Open Pineglass.")
        stage.allDone()
        let began = ContinuousClock.now
        stage.waits(wait, seconds: 10)
        // The mark goes by itself after a moment, and only a wait of more than a second and a half is shown. On a busy Mac the mark can take longer than that.
        for _ in 0..<200 where stage.model.isDone || .now - began < .milliseconds(1600) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!stage.model.isDone && stage.model.line == BarModel.Line(text: "Listening"))
        #expect(stage.model.share == nil)
        stage.heard("Open a new tab.")
        #expect(stage.model.line == BarModel.Line(kind: .words, text: "Open a new tab.", detail: Wording.detail(wait)))
        #expect(stage.model.share != nil)
        stage.allDone()
        #expect(stage.model.isDone && stage.model.line == BarModel.Line(kind: .words, text: "Open a new tab."))
        stage.heard("Close the tab.")
        #expect(stage.model.line.detail == Wording.detail(wait))
        stage.waits(nil)
    }

    @Test func theMarkShowsPlainWordsWhileTheModelLoads() {
        let stage = talking(), words = "Open Pineglass."
        stage.loading(speech: false, picking: true)
        stage.heard(words)
        #expect(stage.model.line == BarModel.Line(kind: .words, text: words, symbol: "hourglass", breathes: true))
        stage.allDone()
        #expect(stage.model.isDone && stage.model.line == BarModel.Line(kind: .words, text: words))
        stage.waits(.speech(afterUpdate: true))
        #expect(stage.model.isDone && stage.model.line == BarModel.Line(kind: .words, text: words))
        stage.waits(nil)
    }

    @Test func theEmptyFieldKeepsTheirWordsUntilTheyTypeOrLeave() {
        let stage = talking()
        stage.open(.typing)
        stage.heard("sort")
        stage.model.entered()
        stage.allDone()
        stage.heard("")
        #expect(stage.model.isDone && stage.model.isEmpty && stage.model.line.text == "sort")
        stage.heard("reply")
        #expect(!stage.model.isDone && stage.model.line.text == "reply")
        stage.allDone()
        stage.model.isEmpty = false
        #expect(!stage.model.isDone)
        stage.model.entered()
        #expect(stage.model.line.text == "Type what to do")
        stage.heard("sort")
        stage.allDone()
        stage.open(.typing)
        #expect(!stage.model.isDone && stage.model.line.text == "Type what to do")
        stage.heard("reply")
        stage.allDone()
        stage.close()
        #expect(!stage.model.isDone)
    }

    @Test func onlyTheVisiblePartsTakeClicks() {
        var stops = 0
        let model = BarModel(.init(stop: { stops += 1 }, toggleMicrophone: {}, typed: { _ in }, entered: {}, answered: { _, _ in }))
        model.orbFrame = CGRect(x: 0, y: 0, width: 98, height: 98)
        model.pillFrame = CGRect(x: 0, y: 73, width: 180, height: 36)
        let button = CGPoint(x: 162, y: 91)
        model.isOpen = true
        model.microphone = .waiting
        #expect(model.takesClick(at: CGPoint(x: 61, y: 49)))
        #expect(!model.takesClick(at: CGPoint(x: 73, y: 49)))
        #expect(!model.takesClick(at: button))
        model.stop()
        #expect(stops == 0)
        model.line = Stage.Loading(speech: true).line(.talking, microphone: false, wait: .speech(afterUpdate: true))
        model.isDone = true
        #expect(model.takesClick(at: button) && model.orbScale(calm: false) == 0.55)
        model.stop()
        #expect(stops == 1)
        model.isOpen = false
        model.stop()
        #expect(stops == 1 && !model.takesClick(at: button))
    }

    @Test func aShortWaitNeverShows() {
        let start = ContinuousClock.now
        var wait = Waiting()
        wait.update(.action, at: start)
        wait.update(.action, at: start + .milliseconds(1499))
        #expect(wait.shown == nil)
        wait.update(nil, at: start + .milliseconds(1499))
        #expect(wait.shown == nil && wait.next == nil)
        wait.update(.reading("Safari"), at: start + .seconds(2))
        #expect(wait.next == start + .milliseconds(3500))
    }

    @Test func onlyTheCurrentPartOfOneLongWaitShows() {
        let start = ContinuousClock.now
        var wait = Waiting()
        func at(_ ms: Int, _ reason: WaitingFor?, shows: WaitingFor?) {
            wait.update(reason, at: start + .milliseconds(ms))
            #expect(wait.shown == shows, "after \(ms) ms")
        }
        at(0, .action, shows: nil)
        at(500, .instructions, shows: nil)
        at(1499, .instructions, shows: nil)
        at(1500, .instructions, shows: .instructions)
        at(1510, .reading("Mail"), shows: .instructions)
        at(1800, .windows, shows: .instructions)
        at(2599, .windows, shows: .instructions)
        at(2600, .windows, shows: .windows)
        at(2700, .decision, shows: .windows)
        at(3500, .decision, shows: .decision)
        at(3510, nil, shows: nil)
        #expect(wait.next == nil)
    }

    @Test func theSpeechModelNeverSpeaksForAClosedMicrophone() {
        let voice = Stage.Loading(speech: true)
        let first = voice.line(.talking, microphone: true, wait: .speech(afterUpdate: false))
        #expect(first.text == "Getting the speech model ready" && first.detail == "You can already talk or type")
        let updated = voice.line(.talking, microphone: true, wait: .speech(afterUpdate: true))
        #expect(updated.text == first.text && updated.detail == "Once after a macOS update, about a minute")
        #expect(voice.line(.talking, microphone: false, wait: .speech(afterUpdate: false)).detail == nil)
    }

    @Test func everyFixedSecondLineFitsBesideTheBar() throws {
        let reasons: [WaitingFor] = [.speech(afterUpdate: false), .speech(afterUpdate: true), .action, .instructions, .windows, .decision, .quiet]
        let notes = [Wording.trouble(.notUnderstood), Wording.trouble(.doneAlready)]
        for text in try reasons.map({ try #require(Wording.detail($0)) }) + notes {
            let width = BarModel.Line(detail: text).smallWidth
            #expect(width + Look.gap + Look.track <= Look.widest, "\(text)")
        }
    }

    @Test func theLastWordStartsAnotherWaitFromTheBeginning() throws {
        let start = ContinuousClock.now
        var wait = Waiting()
        wait.update(.reading("Safari"), seconds: 8, at: start)
        wait.advance(to: start + .seconds(4))
        #expect(try #require(wait.share) == 0.5)
        wait.update(nil, at: start + .seconds(4))
        wait.update(.reading("Safari"), seconds: 4, at: start + .seconds(4))
        wait.advance(to: start + .milliseconds(5499))
        #expect(wait.shown == nil && wait.share == nil)
        wait.advance(to: start + .milliseconds(5500))
        #expect(wait.shown == .reading("Safari"))
        #expect(try #require(wait.share) == 0.375)
    }

    @Test func theNoteKeepsTheirWordsLongEnoughToRead() {
        let start = ContinuousClock.now
        for trouble in [Trouble.notUnderstood, .doneAlready] {
            var wait = Waiting()
            let text = Wording.trouble(trouble)
            wait.update(.decision, seconds: 8, at: start)
            wait.advance(to: start + .seconds(2))
            let pause = start + .seconds(2)
            wait.showNote(text, words: "move mountains", at: pause)
            #expect(wait.note == BarModel.Line(kind: .words, text: "move mountains", detail: text))
            #expect(wait.shown == nil && wait.share == nil && !wait.moves)
            wait.heard("Move mountains.")
            wait.heard("")
            let end = pause + .seconds(max(4, Wording.time(for: text)))
            wait.advance(to: end - .milliseconds(1))
            #expect(wait.note?.text == "Move mountains." && wait.note?.detail == text)
            wait.advance(to: end)
            #expect(wait.note == nil && wait.next == nil)
        }
    }

    @Test func newWordsOrAnEndRemoveTheNoteAtOnce() {
        for more in [true, false] {
            var wait = Waiting()
            wait.showNote(Wording.trouble(.notUnderstood), words: "move mountains", at: .now)
            if more { wait.heard("move mountains closer") } else { wait.update(nil, at: .now) }
            #expect(wait.note == nil && wait.next == nil)
        }
    }

    @Test func theirWordsStayAboveWhatIsTakingTime() {
        let all: [(WaitingFor, String)] = [
            (.action, "Loading the action model"),
            (.instructions, "Reading its instructions, once after an update"),
            (.reading("Google Chrome"), "Reading Google Chrome"),
            (.windows, "Looking at your other windows"),
            (.decision, "Deciding what to do"),
            (.quiet, "Waiting for a quiet moment"),
            (.app("Safari"), "Waiting for Safari")
        ]
        for (reason, text) in all {
            let line = Stage.Loading().line(.talking, microphone: false, words: "open my drafts", wait: reason)
            #expect(line.text == "open my drafts" && line.detail == text)
        }
        let field = Stage.Loading(picking: true).line(.typing, microphone: false, words: "open my drafts", wait: .action)
        #expect(field.text == "Type what to do" && field.detail == "Loading the action model")
    }

    @Test func aSecondLeftCountsFromWhenItWouldComeUp() {
        let start = ContinuousClock.now
        for reason in [WaitingFor.action, .answer] {
            for seconds in [2.499, 2.5] {
                var wait = Waiting()
                wait.update(reason, seconds: seconds, at: start)
                wait.advance(to: start + .milliseconds(1499))
                #expect(wait.shown == nil && wait.share == nil)
                wait.advance(to: start + .milliseconds(1500))
                #expect((wait.shown == reason) == (seconds == 2.5))
                #expect((wait.share != nil) == (seconds == 2.5))
            }
        }
    }

    /// No other estimate comes while the speech model loads.
    @Test func aShortWaitThatTakesLongerShowsAfterAll() throws {
        var wait = Waiting()
        let start = ContinuousClock.now
        wait.update(.speech(afterUpdate: false), seconds: 2, at: start)
        wait.advance(to: start + .milliseconds(1500))
        #expect(wait.shown == nil && wait.next == start + .seconds(2))
        wait.advance(to: start + .seconds(2))
        let line = Stage.Loading(speech: true).line(.talking, microphone: true, wait: wait.shown)
        #expect(line.detail != nil && wait.moves && wait.next == nil)
        let first = try #require(wait.share)
        wait.advance(to: start + .seconds(10))
        let later = try #require(wait.share)
        #expect(first > 0 && first < later && later < 1)
    }

    @Test func anotherShortEstimateCannotKeepTheLineAway() {
        var wait = Waiting()
        let start = ContinuousClock.now
        wait.update(.action, seconds: 2, at: start)
        wait.advance(to: start + .milliseconds(1500))
        wait.update(.action, seconds: 0.5, at: start + .milliseconds(1900))
        wait.advance(to: start + .seconds(2))
        #expect(wait.shown == .action && wait.moves)
    }

    @Test func anotherPageCanOnlyAddTime() throws {
        let start = ContinuousClock.now
        var wait = Waiting()
        wait.update(.reading("Mail"), seconds: 4, at: start)
        wait.advance(to: start + .seconds(2))
        var last = try #require(wait.share)
        #expect(abs(last - 0.5) < 0.02)
        for i in 1...500 {
            let at = start + .seconds(2) + .milliseconds(i * 51)
            let reason: WaitingFor = [.decision, .windows, .instructions, .reading("Mail")][i / 17 % 4]
            wait.update(reason, seconds: [20.0, 0.5, 2, 8, 0.1, 100, 3][i % 7], at: at)
            let now = try #require(wait.share)
            #expect(now >= last && now < 1)
            last = now
        }
        wait.update(nil, at: start + .seconds(28))
        #expect(wait.share == nil)
        wait.update(.reading("Safari"), seconds: 20, at: start + .seconds(29))
        wait.advance(to: start + .seconds(31))
        #expect(try #require(wait.share) < last)
    }

    @Test func aLateAnswerKeepsMovingMoreSlowly() throws {
        let start = ContinuousClock.now
        var wait = Waiting()
        wait.update(.answer, seconds: 5, at: start)
        wait.advance(to: start + .milliseconds(1500))
        func share(_ seconds: Int) throws -> Double {
            wait.advance(to: start + .seconds(seconds))
            return try #require(wait.share)
        }
        let a = try share(5), b = try share(10), c = try share(15)
        #expect(a < b && b < c && c < 1 && c - b < b - a)
        #expect(try share(3600) < 1)
    }

    @Test func noGuessForAWindowOrForSilence() throws {
        let start = ContinuousClock.now
        for reason in [WaitingFor.quiet, .app("Safari")] {
            var wait = Waiting()
            wait.update(reason, at: start)
            wait.advance(to: start + .seconds(3))
            #expect(wait.shown == reason && wait.share == nil)
            wait.update(.decision, seconds: 5, at: start + .seconds(4))
            wait.advance(to: start + .seconds(6))
            wait.update(reason, at: start + .seconds(7))
            let stopped = try #require(wait.share)
            wait.advance(to: start + .seconds(20))
            #expect(wait.shown == reason && wait.share == stopped)
            wait.update(.reading("Safari"), seconds: 12, at: start + .seconds(21))
            #expect(wait.share == stopped)
            wait.advance(to: start + .seconds(22))
            #expect(try #require(wait.share) > stopped)
        }
    }

    @Test func aSecondLineNeverTakesRoomBackUntilTheWaitEnds() {
        let model = BarModel(.init(stop: {}, toggleMicrophone: {}, typed: { _ in }, entered: {}, answered: { _, _ in }))
        let line = Stage.Loading()
        model.line = line.line(.talking, microphone: true, words: "new tab", wait: .reading(String(repeating: "Wide ", count: 50)))
        model.share = 0.4
        let wide = model.width
        #expect(wide == Look.widest)
        model.line = line.line(.talking, microphone: true, words: "new tab", wait: .decision)
        #expect(model.width == wide)
        model.line = line.line(.talking, microphone: true, words: "new tab")
        #expect(model.width < wide)
    }

    @Test func theOrbStaysPutUnlessTheSecondLineWouldGoOffScreen() {
        let screen = CGRect(x: 10, y: -800, width: 1400, height: 800)
        for y in [screen.minY, screen.minY + 7, screen.minY + Look.aboveBottom, screen.midY] {
            let bottom = y - Look.belowPill
            let shift = Look.lift(bottom: bottom, in: screen)
            #expect(shift == max(0, screen.minY + Look.extra - y))
            #expect(y + shift - Look.extra >= screen.minY)
        }
        #expect(Look.panel.height >= Look.extra + Look.orbRoom - Look.overlap + Look.pillHeight + Look.belowPill)
    }

    @Test func atEitherSideTheStopButtonAndTheWholeBarFitUnderTheOrb() {
        let screen = CGRect(x: -1400, y: 0, width: 1400, height: 900)
        // They can hold the orb by its side and drag its middle off the screen.
        for x in [screen.minX - Look.orbRadius, screen.minX + 30, screen.midX, screen.maxX - 30, screen.maxX + Look.orbRadius] {
            let model = BarModel(.init(stop: {}, toggleMicrophone: {}, typed: { _ in }, entered: {}, answered: { _, _ in }))
            model.room = screen.offsetBy(dx: -x, dy: 0)
            #expect(model.shift == 0)
            model.line = Stage.Loading().line(.talking, microphone: true, words: "find it", wait: .reading(String(repeating: "Wide ", count: 50)))
            model.share = 0.8
            for mode in [BarModel.Mode.label, .field] {
                model.mode = mode
                let width = mode == .field ? Look.fieldWidth : Look.widest + 53
                let center = x + model.shift
                #expect(center - width / 2 >= screen.minX && center + width / 2 <= screen.maxX)
                #expect(abs(model.shift) + width / 2 <= Look.panel.width / 2)
                if x == screen.midX { #expect(model.shift == 0) }
            }
        }
    }
}

extension WaitingTests {
    @Test func silenceAndTheMarkCanArriveInEitherOrder() {
        for marked in [true, false] {
            let stage = talking()
            stage.heard("open Drafts")
            if marked { stage.allDone() }
            stage.noSound(from: "Skylamp")
            if !marked { stage.allDone() }
            #expect(!stage.model.isDone && stage.model.line.text == "No sound from Skylamp")
        }
    }
}
