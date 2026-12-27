import Foundation
import Synchronization
@testable import Fetch
@testable import Supply
import Testing

struct FetcherTests {
    let room = Room(), data = Room.bytes(10_000)

    /// What it told the app and how long it waited in between. No test really waits.
    final class Notes: Sendable {
        let states = Mutex<[Supply.State]>([]), waits = Mutex<[Double]>([])
        var last: Supply.State? { states.withLock { $0.last } }
        var slept: [Double] { waits.withLock { $0 } }
    }

    @discardableResult private func fetch(_ files: Manifest.File..., free: Int64 = .max, sleep: (@Sendable (Double) async throws -> Void)? = nil) async -> Notes {
        let notes = Notes()
        await Fetcher(Manifest(files), room.shelf, settings: Server.settings, sleep: { seconds in
            notes.waits.withLock { $0.append(seconds) }
            try Task.checkCancellation()
            try await sleep?(seconds)
        }, free: { _ in free }, tell: { state in notes.states.withLock { $0.append(state) } }).run()
        return notes
    }

    private func ranges(_ server: String) -> [String?] { Server.seen(server).map { $0.value(forHTTPHeaderField: "Range") } }

    @Test func everyFileEndsUpInItsPlace() async {
        let small = Room.bytes(10, seed: 1), server = Server.start { [data] request, _ in Server.answer(request, request.url!.path() == "/b.bin" ? small : data) }
        let files = [Room.file("deep/down/a.bin", data, at: server), Room.file("b.bin", small, .picking, at: server)]
        #expect(await fetch(files[0], files[1]).last == .complete)
        #expect(room.read("deep/down/a.bin") == data && room.read("b.bin") == small)
        #expect(files.map(room.shelf.look) == [.whole, .whole])
        #expect(!room.has("b.bin.part"))
        // The second time there is nothing to do.
        #expect(await fetch(files[0], files[1]).last == .complete)
        #expect(Server.seen(server).count == 2)
    }

    @Test func itGoesOnWhereItWasCut() async {
        let server = Server.start { [data] request, _ in Server.answer(request, data, cutAfter: 4000) }
        let notes = await fetch(Room.file("a.bin", data, at: server))
        #expect(notes.last == .complete && room.read("a.bin") == data)
        #expect(ranges(server) == [nil, "bytes=4000-", "bytes=8000-"])
        #expect(Server.seen(server).last?.value(forHTTPHeaderField: "If-Range") == "\"1\"")
        #expect(notes.slept == [1, 1])
    }

    /// Files share a session, and with it a connection. But that connection may be dead after a cut, and the session would go on using it.
    @Test func afterACutItAsksInANewSession() async {
        let server = Server.start { [data] request, count in Server.answer(request, data, cutAfter: count == 1 ? 4000 : nil) }, files = ["a", "b", "c"].map { Room.file($0, data, at: server) }
        #expect(await fetch(files[0], files[1], files[2]).last == .complete)
        #expect(ranges(server) == [nil, nil, "bytes=4000-", nil] && Server.tasks(server) == [1, 2, 1, 2])
    }

    @Test func aServerThatNeedsItsTimeGetsItAfterTwoTries() async {
        let server = Server.start { [data] request, count in count < 3 ? Server.Reply(isCut: true) : Server.answer(request, data) }
        #expect(await fetch(Room.file("a.bin", data, at: server)).last == .complete)
        #expect(Server.seen(server).map(\.timeoutInterval) == [10, 10, 30, 30])
    }

    @Test func aServerThatCannotContinueStartsOver() async {
        let server = Server.start { [data] _, count in Server.Reply(headers: ["Content-Length": "10000"], body: count == 0 ? data.prefix(4000) : data, isCut: count == 0) }
        #expect(await fetch(Room.file("a.bin", data, at: server)).last == .complete)
        #expect(room.read("a.bin") == data && ranges(server) == [nil, "bytes=4000-"])
    }

    /// The first half is from an older file. The tag tells, so nothing of it is kept.
    @Test func twoHalvesOfDifferentFilesAreNeverPutTogether() async {
        let old = Room.bytes(10_000, seed: 99)
        let server = Server.start { [data] request, count in count == 0 ? Server.answer(request, old, tag: "\"old\"", cutAfter: 4000) : Server.answer(request, data, tag: "\"new\"") }
        #expect(await fetch(Room.file("a.bin", data, at: server)).last == .complete)
        #expect(room.read("a.bin") == data)
        #expect(Server.seen(server).count == 2)
    }

    /// Some servers have another tag every time they are asked. That must not mean that a big file starts over with every cut.
    @Test func aTagThatKeepsChangingCostsOneStartAtMost() async {
        let server = Server.start { [data] request, count in Server.answer(request, data, tag: "\"\(count)\"", cutAfter: 3000) }
        #expect(await fetch(Room.file("a.bin", data, at: server)).last == .complete)
        #expect(room.read("a.bin") == data)
        #expect(ranges(server) == [nil, "bytes=3000-", "bytes=3000-", "bytes=6000-", "bytes=9000-"])
    }

