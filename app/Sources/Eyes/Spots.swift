import ApplicationServices
import Core
import Foundation

/// The element that says a text, and the app its window belongs to. Once somebody has looked for the text, also which of the letters in there it is.
struct Mark: Hashable, Sendable { var key: Key, app: pid_t, letters: Range<Int>? = nil, isFound = false }

extension Eyes {
    /// Where a spot is at this moment, as close around its words as the app can tell. Nil when it can't be seen any more: it was scrolled away, it says something
    /// else, its window has gone, or something lies on top of it. What comes back can be looked for again, and that is quicker.
    public func find(_ spot: Spot) async -> Spot? {
        await withCheckedContinuation { answer in DispatchQueue.global(qos: .userInitiated).async { answer.resume(returning: Self.find(spot)) } }
    }

    package static func find(_ spot: Spot) -> Spot? {
        var out = spot
        for i in spot.pieces.indices {
            guard let piece = find(spot.pieces[i]) else { return nil }
            out.pieces[i] = piece
        }
        // A ring around half a page points at nothing.
        guard let first = out.pieces.first, let last = out.pieces.last, out.box.height <= 300 else { return nil }
        if AX.replay != nil { return out }
        // Chrome answers at once with a guess from its boxes, and only looks after that. What it has found comes with the next question about the same place.
        func look() -> (Bool, Bool) { (isOnTop(first, atEnd: false), isOnTop(last, atEnd: true)) }
        if (spot.pieces[0].key as? Mark)?.isFound != true {
            _ = look()
            Thread.sleep(forTimeInterval: 0.03)
        }
        return look() == (true, true) ? out : nil
    }

    private static func find(_ piece: WindowText.Piece) -> WindowText.Piece? {
        guard var mark = piece.key as? Mark else { return nil }
        let element = mark.key.element
        // An app that doesn't answer hasn't moved anything either.
        guard let node = Node(element) else { return AX.isSilent(element) ? piece : nil }
        if !mark.isFound, ["AXStaticText", "AXTextArea", "AXTextField"].contains(node.role) {
            let text = node.value as? String ?? (node.value as? NSAttributedString)?.string ?? "", near = AX.letters(kAXVisibleCharacterRangeAttribute, of: element)?.lowerBound
            if let words = Passage.find(piece.words, in: text, near: near) { mark.letters = Range(NSRange(words, in: text)) } else if node.role == "AXStaticText" {
                guard [node.title, node.about].contains(where: { $0.map { Passage.find(piece.words, in: $0) != nil } ?? false }) else { return nil }
            }
        }
        mark.isFound = true
        // Some apps don't know where their letters are, and some count from another corner.
        let words = mark.letters.flatMap { AX.box(of: $0, in: element) }.flatMap { !$0.isEmpty && node.frame.insetBy(dx: -4, dy: -4).contains($0) ? $0 : nil }
        let box = words ?? node.frame, seen = box.intersection(CGRect(x: piece.view.x, y: piece.view.y, width: piece.view.width, height: piece.view.height))
        guard seen.width > 2, seen.height > 2, seen.height > box.height * 0.6 else { return nil }
        var out = piece
        (out.key, out.box) = (mark, Box(seen))
        return out
    }

    /// Goes by its first or its last letter. The middle of words that go on in a second line can belong to the bold word behind them.
    private static func isOnTop(_ piece: WindowText.Piece, atEnd: Bool) -> Bool {
        guard let mark = piece.key as? Mark, case let element = mark.key.element else { return false }
        if AX.isSilent(element) { return true }
        let letters = mark.letters ?? 0..<0, end = atEnd ? letters.upperBound - 1 : letters.lowerBound, all = CGRect(x: piece.box.x, y: piece.box.y, width: piece.box.width, height: piece.box.height)
        let letter = letters.isEmpty ? nil : AX.box(of: end..<end + 1, in: element).flatMap { !$0.isEmpty && all.insetBy(dx: -1, dy: -1).contains($0) ? $0 : nil }, x = (letter ?? all).midX, y = (letter ?? all).midY
        guard AX.owner(ofWindowAt: CGPoint(x: x, y: y)) == mark.app, let hit = AX.hit(AXUIElementCreateApplication(mark.app), x, y) else { return false }
        func isInside(_ child: AXUIElement, _ parent: AXUIElement, levels: Int) -> Bool {
            CFEqual(child, parent) || levels > 0 && AX.element(AX.one(child, kAXParentAttribute)).map { isInside($0, parent, levels: levels - 1) } ?? false
        }
        // Some apps only say what a text is in.
        return isInside(hit, element, levels: 12) || isInside(element, hit, levels: 3)
    }

    package static func find(_ spot: Spot, in replay: Replay) -> Spot? {
        AX.replay = replay
        defer { AX.replay = nil }
        return find(spot)
    }
}

extension Box {
    init(_ box: CGRect) { self.init(x: box.minX, y: box.minY, width: box.width, height: box.height) }
}
