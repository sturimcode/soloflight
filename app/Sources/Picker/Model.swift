import Accelerate
import Core
import CGgml
import CLlama
import Foundation
import Synchronization

/// A language model inside the app. It keeps several copies of what it has read, so a guess can start from "this screen"
/// without reading the screen again. Not safe to use from two threads at once.
package class Model {
    /// `broken` means that the graphics part gave up, mostly because the Mac ran out of memory. After that it turns everything down until `renew`.
    package enum Failure: Error { case noFile, noMemory, tooLong, broken }

    /// What works with the model: its memory for everything it has read, and the graphics part. Breaking down leaves the model itself alone.
    struct Engine {
        let context: OpaquePointer, memory: OpaquePointer, batch: OpaquePointer

        init?(_ model: OpaquePointer, _ sizes: llama_context_params) {
            guard let context = llama_init_from_model(model, sizes) else { return nil }
            guard let memory = llama_get_memory(context), let batch = llama_batch_ext_init(context) else {
                llama_free(context)
                return nil
            }
            (self.context, self.memory, self.batch) = (context, memory, batch)
        }

        func stop() {
            llama_batch_ext_free(batch)
            llama_free(context)
        }
    }

    /// Nil only in a test, where a pretend model takes the place of this one.
    let model: OpaquePointer!, vocab: OpaquePointer!
    private let sizes: llama_context_params
    /// Nil only when it couldn't be started again. Then the whole model has to go.
    private var engine: Engine?
    var context: OpaquePointer { engine!.context }
    var memory: OpaquePointer { engine!.memory }
    var batch: OpaquePointer { engine!.batch }
    static let batchSize = 1024
    /// How far each copy has read.
    var position: [Int32]
    /// How often the engine has reported an error. The graphics part fails some time after it was given its work, and nothing else says so before the next
    /// piece of work. Until then the scores are only leftovers.
    private static let errors = Atomic(0)
    private var known = 0

    private static let backends: Void = {
        llama_log_set({ level, text, _ in
            guard level.rawValue >= GGML_LOG_LEVEL_ERROR.rawValue, let text else { return }
            Model.errors.add(1, ordering: .sequentiallyConsistent)
            fputs(String(cString: text), stderr)
        }, nil)
        let inside = Bundle.main.privateFrameworksURL?.path ?? ""
        loadBackends(from: FileManager.default.fileExists(atPath: inside + "/libggml-metal.so") ? inside : "/opt/homebrew/opt/ggml/libexec")
    }()

    /// Any program can open the app with settings that name one more library to load, one for ggml and one for OpenMP. It would have every permission of the app.
    static func loadBackends(from folder: String) {
        unsetenv("GGML_BACKEND_PATH")
        setenv("OMP_TOOL", "disabled", 1)
        ggml_backend_load_all_from_path(folder)
    }

    /// Has a whole file read into memory at once. Otherwise every page of it waits until the model gets there.
    package static func fetch(_ file: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let source = open(file.path, O_RDONLY)
            guard source >= 0 else { return }
            defer { close(source) }
            let size = lseek(source, 0, SEEK_END), piece = 64 << 20
            for start in stride(from: 0, to: size, by: piece) {
                var wish = radvisory(ra_offset: start, ra_count: Int32(piece))
                _ = fcntl(source, F_RDADVISE, &wish)
            }
        }
    }

    /// The callback from the loader has no place of its own to keep a Swift closure.
    private final class Loader {
        let progress: @Sendable (Double) -> Void
        init(_ progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }
    }

    /// `room` says how many tokens have to fit all together. It gets a way to count them, because only the model knows how it cuts up a text.
    package init(file: URL, copies: Int, progress: @escaping @Sendable (Double) -> Void = { _ in }, room: (_ count: (String) -> Int) -> Int) throws {
        guard FileManager.default.isReadableFile(atPath: file.path) else { throw Failure.noFile }
        Self.backends
        var settings = llama_model_default_params()
        settings.n_gpu_layers = 99
        let loader = Loader(progress)
        settings.progress_callback_user_data = Unmanaged.passUnretained(loader).toOpaque()
        settings.progress_callback = { share, data in
            if let data { Unmanaged<Loader>.fromOpaque(data).takeUnretainedValue().progress(Double(share)) }
            return true
        }
        guard let model = withExtendedLifetime(loader, { llama_model_load_from_file(file.path, settings) }) else { throw Failure.noFile }
        let words = llama_model_get_vocab(model)!
        var sizes = llama_context_default_params()
        sizes.n_ctx = UInt32(room { Self.tokens($0, marks: true, words).count })
        sizes.n_batch = 2048
        sizes.n_ubatch = UInt32(Self.batchSize)
        sizes.n_seq_max = UInt32(copies)
        sizes.kv_unified = true
        sizes.no_perf = true
        guard let engine = Engine(model, sizes) else {
            llama_model_free(model)
            throw Failure.noMemory
        }
        (self.model, self.sizes, self.engine, vocab) = (model, sizes, engine, words)
        position = Array(repeating: 0, count: copies)
        known = Self.errors.load(ordering: .sequentiallyConsistent)
    }

    init(copies: Int) { (model, vocab, sizes, position) = (nil, nil, llama_context_default_params(), Array(repeating: 0, count: copies)) }

    // Leaving these for the end of the program crashes the graphics part.
    deinit {
        engine?.stop()
        llama_model_free(model)
    }

    // MARK: When it breaks down

    package var isBroken: Bool { Self.errors.load(ordering: .sequentiallyConsistent) != known }

    /// Starts everything but the model itself again. All copies are empty after that. The old one goes first, because there may not be room for two.
    package func renew() throws {
        engine?.stop()
        engine = Engine(model, sizes)
        for copy in position.indices { position[copy] = 0 }
        known = Self.errors.load(ordering: .sequentiallyConsistent)
        guard engine != nil else { throw Failure.noMemory }
    }

    /// Makes it look broken, only for trying out what happens then.
    package func pretendBroken() { known -= 1 }

    /// Has the batch worked through.
    func process() throws {
        let answer = llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)
        // This one only means that there was no room left. Everything is as it was before.
        guard answer != 1 else { throw Failure.tooLong }
        guard answer == 0, !isBroken else { throw Failure.broken }
    }

    /// What the model expects after a place. This waits for the graphics part.
    func scores(at place: Int32) throws -> UnsafeMutablePointer<Float> {
        guard let scores = llama_get_logits_ith(context, place), !isBroken else { throw Failure.broken }
        return scores
    }

    // MARK: Reading

    /// `marks` allows the chat format's own marks. Off for anything that comes from the screen or the person.
    package func tokens(_ text: String, marks: Bool = false) -> [llama_token] { Self.tokens(text, marks: marks, vocab) }

    private static func tokens(_ text: String, marks: Bool, _ vocab: OpaquePointer) -> [llama_token] {
        let length = Int32(text.utf8.count)
        var out = [llama_token](repeating: 0, count: Int(length) + 8)
        let count = llama_tokenize(vocab, text, length, &out, Int32(out.count), false, marks)
        return Array(out.prefix(Int(max(0, count))))
    }

    /// Makes copy `to` a copy of `from`. That costs next to nothing.
    package func branch(from: Int, to: Int) {
        llama_memory_seq_rm(memory, Int32(to), -1, -1)
        llama_memory_seq_cp(memory, Int32(from), Int32(to), -1, -1)
        position[to] = position[from]
    }

    package func forget(_ copy: Int) {
        llama_memory_seq_rm(memory, Int32(copy), -1, -1)
        position[copy] = 0
    }

    package func read(_ tokens: [llama_token], on copy: Int) throws {
        for start in stride(from: 0, to: tokens.count, by: Self.batchSize) {
            llama_batch_ext_clear(batch)
            for i in start..<min(tokens.count, start + Self.batchSize) {
                let slot = llama_batch_ext_add_token(batch, Int32(copy), tokens[i])
                guard slot >= 0 else { throw Failure.tooLong }
                llama_batch_ext_set_pos(batch, slot, &position[copy])
                position[copy] += 1
                llama_batch_ext_set_output_logits(batch, slot, i == tokens.count - 1)
            }
            try process()
        }
    }

    /// Reads a short text and says where the scores after each of its tokens are.
    func readAll(_ text: [llama_token], on copy: Int) throws -> [Int32] {
        llama_batch_ext_clear(batch)
        let places = try text.map { token in
            let slot = llama_batch_ext_add_token(batch, Int32(copy), token)
            guard slot >= 0 else { throw Failure.tooLong }
            llama_batch_ext_set_pos(batch, slot, &position[copy])
            position[copy] += 1
            llama_batch_ext_set_output_logits(batch, slot, true)
            return slot
        }
        try process()
        return places
    }

    /// The chance of each of these right after the token at this place, out of everything the model could say. -1 is the last one read.
    package func chances(at place: Int32 = -1, of tokens: [llama_token]) throws -> [Double] {
        let scores = try scores(at: place), all = UnsafeBufferPointer(start: scores, count: Int(llama_vocab_n_tokens(vocab)))
        let top = vDSP.maximum(all), sum = Double(vDSP.sum(vForce.exp(vDSP.add(-top, all))))
        return tokens.map { exp(Double(scores[Int($0)] - top)) / sum }
    }

    /// Keeps on disk what a copy has read, so that it only has to be read once. What came out of a breakdown must never get there: it would be put back
    /// every time from then on.
    package func save(_ copy: Int, as tokens: [llama_token], to file: URL) throws {
        try finish()
        // Under another name first, so that a file that was cut off never counts.
        let new = file.appendingPathExtension("new")
        defer { try? FileManager.default.removeItem(at: new) }  // On a full disk, half of it would fill what is left for good.
        let least = size(of: copy) + tokens.count * MemoryLayout<llama_token>.stride
        let bytes = store(copy, as: tokens, to: new)
        // The last write may fail when the file closes. Both the tokens and what the model read must have made it.
        guard bytes > 0, let size = try? new.resourceValues(forKeys: [.fileSizeKey]).fileSize, size >= max(least, bytes) else {
            // The engine reports file errors the same way as a breakdown. All its other work finished before this write.
            known = Self.errors.load(ordering: .sequentiallyConsistent)
            return
        }
        guard !isBroken else { throw Failure.broken }
        rename(new.path, file.path)
    }

    func store(_ copy: Int, as tokens: [llama_token], to file: URL) -> Int {
        llama_state_seq_save_file(context, file.path, Int32(copy), tokens, tokens.count)
    }

    /// Puts it back, if it was made from exactly this text. A file from another model doesn't fit and is turned down.
    package func restore(_ copy: Int, as tokens: [llama_token], from file: URL) -> Bool {
        guard FileManager.default.isReadableFile(atPath: file.path), (try? finish()) != nil else { return false }
        forget(copy)
        var saved = [llama_token](repeating: 0, count: tokens.count), count = 0
        let bytes = llama_state_seq_load_file(context, file.path, Int32(copy), &saved, saved.count, &count)
        if bytes == 0 { known = Self.errors.load(ordering: .sequentiallyConsistent) }
        guard bytes > 0, count == tokens.count, saved == tokens else {
            forget(copy)
            try? FileManager.default.removeItem(at: file)
            return false
        }
        position[copy] = Int32(tokens.count)
        return true
    }

    /// Waits until everything read so far has really been processed.
    package func finish() throws {
        llama_synchronize(context)
        guard !isBroken else { throw Failure.broken }
    }

    /// The likeliest next tokens as text, for looking into what the model is thinking of.
    package func likeliest(_ count: Int) throws -> [(String, Double)] {
        let scores = try scores(at: -1)
        let best = Array((0..<llama_vocab_n_tokens(vocab)).sorted { scores[Int($0)] > scores[Int($1)] }.prefix(count))
        return zip(best, try chances(of: best)).map { token, chance in
            var piece = [CChar](repeating: 0, count: 256)
            let length = llama_token_to_piece(vocab, token, &piece, 256, 0, true)
            return (String(decoding: piece.prefix(Int(max(0, length))).map(UInt8.init(bitPattern:)), as: UTF8.self), chance)
        }
    }

    /// What the model would say by itself after everything this copy has read, how sure it is of that, and whether that is all of its answer. That is over with
    /// `mark`. `hears` gets to know it as far as it has come, and says whether anybody wants to hear the rest. `unless` is the beginning of an answer that isn't
    /// wanted, with the chance of each token of it.
    package func write(on copy: Int, most: Int, until mark: String = "<|im_end|>", unless other: [(token: llama_token, chance: Double)] = [],
                       hears: (String) -> Bool = { _ in true }) throws -> (text: String, chance: Double, isWhole: Bool) {
        let end = tokens(mark, marks: true)[0]
        var text: [UInt8] = [], chance = 1.0, isWhole = false, along = 0
        for i in 0..<most {
            let scores = try scores(at: -1), all = 0..<llama_vocab_n_tokens(vocab)
            var next = all.max { scores[Int($0)] < scores[Int($1)] }!
            if along == i, i < other.count, next == other[i].token {
                // "It" can also be how a right answer begins. What counts is how likely that is.
                let left = other[i].chance * (1 - other[(i + 1)...].reduce(1) { $0 * $1.chance }), second = all.max { $0 == next || $1 != next && scores[Int($0)] < scores[Int($1)] }!
                if try chances(of: [second])[0] > left { next = second } else { along += 1 }
            }
            chance *= try chances(of: [next])[0]
            isWhole = next == end
            guard !isWhole else { break }
            var piece = [CChar](repeating: 0, count: 256)
            let length = llama_token_to_piece(vocab, next, &piece, 256, 0, false)
            text += piece.prefix(Int(max(0, length))).map(UInt8.init(bitPattern:))
            // Half of a letter that takes several pieces isn't one yet.
            if let words = String(validating: text, as: UTF8.self), !hears(words) { break }
            try read([next], on: copy)
        }
        return (String(decoding: text, as: UTF8.self), chance, isWhole)
    }

    /// How many bytes one copy takes, to know what it costs to keep it.
    package func size(of copy: Int) -> Int { llama_state_seq_get_size(context, Int32(copy)) }
}