    @Test func aWeakTagIsNotUsedToContinue() async {
        let server = Server.start { [data] request, _ in Server.answer(request, data, tag: "W/\"1\"", cutAfter: 6000) }
        #expect(await fetch(Room.file("a.bin", data, at: server)).last == .complete)
        #expect(ranges(server) == [nil, "bytes=6000-"] && Server.seen(server).last?.value(forHTTPHeaderField: "If-Range") == nil)
    }

    @Test func aDamagedFileIsFetchedOnceMoreAndThenReported() async {
        var bad = data
        bad[5000] ^= 1
        let once = Server.start { [data, bad] request, count in Server.answer(request, count == 0 ? bad : data) }, always = Server.start { [bad] request, _ in Server.answer(request, bad) }
        #expect(await fetch(Room.file("a.bin", data, at: once)).last == .complete)
        #expect(room.read("a.bin") == data && Server.seen(once).count == 2)
        #expect(await fetch(Room.file("x/b.bin", data, at: always)).last == .failed(.damaged("x/b.bin"), done: 0, of: 10_000))
        #expect(Server.seen(always).count == 2 && !room.has("x/b.bin"))
    }

    @Test func aPageInsteadOfTheFileIsNotTheFile() async {
        let short = Server.start { _, _ in Server.Reply(body: Data("<html>Please sign in</html>".utf8)) }, long = Server.start { [data] _, _ in Server.Reply(body: data + data) }
        #expect(await fetch(Room.file("a.bin", data, at: short)).last == .failed(.damaged("a.bin"), done: 0, of: 10_000))
        #expect(await fetch(Room.file("b.bin", data, at: long)).last == .failed(.damaged("b.bin"), done: 0, of: 10_000))
    }

    @Test func aRedirectTakesTheRangeAlong() async {
        let far = Server.start { [data] request, _ in Server.answer(request, data, cutAfter: 7000) }
        let near = Server.start { request, _ in Server.Reply(status: 302, redirect: URL(string: "https://\(far)\(request.url!.path())")!) }
        #expect(await fetch(Room.file("a.bin", data, at: near)).last == .complete)
        #expect(room.read("a.bin") == data && ranges(far) == [nil, "bytes=7000-"] && ranges(near) == [nil, "bytes=7000-"])
    }

    @Test func aMissingFileComesFromTheNextAddress() async {
        let gone = Server.start { _, _ in Server.Reply(status: 404) }, there = Server.start { [data] request, _ in Server.answer(request, data) }
        #expect(await fetch(Room.file("a.bin", data, at: gone, there)).last == .complete)
        #expect(await fetch(Room.file("b.bin", data, at: gone)).last == .failed(.refused(404), done: 0, of: 10_000))
        #expect(Server.seen(gone).count == 2)
    }

    @Test func aBusyServerIsGivenTime() async {
        let server = Server.start { [data] request, count in
            switch count {
            case 0: Server.Reply(status: 429, headers: ["Retry-After": "7"])
            case 1: Server.Reply(status: 503)
            default: Server.answer(request, data)
            }
        }, always = Server.start { _, _ in Server.Reply(status: 503) }
        let notes = await fetch(Room.file("a.bin", data, at: server))
        #expect(notes.last == .complete && notes.slept == [7, 4])
        #expect(await fetch(Room.file("b.bin", data, at: always)).last == .failed(.refused(503), done: 0, of: 10_000))
        #expect(Server.seen(always).count == 9)
    }

    @Test func withoutInternetItWaitsAndSaysSo() async {
        let server = Server.start { [data] request, count in
            switch count {
            case 0: Server.answer(request, data, cutAfter: 4000)
            case 1...4: Server.Reply(status: 206, headers: ["Content-Range": "bytes 4000-9999/10000"], isCut: true)
            default: Server.answer(request, data)
            }
        }
        let notes = await fetch(Room.file("a.bin", data, at: server))
        #expect(notes.last == .complete && room.read("a.bin") == data)
        #expect(notes.states.withLock { $0 }.contains(.waiting(done: 4000, of: 10_000)) && notes.slept == [1, 2, 4, 8, 15])
    }

    @Test func aFullDiskIsNoticedBefore() async {
        let server = Server.start { [data] request, _ in Server.answer(request, data) }, file = Room.file("a.bin", data, at: server)
        #expect(await fetch(file, free: 1_000_009_999).last == .failed(.noSpace(needed: 1_000_010_000, free: 1_000_009_999), done: 0, of: 10_000))
        #expect(Server.seen(server).isEmpty)
        #expect(await fetch(file, free: 1_000_010_000).last == .complete)
        // Nothing is missing, so it doesn't matter.
        #expect(await fetch(file, free: 0).last == .complete)
    }

