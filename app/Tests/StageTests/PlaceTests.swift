import CoreGraphics
import SwiftUI
import Testing
@testable import Stage

/// Where the card lies that says something about a control. Everything counts from the bottom left.
@Suite struct PlaceTests {
    let room = CGRect(x: 0, y: 0, width: 1500, height: 900), card = CGSize(width: 280, height: 120)

    private func place(_ target: CGRect, avoiding taken: CGRect = .null) -> (box: CGRect, side: Edge?) { Bubble.place(card, beside: target, in: room, avoiding: taken) }

    @Test(arguments: [(CGRect(x: 700, y: 500, width: 80, height: 30), Edge.bottom), (CGRect(x: 700, y: 40, width: 80, height: 30), .top),
                      (CGRect(x: 0, y: 0, width: 200, height: 900), .trailing), (CGRect(x: 1300, y: 0, width: 200, height: 900), .leading)])
    func liesBesideTheControl(target: CGRect, side: Edge) {
        let found = place(target)
        #expect(found.side == side && room.contains(found.box) && !found.box.intersects(target))
    }

    @Test func staysOnScreenNextToACorner() {
        let found = place(CGRect(x: 4, y: 860, width: 30, height: 30))
        #expect(found.side == .bottom && found.box.minX == 0)
    }

    @Test func goesAboveWhenThePillIsBelow() {
        let target = CGRect(x: 700, y: 200, width: 80, height: 30)
        #expect(place(target, avoiding: CGRect(x: 600, y: 20, width: 300, height: 130)).side == .top)
    }

    @Test func liesOnTopOfSomethingAsLargeAsTheScreen() {
        let found = place(room)
        #expect(found.side == nil && room.contains(found.box))
    }
}
