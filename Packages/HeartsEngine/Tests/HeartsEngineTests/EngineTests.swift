import Foundation
import Testing
@testable import HeartsEngine

private func cards(_ suit: Suit, _ ranks: [Rank]) -> [Card] { ranks.map { Card($0, suit) } }
private let allRanks = Rank.allCases

/// Seat 0 all clubs, 1 all diamonds, 2 all spades, 3 all hearts.
private func suitedHands() -> [[Card]] {
    [cards(.clubs, allRanks), cards(.diamonds, allRanks), cards(.spades, allRanks), cards(.hearts, allRanks)]
}

private func trick(leader: Int, _ cards: [Card]) -> Trick {
    var t = Trick(leader: leader)
    for (i, c) in cards.enumerated() { t.add(Play(seat: (leader + i) % 4, card: c)) }
    return t
}

@Suite struct DealTests {
    @Test func deckIsComplete() {
        #expect(Card.fullDeck.count == 52)
        #expect(Set(Card.fullDeck).count == 52)
    }

    @Test func dealGivesThirteenUniqueCardsEach() {
        let state = GameState(seed: 42)
        #expect(state.hands.allSatisfy { $0.count == 13 })
        #expect(Set(state.hands.flatMap { $0 }).count == 52)
        #expect(state.phase == .passing)
    }

    @Test func sameSeedSameDeal() {
        #expect(GameState(seed: 7).hands == GameState(seed: 7).hands)
        #expect(GameState(seed: 7).hands != GameState(seed: 8).hands)
    }

    @Test func passDirectionCycles() {
        #expect((0..<8).map(PassDirection.forHand) ==
            [.left, .right, .across, .hold, .left, .right, .across, .hold])
        #expect(PassDirection.left.target(from: 0) == 1)
        #expect(PassDirection.right.target(from: 0) == 3)
        #expect(PassDirection.across.target(from: 1) == 3)
    }
}

@Suite struct PassingTests {
    @Test func cardsMoveToTheRightSeat() throws {
        var state = GameState(seed: 1)
        let given = (0..<4).map { Array(state.hands[$0].prefix(3)) }
        for seat in 0..<4 { try state.apply(.pass(seat: seat, cards: given[seat])) }
        #expect(state.phase == .playing)
        for seat in 0..<4 {
            let to = PassDirection.left.target(from: seat)
            #expect(given[seat].allSatisfy(state.hands[to].contains))
            #expect(!given[seat].contains(where: state.hands[seat].contains))
            #expect(state.received[to] == given[seat])
            #expect(state.hands[seat].count == 13)
        }
    }

    @Test func rejectsBadPasses() throws {
        var state = GameState(seed: 1)
        let hand = state.hands[0]
        #expect(throws: EngineError.invalidPass) { try state.apply(.pass(seat: 0, cards: Array(hand.prefix(2)))) }
        #expect(throws: EngineError.invalidPass) { try state.apply(.pass(seat: 0, cards: [hand[0], hand[0], hand[1]])) }
        #expect(throws: EngineError.invalidPass) { try state.apply(.pass(seat: 0, cards: Array(state.hands[1].prefix(3)))) }
        try state.apply(.pass(seat: 0, cards: Array(hand.prefix(3))))
        #expect(throws: EngineError.alreadyPassed) { try state.apply(.pass(seat: 0, cards: Array(hand.suffix(3)))) }
    }

    @Test func holdHandSkipsPassing() throws {
        var state = GameState(seed: 3)
        for _ in 0..<3 {
            state.debugSetHands(state.hands)
            while state.phase == .playing {
                let seat = state.turn!
                try state.apply(.play(seat: seat, card: state.legalPlays(for: seat)[0]))
            }
            try state.startNextHand()
        }
        #expect(state.passDirection == .hold)
        #expect(state.phase == .playing)
    }
}

@Suite struct PlayRuleTests {
    @Test func twoOfClubsLeadsFirstTrick() {
        var state = GameState(seed: 5)
        state.debugSetHands(suitedHands())
        #expect(state.turn == 0)
        #expect(state.legalPlays(for: 0) == [.twoOfClubs])
        #expect(state.legalPlays(for: 1).isEmpty)
    }

    @Test func mustFollowSuit() throws {
        var state = GameState(seed: 5)
        state.debugSetHands([
            [.twoOfClubs] + cards(.hearts, Array(allRanks.prefix(12))),
            cards(.clubs, [.three, .four]) + cards(.diamonds, Array(allRanks.prefix(11))),
            cards(.clubs, Array(allRanks.dropFirst(3).prefix(10))) + cards(.spades, [.two, .three, .four]),
            [Card(.ace, .hearts)] + cards(.spades, Array(allRanks.dropFirst(3))) + cards(.diamonds, [.king, .ace]),
        ])
        try state.apply(.play(seat: 0, card: .twoOfClubs))
        #expect(state.legalPlays(for: 1) == cards(.clubs, [.three, .four]))
    }

