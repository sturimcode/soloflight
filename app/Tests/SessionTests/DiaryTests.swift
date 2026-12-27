import Core
import Foundation
import Testing
@testable import Session

struct DiaryTests {
    let file = FileManager.default.temporaryDirectory.appending(path: "diary-\(UUID().uuidString).txt")
    var text: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }

    func screen(_ controls: [Control]) -> Brain.Event { .screen(Screen(version: 1, controls: controls), after: 1) }
    let password = Control(id: 1, kind: .field, name: "Password", isSecret: true)

    @Test func theLogCallsANoteByItsKind() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        diary.write(.note(.notUnderstood))
        diary.write(.note(.doneAlready))
        diary.turnPage()
        #expect(text.contains("note notUnderstood") && text.contains("note doneAlready"))
        #expect(!text.contains("trouble"))
    }

    @Test func wordsAreAddedWhenTheRequestIsOver() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        diary.write(screen([]))
        diary.write(.heard([Word("open", 0, 0.2), Word("drafts", 0.3, 0.5)], at: 1))
        #expect(text.contains("heard 1.00 2 words") && !text.contains("drafts"))
        diary.turnPage()
        #expect(text.contains("heard 1.00 \"open drafts\"") && !text.contains("2 words"))
        #expect(text.split(separator: "\n").count == 3)
    }

    @Test func aPasswordNeverReachesTheFile() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        let said = "open the login page and type hunter2", ask = Ask(request: 0, said: said, done: ["wrote \"hunter2\""])
        diary.write(screen([]))
        diary.write(.typed(said))
        diary.write(.ask(ask))
        diary.write(.picked(Pick(ask, .press(9), sure: 0.9, name: "Log in")))
        diary.write([(name: "hunter2", chance: 0.8)], here: 0.9)
        #expect(!text.contains("hunter2"))
        // The field only shows up now.
        diary.write(screen([password]))
        diary.write(.perform(Step(id: 1, action: .set(1, "hunter2"), control: password, name: "Password")))
        diary.write(.perform(Step(id: 2, action: .type("hunter2"))))
        diary.turnPage()
        #expect(!text.contains("hunter2") && !text.contains("login page") && text.contains("typed 7 words") && text.contains("do \"Password\" 1 words"))
        // As long as it stays, so does the rule.
        diary.write(.typed("hunter2"))
        diary.turnPage()
        #expect(!text.contains("hunter2"))
        diary.write(screen([]))
        diary.turnPage()
        diary.write(.typed("go to drafts"))
        diary.turnPage()
        #expect(text.contains("go to drafts"))
        diary.startOver()
        // Until it has looked, there may be one.
        diary.write(.typed("go to trash"))
        diary.turnPage()
        #expect(!text.contains("go to trash"))
        diary.write(screen([]))
        diary.write(.typed("go to sent"))
        diary.turnPage()
        #expect(text.contains("go to sent") && !text.contains("hunter2"))
    }

    @Test func oldSoundStaysHiddenUntilTheEarsLetItGo() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        let secret = "hiddenword"
        diary.write(screen([password]))
        diary.write(.heard([Word(secret, 2, 2.2)], at: 2.3))
        diary.write(.ask(Ask(request: 0, said: secret)))
        diary.write(screen([]))
        diary.turnPage()

        diary.write(.heard([Word("changedword", 2.3, 2.6), Word("plans", 4, 4.5)], at: 5))
        diary.write(.ask(Ask(request: 1, said: "plans")))
        diary.write(.heard([Word("plans", 4, 4.5)], at: 6))
        diary.turnPage()
        diary.write(.heard([Word("overview", 7, 7.2)], at: 8))
        diary.write(.ask(Ask(request: 2, said: "overview")))
        diary.write(.picked(Pick(Ask(request: 0, said: secret), .type(secret), sure: 1)))
        diary.turnPage()
        #expect(diary.recent.map(\.title) == ["overview", "1 word", "1 word"])
        for shown in [text, "\(diary.recent)"] {
            #expect(shown.contains("overview") && !shown.contains(secret) && !shown.contains("changedword") && !shown.contains("plans"))
        }
    }

    @Test func delayedWordsFromThePasswordPageStayHidden() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        diary.write(screen([password]))
        diary.turnPage()
        diary.write(screen([]))
        diary.turnPage()
        diary.write(.heard([Word("hiddenword", 1, 1.3)], at: 2))
        diary.write(.ask(Ask(request: 0, said: "hiddenword")))
        diary.turnPage()
        diary.write(.typed("still held"))
        diary.write(.ask(Ask(request: 1, said: "still held")))
        diary.turnPage()
        diary.write(.heard([], at: 4))
        diary.turnPage()
        want("show plans", 2, in: &diary)
        #expect(diary.recent.map(\.title) == ["show plans", "2 words", "1 word"])
        #expect(text.contains("show plans") && !text.contains("hiddenword") && !text.contains("still held"))
    }

    @Test func theClockSeparatesLateWordsFromTheNextRequest() throws {
        for delayed in [true, false] {
            var diary = try #require(Diary(file))
            defer { try? FileManager.default.removeItem(at: file) }
            diary.newSound(from: 20, since: .now - .seconds(5))
            diary.write(screen([password]))
            diary.write(screen([]))
            diary.turnPage()
            if delayed {
                diary.write(.heard([Word("hiddenword", 23, 23.2)], at: 24))
                diary.write(.ask(Ask(request: 0, said: "hiddenword")))
                diary.turnPage()
            }
            diary.write(.heard([Word("overview", 30, 30.2)], at: 31))
            diary.write(.ask(Ask(request: 1, said: "overview")))
            diary.turnPage()
            #expect(text.contains("overview") && !text.contains("hiddenword"))
            #expect(diary.recent.first?.title == "overview")
        }
    }

    @Test func aDialogDoesNotMakeAPasswordPageSafe() {
        var diary = Diary(), page = Screen(version: 1, dialog: "Continue?")
        page.behind = [password]
        diary.write(.screen(page, after: nil))
        diary.write(.typed("hiddenword"))
        diary.write(.ask(Ask(request: 0, said: "hiddenword")))
        diary.write(screen([]))
        diary.turnPage()
        #expect(diary.recent.first?.isHidden == true)
    }

    @Test func aLateGuessIsHiddenWhenTheyStartAgain() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        want("hiddenword", 0, in: &diary, sees: [password])
        diary.startOver()
        want("show plans", 1, in: &diary, isOver: false)
        diary.write(left: "hiddenword", nothing: 0.1)
        diary.turnPage()
        #expect(text.contains("show plans") && !text.contains("hiddenword") && !"\(diary.recent)".contains("hiddenword"))
    }

    /// The places where it looks for something are called by what they said, and so is a question. What is left of a request are their words as well.
    @Test func whereItLooksAndWhatTheyAskIsHiddenToo() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        let said = "what does hunter2 mean", ask = Ask(request: 0, said: said)
        diary.write(screen([password]))
        diary.write(.lookUp(said))
        for (door, name) in [(Door.web("hunter2"), "web: hunter2"), (.files("hunter2"), "files: hunter2"), (.window(Open(app: "Safari", title: "hunter2")), "window: hunter2")] {
            let step = Step(id: 1, action: .go(door), name: name)
            diary.write(.picked(Pick(ask, .go(door), sure: 0.5, name: name)))
            diary.write(.question(.which([Option(name, .go(door), sure: 0.5)], goal: nil)))
            diary.write(.question(.sure(step, loses: nil)))
            diary.write(.perform(step))
        }
        var question = Step(id: 2, action: .answer, name: said)
        diary.write(.perform(question))
        (question.isTry, question.isPressed) = (true, true)
        diary.write(.perform(question))
        diary.write(left: "find hunter2", nothing: 0.1)
        diary.turnPage()
        #expect(!text.contains("hunter2") && text.contains("look up 4 words") && text.contains("model says 2 words is left"), "\(text)")
        // What kind of place it is says nothing about them.
        #expect(["do 2 words web", "do 2 words files", "do 2 words window", "do 4 words answer\n", "do 4 words answer, if the window says it"].allSatisfy(text.contains), "\(text)")
    }

    /// What is to be selected in a text has no other name than the words themselves.
    @Test func whatItSelectsIsHiddenToo() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        let ask = Ask(request: 0, said: "select hunter2"), select = Action.select("hunter2")
        diary.write(screen([password]))
        diary.write(.picked(Pick(ask, select, sure: 0.5, name: "hunter2")))
        diary.write(.question(.which([Option("hunter2", select, sure: 0.5)], goal: nil)))
        diary.write(.perform(Step(id: 1, action: select, name: "hunter2")))
        diary.turnPage()
        #expect(!text.contains("hunter2") && text.contains("do 1 words"), "\(text)")
    }

    /// The request is over, and the page with the password is gone. Then the model answers a question from before, or the same words are heard once more.
    @Test func whatComesLateDoesNotGiveThePasswordAway() throws {
        let said = "log in with hunter2", ask = Ask(request: 0, said: said)
        for late in [Brain.Event.picked(Pick(ask, .finished, sure: 0.9)), .unanswered(ask), .heard(said.split(separator: " ").map { Word(String($0), 0, 0.2) } + [Word("thanks", 3, 3.2)], at: 4)] {
            var diary = try #require(Diary(file))
            defer { try? FileManager.default.removeItem(at: file) }
            for event in [screen([password]), .typed(said), screen([])] { diary.write(event) }
            diary.turnPage()
            diary.write(late)
            diary.turnPage()
            #expect(text.contains("4 words") && !text.contains("hunter2"), "\(late)")
        }
    }

    /// Somebody turns the log on in the middle of something.
    @Test func whatWasOnTheScreenBeforeTheLogBeganMayHaveBeenAPassword() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        diary.hide()
        diary.write(screen([]))
        diary.write(.typed("hunter2"))
        diary.turnPage()
        #expect(text.contains("typed 1 words") && !text.contains("hunter2"))
    }

    // MARK: what stays in memory

    /// They want something, it is asked about, and it is over.
    private func want(_ said: String, _ n: Int, in diary: inout Diary, sees controls: [Control] = [], isOver: Bool = true) {
        diary.write(screen(controls))
        diary.write(.typed(said))
        diary.write(.ask(Ask(request: n, said: said)), for: n)
        diary.shows(said, for: n)
        if isOver { diary.turnPage() }
    }

    @Test func theLastRequestsStayInMemoryWithoutAFile() {
        var diary = Diary()
        for n in 0..<8 { want("open note \(n)", n, in: &diary) }
        #expect(diary.recent.map(\.title) == ["open note 7", "open note 6", "open note 5", "open note 4", "open note 3"])
        #expect(diary.recent[0].entries.map(\.line.text) == ["screen 1 , 0 controls, 0 commands, settled", "typed \"open note 7\"", "  ask \"open note 7\""])
    }

    /// The same rule as for the file, and for as long as there: it is not only the words themselves that are gone, nobody can get them back.
    @Test func aPasswordIsNotKeptInMemoryEither() {
        var diary = Diary()
        want("log in with hunter2", 0, in: &diary, sees: [password])
        want("go to drafts", 1, in: &diary, sees: [password])
        #expect(diary.recent.map(\.title) == ["3 words", "4 words"] && diary.recent.allSatisfy(\.isHidden))
        #expect(!"\(diary.recent)".contains("hunter2") && !"\(diary.recent)".contains("drafts"))
        want("go to sent", 2, in: &diary)
        #expect(diary.recent.map(\.title) == ["go to sent", "3 words", "4 words"])
    }

    /// The field with the password only comes up with the second request. Nobody rested in between, so the first one may have been about it as well.
    @Test func aPasswordHidesEverythingSinceTheLastRest() {
        var diary = Diary()
        want("open the login page for hunter2", 0, in: &diary, isOver: false)
        want("press log in", 1, in: &diary, sees: [password])
        #expect(diary.recent.map(\.title) == ["3 words", "6 words"] && !"\(diary.recent)".contains("hunter2"))
    }

    /// Whoever goes on talking doesn't wait until the app is done.
    @Test func requestsWithoutARestInBetweenAreStillSeveral() throws {
        var diary = Diary()
        want("open drafts", 4, in: &diary, isOver: false)
        // The next one has begun by the time this one has gone wrong.
        diary.write(.trouble(.notFound, at: nil), for: 5)
        diary.write(.ask(Ask(request: 5, said: "write to nora")), for: 5)
        diary.shows("write to nora", for: 5)
        diary.write("over")
        diary.turnPage()
        try #require(diary.recent.map(\.title) == ["write to nora", "open drafts"])
        #expect(diary.recent[1].entries.map(\.line.text).last == "  trouble notFound")
        // What is on the screen belongs to both.
        #expect(diary.recent[0].entries.map(\.line.text) == ["screen 1 , 0 controls, 0 commands, settled", "  ask \"write to nora\"", "over"])
    }

    /// Nobody wants to report that a window has changed while nothing was going on, or what was heard afterwards.
    /// The app has only just been called up, or somewhere else, and they are faster than its eyes. It is about what they see then.
    @Test func whoeverIsQuickStillHasAnApp() {
        var diary = Diary()
        func see(_ app: String) { diary.write(.screen(Screen(version: 1, app: app), after: nil)) }
        for (n, before) in [nil, "Safari"].enumerated() {
            if let before { see(before) }
            diary.write(.ask(Ask(request: n, said: "reply")), for: n)
            see("Mail")
            diary.write(.perform(Step(id: 1, action: .press(1), name: "Reply")), for: n)
            // What it opens itself is no longer where it began.
            see("Notes")
            diary.turnPage()
            #expect(diary.recent[0].app == "Mail")
        }
    }

    @Test func whatHappensInBetweenIsNoRequest() {
        var diary = Diary()
        want("open drafts", 0, in: &diary)
        for event in [screen([]), .quiet(2), .heard([Word("open", 0, 0.2), Word("drafts", 0.3, 0.5)], at: 4)] {
            diary.write(event)
            diary.turnPage()
        }
        #expect(diary.recent.map(\.title) == ["open drafts"] && diary.recent[0].entries.count == 3)
    }

    /// The television is on, and nobody ever stops talking.
    @Test func aRequestWithoutAnEndDoesNotFillTheMemory() throws {
        var diary = try #require(Diary(file))
        defer { try? FileManager.default.removeItem(at: file) }
        want("and now the weather", 0, in: &diary, isOver: false)
        for n in 0..<12_000 {
            diary.write(.typed("and now the weather \(n)"))
            if n % 100 == 0 { diary.write(.ask(Ask(request: 0, said: "and now the weather \(n)")), for: 0) }
        }
        diary.turnPage()
        #expect(diary.recent.count == 1 && diary.recent[0].entries.count <= Diary.most)
        #expect(text.split(separator: "\n").count == 12_124)
    }

    // MARK: the file

    @Test func aFullLogGoesOnInANewFile() throws {
        defer { for file in [file, file.olderLog] { try? FileManager.default.removeItem(at: file) } }
        #expect(URL(filePath: "/Logs/log.txt").olderLog.path == "/Logs/log-1.txt")
        try Data("the one before".utf8).write(to: file.olderLog)
        try Data(repeating: 0x2E, count: 4_999_990).write(to: file)
        var diary = try #require(Diary(file))
        want("open drafts", 0, in: &diary)
        want("open sent", 1, in: &diary)
        let older = try String(contentsOf: file.olderLog, encoding: .utf8)
        // The line with the time still fitted in, and everything after that is in the new file, which begins with the time too.
        #expect(older.count > 5_000_000 && older.hasPrefix("....") && older.contains("opened"))
        #expect(text.split(separator: "\n").count == 7 && text.contains("opened") && text.contains("typed \"open drafts\"") && text.contains("typed \"open sent\""), "\(text)")
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    }

    /// Somebody throws it away while it is on, or saves it in an editor. That puts another file in its place.
    @Test func aLogThatIsGoneBeginsAnew() throws {
        defer { try? FileManager.default.removeItem(at: file) }
        var diary = try #require(Diary(file))
        want("open drafts", 0, in: &diary)
        try FileManager.default.removeItem(at: file)
        want("open sent", 1, in: &diary)
        #expect(text.contains("opened") && text.contains("open sent") && !text.contains("drafts"))
        try Data("edited\n".utf8).write(to: file, options: .atomic)
        want("open trash", 2, in: &diary)
        #expect(text.hasPrefix("edited\n") && text.contains("open trash"))
    }

    /// When there is no way to make a new file, it goes on in the old one.
    @Test func noLineIsLostWhenThereCanBeNoNewFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "diary-\(UUID().uuidString)"), file = folder.appending(path: "log.txt")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(repeating: 0x2E, count: 5_000_001).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        var diary = try #require(Diary(file))
        want("open drafts", 0, in: &diary)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("typed \"open drafts\""))
    }

    @Test func theMemoryGoesOnWhenTheFileIsSwitchedOnAndOff() throws {
        defer { try? FileManager.default.removeItem(at: file) }
        var diary = Diary()
        want("open drafts", 0, in: &diary)
        diary.write(to: file)
        want("open sent", 1, in: &diary)
        diary.write(to: nil)
        want("open trash", 2, in: &diary)
        #expect(text.contains("open sent") && !text.contains("drafts") && !text.contains("trash"))
        #expect(diary.recent.map(\.title) == ["open trash", "open sent", "open drafts"])
    }
}
