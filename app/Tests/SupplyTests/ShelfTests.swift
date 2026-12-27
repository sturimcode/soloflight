import Foundation
@testable import Supply
import Testing

struct ShelfTests {
    let room = Room(), data = Room.bytes(5000)

    @Test func aFileCountsOnceItHasBeenChecked() throws {
        let file = Room.file("a/b.bin", data), shelf = room.shelf
        #expect(shelf.look(for: file) == .missing && shelf.come(of: [file]) == 0)
        try room.put(data.dropLast(), "a/b.bin")
        #expect(shelf.look(for: file) == .missing)
        try room.put(data, "a/b.bin")
        #expect(shelf.look(for: file) == .unchecked && shelf.come(of: [file]) == 5000)
        try shelf.check(file)
        #expect(shelf.look(for: file) == .whole)
        // It is written on the file, so the next start knows it too.
        #expect(room.shelf.look(for: file) == .whole)
    }

    @Test func aDamagedFileIsRememberedToo() throws {
        let file = Room.file("b.bin", data)
        try room.put(Room.bytes(5000, seed: 8), "b.bin")
        try room.shelf.check(file)
        #expect(room.shelf.look(for: file) == .damaged && room.shelf.come(of: [file]) == 0)
        // Somebody copies the right one over it.
        try room.put(data, "b.bin")
        #expect(room.shelf.look(for: file) == .unchecked)
    }

    /// A copy takes the note along, but it is another file, and it may have been damaged on the way.
    @Test func aCopyIsCheckedAgain() throws {
        let file = Room.file("b.bin", data), other = Room()
        try room.put(data, "b.bin")
        try room.shelf.check(file)
        try FileManager.default.copyItem(at: room.home.appending(path: "b.bin"), to: other.home.appending(path: "b.bin"))
        #expect(Shelf.read("sha256", on: other.home.appending(path: "b.bin").path) != nil)
        #expect(other.shelf.look(for: file) == .unchecked)
    }

    @Test func aFileInAFolderThatCannotBeWrittenIsCheckedOnce() throws {
        let file = Room.file("b.bin", data), shelf = room.shelf
        try room.put(data, "b.bin")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: room.home.appending(path: "b.bin").path)
        try shelf.check(file)
        #expect(shelf.look(for: file) == .whole && room.shelf.look(for: file) == .unchecked)
    }

    @Test func theFirstHalfIsNotTakenForTheFile() throws {
        let file = Room.file("b.bin", data)
        try room.put(data.prefix(2000), "b.bin.part")
        #expect(room.shelf.look(for: file) == .missing && room.shelf.come(of: [file]) == 2000)
        // Then somebody copies the whole file into the folder, and nobody needs the half any more.
        try room.put(data, "b.bin")
        try room.shelf.check(file)
        #expect(room.shelf.look(for: file) == .whole && !room.has("b.bin.part"))
    }
}

struct ManifestTests {
    let manifest = Manifest.now

    @Test func everyFileComesFromOneExactRevision() {
        #expect(Set(manifest.files.map(\.path)).count == manifest.files.count)
        for file in manifest.files {
            #expect(file.size > 0 && file.sha256.count == 64 && file.sha256.allSatisfy(\.isHexDigit) && !file.addresses.isEmpty)
            for address in file.addresses {
                #expect(address.scheme == "https" && address.path().contains(/\/resolve\/[0-9a-f]{40}\//) && address.lastPathComponent == URL(filePath: file.path).lastPathComponent)
            }
        }
    }

    /// People can start talking while the big one is still on its way.
    @Test func theSpeechModelComesFirst() {
        #expect(manifest.files.map { $0.model == .speech ? 0 : 1 } == manifest.files.map { $0.model == .speech ? 0 : 1 }.sorted())
        #expect(manifest.files.count { $0.model == .speech } == 21 && manifest.files.count { $0.model == .picking } == 1)
        #expect(manifest.size == 483_105_645 + 2_740_937_888)
    }
}

@MainActor struct SupplyTests {
    let room = Room(), data = Room.bytes(5000)
    var files: [Manifest.File] { [Room.file("a.bin", data, .speech), Room.file("b.bin", data, .picking)] }

    private func wait(_ supply: Supply, until isRight: (Supply.State) -> Bool) async throws {
        for _ in 0..<1500 where !isRight(supply.state) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isRight(supply.state))
    }

    @Test func whatIsThereCounts() async throws {
        let empty = Supply(home: room.home, manifest: Manifest(files))
        #expect(empty.state == .missing && empty.left == 10_000 && !empty.has(.speech))
        // Somebody copies one of them into the folder while the app is running, and then the other.
        try room.put(data, "a.bin")
        try await wait(empty) { _ in empty.has(.speech) }
        try await wait(empty) { $0 == .missing }
        #expect(empty.left == 5000 && !empty.has(.picking))
        try room.put(data, "b.bin")
        try await wait(empty) { $0 == .complete }
        #expect(empty.left == 0 && empty.has(.picking))
        // From then on it is known right away.
        #expect(Supply(home: room.home, manifest: Manifest(files)).state == .complete)
    }

    @Test func aDamagedFileIsMissing() async throws {
        try room.put(data, "a.bin")
        try room.put(Room.bytes(5000, seed: 3), "b.bin")
        let supply = Supply(home: room.home, manifest: Manifest(files))
        #expect(supply.state == .checking(done: 0, of: 10_000) && !supply.has(.speech))
        try await wait(supply) { $0 == .missing }
        #expect(supply.has(.speech) && !supply.has(.picking) && supply.left == 5000)
    }

    /// Somebody has copied it there as another user, or the disk has a bad spot. Looking again doesn't help, but the download puts another one in its place.
    @Test func aFileThatCannotBeReadIsMissing() async throws {
        try room.put(data, "a.bin")
        try room.put(data, "b.bin")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: room.home.appending(path: "b.bin").path)
        let supply = Supply(home: room.home, manifest: Manifest(files))
        try await wait(supply) { $0 == .missing }
        #expect(supply.has(.speech) && !supply.has(.picking) && supply.left == 5000)
    }

    @Test func whatWasBegunIsPaused() throws {
        try room.put(data.prefix(1234), "a.bin.part")
        let supply = Supply(home: room.home, manifest: Manifest(files))
        #expect(supply.state == .paused(done: 1234, of: 10_000) && supply.left == 8766)
    }

    /// There is no second program next to the tests, so this is what somebody sees whose copy of the app is broken.
    @Test func withoutTheSecondProgramItSaysSo() async throws {
        let supply = Supply(home: room.home, manifest: Manifest(files))
        supply.fetch()
        #expect(supply.state == .fetching(done: 0, of: 10_000, secondsLeft: nil))
        for _ in 0..<1500 where supply.state == .fetching(done: 0, of: 10_000, secondsLeft: nil) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(supply.state == .failed(.refused(0), done: 0, of: 10_000))
        supply.fetch()
        supply.pause()
        #expect(supply.state == .paused(done: 0, of: 10_000))
    }
}