    @Test func noPointsOnFirstTrickWhenVoid() throws {
        var state = GameState(seed: 5)
        state.debugSetHands(suitedHands())
        try state.apply(.play(seat: 0, card: .twoOfClubs))
        try state.apply(.play(seat: 1, card: Card(.five, .diamonds)))
        // Seat 2 has spades only: anything but the Q♠.
        #expect(!state.legalPlays(for: 2).contains(.queenOfSpades))
        #expect(state.legalPlays(for: 2).count == 12)
        try state.apply(.play(seat: 2, card: Card(.ace, .spades)))
        // Seat 3 has only hearts, so hearts are allowed.
        #expect(state.legalPlays(for: 3).count == 13)
    }

    @Test func cannotLeadHeartsUntilBroken() throws {
        var state = GameState(seed: 5)
        // Seat 0 wins trick 1 with A♣ and then has hearts + a diamond.
        state.debugSetHands([
            [.twoOfClubs, Card(.ace, .clubs), Card(.two, .diamonds)] + cards(.hearts, Array(allRanks.prefix(10))),
            cards(.clubs, [.three, .four, .five]) + cards(.diamonds, Array(allRanks.dropFirst().prefix(10))),
            cards(.clubs, [.six, .seven, .eight]) + cards(.spades, Array(allRanks.prefix(10))),
            cards(.clubs, [.nine, .ten, .jack, .queen, .king]) + cards(.spades, Array(allRanks.suffix(3)))
                + cards(.hearts, Array(allRanks.suffix(3))) + [Card(.king, .diamonds), Card(.ace, .diamonds)],
        ])
        try state.apply(.play(seat: 0, card: .twoOfClubs))
        try state.apply(.play(seat: 1, card: Card(.three, .clubs)))
        try state.apply(.play(seat: 2, card: Card(.six, .clubs)))
        try state.apply(.play(seat: 3, card: Card(.king, .clubs)))
        #expect(state.turn == 3)
        try state.apply(.play(seat: 3, card: Card(.nine, .clubs)))
        try state.apply(.play(seat: 0, card: Card(.ace, .clubs)))
        try state.apply(.play(seat: 1, card: Card(.four, .clubs)))
        try state.apply(.play(seat: 2, card: Card(.seven, .clubs)))
        #expect(state.turn == 0)
        #expect(state.legalPlays(for: 0) == [Card(.two, .diamonds)])
    }

    @Test func heartPlayedWhenVoidBreaksHearts() throws {
        var state = GameState(seed: 5)
        state.debugSetHands(suitedHands())
        try state.apply(.play(seat: 0, card: .twoOfClubs))
        try state.apply(.play(seat: 1, card: Card(.two, .diamonds)))
        try state.apply(.play(seat: 2, card: Card(.two, .spades)))
        try state.apply(.play(seat: 3, card: Card(.two, .hearts)))
        #expect(state.heartsBroken)
        #expect(state.handPoints[0] == 1)
    }

    @Test func queenOfSpadesBreaksHeartsOnlyWhenEnabled() throws {
        for breaks in [true, false] {
            var state = GameState(rules: RuleSet(queenBreaksHearts: breaks), seed: 5)
            state.debugSetHands([
                [.twoOfClubs] + cards(.diamonds, Array(allRanks.prefix(12))),
                [Card(.three, .clubs), Card(.ace, .diamonds)] + cards(.spades, Array(allRanks.prefix(11))),
                [Card(.four, .clubs), Card(.king, .spades)] + cards(.hearts, Array(allRanks.prefix(11))),
                cards(.clubs, Array(allRanks.dropFirst(3))) + [Card(.ace, .spades), Card(.king, .hearts), Card(.ace, .hearts)],
            ])
            try state.apply(.play(seat: 0, card: .twoOfClubs))
            try state.apply(.play(seat: 1, card: Card(.three, .clubs)))
            try state.apply(.play(seat: 2, card: Card(.four, .clubs)))
            try state.apply(.play(seat: 3, card: Card(.ace, .clubs)))
            // Seat 3 leads spades, seat 0 discards a diamond, seat 1 follows with the Q♠.
            try state.apply(.play(seat: 3, card: Card(.ace, .spades)))
            try state.apply(.play(seat: 0, card: Card(.two, .diamonds)))
            try state.apply(.play(seat: 1, card: .queenOfSpades))
            #expect(state.heartsBroken == breaks)
        }
    }

    @Test func trickWinnerIsHighestOfLedSuit() {
        let t = trick(leader: 2, [Card(.five, .diamonds), Card(.ace, .spades), Card(.nine, .diamonds), Card(.ace, .hearts)])
        #expect(t.winner == 0)
        #expect(t.points(rules: .standard) == 1)
    }

