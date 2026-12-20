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
        return analyze(state: state, seat: seat, rng: &rng, statistics: false).best.card
    }

    /// Average result of each legal card (lower is better: own points minus the others' average).
    public func evaluate(state: GameState, seat: Int, rng: inout SeededRNG) -> [(card: Card, value: Double)] {
        analyze(state: state, seat: seat, rng: &rng).cards.map { ($0.card, $0.value) }
    }

    /// Plays each legal card out in many sampled deals and measures how it goes.
    /// Every card is tried in the same deals, so differences between cards are measured precisely.
    /// `statistics: false` skips the per-card extras (trick wins, Q♠, points) for speed: CPU players only need values.
    /// `shooter`: a seat that goes for the moon in every playout (the coach uses this to weigh a moon shot,
    /// yours or an opponent's); nil plays every hand out normally.
    public func analyze(state: GameState, seat: Int, rng: inout SeededRNG, statistics: Bool = true,
                        shooter: Int? = nil) -> SearchAnalysis {
        let options = state.legalPlays(for: seat)
        let tracker = CardTracker(state: state, seat: seat)
        let trickIndex = state.completedTricks.count
        var values = Array(repeating: [Double](), count: options.count)
        var points = Array(repeating: 0.0, count: options.count)
        var queen = Array(repeating: 0, count: options.count)
        var wins = Array(repeating: 0, count: options.count)
        var ownMoon = Array(repeating: 0, count: options.count)
        var otherMoon = Array(repeating: 0, count: options.count)
        let clock = ContinuousClock()
        let start = clock.now
        var samples = 0
        while samples < maxSamples {
            if samples >= minSamples, let budget = timeBudget, clock.now - start > budget { break }
            let world = state.replacingHands(Determinizer.sample(state: state, tracker: tracker, rng: &rng))
            for (i, card) in options.enumerated() {
                var sim = world
                try! sim.apply(.play(seat: seat, card: card))
                Rollout.finishHand(&sim, shooter: shooter)
                values[i].append(Rollout.value(of: sim, for: seat))
                guard statistics else { continue }
                if let moon = sim.handHistory.last?.moonShooter {
                    if moon == seat { ownMoon[i] += 1 } else { otherMoon[i] += 1 }
                }
                points[i] += Double(sim.handHistory.last?.rawPoints[seat] ?? 0)
                if sim.completedTricks.indices.contains(trickIndex), sim.completedTricks[trickIndex].winner == seat {
                    wins[i] += 1
                }
                if sim.completedTricks.contains(where: { $0.winner == seat && $0.cards.contains(.queenOfSpades) }) {
                    queen[i] += 1
                }
            }
            samples += 1
        }
        let n = Double(max(samples, 1))
        return SearchAnalysis(samples: samples, values: values, cards: options.indices.map { i in
            CardAnalysis(card: options[i], value: values[i].reduce(0, +) / n, expectedPoints: points[i] / n,
                         takesQueen: Double(queen[i]) / n, winsTrick: Double(wins[i]) / n,
                         ownMoon: Double(ownMoon[i]) / n, otherMoon: Double(otherMoon[i]) / n)
        })
    }
}

/// How one card fared in the search.
public struct CardAnalysis: Hashable, Sendable {
    public let card: Card
    /// Average result: own points minus the others' average (lower is better).
    public let value: Double
    /// Your average points for the hand.
    public let expectedPoints: Double
    /// Share of deals where you end up taking the Q♠.
    public let takesQueen: Double
    /// Share of deals where you win the current trick.
    public let winsTrick: Double
    /// Share of deals where you shoot the moon.
    public var ownMoon: Double = 0
    /// Share of deals where someone else shoots the moon.
    public var otherMoon: Double = 0
}

/// The search's verdict on every legal card.
public struct SearchAnalysis: Sendable {
    public let samples: Int
    /// Per-sample results, by option, in the same order as `cards`.
    let values: [[Double]]
    public let cards: [CardAnalysis]

    public var best: CardAnalysis { cards.min { $0.value < $1.value }! }

    /// Standard error of the difference between two options, measured on the same deals.
    public func standardError(_ a: Card, versus b: Card) -> Double {
        guard let i = cards.firstIndex(where: { $0.card == a }), let j = cards.firstIndex(where: { $0.card == b }),
              samples > 1 else { return .infinity }
        let diffs = zip(values[i], values[j]).map { $0 - $1 }
        let mean = diffs.reduce(0, +) / Double(diffs.count)
        let variance = diffs.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(diffs.count - 1)
        return (variance / Double(diffs.count)).squareRoot()
    }

    /// Cards whose result is within noise of the best: within max(`minGap`, 1.5 standard errors).
    /// `minGap` also absorbs the playout policy's own bias (it never plans several tricks ahead).
    public func closeToBest(minGap: Double = 0.75) -> [CardAnalysis] {
        let top = best
        return cards.filter { option in
            option.card == top.card
                || option.value - top.value <= max(minGap, 1.5 * standardError(option.card, versus: top.card))
        }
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
        for (card, holder) in tracker.knownHeld.sorted(by: { $0.key < $1.key })
        where pool.contains(card) && baseNeed[holder] > 0 {
            base[holder].append(card)
            baseNeed[holder] -= 1
            pool.remove(card)
        }
        // Sorted so a seeded search gives the same answer in every run (Set order varies by process).
        let cards = pool.sorted()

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
            if ok { return hands.map { $0.sorted() } }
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
        // The K♠ or A♠ is winning: drop the Q♠ on it. Any player holding her would, and a playout that
        // ducks with another spade instead makes leading a high spade look safe when it isn't.
        if options.contains(.queenOfSpades), winner.suit == .spades, winner.rank > .queen { return .queenOfSpades }
        if let duck = options.filter({ $0.rank < winner.rank && $0 != .queenOfSpades }).max(by: byRank) { return duck }
        let pool = options.filter { $0 != .queenOfSpades }
        let choices = pool.isEmpty ? options : pool
        return trick.plays.count == 3 ? choices.max(by: byRank)! : choices.min(by: byRank)!
    }
}
