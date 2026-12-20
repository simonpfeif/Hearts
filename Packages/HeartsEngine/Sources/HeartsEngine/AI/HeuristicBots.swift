/// Tier 2: sensible rules of thumb, no memory of what's been played.
public struct CasualBot: Bot {
    public init() {}

    public func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
        // Get rid of the scariest cards.
        let danger: (Card) -> Int = { card in
            if card == .queenOfSpades { return 100 }
            if card.suit == .spades && card.rank > .queen { return 90 }
            return card.rank.rawValue + (card.suit == .hearts ? 5 : 0)
        }
        return Array(state.hands[seat].sorted { danger($0) > danger($1) }.prefix(GameState.passCount))
    }

    public func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return options[0] }
        let trick = state.currentTrick!
        let tracker = CardTracker(state: state, seat: seat)

        // Leading: lowest card.
        guard let winner = TrickMath.winningCard(trick) else {
            return options.min { $0.rank < $1.rank }!
        }
        // Can't follow: dump something bad.
        if options[0].suit != trick.leadSuit { return TrickMath.discard(options, tracker: tracker) }
        // Dump the Q♠ under a higher spade.
        if options.contains(.queenOfSpades) && winner.suit == .spades && winner.rank > .queen {
            return .queenOfSpades
        }
        if let duck = TrickMath.bestDuck(options, under: winner) { return duck }
        // Have to win it: if last, win with the highest card; else go low and hope.
        let isLast = trick.plays.count == 3
        let nonQueen = options.filter { $0 != .queenOfSpades }
        let pool = nonQueen.isEmpty ? options : nonQueen
        return isLast ? pool.max { $0.rank < $1.rank }! : pool.min { $0.rank < $1.rank }!
    }
}

/// Tier 3: Casual's instincts plus card counting, void tracking and smarter passing.
public struct SolidBot: Bot {
    public init() {}

    public func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
        let hand = state.hands[seat]
        let spades = hand.filter { $0.suit == .spades }
        let lowSpades = spades.filter { $0.rank < .queen }.count
        // With 4+ low spades the Q♠ (and A/K) are safe to keep.
        let spadesProtected = lowSpades >= 4

        var picks: [Card] = []
        func take(_ card: Card) { if picks.count < 3 && !picks.contains(card) { picks.append(card) } }

        if !spadesProtected {
            for rank in [Rank.queen, .ace, .king] where hand.contains(Card(rank, .spades)) { take(Card(rank, .spades)) }
        }
        // Try to void a short minor suit (clubs or diamonds) if it fits in the remaining slots.
        let minors = [Suit.clubs, .diamonds]
            .map { suit in hand.filter { $0.suit == suit && $0 != .twoOfClubs } }
            .filter { !$0.isEmpty && $0.count <= 3 - picks.count }
            .min { $0.count < $1.count }
        if let shortSuit = minors, shortSuit.contains(where: { $0.rank >= .ten }) {
            shortSuit.forEach(take)
        }
        // Fill with the highest hearts, then highest remaining non-spade-low cards.
        let rest = hand.filter { !picks.contains($0) && !($0.suit == .spades && $0.rank < .queen) }
            .sorted { ($0.rank.rawValue + ($0.suit == .hearts ? 2 : 0)) > ($1.rank.rawValue + ($1.suit == .hearts ? 2 : 0)) }
        rest.forEach(take)
        hand.sorted { $0.rank > $1.rank }.forEach(take)
        return picks
    }

    public func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return options[0] }
        let trick = state.currentTrick!
        let tracker = CardTracker(state: state, seat: seat)

        guard let winner = TrickMath.winningCard(trick) else {
            return lead(options: options, tracker: tracker)
        }
        if options[0].suit != trick.leadSuit { return TrickMath.discard(options, tracker: tracker) }

        let lead = trick.leadSuit!
        let isLast = trick.plays.count == 3
        let pointsInTrick = trick.points(rules: state.rules)

        if lead == .spades && options.contains(.queenOfSpades) && winner.rank > .queen { return .queenOfSpades }

        if isLast {
            // Safe to win a clean trick: shed the highest card (but never the Q♠).
            if pointsInTrick <= 0 {
                let pool = options.filter { $0 != .queenOfSpades }
                if let high = pool.max(by: { $0.rank < $1.rank }) { return high }
            }
            if let duck = TrickMath.bestDuck(options, under: winner) { return duck }
            return options.filter { $0 != .queenOfSpades }.max { $0.rank < $1.rank } ?? options[0]
        }

        // Not last: duck if possible.
        if let duck = TrickMath.bestDuck(options, under: winner) {
            // In spades, don't drop the Q♠ when ducking unless it's already beaten.
            if duck == .queenOfSpades, winner.rank < .queen {
                return options.filter { $0 != .queenOfSpades }.min { $0.rank < $1.rank } ?? duck
            }
            return duck
        }
        // Will probably win: if nobody left can follow (they're void), they may dump points, so go low;
        // otherwise go high to shed a dangerous card.
        let remainingSeats = (trick.plays.count + 1..<4).map { (trick.leader + $0) % 4 }
        let someoneCanBeat = remainingSeats.contains { !tracker.voids[$0].contains(lead) }
            && tracker.unseen(in: lead).contains { $0.rank > (options.max { $0.rank < $1.rank }!.rank) }
        let pool = options.filter { $0 != .queenOfSpades }.isEmpty ? options : options.filter { $0 != .queenOfSpades }
        if lead == .spades && tracker.queenOfSpadesOut {
            // Avoid winning a spade trick while the queen is still out there.
            return pool.min { $0.rank < $1.rank }!
        }
        return someoneCanBeat ? pool.min { $0.rank < $1.rank }! : pool.max { $0.rank < $1.rank }!
    }

    private func lead(options: [Card], tracker: CardTracker) -> Card {
        // Score each candidate: prefer cards likely to lose, in suits others can still follow.
        func safety(_ card: Card) -> Double {
            let unseen = tracker.unseen(in: card.suit)
            if unseen.isEmpty { return -50 } // nobody can follow: you take it with whatever they dump
            let lower = unseen.filter { $0.rank < card.rank }.count
            let higher = unseen.count - lower
            var score = Double(higher) - Double(lower) * 1.5
            // Opponents void here will dump points on us.
            let voidCount = (0..<4).filter { $0 != tracker.seat && tracker.voids[$0].contains(card.suit) }.count
            score -= Double(voidCount) * 4
            if card.suit == .spades {
                let holdsBig = tracker.hand.contains { $0.suit == .spades && $0.rank >= .queen }
                if holdsBig { score -= 20 }               // don't flush the queen onto ourselves
                else if tracker.queenOfSpadesOut && card.rank < .queen { score += 6 } // smoke out the queen
            }
            if card.suit == .hearts { score -= Double(card.rank.rawValue) * 0.5 }
            return score
        }
        return options.max { safety($0) < safety($1) }!
    }
}