    @Test func wrongTurnAndIllegalCardAreRejected() {
        var state = GameState(seed: 5)
        state.debugSetHands(suitedHands())
        #expect(throws: EngineError.notYourTurn) { try state.apply(.play(seat: 1, card: Card(.two, .diamonds))) }
        #expect(throws: EngineError.illegalCard) { try state.apply(.play(seat: 0, card: Card(.ace, .clubs))) }
        #expect(throws: EngineError.wrongPhase) { try state.apply(.pass(seat: 0, cards: [])) }
    }
}

@Suite struct ScoringTests {
    /// 13 tricks (the deck in order, 4 cards at a time) all won by `taker`:
    /// each trick is led with its highest card, so every penalty card goes to them.
    private func tricksAllTo(_ taker: Int) -> [Trick] {
        stride(from: 0, to: 52, by: 4).map { i in
            trick(leader: taker, Card.fullDeck[i..<(i + 4)].sorted { $0.rank > $1.rank })
        }
    }

    @Test func pointsSumToTwentySix() {
        let state = Simulator.playGame(bots: Array(repeating: RookieBot(), count: 4), seed: 11)
        for hand in state.handHistory where hand.moonShooter == nil {
            #expect(hand.rawPoints.reduce(0, +) == 26)
        }
    }

    @Test func moonAddsToOthers() {
        let result = Scoring.handResult(tricks: tricksAllTo(1), rules: .standard)
        #expect(result.moonShooter == 1)
        #expect(result.rawPoints == [0, 26, 0, 0])
        #expect(result.scoreDeltas == [26, 0, 26, 26])
    }

    @Test func moonSubtractsFromSelf() {
        let rules = RuleSet(moonStyle: .subtractFromSelf)
        let result = Scoring.handResult(tricks: tricksAllTo(2), rules: rules)
        #expect(result.scoreDeltas == [0, 0, -26, 0])
    }

    @Test func jackOfDiamondsIsMinusTen() {
        let rules = RuleSet(jackOfDiamonds: true)
        let jackTrick = trick(leader: 3, [.jackOfDiamonds, Card(.two, .diamonds), Card(.three, .diamonds), Card(.four, .diamonds)])
        #expect(jackTrick.winner == 3)
        #expect(jackTrick.points(rules: rules) == -10)
        #expect(jackTrick.points(rules: .standard) == 0)
    }

    @Test func moonKeepsJackBonus() {
        let rules = RuleSet(jackOfDiamonds: true)
        let result = Scoring.handResult(tricks: tricksAllTo(0), rules: rules)
        // Taker also took J♦: 0 + (−10) for them, +26 for everyone else.
        #expect(result.scoreDeltas == [-10, 26, 26, 26])
    }
}

@Suite struct SimulationTests {
    @Test(arguments: 0..<50)
    func randomGamesFinishCleanly(seed: UInt64) {
        let state = Simulator.playGame(bots: Array(repeating: RookieBot(), count: 4), seed: seed)
        #expect(state.phase == .gameOver)
        #expect(state.scores.contains { $0 >= 100 })
        #expect(!state.winners.isEmpty)
        #expect(state.scores == state.handHistory.reduce([0, 0, 0, 0]) { acc, h in zip(acc, h.scoreDeltas).map(+) })
    }

    @Test func gamesAreReproducible() {
        let bots: [any Bot] = Array(repeating: RookieBot(), count: 4)
        #expect(Simulator.playGame(bots: bots, seed: 99) == Simulator.playGame(bots: bots, seed: 99))
    }

    @Test func shortGameRule() {
        let state = Simulator.playGame(bots: Array(repeating: RookieBot(), count: 4), rules: RuleSet(endScore: 50), seed: 4)
        #expect(state.scores.contains { $0 >= 50 })
        #expect(state.handHistory.count < 20)
    }

    @Test func stateRoundTripsThroughJSON() throws {
        var state = GameState(seed: 12)
        try state.apply(.pass(seat: 0, cards: Array(state.hands[0].prefix(3))))
        let data = try JSONEncoder().encode(state)
        #expect(try JSONDecoder().decode(GameState.self, from: data) == state)
    }

    /// The same three cards, in any order, make the same game (passes are often picked from a Set,
    /// whose order changes between runs; the bots read them in order).
    @Test func passOrderDoesNotChangeTheGame() throws {
        func game(reversed: Bool) throws -> GameState {
            var state = GameState(seed: 9)
            for seat in 0..<4 {
                let picks = Array(state.hands[seat].suffix(3))
                try state.apply(.pass(seat: seat, cards: reversed ? picks.reversed() : picks))
            }
            Rollout.finishHand(&state)
            return state
        }
        let a = try game(reversed: false), b = try game(reversed: true)
        #expect(a.passes == b.passes)
        #expect(a.received == b.received)
        #expect(a == b)
    }
}
