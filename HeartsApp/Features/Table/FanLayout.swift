import CoreGraphics
import Foundation
import HeartsEngine

/// Where each card in your hand sits: a gentle arc, like cards held in a hand. Cards are big, overlap
/// so each shows a strip you can tap, and the last card may hang a little off the right edge.
struct FanLayout: Equatable {
    struct Slot: Equatable {
        /// Center of the card.
        var x: CGFloat
        var y: CGFloat
        /// Tilt in degrees (negative leans left), applied around the card's bottom edge.
        var angle: Double
    }

    let cardWidth: CGFloat
    var cardHeight: CGFloat { cardWidth * 1.42 }
    /// The horizontal gap between neighboring cards: the strip of each card you can see and tap.
    let step: CGFloat
    let slots: [Slot]
    /// Height the fan needs, including the dip at the edges.
    let height: CGFloat

    /// How far the last card may hang off the right edge (its corner, with the rank, stays visible).
    static let overhang: CGFloat = 30
    /// Space between the screen edge and the leftmost card's tilted top corner, where its rank is.
    static let leftMargin: CGFloat = 6
    /// Tilt between neighboring cards, and the most any card tilts.
    static let tiltPerCard = 1.4
    static let maxTilt = 8.0
    /// Radius of the arc the card centers follow: smaller dips the edges more.
    static let arcRadius: CGFloat = 900

    /// The card size for a container this wide (used by the hand and by cards flying in and out of it).
    static func cardWidth(forContainer width: CGFloat) -> CGFloat {
        min(98, max(64, width / 4.2))
    }

    init(count: Int, containerWidth: CGFloat) {
        let width = Self.cardWidth(forContainer: containerWidth)
        cardWidth = width
        let middle = CGFloat(count - 1) / 2
        let tilt = count > 1 ? min(Self.tiltPerCard, 2 * Self.maxTilt / Double(count - 1)) : 0
        // The leftmost card leans left, so its top corner sits further left than its frame: keep that
        // corner on screen. (A corner at (-w/2, -h) from the bottom-center pivot, turned by the tilt.)
        let firstTilt = (Double(0) - Double(middle)) * tilt * .pi / 180
        let reach = width / 2 * CGFloat(cos(firstTilt)) + width * 1.42 * CGFloat(abs(sin(firstTilt)))
        let firstCenter = Self.leftMargin + reach
        let span = containerWidth + Self.overhang - firstCenter - width / 2
        step = count > 1 ? min(width * 0.62, span / CGFloat(count - 1)) : 0
        // Center the fan; when it's full width it starts at the margin and hangs off the right.
        let fanWidth = step * CGFloat(max(count - 1, 0)) + width
        let left = firstCenter - width / 2 + fanWidth <= containerWidth ? max(firstCenter - width / 2, (containerWidth - fanWidth) / 2)
                                                                        : firstCenter - width / 2
        let center = left + fanWidth / 2
        var slots: [Slot] = []
        for i in 0..<count {
            let x = left + width / 2 + step * CGFloat(i)
            let dx = x - center
            let dip = dx * dx / (2 * Self.arcRadius)
            slots.append(Slot(x: x, y: dip, angle: (Double(i) - Double(middle)) * tilt))
        }
        self.slots = slots
        height = width * 1.42 + (slots.map(\.y).max() ?? 0)
    }

    /// Where card `index` is drawn: the center of the tilted card, measured from the top of the fan.
    ///
    /// A card tilts about its bottom edge, which also moves its center sideways and down a little. The
    /// hand places each card at this center and turns it about the center, which looks the same but
    /// keeps the card's frame on the card. So everything attached to the card (its outlines, the 2♣'s
    /// bounce, taps, VoiceOver and the flight to the trick) lines up with what you see.
    func center(of index: Int) -> CGPoint {
        let slot = slots[index]
        let a = slot.angle * .pi / 180
        let half = cardHeight / 2
        return CGPoint(x: slot.x + half * CGFloat(sin(a)), y: slot.y + half + half * (1 - CGFloat(cos(a))))
    }

    /// The tilt a card had in the hand just before it left it, given the cards still there (the hand is
    /// kept sorted, so the card goes back where it was). The trick card starts its flight at this tilt.
    static func tilt(ofCardLeaving card: Card, remaining: [Card], containerWidth: CGFloat) -> Double {
        let before = (remaining + [card]).sorted()
        guard let index = before.firstIndex(of: card) else { return 0 }
        return FanLayout(count: before.count, containerWidth: containerWidth).slots[index].angle
    }

    /// Where on card `index` its visible part is (for VoiceOver and taps): the strip left of the next
    /// card, near the top where the rank is. The last card shows whole.
    func visiblePoint(of index: Int) -> CGPoint {
        guard index < slots.count - 1 else { return CGPoint(x: 0.5, y: 0.4) }
        return CGPoint(x: min(0.5, (step / 2) / cardWidth), y: 0.25)
    }
}