    @Test func aFolderThatCannotBeWrittenIsReported() async throws {
        let server = Server.start { [data] request, _ in Server.answer(request, data) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: room.home.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: room.home.path) }
        #expect(await fetch(Room.file("a.bin", data, at: server)).last == .failed(.cannotWrite, done: 0, of: 10_000))
        #expect(await fetch(Room.file("x/b.bin", data, at: server)).last == .failed(.cannotWrite, done: 0, of: 10_000))
    }

    /// Pausing, quitting and pulling the plug are all the same: the next one goes on with what is on the disk.
    @Test func theNextOneGoesOnWhereTheLastWasStopped() async throws {
        let server = Server.start { [data] request, count in
            var reply = Server.answer(request, data)
            if count == 0 { (reply.body, reply.hangs) = (data.prefix(6500), true) }
            return reply
        }, file = Room.file("a.bin", data, at: server)
        let first = Task { await fetch(file) }
        for _ in 0..<1000 where room.shelf.come(of: [file]) < 6500 { try await Task.sleep(for: .milliseconds(5)) }
        // Somebody already goes on before the first one has let go of the folder.
        async let second = fetch(file)
        try await Task.sleep(for: .milliseconds(20))
        first.cancel()
        #expect(await first.value.states.withLock { $0 }.allSatisfy { if case .fetching = $0 { true } else { false } })
        #expect(await second.last == .complete)
        #expect(room.read("a.bin") == data && ranges(server) == [nil, "bytes=6500-"])
    }

    @Test(.timeLimit(.minutes(1))) func itStopsWhileItWaitsToo() async {
        let server = Server.start { _, _ in Server.Reply(status: 503, headers: ["Retry-After": "300"]) }
        let (waits, isWaiting) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            await fetch(Room.file("a.bin", data, at: server)) {
                isWaiting.yield()
                try await Task.sleep(for: .seconds($0))
            }
        }
        for await _ in waits { break }
        task.cancel()
        #expect(await task.value.last == .fetching(done: 0, of: 10_000, secondsLeft: nil))
        #expect(Server.seen(server).count == 1)
    }

    /// Somebody may pause in the very moment in which a request begins or ends.
    @Test(.timeLimit(.minutes(1))) func itStopsAtAnyMoment() async {
        let server = Server.start { [data] _, _ in Server.Reply(body: data.prefix(100), hangs: true) }, file = Room.file("a.bin", data, at: server)
        for moment in 0..<200 {
            let task = Task { await fetch(file) }
            try? await Task.sleep(for: .microseconds(moment * 20))
            task.cancel()
            _ = await task.value
        }
    }

    @Test(.timeLimit(.minutes(1))) func nothingGetsLostBetweenManySmallFiles() async {
        let server = Server.start { [data] request, _ in Server.answer(request, data.prefix(10)) }
        let files = (0..<200).map { Room.file("\($0).bin", data.prefix(10), at: server) }, notes = Notes()
        await Fetcher(Manifest(files), room.shelf, settings: Server.settings, free: { _ in .max }, tell: { state in notes.states.withLock { $0.append(state) } }).run()
        #expect(notes.last == .complete)
    }

    @Test func twoAtOnceDoNotGetInEachOthersWay() async {
        let server = Server.start { [data] request, _ in Server.answer(request, data, cutAfter: 3000) }, file = Room.file("a.bin", data, at: server)
        async let one = fetch(file) { _ in try? await Task.sleep(for: .milliseconds(20)) }
        async let two = fetch(file) { _ in try? await Task.sleep(for: .milliseconds(20)) }
        #expect(await [one.last, two.last] == [.complete, .complete])
        #expect(room.read("a.bin") == data && ranges(server) == [nil, "bytes=3000-", "bytes=6000-", "bytes=9000-"])
    }

    @Test func aFileThatWasPutThereByHandIsKept() async throws {
        let server = Server.start { [data] request, _ in Server.answer(request, data) }
        var bad = data
        bad[1] ^= 1
        try room.put(data, "a.bin")
        try room.put(bad, "b.bin")
        #expect(await fetch(Room.file("a.bin", data, at: server), Room.file("b.bin", data, at: server)).last == .complete)
        #expect(Server.seen(server).map { $0.url!.path() } == ["/b.bin"] && room.read("b.bin") == data)
    }

    /// Where the address is blocked it waits forever. Then people get the files some other way.
    @Test func aFileThatIsCopiedWhileItWaitsIsEnough() async {
        let server = Server.start { _, _ in Server.Reply(isCut: true) }
        let notes = await fetch(Room.file("a.bin", data, at: server), Room.file("b.bin", data, at: server)) { if $0 == 4 { try room.put(data, "a.bin"); try room.put(data, "b.bin") } }
        #expect(notes.last == .complete && Server.seen(server).count == 3)
    }

    @Test func aPartThatIsTooLongIsThrownAway() async throws {
        let server = Server.start { [data] request, _ in Server.answer(request, data) }
        try room.put(data + data, "a.bin.part")
        try room.put(data, "b.bin.part")
        #expect(await fetch(Room.file("a.bin", data, at: server), Room.file("b.bin", data, at: server)).last == .complete)
        // Of the other one everything was there. Only its name was missing.
        #expect(room.read("a.bin") == data && room.read("b.bin") == data && Server.seen(server).map { $0.url!.path() } == ["/a.bin"])
    }
}
