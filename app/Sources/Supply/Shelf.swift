import CryptoKit
import Foundation
import Synchronization

/// The folder with the models. What is known about a file is kept on the file itself, so it doesn't matter how the last download ended or who put it there.
package final class Shelf: Sendable {
    /// `unchecked` has the right size, but nobody has compared it yet, so it was put there by hand.
    package enum Find: Sendable { case whole, unchecked, damaged, missing }

    package let home: URL
    /// What was written on the files, in case a folder doesn't let us write.
    private let notes = Mutex<[String: String]>([:])

    package init(_ home: URL) { self.home = home }

    package func place(of file: Manifest.File) -> URL { home.appending(path: file.path) }
    /// A file only gets its own name once all of it is there and right. Until then it goes by this one.
    package func part(of file: Manifest.File) -> URL { home.appending(path: file.path + ".part") }

    /// Doesn't read the file, so it takes no time.
    package func look(for file: Manifest.File) -> Find {
        let path = place(of: file).path
        guard let now = Self.stamp(path), now.size == file.size else { return .missing }
        let notes = [notes.withLock { $0[path] }, Self.read("sha256", on: path)]
        if notes.contains("\(file.sha256) \(now.text)") { return .whole }
        return notes.contains { $0?.hasSuffix(" \(now.text)") == true } ? .damaged : .unchecked
    }

    /// How many bytes of these files are there.
    package func come(of files: [Manifest.File]) -> Int64 {
        files.reduce(0) { sum, file in
            switch look(for: file) {
            case .whole, .unchecked: sum + file.size
            case .damaged, .missing: sum + min(Self.stamp(part(of: file).path)?.size ?? 0, file.size)
            }
        }
    }

    /// Compares a file somebody else has put there.
    package func check(_ file: Manifest.File, read: (Int64) -> Void = { _ in }) throws {
        // From before, so that a file that is still being copied gets checked again.
        let place = place(of: file), before = Self.stamp(place.path)
        var hash = SHA256()
        // Also when it can't be read. Its hash is wrong then, so it counts as damaged, and nobody looks at it again and again.
        defer {
            note(hash.text, before, on: place.path)
            if look(for: file) == .whole { try? FileManager.default.removeItem(at: part(of: file)) }
        }
        let handle = try FileHandle(forReadingFrom: place)
        defer { try? handle.close() }
        try Self.read(handle) {
            hash.update(data: $0)
            read(Int64($0.count))
        }
    }

    /// Gives a file its own name, in one step. Its hash has to be right.
    package func put(_ file: Manifest.File) throws {
        let part = part(of: file).path
        note(file.sha256, Self.stamp(part), on: part)
        guard rename(part, place(of: file).path) == 0 else { throw CocoaError(.fileWriteNoPermission) }
    }

    /// In small pieces, so it hardly takes any memory.
    package static func read(_ file: FileHandle, _ take: (Data) -> Void) throws {
        while try autoreleasepool(invoking: {
            guard let piece = try file.read(upToCount: 1 << 20), !piece.isEmpty else { return false }
            take(piece)
            return true
        }) {}
    }

    /// The hash, and what is different once somebody changes the file or puts another one in its place.
    private func note(_ hash: String, _ stamp: (size: Int64, text: String)?, on path: String) {
        guard let stamp else { return }
        notes.withLock { $0[path] = "\(hash) \(stamp.text)" }
        Self.write("\(hash) \(stamp.text)", as: "sha256", on: path)
    }

    private static func stamp(_ path: String) -> (size: Int64, text: String)? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return (info.st_size, "\(info.st_ino) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec)")
    }

    // MARK: Notes on a file

    package static func write(_ text: String, as name: String, on path: String) { setxattr(path, "soloflight.\(name)", text, text.utf8.count, 0, 0) }

    package static func read(_ name: String, on path: String) -> String? {
        var text = [UInt8](repeating: 0, count: 1000)
        let count = getxattr(path, "soloflight.\(name)", &text, text.count, 0, 0)
        return count > 0 ? String(decoding: text.prefix(count), as: UTF8.self) : nil
    }
}

package extension SHA256 {
    /// The way everybody writes it.
    var text: String { finalize().map { String(format: "%02x", $0) }.joined() }
}