/// Wraps a bot and occasionally plays a random legal card instead, to soften difficulty smoothly.
public struct BlunderingBot<Base: Bot>: Bot {
    public let base: Base
    /// 0...1 chance per decision of a random move.
    public let blunderRate: Double

    public init(_ base: Base, blunderRate: Double) {
        self.base = base
        self.blunderRate = blunderRate
    }

    public func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
        if Double.random(in: 0..<1, using: &rng) < blunderRate {
            return RookieBot().choosePass(state: state, seat: seat, rng: &rng)
        }
        return base.choosePass(state: state, seat: seat, rng: &rng)
    }

    public func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
        if Double.random(in: 0..<1, using: &rng) < blunderRate {
            return RookieBot().choosePlay(state: state, seat: seat, rng: &rng)
        }
        return base.choosePlay(state: state, seat: seat, rng: &rng)
    }
}

/// The CPU difficulty ladder.
public enum BotTier: Int, CaseIterable, Codable, Sendable, Comparable {
    case rookie = 1, casual, solid, sharp, expert, master

    public static func < (lhs: BotTier, rhs: BotTier) -> Bool { lhs.rawValue < rhs.rawValue }

    public var displayName: String {
        switch self {
        case .rookie: "Rookie"
        case .casual: "Casual"
        case .solid: "Solid"
        case .sharp: "Sharp"
        case .expert: "Expert"
        case .master: "Master"
        }
    }

    /// Default chance of a random move, which softens each tier slightly
    /// (for Rookie: the chance of a beginner mistake, see `BeginnerBot`).
    public var defaultBlunderRate: Double {
        switch self {
        case .rookie: 0.25
        case .casual: 0.12
        case .solid: 0.04
        case .sharp: 0.02
        case .expert, .master: 0
        }
    }

    public func makeBot(blunderRate: Double? = nil) -> any Bot {
        let blunder = blunderRate ?? defaultBlunderRate
        return switch self {
        case .rookie: BeginnerBot(mistakeRate: blunder)
        case .casual: BlunderingBot(CasualBot(), blunderRate: blunder)
        case .solid: BlunderingBot(SolidBot(), blunderRate: blunder)
        case .sharp: BlunderingBot(SharpBot(), blunderRate: blunder)
        case .expert: BlunderingBot(SearchBot(minSamples: 12, maxSamples: 120, timeBudget: .milliseconds(150)), blunderRate: blunder)
        case .master: BlunderingBot(SearchBot(minSamples: 30, maxSamples: 400, timeBudget: .milliseconds(350)), blunderRate: blunder)
        }
    }
}
