import Foundation
import Testing
@testable import Hearts
@testable import HeartsEngine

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

    /// A point on a card (x, y measured from its center, y down), once the card is turned by `angle`
    /// degrees about `pivot` (also from its center).
    private func turned(_ p: CGPoint, by angle: Double, about pivot: CGPoint) -> CGPoint {
        let a = angle * .pi / 180
        let dx = p.x - pivot.x, dy = p.y - pivot.y
        return CGPoint(x: pivot.x + dx * CGFloat(cos(a)) - dy * CGFloat(sin(a)),
                       y: pivot.y + dx * CGFloat(sin(a)) + dy * CGFloat(cos(a)))
    }

    /// The hand draws each card turned about its center at `center(of:)`. That must put every corner
    /// exactly where tilting about the bottom edge of the slot does, so the card (and its outlines,
    /// which are drawn on it before it turns) sits on the arc and its frame stays on what you see.
    @Test(arguments: widths)
    func cardsTurnedAboutTheirCenterSitWhereTheArcPutsThem(width: CGFloat) {
        for count in [1, 2, 5, 10, 13] {
            let fan = FanLayout(count: count, containerWidth: width)
            let w = fan.cardWidth, h = fan.cardHeight
            for index in 0..<count {
                let slot = fan.slots[index]
                let center = fan.center(of: index)
                let corners = [CGPoint(x: -w / 2, y: -h / 2), CGPoint(x: w / 2, y: -h / 2),
                               CGPoint(x: -w / 2, y: h / 2), CGPoint(x: w / 2, y: h / 2), .zero]
                for corner in corners {
                    // About the card's own center, placed at `center`.
                    let drawn = turned(corner, by: slot.angle, about: .zero)
                    let a = CGPoint(x: center.x + drawn.x, y: center.y + drawn.y)
                    // About the bottom edge, with the unturned card centered on the slot.
                    let pivoted = turned(corner, by: slot.angle, about: CGPoint(x: 0, y: h / 2))
                    let b = CGPoint(x: slot.x + pivoted.x, y: slot.y + h / 2 + pivoted.y)
                    #expect(abs(a.x - b.x) < 0.01 && abs(a.y - b.y) < 0.01, "card \(index) of \(count) at \(width)")
                }
            }
        }
    }

    @Test func anUntiltedCardIsCenteredOnItsSlot() {
        let fan = FanLayout(count: 13, containerWidth: 402)
        let middle = fan.center(of: 6)
        #expect(abs(middle.x - fan.slots[6].x) < 0.001)
        #expect(abs(middle.y - (fan.slots[6].y + fan.cardHeight / 2)) < 0.001)
        // Tilting about the bottom edge moves a left-leaning card's center left, and every edge card down.
        #expect(fan.center(of: 0).x < fan.slots[0].x)
        #expect(fan.center(of: 12).x > fan.slots[12].x)
        #expect(fan.center(of: 0).y > fan.slots[0].y + fan.cardHeight / 2)
    }

    /// A card played from the hand starts its flight at the tilt it had in the fan.
    @Test func aPlayedCardKeepsItsTiltFromTheHand() {
        let state = GameState(seed: 4)
        let hand = state.hands[0]
        let fan = FanLayout(count: hand.count, containerWidth: 402)
        for (index, card) in hand.enumerated() {
            let remaining = hand.filter { $0 != card }
            #expect(FanLayout.tilt(ofCardLeaving: card, remaining: remaining, containerWidth: 402) == fan.slots[index].angle)
        }
        #expect(FanLayout.tilt(ofCardLeaving: hand[0], remaining: [], containerWidth: 402) == 0, "a last card isn't tilted")
    }

    /// Cards you pass leave from their raised places in the hand, at their tilt (not from a fan in the middle).
    @MainActor @Test func passedCardsLeaveFromTheirPlacesInTheHand() {
        let hand = GameState(seed: 4).hands[0]
        let handFrame = CGRect(x: 0, y: 600, width: 402, height: 160)
        let fan = FanLayout(count: hand.count, containerWidth: 402)
        for index in [0, 6, 12] {
            let start = PassFlightView.start(of: hand[index], in: hand, handFrame: handFrame, origin: CGPoint(x: 0, y: 20))
            let center = fan.center(of: index)
            #expect(start?.point.x == center.x)
            #expect(start?.point.y == 600 - 20 + HandView.topRoom + center.y - 26, "raised like a selected card")
            #expect(start?.angle == fan.slots[index].angle)
        }
        #expect(PassFlightView.start(of: hand[0], in: hand, handFrame: .zero, origin: .zero) == nil, "not measured yet")
        #expect(PassFlightView.start(of: hand[0], in: [], handFrame: handFrame, origin: .zero) == nil)
    }
}
