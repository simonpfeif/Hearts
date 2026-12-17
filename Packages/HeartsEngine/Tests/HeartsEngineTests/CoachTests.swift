import Testing
@testable import HeartsEngine

@Suite struct CoachTests {
    private let names = ["You", "Maya", "Leo", "Kai"]

    /// Plays one hand from a fresh deal (no passing) with the given bots; returns start and end.
    private func playHand(seed: UInt64, bots: [any Bot]) -> (start: GameState, end: GameState) {
        var state = GameState(seed: seed)
        state.debugSetHands(state.hands)
        let start = state
        var rng = SeededRNG(seed: seed)
        while state.phase == .playing, let seat = state.turn {
            try! state.apply(.play(seat: seat, card: bots[seat].choosePlay(state: state, seat: seat, rng: &rng)))
        }
        return (start, state)
    }

    @Test func playHintIsLegalAndExplained() {
        var rng = SeededRNG(seed: 4)
        var state = GameState(seed: 4)
        state.debugSetHands(state.hands)
        // Advance to the third trick so there's something to think about.
        while state.completedTricks.count < 2 {
            let seat = state.turn!
            try! state.apply(.play(seat: seat, card: Rollout.choose(state, seat: seat)))
        }
        let seat = state.turn!
        let hint = Coach.playHint(state: state, seat: seat, names: names, rng: &rng,
                                  search: SearchBot(minSamples: 8, maxSamples: 8, timeBudget: nil))!
        #expect(hint.cards.count == 1)
        #expect(state.legalPlays(for: seat).contains(hint.cards[0]))
        #expect(!hint.reason.isEmpty)
    }

    @Test func passHintPicksThreeOwnCards() {
        var rng = SeededRNG(seed: 1)
        let state = GameState(seed: 8)
        let hint = Coach.passHint(state: state, seat: 0, rng: &rng)!
        #expect(hint.cards.count == 3)
        #expect(hint.cards.allSatisfy(state.hands[0].contains))
        #expect(hint.reason.hasPrefix("Pass "))
    }

    @Test func explainsDucking() throws {
        var state = GameState(seed: 5)
        let all = Rank.allCases
        state.debugSetHands([
            [.twoOfClubs, Card(.ten, .clubs)] + all.prefix(11).map { Card($0, .diamonds) },
            [Card(.king, .clubs)] + all.prefix(12).map { Card($0, .spades) },
            [Card(.three, .clubs)] + all.prefix(12).map { Card($0, .hearts) },
            [Rank.four, .five, .six, .seven, .eight, .nine, .jack, .queen, .ace].map { Card($0, .clubs) }
                + [Card(.ace, .spades), Card(.ace, .hearts), Card(.king, .diamonds), Card(.ace, .diamonds)],
        ])
        #expect(state.hands.map(\.count) == [13, 13, 13, 13])
        try state.apply(.play(seat: 0, card: .twoOfClubs))
        try state.apply(.play(seat: 1, card: Card(.king, .clubs)))
        // Seat 2 holds only the 3♣ in clubs: it ducks under the K♣.
        let text = Coach.explain(card: Card(.three, .clubs), state: state, seat: 2, names: names)
        #expect(text.contains("Duck under the K♣"))
    }

    @Test(arguments: 0..<UInt64(12))
    func reviewFindsOnlyRealImprovements(seed: UInt64) {
        let (start, end) = playHand(seed: seed, bots: [RookieBot(), SolidBot(), SolidBot(), SolidBot()])
        let insights = Coach.review(handStart: start, tricks: end.completedTricks, seat: 0, names: names)
        #expect(insights.count <= 3)
        for insight in insights {
            #expect(insight.better != insight.played)
            #expect(insight.pointsSaved >= 3)
            #expect((1...13).contains(insight.trickNumber))
            #expect(!insight.reason.isEmpty)
        }
    }

    @Test func randomPlayGetsCoached() {
        // A random player should get coaching notes in at least some hands.
        let noted = (0..<UInt64(12)).filter { seed in
            let (start, end) = playHand(seed: seed, bots: [RookieBot(), SolidBot(), SolidBot(), SolidBot()])
            return !Coach.review(handStart: start, tricks: end.completedTricks, seat: 0, names: names).isEmpty
        }
        #expect(noted.count >= 3)
    }
}
