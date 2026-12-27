import Foundation
@testable import Fetch
@testable import Supply
import Testing

struct PlanTests {
    private func answer(_ status: Int, have: Int64 = 0, _ headers: [String: String] = [:]) -> Answer { Answer(status, have: have, of: 1000) { headers[$0] } }

    @Test func aServerGivesTheWholeFileOrTheRest() {
        #expect(answer(200) == .bytes(from: 0))
        #expect(answer(200, ["Content-Length": "1000"]) == .bytes(from: 0))
        #expect(answer(206, have: 400, ["Content-Range": "bytes 400-999/1000"]) == .bytes(from: 400))
        // It was asked for the rest and sends everything. Then it starts at the beginning.
        #expect(answer(200, have: 400, ["Content-Length": "1000"]) == .bytes(from: 0))
    }

    @Test func somethingElseIsNotOurFile() {
        // A page that says sorry, for example.
        #expect(answer(200, ["Content-Length": "512"]) == .wrong)
        #expect(answer(206, have: 400, ["Content-Range": "bytes 400-1999/2000"]) == .wrong)
        #expect(answer(206, have: 400, ["Content-Range": "bytes 0-999/1000"]) == .wrong)
        #expect(answer(206, have: 400) == .wrong)
        #expect(answer(416, have: 400) == .wrong)
    }

    @Test func aBusyServerIsAskedAgainAndAnOtherOneIsNot() {
        #expect(answer(429, ["Retry-After": "30"]) == .later(429, after: 30))
        #expect(answer(503) == .later(503, after: nil))
        #expect(answer(503, ["Retry-After": "Fri, 25 Dec 2026 12:00:00 GMT"]) == .later(503, after: nil))
        for status in [400, 401, 403, 404, 410] { #expect(answer(status) == .never(status)) }
    }

    private func route(_ count: Int) -> Route { Route(Manifest.File(model: .speech, path: "a/b", size: 1000, sha256: "", addresses: (0..<count).map { URL(string: "https://\($0).test/b")! })) }

    @Test func withoutInternetItWaitsLongerAndLongerButNeverGivesUp() {
        var route = route(1)
        #expect(route.next(after: .cut(gotSome: true)) == .ask(after: 1))
        let waits = (0..<50).map { _ in route.next(after: .cut(gotSome: false)) }
        #expect(waits.prefix(5) == [.offline(2), .offline(4), .offline(8), .offline(15), .offline(15)])
        #expect(waits.last == .offline(15))
        // Something came, so it starts over.
        #expect(route.next(after: .cut(gotSome: true)) == .ask(after: 1))
    }

    @Test func anAddressThatCannotBeReachedMakesRoomForTheNext() {
        var route = route(2)
        for _ in 0..<4 { _ = route.next(after: .cut(gotSome: false)) }
        #expect(route.addresses.map { $0.host() } == ["1.test", "0.test"])
    }

    @Test func aBusyServerGetsEightChances() {
        var route = route(2)
        #expect(route.next(after: .later(429, after: 30)) == .ask(after: 30))
        #expect(route.next(after: .later(429, after: 9999)) == .ask(after: 300))
        #expect((0..<6).map { _ in route.next(after: .later(503, after: nil)) } == [.ask(after: 8), .ask(after: 16), .ask(after: 32), .ask(after: 64), .ask(after: 128), .ask(after: 256)])
        #expect(route.next(after: .later(503, after: nil)) == .ask(after: 0))
        #expect(route.addresses.map { $0.host() } == ["1.test"])
        #expect((0..<9).map { _ in route.next(after: .later(503, after: 1)) }.last == .giveUp(.refused(503)))
    }

    @Test func aBusyServerThatSaysInASecondGetsMinutesToo() {
        var route = route(1)
        #expect((1...8).map { _ in route.next(after: .later(503, after: 1)) } == [2, 4, 8, 16, 32, 64, 128, 256].map { .ask(after: $0) })
    }

    @Test func aMissingFileIsLookedForAtTheNextAddress() {
        var route = route(2)
        #expect(route.next(after: .never(404)) == .ask(after: 0))
        #expect(route.addresses.map { $0.host() } == ["1.test"])
        #expect(route.next(after: .never(403)) == .giveUp(.refused(403)))
    }

    @Test func aDamagedFileIsFetchedOnceMore() {
        var alone = route(1), two = route(2)
        #expect(alone.next(after: .wrong) == .ask(after: 0))
        #expect(alone.next(after: .wrong) == .giveUp(.damaged("a/b")))
        #expect(two.next(after: .wrong) == .ask(after: 0))
        #expect(two.addresses.first?.host() == "1.test")
    }

    @Test func theTimeLeftIsCalm() throws {
        var pace = Pace(), shown: [Double] = [], left: Int64 = 3_000_000_000
        // Around 20 MB a second, but half of the time it is 10 and the other half 30.
        for tick in 0..<400 {
            let bytes: Int64 = tick % 8 < 4 ? 2_500_000 : 7_500_000
            left -= bytes
            pace.add(bytes, at: Double(tick) / 4)
            if let seconds = pace.secondsLeft(for: left) { shown.append(seconds + Double(tick) / 4) }
        }
        // It says nothing in the first five seconds, and after that the moment it will be done hardly moves.
        #expect((378...382).contains(shown.count))
        #expect(try #require(shown.max()) - #require(shown.min()) < 25)
    }

    @Test func theTimeBetweenTwoFilesDoesNotCount() throws {
        var pace = Pace(), now = 0.0
        for _ in 0..<20 {
            pace.pause()
            now += 3
            for _ in 0..<5 {
                pace.add(1_000_000, at: now)
                now += 0.25
            }
        }
        #expect(abs(try #require(pace.secondsLeft(for: 40_000_000)) - 10) < 0.1)
    }

    @Test func aSlowerNetworkShowsWithinAMinute() throws {
        var pace = Pace()
        for tick in 0..<360 { pace.add(tick < 120 ? 5_000_000 : 500_000, at: Double(tick) / 4) }
        // 100 MB at 2 MB a second.
        #expect((25...50).contains(try #require(pace.secondsLeft(for: 100_000_000))))
    }
}
