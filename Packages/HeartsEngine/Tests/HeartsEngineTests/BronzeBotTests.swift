import Testing
@testable import HeartsEngine

/// What Bronze-table CPUs did over many simulated games.
struct BronzeStats: Equatable {
    /// One entry per CPU per hand.
    var cpuHands = 0
    /// Hands (whole table) played.
    var hands = 0
    /// A CPU took 13+ points including most (7+) of the hearts.
    var bigHauls = 0
    /// A CPU shot the moon.
    var moons = 0
    /// A CPU that had taken every penalty card so far (6+) chose to win a trick it could have lost.
    var moonishPlays = 0
    /// CPU decisions with a real choice (passes, and plays with 2+ legal cards).
    var choices = 0
    /// How many of those were beginner mistakes, by kind.
    var mistakes: [BeginnerBot.Mistake: Int] = [:]
    /// Points per hand: seat 0 (the stand-in human) and the CPUs (averaged over seats 1–3).
    var youPoints = 0
    var cpuPoints = 0

    var moonRatePerCPUHand: Double { Double(moons) / Double(cpuHands) }
    var moonRatePerHand: Double { Double(moons) / Double(hands) }
    var mistakeRate: Double { Double(mistakes.values.reduce(0, +)) / Double(choices) }
}

/// Plays `games` games at a Bronze table: seat 0 is a stand-in human (`you`), seats 1–3 the
/// division's CPUs, and records how the CPUs behaved.
func simulateBronze(division: Int, games: Int, you: any Bot = SolidBot(), seedBase: UInt64 = 0) -> BronzeStats {
    let cpus = ProgressionConfig.standard.makeOpponentBots(for: LeagueRank(.bronze, division))
    let bots: [any Bot] = [you] + cpus
    var stats = BronzeStats()
    for game in 0..<UInt64(games) {
        let seed = (seedBase &+ game) &* 104_729 &+ 17
        var state = GameState(seed: seed)
        var rng = SeededRNG(seed: seed ^ 0xA5A5_A5A5)
        while state.phase != .gameOver {
            if state.phase == .handOver {
                tallyHand(state, into: &stats)
                try! state.startNextHand()
                continue
            }
            for seat in 0..<4 {
                if seat != 0, let beginner = bots[seat] as? BeginnerBot {
                    // Replay the decision on a copy of the RNG to see what kind it was.
                    var copy = rng
                    var decision: BeginnerBot.Decision?
                    if state.phase == .passing, state.passes[seat] == nil {
                        decision = beginner.explainPass(state: state, seat: seat, rng: &copy).decision
                    } else if state.turn == seat {
                        decision = beginner.explainPlay(state: state, seat: seat, rng: &copy).decision
                    }
                    if let decision, decision != .forced { stats.choices += 1 }
                    if case let .mistake(kind)? = decision { stats.mistakes[kind, default: 0] += 1 }
                }
                guard let action = bots[seat].action(state: state, seat: seat, rng: &rng) else { continue }
                if seat != 0, case let .play(_, card) = action, isMoonish(card, state: state, seat: seat) {
                    stats.moonishPlays += 1
                }
                try! state.apply(action)
            }
        }
        tallyHand(state, into: &stats)
    }
    return stats
}

private func tallyHand(_ state: GameState, into stats: inout BronzeStats) {
    guard let result = state.handHistory.last, state.completedTricks.count == 13 else { return }
    stats.hands += 1
    stats.youPoints += result.rawPoints[0]
    for seat in 1..<4 {
        stats.cpuHands += 1
        stats.cpuPoints += result.rawPoints[seat]
        let hearts = state.completedTricks.filter { $0.winner == seat }.flatMap(\.cards).filter { $0.suit == .hearts }.count
        if result.rawPoints[seat] >= 13 && hearts >= 7 { stats.bigHauls += 1 }
        if result.moonShooter == seat { stats.moons += 1 }
    }
}

/// The seat has taken every penalty card so far (at least 6) and plays a card that wins the
/// trick as it stands, though another legal card would have lost it.
private func isMoonish(_ card: Card, state: GameState, seat: Int) -> Bool {
    guard let trick = state.currentTrick, let winner = TrickMath.winningCard(trick) else { return false }
    var penalty = [0, 0, 0, 0]
    for done in state.completedTricks { penalty[done.winner!] += done.cards.filter(\.isPenalty).count }
    guard penalty[seat] >= 6, (0..<4).allSatisfy({ $0 == seat || penalty[$0] == 0 }) else { return false }
    let wins = { (c: Card) in c.suit == winner.suit && c.rank > winner.rank }
    return wins(card) && state.legalPlays(for: seat).contains { !wins($0) }
}

