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
        for seed in 0..<UInt64(30) {
            let state = Simulator.playGame(bots: Array(repeating: tier.makeBot(blunderRate: 0.1), count: 4), seed: seed)
            #expect(state.phase == .gameOver)
        }
    }
}
