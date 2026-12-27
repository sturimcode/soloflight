import Testing
@testable import Core

struct ReplyTimingTests {
    private let screen = BrainTests.inbox
    private let choice = Scene.Answer(.press(1), 0.4, or: [(.press(2), 0.35)])

    @Test func aPauseRequestCanStraddleTheSignInPrompt() {
        let request = "show my messages on Reedbank"
        let web = Action.go(.web("Reedbank"))
        for gap in [-0.12, 0.15, 1.5] {
            var scene = Scene([screen, BrainTests.gate, BrainTests.site], [request: [.do(web), .atALoss]])
            scene.isSettling = true
            scene.say(request)
            scene.pause(Gate.doubt)
            scene.isSettling = false
            scene.screens = [BrainTests.gate, BrainTests.site]
            scene.brain.sinceHeard = 0.5
            scene.send(.screen(BrainTests.gate, after: 1))
            #expect(scene.brain.isTheirTurn)
            scene.say("wait a second", gap: gap)
            scene.pause(Gate.forget)
            #expect(scene.brain.isAtRest == (gap < 0.5))
            scene.answers[request] = [.atALoss, .do(.press(30))]
            scene.send(.screen(BrainTests.site, after: nil))
            #expect(scene.actions == (gap < 0.5 ? [web] : [web, .press(30)]))
            #expect(scene.asks.last?.said == request)
        }
    }

    @Test func aCommandDuringAnAnswerIsNotPartOfTheQuestion() {
        let first = "how much is the crate"
        let next = "type copper and silver"
        let revision = "how much are the crates"
        let both = revision + " " + next
        var scene = Scene([screen], [both: [.allDone, .init(.finished, 0.5)], next: [.do(.type("copper and silver"))]])
        scene.rests[both] = both
        scene.says = [first]
        scene.isSlow = true
        scene.say(first)
        scene.pause()
        scene.hearAgain(revision, from: 0.1)
        scene.say(next, gap: 1)
        scene.finishSteps()
        scene.pause(Gate.forget)
        #expect(scene.tries.isEmpty)
        #expect(scene.actions == [.answer, .type("copper and silver")])
    }

    @Test func lookingForAnAnswerDoesNotFinishTheQuestion() {
        let first = "scroll down"
        let next = "when will the gates open"
        let both = first + " " + next
        var scene = Scene([screen], [both: [.allDone, .init(.finished, 0.5)]])
        scene.rests[both] = next
        scene.isSlow = true
        scene.say(first)
        scene.pause()
        scene.say(next, gap: 1)
        scene.finishSteps()
        scene.pause(Gate.forget)
        #expect(scene.tries == [next])
        #expect(scene.troubles == [.notFound])
    }

    @Test func aMissingTargetStaysMissingWhenTheCardCloses() {
        let selected = screen.after { $0[5].isChosen = true }
        for target in ["the estimate", "the booking"] {
            var scene = Scene([selected], ["show the older items": [choice]])
            scene.say("show the older items")
            scene.pause()
            #expect(scene.brain.isAsking)
            scene.say("no, archive " + target, gap: 1)
            scene.words.removeLast(2)
            scene.send(.heard(scene.words, at: scene.clock))
            scene.pause(Gate.doubt)
            #expect(scene.actions.isEmpty && scene.brain.isAsking)
        }
    }

    @Test func aRevisedAnswerToTheNextCardCannotUndoTheEarlierStep() {
        let request = "scroll down and show the older items"
        let more = request + " the faded set"
        let other = Scene.Answer(.press(5), 0.41, or: [(.press(6), 0.36)])
        var scene = Scene([screen], [request: [.do(.scroll(.down)), choice], more: [.allDone, other]])
        scene.say(request)
        scene.pause()
        scene.say("the faded set", gap: 1)
        scene.pause()
        #expect(scene.brain.isAsking && scene.questions.count == 2)
        scene.isThinking = true
        let start = scene.clock + 1
        scene.say("n o,", gap: 1)
        scene.pause(Gate.pause)
        scene.words.removeLast(2)
        scene.words.append(Word("no,", start, start + 0.2))
        scene.say("the one with stripes")
        scene.pause()
        #expect(scene.actions == [.scroll(.down)])
        #expect(scene.asks.last?.canTakeBack == false)
    }

    @Test func aRefusalCanDisappearWhileTheCardCloses() {
        let request = "scroll down and show the older items"
        var scene = Scene([screen], [request: [.do(.scroll(.down)), choice]])
        scene.say(request)
        scene.pause()
        let original = scene.words
        scene.isThinking = true
        scene.say("my nope", gap: 1)
        scene.pause(Gate.pause)
        scene.words = original
        scene.send(.heard(original, at: scene.clock))
        scene.pause(Gate.patience)
        #expect(scene.troubles == [.notUnderstood])
        let reply = Word("nope", scene.clock - 1.5, scene.clock - 1.1)
        scene.words.append(reply)
        scene.send(.heard(scene.words, at: scene.clock))
        scene.pause()
        #expect(scene.actions == [.scroll(.down)])
    }

    @Test func aCorrectionEndsTheReasonForAChoice() {
        let request = "show the older items"
        for split in [true, false] {
            var scene = Scene([screen], [request: [choice]])
            scene.say(request)
            scene.pause()
            scene.say("the first one,", gap: 1)
            if split {
                scene.outcome = .failed(.didNotWork)
                scene.pause(Gate.pause)
                scene.outcome = .done
                #expect(scene.troubles == [.didNotWork])
            }
            scene.say("and it's in the notebook no scroll down")
            scene.pause(Gate.forget)
            #expect(scene.actions.last == .scroll(.down))
        }
    }
}
