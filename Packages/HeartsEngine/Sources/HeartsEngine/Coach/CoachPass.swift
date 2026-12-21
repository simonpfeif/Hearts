/// The coach on your pass, after the hand. Deliberately narrow: passing is subjective, and live pass
/// hints already exist. It speaks up only for a clear-cut weak pass: low cards passed that didn't
/// short-suit you, while high cards you could have passed stayed in your hand.
public struct PassReview: Hashable, Sendable {
    public let headline: String
    public let points: [String]

    public init(headline: String, points: [String]) {
        self.headline = headline
        self.points = points
    }
}

extension Coach {
    /// A passed card this low (8 or under) did little for you…
    static let lowPassRank = Rank.eight
    /// …unless it left you with at most this many cards of its suit (short-suiting yourself).
    static let shortSuitLeft = 1
    /// The replay must show at least this many points saved before the note names a result.
    static let passOutcomeThreshold = 5

    /// Kept cards you'd have done better to pass, most dangerous first.
    static func dangerousKeeps(_ kept: [Card]) -> [Card] {
        let lowSpades = kept.filter { $0.suit == .spades && $0.rank < .queen }.count
        let holdsQueen = kept.contains(.queenOfSpades)
        func danger(_ card: Card) -> Int? {
            if card == .queenOfSpades { return lowSpades <= 2 ? 100 : nil }
            if card.suit == .spades, card.rank > .queen { return holdsQueen ? 60 : 90 }
            if card.suit == .hearts, card.rank >= .queen { return 70 + card.rank.rawValue }
            if card.rank >= .queen { return 50 + card.rank.rawValue }
            return nil
        }
        return kept.compactMap { card in danger(card).map { (card, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.rank > $1.0.rank }
            .map(\.0)
    }

    /// The pass note for `seat`, or nil when the pass was reasonable (or there was no pass).
    static func passReview(handStart: GameState, tricks: [Trick], seat: Int, actual: HandResult) -> PassReview? {
        guard handStart.passDirection != .hold, let passed = handStart.passes[seat] else { return nil }
        let received = handStart.received[seat]
        let before = handStart.hands[seat].filter { !received.contains($0) } + passed
        let kept = before.filter { !passed.contains($0) }

        // Low cards that didn't empty (or nearly empty) a suit. The 2♣ is fine to pass either way.
        let wasted = passed.filter { card in
            card != .twoOfClubs && card.rank <= lowPassRank
                && kept.filter { $0.suit == card.suit }.count > shortSuitLeft
        }.sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.suit < $1.suit }
        let better = dangerousKeeps(kept)
        guard wasted.count >= 2, better.count >= 2 else { return nil }

        let swap = min(wasted.count, better.count)
        let lows = Array(wasted.prefix(swap)), highs = Array(better.prefix(swap))
        var points = [
            "You passed the \(listed(lows)) but kept the \(listed(highs)). Passing high cards (or emptying a short suit) usually helps you more than passing low ones.",
        ]
        if let result = passOutcome(handStart: handStart, tricks: tricks, seat: seat, actual: actual, lows: lows, highs: highs) {
            points.append("Passing the \(listed(highs)) instead of the \(listed(lows)) would likely have \(result).")
        }
        return PassReview(headline: "Your pass", points: points)
    }

    /// Replays the hand as if you'd passed `highs` instead of `lows` (the receiver holds them instead),
    /// everyone playing their real cards where still legal. Says what it changed, when that's big.
    static func passOutcome(handStart: GameState, tricks: [Trick], seat: Int, actual: HandResult,
                            lows: [Card], highs: [Card]) -> String? {
        let receiver = handStart.passDirection.target(from: seat)
        var hands = handStart.hands
        hands[seat] = hands[seat].filter { !highs.contains($0) } + lows
        hands[receiver] = hands[receiver].filter { !lows.contains($0) } + highs
        var sim = handStart.replacingHands(hands.map { $0.sorted() })
        let plans = (0..<4).map { s in tricks.flatMap(\.plays).filter { $0.seat == s }.map(\.card) }
        replay(&sim, plans: plans, discards: discards(in: tricks))
        guard let alternative = sim.handHistory.last else { return nil }
        let saved = actual.scoreDeltas[seat] - alternative.scoreDeltas[seat]
        guard saved >= passOutcomeThreshold, relative(alternative, seat) < relative(actual, seat) else { return nil }
        let tookQueen = tricks.contains { $0.winner == seat && $0.cards.contains(.queenOfSpades) }
        let wouldTakeQueen = sim.completedTricks.contains { $0.winner == seat && $0.cards.contains(.queenOfSpades) }
        // Credit the Q♠ only when the swap involves spades; otherwise it's a side effect of the replay.
        if tookQueen && !wouldTakeQueen, highs.contains(where: { $0.suit == .spades }) { return "kept the Q♠ off you" }
        return "saved you about \(points(saved))"
    }
}
