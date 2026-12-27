import CLlama
import Foundation

/// Finding the likeliest of many given answers.
extension Model {
    /// `rest` is the chance of everything that wasn't read to its end. Together with the answers that is all that can be said here, and the best answer's share
    /// of it is how sure the model is.
    package struct Found { package var chances: [Int: Double] = [:], rounds = 0, rest = 0.0 }

    /// A place in the tree of all answers. `guess` is the answer that is tried first from here, `answer` the one that is over here, and `own` the entry of the
    /// menu whose name ends here that is called the same.
    private final class Point {
        var next: [llama_token: Point] = [:], answer: Int?, own: Int?
        let guess: Int
        init(guess: Int) { self.guess = guess }
    }

    /// Finds the likeliest of these answers by guessing one, reading all of it in one go, and looking at what else was likely along the way.
    /// The next guess starts from the likeliest of those. It ends when nothing it hasn't read could be likelier than the best answer, and when
    /// that is no better than `enough`, only after the runners-up are known too. Answers that come first in `likely` are guessed first. Those in `begun` are
    /// only how something begins, so whatever could come after that counts for them, unless it is another answer. `menus` are the names of menus that have an
    /// entry called the same, and which one that is. `known` is how many tokens of the text the first of the copies has read already. After that it has read
    /// all of them, for a question that goes on from there. Nil when `isOver` says that nobody is waiting for it any more.
    package func find(after text: [llama_token], known: Int = 0, among answers: [[llama_token]], from base: Int, on copies: (Int, Int), likely: [Int] = [], begun: Set<Int> = [], menus: [(name: [llama_token], entry: Int)] = [], enough: Double, close: Double = 0.2, most: Int = 12, unless isOver: () -> Bool = { false }) throws -> Found? {
        struct Open { var point: Point, depth: Int, chance: Double }
        let end = tokens("<|im_end|>", marks: true)[0], paths = answers.indices.map { answers[$0] + (begun.contains($0) ? [] : [end]) }, root = Point(guess: likely.first ?? 0)
        var isPlaced = [Bool](repeating: false, count: answers.count)
        for i in likely + Array(answers.indices) where !isPlaced[i] {
            isPlaced[i] = true
            var here = root
            for token in paths[i] {
                let next = here.next[token] ?? Point(guess: i)
                here.next[token] = next
                here = next
            }
            if here.answer == nil { here.answer = i }
        }
        for (name, entry) in menus { name.reduce(root as Point?) { $0?.next[$1] }?.own = entry }

        var found = Found(), open: [Open] = []
        // A menu is no answer. But the model may stop at the name of one, "Edit > Find", and means what is called like that in there: "Edit > Find > Find…".
        // Or it goes on like the list of commands does: "Edit > Find: Find…". Without this, both would count as something that doesn't exist.
        let into = tokens(" >")[0], colon = tokens(":")[0]
        /// Notes what could come next at a point, and returns the chance of the token the guess goes on with.
        func look(at point: Point, _ depth: Int, _ chance: Double, _ place: Int32, goingOnWith guessed: llama_token? = nil) throws -> Double {
            let isMenu = point.next[into] != nil && point.answer == nil && point.next[end] == nil && point.next[colon] == nil, tokens = Array(point.next.keys)
            var all = try chances(at: place, of: tokens + (isMenu ? [colon, end] : [])), on = 0.0
            if isMenu, case let stops = all.removeLast(), case let goesOn = all.removeLast() {
                if let own = point.own { found.chances[own, default: 0] += chance * stops }
                all[tokens.firstIndex(of: into)!] += goesOn + (point.own == nil ? stops : 0)
            }
            for (token, p) in zip(tokens, all) {
                let next = point.next[token]!
                if next.next.isEmpty { found.chances[next.answer!, default: 0] += chance * p } else if token == guessed { on = chance * p } else { open.append(Open(point: next, depth: depth + 1, chance: chance * p)) }
            }
            if let answer = point.answer { found.chances[answer, default: 0] += chance * max(0, 1 - all.reduce(0, +)) }
            return on
        }
        defer { forget(copies.1) }
        if known == 0 { branch(from: base, to: copies.0) }
        try read(Array(text[known...]), on: copies.0)
        _ = try look(at: root, 0, 1, -1)
        while found.rounds < most {
            if isOver() { return nil }
            let best = found.chances.values.max() ?? 0
            guard let i = open.indices.max(by: { open[$0].chance < open[$1].chance }), open[i].chance > (best >= enough ? best : best * close), open[i].chance > 1e-6 else { break }
            let item = open.remove(at: i), path = paths[item.point.guess]
            var here = item.point, chance = item.chance, depth = item.depth, last = here
            for token in path[depth...] { last = last.next[token]! }
            found.rounds += 1
            branch(from: copies.0, to: copies.1)
            // What an answer ends with needs no reading, unless another one goes on from there.
            let places = try readAll(last.next.isEmpty ? path.dropLast() : path, on: copies.1)
            while !here.next.isEmpty {
                let token = depth < path.count ? path[depth] : nil
                chance = try look(at: here, depth, chance, places[depth - 1], goingOnWith: token)
                guard let next = token.flatMap({ here.next[$0] }) else { break }
                (here, depth) = (next, depth + 1)
            }
        }
        found.rest = open.reduce(0) { $0 + $1.chance }
        return found
    }
}
