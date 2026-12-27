import AppKit
import SwiftUI

/// Every size and timing of the look, in one place.
enum Look {
    static let palette = Palette.meadow

    /// The orb is 56 points wide. Its light needs room around it.
    static let orbRadius: CGFloat = 28, orbRoom: CGFloat = 98
    /// How far the orb sits into the pill below it.
    static let overlap: CGFloat = 25
    static let pillHeight: CGFloat = 36, fieldWidth: CGFloat = 400, cardWidth: CGFloat = 280, widest: CGFloat = 340
    /// The one-line pill keeps its place. The extra room is all below it.
    static let extra: CGFloat = 17, belowPill = 14 + extra, aboveOrb = extra
    // When they drag by the side of the orb, its center can be a radius beyond the edge.
    static let panel = CGSize(width: (fieldWidth + orbRadius) * 2, height: aboveOrb + orbRoom - overlap + pillHeight + belowPill)
    static let track: CGFloat = 56, gap: CGFloat = 9
    static func lift(bottom: CGFloat, in screen: CGRect) -> CGFloat { min(extra, max(0, screen.minY - bottom - 14)) }
    static let aboveBottom: CGFloat = 26
    /// The card with an answer at its tallest. It is as wide as the field, so that both line up. About 55 letters fit on a line, which is easy to read, and ten lines on
    /// the card. Whatever is longer is scrolled.
    static let answer = CGSize(width: 400, height: 247)
    static let answerFont: CGFloat = 14, answerLine: CGFloat = 20, answerSide: CGFloat = 18, answerHead: CGFloat = 33, answerFoot: CGFloat = 14
    /// How much of its head belongs to each button, from the right.
    static let answerClose: CGFloat = 32, answerCopy: CGFloat = 24
    /// How high the button below the text is, and how far down from the last line.
    static let answerButton: CGFloat = 28, answerGap: CGFloat = 10
    /// So many letters at the end are still coming in while it is written.
    static let answerSoft = 12.0

    /// Shape changes are quick, with a little give at the end.
    static let morph = Animation.spring(duration: 0.28, bounce: 0.2)
    static let words = Animation.smooth(duration: 0.2)
    /// When something has worked, the orb swells by a tenth, and a ring of light goes out as far as its room allows.
    static let swell = 0.1, swellTime = 0.36, ringSize: CGFloat = 1.75, ringTime = 0.6
    static let calm = Animation.linear(duration: 0.12)
    /// An answer comes in quickly. Its words flow in instead of popping up, and the card grows in one glide, without a bounce, because there are words
    /// on it that somebody is reading.
    static let write = Animation.linear(duration: 0.3), grow = Animation.smooth(duration: 0.4)

    /// Above open menus, because the app points at things inside them.
    static let pointerLevel = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
    static let barLevel = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
    static let everywhere: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

    @MainActor static var isCalm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Controls count from the top left of the main screen, windows from the bottom left.
    @MainActor static func flip(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - box.maxY, width: box.width, height: box.height)
    }
}

/// The colors of the orb, for our own windows.
public enum Tint {
    public static let warm = Color(cgColor: Look.palette.color(\.warm)), rich = Color(cgColor: Look.palette.color(\.rich)), deep = Color(cgColor: Look.palette.color(\.deep))
    /// Dark enough for white words on top.
    public static let button = Look.palette.button
}

extension Palette {
    /// The colors of the orb, just dark enough for white words.
    var button: [Color] {
        func light(_ c: SIMD4<Float>) -> Float {
            let l = [c.x, c.y, c.z].map { (x: Float) -> Float in x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        return [Float(0), 0.35].map { share in
            var c = rich + (deep - rich) * share
            while 1.05 / (light(c) + 0.05) < 4.5 { c *= 0.98 }  // The least contrast that is easy to read for most people.
            return Color(.sRGB, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
        }
    }

    func color(_ part: KeyPath<Palette, SIMD4<Float>>, _ alpha: CGFloat = 1) -> CGColor {
        let c = self[keyPath: part]
        return CGColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: alpha)
    }
}

extension NSWindow {
    /// Lets VoiceOver say it.
    func announce(_ text: String) {
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
