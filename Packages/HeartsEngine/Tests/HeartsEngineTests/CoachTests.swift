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
        #expect(text.contains("stay under the K♣"))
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

    // MARK: - Wording

    private func cards(_ text: String) -> [Card] {
        text.split(separator: " ").map { token in
            let suit: Suit = switch token.last! {
            case "c": .clubs
            case "d": .diamonds
            case "s": .spades
            default: .hearts
            }
            return Card(Rank.allCases.first { $0.label == String(token.dropLast()) }!, suit)
        }
    }

    @Test func passReasonsAreOneBulletPerIdea() {
        let hand = cards("Ks 10c 5c 2s 3s 4d 8d Jd Kd Ad 2h 3h 4h")
        let bullets = Coach.passReasons(cards("Ks 10c 5c"), hand: hand)
        #expect(bullets == [
            "K♠: a high spade like this can get stuck winning the Q♠.",
            "10♣ and 5♣: short-suits you in clubs, so you can play any card when clubs are led.",
        ])
    }

    @Test func passReasonForTheQueenCountsLowSpades() {
        let hand = cards("Qs 3s Ah Kh 2c 3c 4c 5c 2d 3d 4d 5d 6d")
        let bullets = Coach.passReasons(cards("Qs Ah Kh"), hand: hand)
        #expect(bullets.first == "Q♠: with only 1 low spade to protect it, you could be forced to take it.")
        #expect(bullets.last == "A♥ and K♥: high hearts win tricks that are full of points.")
    }

    @Test func passReasonsForSingleCardsAndPartialSuits() {
        let hand = cards("Ad Kd 3d 9c 2c 3c 4c 2s 3s 4s 2h 3h 4h")
        #expect(Coach.passReasons(cards("Ad Kd"), hand: hand)
            == ["A♦ and K♦: high cards win tricks you'd rather lose."])
        #expect(Coach.passReasons(cards("3d"), hand: cards("3d 9c"))
            == ["3♦: short-suits you in diamonds, so you can play any card when diamonds are led."])
        #expect(Coach.passReasons(cards("9c"), hand: hand)
            == ["9♣: gets you closer to running out of clubs."])
    }

    @Test func passHintNamesTheCardsHighestSuitFirst() {
        var rng = SeededRNG(seed: 1)
        let hint = Coach.passHint(state: GameState(seed: 8), seat: 0, rng: &rng)!
        #expect(hint.reason.hasPrefix("Pass the "))
        #expect(hint.reason.hasSuffix("."))
        #expect(!hint.details.isEmpty)
    }

    /// Every hint in a few real hands reads as plain sentences: no semicolons, no sentence starting with a number.
    @Test(arguments: 0..<UInt64(4))
    func hintsReadAsPlainSentences(seed: UInt64) throws {
        var state = GameState(seed: seed)
        var rng = SeededRNG(seed: seed)
        let quick = SearchBot(minSamples: 8, maxSamples: 8, timeBudget: nil)
        var texts: [String] = []
        if let pass = Coach.passHint(state: state, seat: 0, rng: &rng) { texts += [pass.reason] + pass.details }
        for seat in 0..<4 {
            try state.apply(.pass(seat: seat, cards: SolidBot().choosePass(state: state, seat: seat, rng: &rng)))
        }
        while state.phase == .playing, let seat = state.turn {
            if let hint = Coach.playHint(state: state, seat: seat, names: names, rng: &rng, search: quick) {
                texts += [hint.reason] + hint.details
            }
            try state.apply(.play(seat: seat, card: SolidBot().choosePlay(state: state, seat: seat, rng: &rng)))
        }
        for text in texts {
            #expect(!text.contains(";"), "\(text)")
            // A bullet may start with a card ("9♣: …"), but not with a bare number ("6 higher…").
            let leadingNumber = text.prefix { $0.isNumber }
            #expect(leadingNumber.isEmpty || text.dropFirst(leadingNumber.count).first != " ", "\(text)")
            #expect(!text.contains("  "), "\(text)")
            #expect(text.last.map { ".!)".contains($0) } ?? false, "\(text)")
            // Players don't know the coach simulates hands; don't talk about it.
            for jargon in ["played this hand out", "came out", "simulat", "samples"] {
                #expect(!text.contains(jargon), "\(text)")
            }
        }
    }
}
