/// Tier 1 (Bronze): a beginner. Plays Casual's simple rules of thumb, never goes for the moon
/// (it backs away from one it is drifting into), and now and then makes a real beginner mistake:
/// playing high when it could duck, hanging on to the Q♠, leading a big card, or a careless pass.
/// Every mistake is drawn with the seeded RNG, so a seed always replays the same game.
public struct BeginnerBot: Bot {
    /// 0...1 chance, per decision with a real choice, of a beginner mistake.
    public let mistakeRate: Double

    public init(mistakeRate: Double = 0.25) {
        self.mistakeRate = mistakeRate
    }

    /// What kind of decision was made, for tests and tuning.
    enum Decision: Equatable {
        case forced
        case normal
        /// Backing away from a moon it was drifting into.
        case avoidMoon
        case mistake(Mistake)
    }

    enum Mistake: Equatable {
        case playedHighInsteadOfDucking
        case keptQueenOfSpades
        case ledHigh
        case carelessPass
    }

    public func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
        explainPass(state: state, seat: seat, rng: &rng).cards
    }

    public func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
        explainPlay(state: state, seat: seat, rng: &rng).card
    }

    func explainPass(state: GameState, seat: Int, rng: inout SeededRNG) -> (cards: [Card], decision: Decision) {
        let good = CasualBot().choosePass(state: state, seat: seat, rng: &rng)
        guard rollMistake(&rng) else { return (good, .normal) }
        // Careless pass: hang on to one or two of the cards it should have passed and send random others.
        let swaps = Int.random(in: 1...2, using: &rng)
        let stillPassed = Array(good.prefix(GameState.passCount - swaps))
        let others = state.hands[seat].filter { !good.contains($0) }.shuffled(using: &rng)
        return (stillPassed + others.prefix(swaps), .mistake(.carelessPass))
    }

    func explainPlay(state: GameState, seat: Int, rng: inout SeededRNG) -> (card: Card, decision: Decision) {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return (options[0], .forced) }
        let trick = state.currentTrick!
        let tracker = CardTracker(state: state, seat: seat)

        let normal = CasualBot().choosePlay(state: state, seat: seat, rng: &rng)
        // Mistakes that win tricks only once someone else has a penalty card, so they can't start a moon run.
        if rollMistake(&rng),
           let (card, mistake) = mistake(options: options, normal: normal, trick: trick,
                                         mayWinTricks: Self.moonIsOff(tracker), rng: &rng) {
            return (card, .mistake(mistake))
        }
        if Self.driftingIntoMoon(tracker), let card = backAwayFromMoon(options: options, trick: trick, tracker: tracker) {
            return (card, .avoidMoon)
        }
        return (normal, .normal)
    }

    // MARK: - Moon avoidance

    /// Another seat has taken a penalty card, so this seat can no longer shoot the moon.
    static func moonIsOff(_ tracker: CardTracker) -> Bool {
        (0..<4).contains { $0 != tracker.seat && tracker.penaltyCardsTaken[$0] > 0 }
    }

    /// This seat has taken every penalty card so far (at least one), so a moon could be forming.
    static func driftingIntoMoon(_ tracker: CardTracker) -> Bool {
        let takers = (0..<4).filter { tracker.penaltyCardsTaken[$0] > 0 }
        return takers == [tracker.seat]
    }

    /// The simple way out: lose this trick if possible, and when leading hand someone else a heart.
    /// Nil means there's nothing better than the usual play.
    private func backAwayFromMoon(options: [Card], trick: Trick, tracker: CardTracker) -> Card? {
        guard let winner = TrickMath.winningCard(trick) else {
            // Leading: the card someone else is most likely to have to win, best of all a heart.
            func escape(_ card: Card) -> Double? {
                guard !tracker.opponentsWhoCouldFollow(card.suit).isEmpty else { return nil }
                let unseen = tracker.unseen(in: card.suit)
                let higher = unseen.filter { $0.rank > card.rank }.count
                guard higher > 0 else { return nil }
                let lower = unseen.count - higher
                return Double(higher) - Double(lower) * 1.5 + (card.suit == .hearts ? 2 : 0)
            }
            let scored = options.compactMap { card in escape(card).map { (card, $0) } }
            return scored.max { $0.1 < $1.1 }?.0
        }
        // Void: the usual discard (Q♠, then the highest heart) hands penalty cards to someone else.
        if options[0].suit != trick.leadSuit { return nil }
        // Following: duck under the winner if possible (otherwise the usual play).
        return TrickMath.bestDuck(options, under: winner)
    }

    // MARK: - Mistakes

    private func rollMistake(_ rng: inout SeededRNG) -> Bool {
        Double.random(in: 0..<1, using: &rng) < mistakeRate
    }

    /// A plausible beginner error for this spot, always one of `options`.
    /// `mayWinTricks` allows the mistakes that take a trick it could have lost.
    private func mistake(options: [Card], normal: Card, trick: Trick, mayWinTricks: Bool,
                         rng: inout SeededRNG) -> (Card, Mistake)? {
        guard let winner = TrickMath.winningCard(trick) else {
            guard mayWinTricks else { return nil }
            // Leading: a big card instead of a safe low one.
            let high = options.filter { $0 != normal && $0.rank >= .ten }
            return high.randomElement(using: &rng).map { ($0, .ledHigh) }
        }
        if options[0].suit != trick.leadSuit {
            // Void: could dump the Q♠ but throws something else.
            guard normal == .queenOfSpades else { return nil }
            let other = options.filter { $0 != .queenOfSpades }
            return other.randomElement(using: &rng).map { ($0, .keptQueenOfSpades) }
        }
        // Following: could duck but plays a high card over the winner.
        guard mayWinTricks, normal.rank < winner.rank,
              let high = options.filter({ $0.rank > winner.rank }).max(by: { $0.rank < $1.rank }) else { return nil }
        return (high, .playedHighInsteadOfDucking)
    }
}
