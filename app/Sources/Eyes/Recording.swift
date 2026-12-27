import ApplicationServices
import Core
import Foundation
import Synchronization

/// One app as it was at one moment: everything its elements said about themselves. The eyes can read it again later, without the app,
/// so a window that was read wrong once can be a test from then on.
package struct Recording: Codable, Sendable {
    package enum Value: Sendable, Equatable {
        case text(String), number(Double), flag(Bool), element(Int), list([Value]), point(Double, Double), size(Double, Double), range(Int, Int)
    }

    package struct Element: Codable, Sendable {
        package var values: [String: Value]
        package var actions: [String]
    }

    package var app, bundle: String
    /// The first one is the app itself. The rest follow in reading order.
    package var elements: [Element]

    /// Under this name a text field keeps a list of what can be set on it.
    static let settable = "settable"
}

extension Recording.Value: Codable {
    private enum Mark: String, CodingKey { case e, p, s, r }

    package init(from decoder: any Decoder) throws {
        if let marks = try? decoder.container(keyedBy: Mark.self), let mark = marks.allKeys.first {
            if mark == .e { self = .element(try marks.decode(Int.self, forKey: .e)); return }
            let two = try marks.decode([Double].self, forKey: mark)
            guard two.count == 2 else { throw DecodingError.dataCorruptedError(forKey: mark, in: marks, debugDescription: "not two numbers") }
            self = mark == .p ? .point(two[0], two[1]) : mark == .s ? .size(two[0], two[1]) : .range(Int(exactly: two[0]) ?? NSNotFound, Int(exactly: two[1]) ?? 0)  // "Nowhere" gets too big to be kept as it is.
            return
        }
        let one = try decoder.singleValueContainer()
        if let flag = try? one.decode(Bool.self) { self = .flag(flag) } else if let number = try? one.decode(Double.self) { self = .number(number) }
        else if let text = try? one.decode(String.self) { self = .text(text) } else { self = .list(try one.decode([Self].self)) }
    }

    package func encode(to encoder: any Encoder) throws {
        func mark<T: Encodable>(_ key: Mark, _ value: T) throws { var marks = encoder.container(keyedBy: Mark.self); try marks.encode(value, forKey: key) }
        var one: any SingleValueEncodingContainer { encoder.singleValueContainer() }
        switch self {
        case .element(let number): try mark(.e, number)
        case .point(let x, let y): try mark(.p, [x, y])
        case .size(let width, let height): try mark(.s, [width, height])
        case .range(let start, let length): try mark(.r, [Double(start), Double(length)])
        case .text(let text): var box = one; try box.encode(text)
        case .number(let number): var box = one; try box.encode(number.isNaN ? 0 : max(-1e300, min(1e300, number)))  // Some sliders have no end.
        case .flag(let flag): var box = one; try box.encode(flag)
        case .list(let list): var box = one; try box.encode(list)
        }
    }
}

/// Answers for an app that isn't there, from a recording of it. Its elements are ordinary ones with process numbers that no real app can have.
package final class Replay: Sendable {
    private static let first: pid_t = 1_000_000
    package let recording: Recording
    /// How many more questions it answers before it freezes. Below zero, that many have gone unanswered.
    let left = Mutex(Int.max)
    /// The first element of a page with a process of its own. Then only that one freezes.
    let page = Mutex(0)
    /// How many seconds each question costs that isn't answered.
    let wait = Mutex(0.0)

    package init(_ recording: Recording) { self.recording = recording }

    /// Every element has another process number here, so that one doesn't tell.
    func process(of element: AXUIElement) -> pid_t { number(of: element) ?? 0 >= page.withLock { $0 } ? 1 : 0 }
    func answers(_ element: AXUIElement) -> Bool { process(of: element) == 0 || left.withLock { $0 -= 1; return $0 >= 0 } }

    package func element(_ number: Int) -> AXUIElement { AXUIElementCreateApplication(Self.first + pid_t(number)) }

    package func number(of element: AXUIElement) -> Int? {
        let number = Int(AX.pid(element) - Self.first)
        return recording.elements.indices.contains(number) ? number : nil
    }

    func value(of element: AXUIElement, _ name: String) -> Any? {
        guard let values = number(of: element).map({ recording.elements[$0].values }) else { return nil }
        // Every row is one of the children too, so a recording leaves these two out.
        if [kAXRowsAttribute, kAXVisibleRowsAttribute].contains(name), case .list(let children)? = values[kAXChildrenAttribute] {
            return children.filter { if case .element(let i) = $0 { recording.elements[i].values[kAXRoleAttribute] == .text(kAXRowRole) } else { false } }.compactMap(real)
        }
        return values[name].flatMap(real)
    }

    private func real(_ value: Recording.Value) -> Any? {
        switch value {
        case .text(let text): return text
        case .number(let number): return NSNumber(value: number)
        case .flag(let flag): return flag
        case .element(let number): return element(number)
        case .list(let list): return list.compactMap(real)
        case .point(let x, let y): var point = CGPoint(x: x, y: y); return AXValueCreate(.cgPoint, &point)
        case .size(let width, let height): var size = CGSize(width: width, height: height); return AXValueCreate(.cgSize, &size)
        case .range(let start, let length): var range = CFRange(location: start, length: length); return AXValueCreate(.cfRange, &range)
        }
    }
}
