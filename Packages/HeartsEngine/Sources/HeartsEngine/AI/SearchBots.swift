/// Tier 4: Solid's play plus moon defense (stop a runaway shooter) and smarter discards.
public struct SharpBot: Bot {
    public init() {}

    public func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
        SolidBot().choosePass(state: state, seat: seat, rng: &rng)
    }

    public func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return options[0] }
        let tracker = CardTracker(state: state, seat: seat)

        if let shooter = Self.moonThreat(tracker), let trick = state.currentTrick,
           let winner = TrickMath.winningCard(trick), let winnerSeat = trick.winner {
            let trickHasPenalty = trick.cards.contains(where: \.isPenalty)
            if options[0].suit == trick.leadSuit {
                // Steal a penalty card from the shooter with the cheapest winning card.
                if winnerSeat == shooter, trickHasPenalty || trick.plays.count == 3,
                   let steal = options.filter({ $0.rank > winner.rank }).min(by: { $0.rank < $1.rank }) {
                    return steal
                }
            } else if winnerSeat == shooter {
                // Don't feed the shooter hearts: throw a safe high card instead.
                let safe = options.filter { !$0.isPenalty }
                if let high = safe.max(by: { $0.rank < $1.rank }) { return high }
            }
        }
        return SolidBot().choosePlay(state: state, seat: seat, rng: &rng)
    }

    /// An opponent who has taken every penalty card so far, and enough of them to be dangerous.
    static func moonThreat(_ tracker: CardTracker) -> Int? {
        let takers = (0..<4).filter { tracker.penaltyCardsTaken[$0] > 0 }
        guard takers.count == 1, let seat = takers.first, seat != tracker.seat,
              tracker.penaltyCardsTaken[seat] >= 6 else { return nil }
        return seat
    }
}

/// Tiers 5–6: determinized Monte Carlo search. For each legal card, deal the hidden cards
/// many plausible ways (respecting known voids and passed cards), play the hand out with a
/// fast policy, and pick the card with the best average result.
public struct SearchBot: Bot {
    /// Minimum and maximum arrangements of hidden cards to try per decision.
    public let minSamples: Int
    public let maxSamples: Int
    /// Stop sampling (after minSamples) once this much time has passed; nil = no limit (deterministic).
    public let timeBudget: Duration?

    public init(minSamples: Int = 12, maxSamples: Int = 200, timeBudget: Duration? = .milliseconds(150)) {
        self.minSamples = minSamples
        self.maxSamples = maxSamples
        self.timeBudget = timeBudget
    }

    public func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
        SolidBot().choosePass(state: state, seat: seat, rng: &rng)
    }

    public func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return options[0] }
        let tracker = CardTracker(state: state, seat: seat)

        var totals = Array(repeating: 0.0, count: options.count)
        let clock = ContinuousClock()
        let start = clock.now
        var samples = 0
        while samples < maxSamples {
            if samples >= minSamples, let budget = timeBudget, clock.now - start > budget { break }
            let world = state.replacingHands(Determinizer.sample(state: state, tracker: tracker, rng: &rng))
            for (i, card) in options.enumerated() {
                var sim = world
                try! sim.apply(.play(seat: seat, card: card))
                Rollout.finishHand(&sim)
                totals[i] += Rollout.value(of: sim, for: seat)
            }
            samples += 1
        }
        return options[totals.indices.min { totals[$0] < totals[$1] }!]
    }
}

/// Deals the cards a seat can't see to the other players in a way consistent with what it knows.
enum Determinizer {
    static func sample(state: GameState, tracker: CardTracker, rng: inout SeededRNG) -> [[Card]] {
        let me = tracker.seat
        var base = Array(repeating: [Card](), count: 4)
        base[me] = state.hands[me]
        var baseNeed = (0..<4).map { $0 == me ? 0 : state.hands[$0].count }

        // Cards we passed are known to be with the receiver.
        var pool = tracker.unseen
        for (card, holder) in tracker.knownHeld where pool.contains(card) && baseNeed[holder] > 0 {
            base[holder].append(card)
            baseNeed[holder] -= 1
            pool.remove(card)
        }
        let cards = Array(pool)

        for attempt in 0..<30 {
            let respectVoids = attempt < 29
            var hands = base
            var need = baseNeed
            var ok = true
            for card in cards.shuffled(using: &rng) {
                let eligible = (0..<4).filter {
                    $0 != me && need[$0] > 0 && (!respectVoids || !tracker.voids[$0].contains(card.suit))
                }
                guard let seat = eligible.randomElement(using: &rng) else { ok = false; break }
                hands[seat].append(card)
                need[seat] -= 1
            }
            if ok { return hands }
        }
        // Unreachable in practice: the last attempt ignores voids and always fits.
        return base
    }
}

/// A quick, reasonable policy for playing out imagined hands.
enum Rollout {
    static func finishHand(_ state: inout GameState) {
        while state.phase == .playing, let seat = state.turn {
            try! state.apply(.play(seat: seat, card: choose(state, seat: seat)))
        }
    }

    /// Hand result from `seat`'s point of view: own points minus the others' average (lower is better).
    /// Shooting the moon yourself scores −26, letting someone else do it +26.
    static func value(of state: GameState, for seat: Int) -> Double {
        guard let result = state.handHistory.last else { return 0 }
        let mine = Double(result.scoreDeltas[seat])
        let others = (0..<4).filter { $0 != seat }.map { Double(result.scoreDeltas[$0]) }
        return mine - others.reduce(0, +) / 3
    }

    static func choose(_ state: GameState, seat: Int) -> Card {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return options[0] }
        let trick = state.currentTrick!
        let byRank: (Card, Card) -> Bool = { $0.rank < $1.rank }

        guard let lead = trick.leadSuit, let winner = TrickMath.winningCard(trick) else {
            // Lead low, avoiding spades above the jack.
            let safe = options.filter { !($0.suit == .spades && $0.rank > .jack) }
            return (safe.isEmpty ? options : safe).min(by: byRank)!
        }
        if options[0].suit != lead {
            if options.contains(.queenOfSpades) { return .queenOfSpades }
            if let heart = options.filter({ $0.suit == .hearts }).max(by: byRank) { return heart }
            return options.max(by: byRank)!
        }
        if let duck = options.filter({ $0.rank < winner.rank && $0 != .queenOfSpades }).max(by: byRank) { return duck }
        if options.contains(.queenOfSpades), winner.suit == .spades, winner.rank > .queen { return .queenOfSpades }
        let pool = options.filter { $0 != .queenOfSpades }
        let choices = pool.isEmpty ? options : pool
        return trick.plays.count == 3 ? choices.max(by: byRank)! : choices.min(by: byRank)!
    }
}
