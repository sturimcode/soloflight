import Core
import Foundation
import Picker
import Testing
@testable import Session

@Suite struct TimingTests {
    /// Keep the tests out of the settings of the app.
    private final class Settings: UserDefaults {
        var kept: [String: Any] = [:]
        override func object(forKey key: String) -> Any? { kept[key] }
        override func set(_ value: Any?, forKey key: String) { kept[key] = value }
    }

    @Test func onlyALoadThatWorkedCountsForThisBuild() {
        let kept = Settings(), start = ContinuousClock.now
        var first = Timing(settings: kept, build: "25A1")
        #expect(!first.afterUpdate && first.speechTime == 40)
        first.speechBegan(at: start)
        first.speechReady(at: start + .seconds(32))
        var usual = Timing(settings: kept, build: "25A1")
        #expect(!usual.afterUpdate && usual.speechTime == 2)
        usual.speechBegan(at: start)
        usual.speechBegan(at: start + .seconds(1))
        usual.speechReady(at: start + .seconds(3))
        #expect(Timing(settings: kept, build: "25A1").speechTime == 3)
        var next = Timing(settings: kept, build: "25B2")
        #expect(next.afterUpdate && next.speechTime == 32)
        next.speechBegan(at: start)
        #expect(Timing(settings: kept, build: "25B2").afterUpdate)
        next.speechReady(at: start + .seconds(23))
        let again = Timing(settings: kept, build: "25B2")
        #expect(!again.afterUpdate && again.speechTime == 3)
        #expect(Timing(settings: kept, build: "25C3").speechTime == 23)
        #expect(!Timing(settings: kept, build: nil).afterUpdate)
        #expect(Timing.build?.isEmpty == false)
    }

    @Test func remembersOnlyASensibleNumberOfTokensPerSecond() throws {
        let kept = Settings(), start = ContinuousClock.now
        var time = Timing(settings: kept)
        let usual = time.speed
        time.progress(.reading(.window("Mail"), left: 320), at: start)
        time.progress(.reading(.window("Mail"), left: 160, tokens: 160, seconds: 0.4), at: start + .milliseconds(400))
        time.progress(.reading(.window("Mail"), left: 0, tokens: 160, seconds: 0.4), at: start + .milliseconds(800))
        #expect(kept.kept.count == 1 && abs(Timing(settings: kept).speed - 400) < 1)
        let key = try #require(kept.kept.keys.first)
        for bad: Any in ["400", "broken", -1.0, 0.0001, 1e10, Double.infinity, Double.nan] {
            kept.set(bad, forKey: key)
            #expect(Timing(settings: kept).speed == usual)
        }
    }

    @Test func timeLeftIncludesTheDecisionAndParallelWorkOnlyOnce() {
        var time = Timing()
        let start = ContinuousClock.now
        time.progress(.deciding(true), at: start)
        time.progress(.deciding(false), at: start + .seconds(2))
        let next = start + .seconds(4)
        time.progress(.load(0), at: next)
        time.progress(.load(0.5), at: next + .seconds(3))
        #expect(abs(time.seconds(at: next + .seconds(3)) - 5) < 0.1)
        let read = next + .seconds(6)
        time.progress(.load(1), at: read)
        #expect(time.seconds(at: read, fresh: true) > 3)
        time.progress(.reading(.instructions, left: 1760), at: read)
        time.progress(.reading(.instructions, left: 1600, tokens: 160, seconds: 1), at: read + .seconds(1))
        #expect(abs(time.seconds(at: read + .seconds(1)) - 12) < 0.1)
        time.progress(.reading(.apps, left: 320), at: read + .seconds(9))
        #expect(abs(time.seconds(at: read + .seconds(9)) - 4) < 0.1)
        time.progress(.reading(.window("Safari"), left: 480), at: read + .seconds(11))
        time.progress(.windows(true), at: read + .seconds(11))
        #expect(abs(time.seconds(at: read + .seconds(11)) - 5) < 0.1)
        time.progress(.reading(.window("Safari"), left: 0), at: read + .milliseconds(11500))
        #expect(abs(time.seconds(at: read + .milliseconds(11500)) - 2.5) < 0.1)
        time.progress(.windows(false), at: read + .seconds(12))
        time.progress(.reading(.answer, left: 960), at: read + .seconds(12))
        #expect(abs(time.seconds(at: read + .seconds(12)) - 8) < 0.1)
    }
}
