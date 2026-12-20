import Foundation
import Testing
@testable import Hearts

/// The hand: big cards in an arc, every card's corner (rank and suit) on screen, a strip to tap.
@Suite struct FanLayoutTests {
    /// iPhone SE, iPhone 17, iPhone 17 Pro Max widths.
    static let widths: [CGFloat] = [375, 402, 440]

    /// Where a card's top-left corner ends up after its tilt (rotation about its bottom center).
    private func topLeftCorner(_ slot: FanLayout.Slot, _ fan: FanLayout) -> CGFloat {
        let a = slot.angle * .pi / 180
        return slot.x - fan.cardWidth / 2 * CGFloat(cos(a)) + fan.cardHeight * CGFloat(sin(a))
    }

    @Test(arguments: widths)
    func aFullHandFitsWithBigCards(width: CGFloat) {
        let fan = FanLayout(count: 13, containerWidth: width)
        #expect(fan.cardWidth >= 88, "cards should be big (were 70)")
        #expect(fan.step >= 24, "each card shows a strip wide enough to tap")
        // The leftmost card's tilted corner (where its rank is) stays on screen.
        #expect(topLeftCorner(fan.slots[0], fan) >= FanLayout.leftMargin - 0.5)
        // The last card may hang off the right, but no more than allowed, and its rank corner shows.
        let last = fan.slots[12]
        #expect(last.x + fan.cardWidth / 2 <= width + FanLayout.overhang + 1)
        #expect(topLeftCorner(last, fan) < width - 20)
    }

    @Test func theArcIsSymmetricAndDipsAtTheEdges() {
        let fan = FanLayout(count: 13, containerWidth: 402)
        let angles = fan.slots.map(\.angle)
        #expect(angles.first! < 0 && angles.last! > 0 && abs(angles[6]) < 0.001)
        #expect(zip(angles, angles.reversed()).allSatisfy { abs($0 + $1) < 0.001 })
        #expect(angles.allSatisfy { abs($0) <= FanLayout.maxTilt + 0.001 })
        // Middle cards sit highest; edges dip.
        #expect(fan.slots[6].y < fan.slots[0].y && fan.slots[6].y < fan.slots[12].y)
        #expect(fan.slots.map(\.x) == fan.slots.map(\.x).sorted())
    }

    @Test func fewCardsStayTogetherInTheMiddle() {
        let fan = FanLayout(count: 3, containerWidth: 402)
        #expect(fan.step <= fan.cardWidth * 0.62 + 0.001, "a short hand doesn't spread across the screen")
        let middle = (fan.slots.first!.x + fan.slots.last!.x) / 2
        #expect(abs(middle - 201) < 1, "centered")
        let one = FanLayout(count: 1, containerWidth: 402)
        #expect(one.slots.count == 1 && one.slots[0].angle == 0)
        #expect(FanLayout(count: 0, containerWidth: 402).slots.isEmpty)
    }

    @Test func theTapPointIsOnTheVisibleStrip() {
        let fan = FanLayout(count: 13, containerWidth: 402)
        let point = fan.visiblePoint(of: 0)
        #expect(point.x * fan.cardWidth < fan.step, "inside the part the next card doesn't cover")
        #expect(fan.visiblePoint(of: 12) == CGPoint(x: 0.5, y: 0.4), "the last card shows whole")
    }
}