@Suite struct BronzeBotTests {
    @Test func bronzeIsBeginnersWhoSharpenEachDivision() {
        let config = ProgressionConfig.standard
        for division in [3, 2, 1] {
            let rank = LeagueRank(.bronze, division)
            #expect(config.opponents(for: rank) == [.rookie, .rookie, .rookie])
            #expect(config.makeOpponentBots(for: rank).allSatisfy { $0 is BeginnerBot })
        }
        // Beginners make fewer mistakes each division up.
        let rates = [3, 2, 1].map { config.beginnerMistakeRate(for: LeagueRank(.bronze, $0))! }
        #expect(rates == rates.sorted(by: >) && Set(rates).count == 3)
        #expect(config.makeOpponentBots(for: LeagueRank(.bronze, 1)).map { ($0 as! BeginnerBot).mistakeRate } == [rates[2], rates[2], rates[2]])
        #expect(config.beginnerMistakeRate(for: LeagueRank(.silver, 3)) == nil)
        #expect(config.opponents(for: LeagueRank(.silver, 3)) == [.casual, .casual, .solid])
        #expect(config.opponents(for: LeagueRank(.silver, 1)) == [.solid, .solid, .solid])
        // From Silver up (Bronze climbs by mistake rate, see bronzeGetsHarderEachDivision) the table
        // never gets weaker, and no seat jumps more than one tier a step.
        var ranks: [LeagueRank] = []
        for league in League.allCases where league != .bronze {
            for division in (league == .champion ? [1] : [3, 2, 1]) { ranks.append(LeagueRank(league, division)) }
        }
        for (lower, higher) in zip(ranks, ranks.dropFirst()) {
            let a = config.opponents(for: lower).map(\.rawValue).sorted()
            let b = config.opponents(for: higher).map(\.rawValue).sorted()
            #expect(zip(a, b).allSatisfy { $1 - $0 == 0 || $1 - $0 == 1 }, "\(lower) → \(higher)")
        }
    }

