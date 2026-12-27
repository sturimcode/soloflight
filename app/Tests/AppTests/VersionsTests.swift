import Foundation
import Supply
import Testing
@testable import App

/// With a clock that only moves when it is told to, and a website that says what it is told to.
@MainActor @Suite struct VersionsTests {
    final class Day {
        var now = Date(timeIntervalSince1970: 1_800_000_000), site: String? = "1.1", isOffline = false, asked = 0, kept = Versions.Memory()

        /// The app is opened, and knows what it has kept in its settings.
        @MainActor func open(own: String = "1.0") -> Versions {
            Versions(own: Version(own), kept, now: { self.now }, ask: { self.asked += 1; return self.isOffline ? .nobody : self.site.flatMap(Version.init).map { .version($0) } ?? .nothing }) { self.kept = try! JSONDecoder().decode(Versions.Memory.self, from: JSONEncoder().encode($0)) }
        }

        /// The app looks every hour.
        @MainActor func pass(_ hours: Int, _ versions: Versions) async {
            for _ in 0..<hours {
                now += 3600
                await versions.lookIfDue()
            }
        }
    }
    private let day = Day()

    @Test func withoutAYesNothingIsEverAsked() async {
        let versions = day.open()
        versions.setupIsOver()
        await day.pass(100, versions)
        versions.isWanted = false
        await day.pass(100, versions)
        #expect(day.asked == 0 && versions.newer == nil)
    }

    @Test func theQuestionComesOnceAndNotOnTheFirstDay() {
        #expect(!day.open().mayAsk)  // They are still setting it up.
        day.open().setupIsOver()
        day.now += 19.9 * 3600
        day.open().setupIsOver()  // That was yesterday, and it stays that way.
        #expect(!day.open().mayAsk)
        day.now += 0.2 * 3600
        #expect(day.open().mayAsk && day.open().mayAsk)
        for answer in [true, false] {
            let versions = day.open()
            versions.isWanted = answer
            day.now += 1e7
            #expect(!versions.mayAsk && !day.open().mayAsk && day.open().isWanted == answer)
        }
    }

    /// Many Macs only sleep at night, so it can take weeks until somebody opens the app again.
    @Test(arguments: [true, false]) func theQuestionComesWhileTheAppGoesOnRunning(answer: Bool) async {
        let versions = day.open()
        versions.setupIsOver()
        var questions: [Int] = []
        for hour in 1...100 {
            day.now += 3600
            await versions.lookIfDue {
                if hour < 30 { return nil }  // Until then they are always doing something else.
                questions.append(hour)
                return answer
            }
        }
        #expect(questions == [30] && versions.isWanted == answer && day.asked == (answer ? 3 : 0))
    }

    /// Whatever the website says, it is asked once a day. Without a connection nobody is asked, so that doesn't count.
    @Test func itLooksOnceADay() async {
        let versions = day.open()
        versions.isWanted = true
        await versions.lookIfDue()
        await day.pass(23, versions)
        #expect(day.asked == 1)
        await day.open().lookIfDue()  // Opening it again changes nothing.
        #expect(day.asked == 1)
        day.isOffline = true
        await day.pass(3, versions)
        #expect(day.asked == 4 && versions.newer?.description == "1.1")
        (day.isOffline, day.site) = (false, nil)
        await day.pass(24, versions)
        #expect(day.asked == 5 && versions.newer?.description == "1.1")
        day.site = "1.2"
        await day.pass(24, versions)
        #expect(day.asked == 6 && versions.newer?.description == "1.2")
    }

    @Test func aClockThatWasWrongDoesNotStopIt() async {
        let versions = day.open()
        versions.isWanted = true
        await versions.lookIfDue()
        day.now -= 1e8
        await versions.lookIfDue()
        #expect(day.asked == 2)
    }

    /// The dot is there until they have the new version, or no longer want to hear about it.
    @Test func whoeverWantsToKnowSeesItUntilTheyHaveIt() async {
        day.open().isWanted = true
        await day.open().lookIfDue()
        #expect(day.open().newer?.description == "1.1" && day.open(own: "1.1").newer == nil && day.open(own: "1.2").newer == nil && day.asked == 1)
        day.open().isWanted = false
        #expect(day.open().newer == nil)
    }

    @Test func askingByHandWorksWithoutAYes() async {
        let versions = day.open()
        #expect(await versions.look()?.description == "1.1" && day.asked == 1 && versions.newer == nil && !versions.isWanted)
    }

    @Test func theAnswerSaysWhatThereIsToDo() {
        func answer(_ newest: String?, own: String = "1.0") -> [String] {
            let words = Words.answer(newest.flatMap(Version.init), own: Version(own))
            return [words.title, words.text] + words.buttons
        }
        #expect(answer("1.0") == ["You have the newest version", "Soloflight 1.0", "OK"] && answer("1.0", own: "1.1") == ["You have the newest version", "Soloflight 1.1", "OK"])
        #expect(answer("1.10", own: "1.9") == ["Soloflight 1.10 is out", "You have 1.9.", "Get It", "Later"])
        #expect(answer(nil) == ["Can\u{2019}t look for new versions right now", "Check whether you\u{2019}re online, and try again.", "OK"])
    }
}
