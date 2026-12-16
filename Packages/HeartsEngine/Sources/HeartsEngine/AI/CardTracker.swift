/// What one seat can legitimately know about the hand so far:
/// its own cards, every card played, who has shown a void, and where its passed cards went.
public struct CardTracker: Sendable {
    public let seat: Int
    public let hand: [Card]
    /// Cards not in this seat's hand and not yet played.
    public let unseen: Set<Card>
    /// voids[s] = suits seat `s` has shown it has none of.
    public let voids: [Set<Suit>]
    /// Cards this seat passed, still unplayed, and who holds them.
    public let knownHeld: [Card: Int]
    /// Points each seat has taken so far this hand.
    public let pointsTaken: [Int]
    /// Hearts + Q♠ each seat has taken so far this hand.
    public let penaltyCardsTaken: [Int]

    public init(state: GameState, seat: Int) {
        self.seat = seat
        hand = state.hands[seat]
        let played = Set(state.playedCards)
        unseen = Set(Card.fullDeck).subtracting(hand).subtracting(played)

        var voids = Array(repeating: Set<Suit>(), count: 4)
        let tricks = state.completedTricks + (state.currentTrick.map { [$0] } ?? [])
        var penalty = [0, 0, 0, 0]
        for trick in tricks {
            guard let lead = trick.leadSuit else { continue }
            for play in trick.plays where play.card.suit != lead {
                voids[play.seat].insert(lead)
            }
        }
        for trick in state.completedTricks {
            penalty[trick.winner!] += trick.cards.filter(\.isPenalty).count
        }
        self.voids = voids
        penaltyCardsTaken = penalty
        pointsTaken = state.handPoints

        var known: [Card: Int] = [:]
        if let passed = state.passes[seat], state.phase == .playing {
            let target = state.passDirection.target(from: seat)
            for card in passed where !played.contains(card) { known[card] = target }
        }
        knownHeld = known
    }

    public func unseen(in suit: Suit) -> [Card] { unseen.filter { $0.suit == suit }.sorted() }
    public func hand(in suit: Suit) -> [Card] { hand.filter { $0.suit == suit } }

    /// Opponents who might still hold cards of `suit`.
    public func opponentsWhoCouldFollow(_ suit: Suit) -> [Int] {
        (0..<4).filter { $0 != seat && !voids[$0].contains(suit) }
    }

    public var queenOfSpadesOut: Bool { unseen.contains(.queenOfSpades) }
}

/// Helpers shared by heuristic bots.
enum TrickMath {
    /// The card currently winning the trick (highest of the led suit).
    static func winningCard(_ trick: Trick) -> Card? {
        guard let lead = trick.leadSuit else { return nil }
        return trick.cards.filter { $0.suit == lead }.max { $0.rank < $1.rank }
    }

    /// Highest card that still loses to the current winner, if any.
    static func bestDuck(_ options: [Card], under winner: Card) -> Card? {
        options.filter { $0.suit == winner.suit && $0.rank < winner.rank }.max { $0.rank < $1.rank }
    }

    /// The card to throw away when void in the led suit: Q♠, then A♠/K♠ while the queen is out,
    /// then the highest heart, then the highest card overall.
    static func discard(_ options: [Card], tracker: CardTracker) -> Card {
        if options.contains(.queenOfSpades) { return .queenOfSpades }
        if tracker.queenOfSpadesOut,
           let bigSpade = options.filter({ $0.suit == .spades && $0.rank > .queen }).max(by: { $0.rank < $1.rank }) {
            return bigSpade
        }
        if let heart = options.filter({ $0.suit == .hearts }).max(by: { $0.rank < $1.rank }) { return heart }
        return options.max { $0.rank < $1.rank }!
    }
}