    @Test(arguments: [3, 2, 1]) func bronzeCPUsRarelyMoonAndMakeSomeMistakes(division: Int) {
        let s = simulateBronze(division: division, games: 300)
        let kinds = s.mistakes.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " ")
        print("""
            Bronze: \(s.hands) hands, \(s.cpuHands) CPU-hands; moons \(s.moons) \
            (\(s.moonRatePerCPUHand * 100)% per CPU-hand, \(s.moonRatePerHand * 100)% per hand); \
            big hauls \(s.bigHauls); moonish plays \(s.moonishPlays); \
            mistakes \(s.mistakeRate * 100)% of \(s.choices) choices [\(kinds)]; \
            points/hand you \(Double(s.youPoints) / Double(s.hands)) CPU \(Double(s.cpuPoints) / Double(s.cpuHands))
            """)
        // Before: ~1.4–5% per CPU-hand for the random Rookie and ~0.6% for Casual at Bronze tables.
        #expect(s.moonRatePerCPUHand < 0.004)
        #expect(s.moonishPlays == 0)
        #expect(s.bigHauls < s.cpuHands / 10)
        // Mistakes are occasional: present but not most of the time.
        #expect(s.mistakeRate > 0.05 && s.mistakeRate < 0.3)
        for kind in [BeginnerBot.Mistake.playedHighInsteadOfDucking, .keptQueenOfSpades, .ledHigh, .carelessPass] {
            #expect((s.mistakes[kind] ?? 0) > 0, "never saw \(kind)")
        }
        // Still easy: the stand-in human takes clearly fewer points than the CPUs.
        #expect(Double(s.youPoints) / Double(s.hands) < Double(s.cpuPoints) / Double(s.cpuHands))
    }

    /// Like every league, Bronze gets harder each division: the same player takes more points.
    @Test func bronzeGetsHarderEachDivision() {
        let pointsPerHand = [3, 2, 1].map { division in
            let s = simulateBronze(division: division, games: 300)
            return Double(s.youPoints) / Double(s.hands)
        }
        print("Bronze III/II/I points per hand for the stand-in human: \(pointsPerHand)")
        #expect(pointsPerHand[0] + 0.2 < pointsPerHand[1] && pointsPerHand[1] + 0.2 < pointsPerHand[2])
    }

    @Test func bronzeGamesAreDeterministicPerSeed() {
        let bots: [any Bot] = [SolidBot()] + ProgressionConfig.standard.opponents(for: .start).map { $0.makeBot() }
        for seed: UInt64 in [1, 42, 9_001] {
            #expect(Simulator.playGame(bots: bots, seed: seed) == Simulator.playGame(bots: bots, seed: seed))
        }
        #expect(simulateBronze(division: 3, games: 5, seedBase: 77) == simulateBronze(division: 3, games: 5, seedBase: 77))
    }

    @Test func noMistakesWithoutAMistakeRate() {
        let careful = BeginnerBot(mistakeRate: 0)
        var state = GameState(seed: 5)
        var rng = SeededRNG(seed: 5)
        while state.phase != .handOver {
            for seat in 0..<4 {
                var copy = rng
                if state.phase == .passing {
                    #expect(careful.explainPass(state: state, seat: seat, rng: &copy).decision == .normal)
                } else if state.turn == seat {
                    if case .mistake = careful.explainPlay(state: state, seat: seat, rng: &copy).decision {
                        Issue.record("mistake with a zero mistake rate")
                    }
                }
                if let action = careful.action(state: state, seat: seat, rng: &rng) { try! state.apply(action) }
            }
        }
    }

    /// Every decision, mistakes included, is legal: passes are 3 distinct cards from the hand and
    /// plays are legal cards. A beginner that always blunders is the harshest check.
    @Test(arguments: [0.25, 1.0])
    func mistakesAreAlwaysLegal(rate: Double) throws {
        let bot = BeginnerBot(mistakeRate: rate)
        var mistakes = 0
        for seed in 0..<UInt64(40) {
            var state = GameState(seed: seed)
            var rng = SeededRNG(seed: seed)
            while state.phase != .gameOver {
                if state.phase == .handOver { try state.startNextHand(); continue }
                for seat in 0..<4 {
                    if state.phase == .passing, state.passes[seat] == nil {
                        let (cards, decision) = bot.explainPass(state: state, seat: seat, rng: &rng)
                        if case .mistake = decision { mistakes += 1 }
                        #expect(cards.count == 3 && Set(cards).count == 3 && cards.allSatisfy(state.hands[seat].contains))
                        try state.apply(.pass(seat: seat, cards: cards))
                    } else if state.turn == seat {
                        let (card, decision) = bot.explainPlay(state: state, seat: seat, rng: &rng)
                        if case .mistake = decision { mistakes += 1 }
                        #expect(state.legalPlays(for: seat).contains(card))
                        try state.apply(.play(seat: seat, card: card))
                    }
                }
            }
        }
        #expect(mistakes > 0)
    }

    @Test func mistakesNeverWinTricksWhileTheMoonIsOpen() throws {
        // With every decision a mistake attempt, a beginner holding every penalty card taken so far
        // (or with none taken yet) never plays over the winner when it could duck.
        let bot = BeginnerBot(mistakeRate: 1)
        for seed in 0..<UInt64(40) {
            var state = GameState(seed: seed)
            var rng = SeededRNG(seed: seed)
            while state.phase != .handOver {
                for seat in 0..<4 {
                    if state.turn == seat {
                        let tracker = CardTracker(state: state, seat: seat)
                        let (card, decision) = bot.explainPlay(state: state, seat: seat, rng: &rng)
                        if !BeginnerBot.moonIsOff(tracker) {
                            #expect(decision != .mistake(.playedHighInsteadOfDucking))
                            #expect(decision != .mistake(.ledHigh))
                        }
                        try state.apply(.play(seat: seat, card: card))
                    } else if let action = bot.action(state: state, seat: seat, rng: &rng) {
                        try state.apply(action)
                    }
                }
            }
        }
    }

    @Test(arguments: [0.0, 0.25, 1.0])
    func beginnerHoldingEveryPenaltyCardDucksWhenItCan(rate: Double) throws {
        let bot = BeginnerBot(mistakeRate: rate)
        var checked = 0
        for seed in 0..<UInt64(100) {
            var state = GameState(seed: seed)
            var rng = SeededRNG(seed: seed)
            while state.phase != .gameOver {
                if state.phase == .handOver { try state.startNextHand(); continue }
                for seat in 0..<4 {
                    guard let action = bot.action(state: state, seat: seat, rng: &rng) else { continue }
                    if case let .play(_, card) = action, let trick = state.currentTrick,
                       let winner = TrickMath.winningCard(trick),
                       BeginnerBot.driftingIntoMoon(CardTracker(state: state, seat: seat)),
                       let duck = TrickMath.bestDuck(state.legalPlays(for: seat), under: winner) {
                        checked += 1
                        #expect(!(card.suit == winner.suit && card.rank > winner.rank), "took a trick it could duck (\(duck))")
                    }
                    try state.apply(action)
                }
            }
        }
        #expect(checked > 30)
    }
}
