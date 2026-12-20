import Foundation
import Testing
@testable import HeartsEngine

/// Average points per hand for a stronger vs weaker bot, seated alternately (0,2 vs 1,3).
private func benchmark(strong: any Bot, weak: any Bot, games: Int = 200) -> (strong: Double, weak: Double) {
    var strongPoints = 0, weakPoints = 0, hands = 0
    for seed in 0..<UInt64(games) {
        let state = Simulator.playGame(bots: [strong, weak, strong, weak], seed: seed &* 7919)
        strongPoints += state.scores[0] + state.scores[2]
        weakPoints += state.scores[1] + state.scores[3]
        hands += state.handHistory.count
    }
    let perHand = Double(hands) * 2
    return (Double(strongPoints) / perHand, Double(weakPoints) / perHand)
}

@Suite struct BotBenchmarkTests {
    @Test func casualBeatsRookie() {
        let r = benchmark(strong: CasualBot(), weak: RookieBot())
        print("Casual \(r.strong) vs Rookie \(r.weak) points/hand")
        #expect(r.strong < r.weak * 0.8)
    }

    @Test func beginnerBeatsRandom() {
        let r = benchmark(strong: BotTier.rookie.makeBot(), weak: RookieBot())
        print("Beginner (Rookie tier) \(r.strong) vs random \(r.weak) points/hand")
        #expect(r.strong < r.weak * 0.8)
    }

    @Test func casualBeatsBeginner() {
        let r = benchmark(strong: BotTier.casual.makeBot(), weak: BotTier.rookie.makeBot())
        print("Casual tier \(r.strong) vs Rookie tier \(r.weak) points/hand")
        #expect(r.strong < r.weak)
    }

    @Test func solidBeatsCasual() {
        let r = benchmark(strong: SolidBot(), weak: CasualBot())
        print("Solid \(r.strong) vs Casual \(r.weak) points/hand")
        #expect(r.strong < r.weak)
    }

    @Test func blundersMakeBotsWeaker() {
        let r = benchmark(strong: SolidBot(), weak: BlunderingBot(SolidBot(), blunderRate: 0.3))
        print("Solid \(r.strong) vs Solid+30% blunders \(r.weak) points/hand")
        #expect(r.strong < r.weak)
    }

    @Test(arguments: BotTier.allCases)
    func botsOnlyMakeLegalMoves(tier: BotTier) {
        // Simulator force-unwraps every action, so finishing proves legality.
        // Search tiers use a tiny fixed sample count here to keep the test fast.
        let isSearch = tier >= .expert
        let bot: any Bot = isSearch ? SearchBot(minSamples: 2, maxSamples: 2, timeBudget: nil) : tier.makeBot(blunderRate: 0.1)
        for seed in 0..<UInt64(isSearch ? 3 : 30) {
            let state = Simulator.playGame(bots: Array(repeating: bot, count: 4), seed: seed)
            #expect(state.phase == .gameOver)
        }
    }

    @Test func determinizerRespectsKnownInformation() throws {
        var state = GameState(seed: 21)
        var rng = SeededRNG(seed: 1)
        for seat in 0..<4 { try state.apply(.pass(seat: seat, cards: Array(state.hands[seat].prefix(3)))) }
        // Play a few tricks so voids and played cards exist.
        while state.completedTricks.count < 4 {
            let seat = state.turn!
            try state.apply(.play(seat: seat, card: Rollout.choose(state, seat: seat)))
        }
        let tracker = CardTracker(state: state, seat: 0)
        for _ in 0..<50 {
            let hands = Determinizer.sample(state: state, tracker: tracker, rng: &rng)
            #expect(hands[0] == state.hands[0])
            #expect(hands.map(\.count) == state.hands.map(\.count))
            #expect(Set(hands.flatMap { $0 }).count == hands.flatMap { $0 }.count)
            for (card, holder) in tracker.knownHeld { #expect(hands[holder].contains(card)) }
            for seat in 1..<4 {
                #expect(!hands[seat].contains { tracker.voids[seat].contains($0.suit) })
            }
        }
    }
}

/// Slow head-to-head benchmarks for the top tiers. Run with:
/// HEARTS_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter TopTierBenchmarks
@Suite(.enabled(if: ProcessInfo.processInfo.environment["HEARTS_BENCH"] == "1"))
struct TopTierBenchmarks {
    @Test func sharpBeatsSolid() {
        let r = benchmark(strong: SharpBot(), weak: SolidBot(), games: 300)
        print("Sharp \(r.strong) vs Solid \(r.weak) points/hand")
        #expect(r.strong < r.weak)
    }

    @Test func expertBeatsSharp() {
        let expert = SearchBot(minSamples: 20, maxSamples: 20, timeBudget: nil)
        let r = benchmark(strong: expert, weak: SharpBot(), games: 40)
        print("Expert \(r.strong) vs Sharp \(r.weak) points/hand")
        #expect(r.strong < r.weak)
    }

    @Test func masterBeatsExpert() {
        let master = SearchBot(minSamples: 60, maxSamples: 60, timeBudget: nil)
        let expert = SearchBot(minSamples: 12, maxSamples: 12, timeBudget: nil)
        let r = benchmark(strong: master, weak: expert, games: 80)
        print("Master \(r.strong) vs Expert \(r.weak) points/hand")
        #expect(r.strong < r.weak)
    }
}
