import Testing
@testable import HeartsEngine

/// Positions where strong players agree on the right card. The coach must find an acceptable card
/// and give a reason that names the idea. When a player disagrees with a hint, add the position here.
@Suite("Coach puzzles", .serialized)
struct CoachPuzzleTests {
    private let names = ["You", "Maya", "Leo", "Kai"]
    /// Fixed sample count and no time limit, so results don't depend on machine speed.
    private let search = SearchBot(minSamples: 160, maxSamples: 160, timeBudget: nil)

    private func c(_ text: String) -> [Card] {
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

    /// Deals `me` to seat 0 and `fixed` cards to the others, spreads the rest of the deck
    /// (keeping any `void` suits out of a seat), then plays `plays` in order.
    private func position(me: String, fixed: [Int: String] = [:], void: [Int: Set<Suit>] = [:],
                          plays: [(Int, String)]) throws -> GameState {
        var hands: [[Card]] = [c(me), [], [], []]
        for (seat, cards) in fixed { hands[seat] = c(cards) }
        let used = Set(hands.flatMap { $0 })
        var seat = 1
        for card in Card.fullDeck where !used.contains(card) {
            var tries = 0
            while hands[seat].count >= 13 || void[seat, default: []].contains(card.suit) {
                seat = seat % 3 + 1
                tries += 1
                precondition(tries < 4, "can't place \(card)")
            }
            hands[seat].append(card)
            seat = seat % 3 + 1
        }
        precondition(hands.allSatisfy { $0.count == 13 }, "bad deal \(hands.map(\.count))")
        var state = GameState(seed: 1)
        state.debugSetHands(hands)
        for (who, card) in plays { try state.apply(.play(seat: who, card: c(card)[0])) }
        #expect(state.turn == 0, "puzzle should end on your move")
        return state
    }

    private func hint(_ state: GameState, seed: UInt64 = 1) -> Hint {
        var rng = SeededRNG(seed: seed)
        return Coach.playHint(state: state, seat: 0, names: names, rng: &rng, search: search)!
    }

    // MARK: - Puzzles

    /// The reported case: you won trick 1 and hold no Q/K/A♠. Fish for the queen with a low spade.
    @Test func fishForTheQueenWithALowSpade() throws {
        let state = try position(
            me: "Ac 9c 4c 3s 5s 8s Ad Kd 6d 3d 4h 7h 10h",
            fixed: [1: "2c", 2: "5c", 3: "7c"],
            plays: [(1, "2c"), (2, "5c"), (3, "7c"), (0, "Ac")])
        let h = hint(state)
        #expect(Set(c("3s 5s 8s")).contains(h.cards[0]), "hinted \(h.cards) — \(h.reason)")
        #expect(h.reason.contains("Q♠"))
    }

    @Test func dumpTheQueenWhenVoid() throws {
        let state = try position(
            me: "4c 6c Qs 2s 3s 2h 3h 4h 5h 6h 7h 8h 9h",
            fixed: [1: "2c", 2: "Ac 5d", 3: "3c 6d"],
            plays: [(1, "2c"), (2, "Ac"), (3, "3c"), (0, "4c"), (2, "5d"), (3, "6d")])
        let h = hint(state)
        #expect(h.cards == [.queenOfSpades], "hinted \(h.cards) — \(h.reason)")
        #expect(h.reason.contains("Q♠"))
    }

    @Test func dropTheQueenOnTheKing() throws {
        let state = try position(
            me: "4c 6c Qs 3s 4s 2d 3d 4d 2h 3h 4h 5h 6h",
            fixed: [1: "2c", 2: "3c", 3: "Ac Ks"],
            plays: [(1, "2c"), (2, "3c"), (3, "Ac"), (0, "4c"), (3, "Ks")])
        let h = hint(state)
        #expect(h.cards == [.queenOfSpades], "hinted \(h.cards) — \(h.reason)")
        #expect(h.reason.contains("K♠"))
    }

    @Test func keepTheQueenUnderALowSpade() throws {
        let state = try position(
            me: "4c 6c Qs 2s 5s 7s 2d 3d 4d 2h 3h 4h 5h",
            fixed: [1: "2c", 2: "3c", 3: "Ac 9s"],
            plays: [(1, "2c"), (2, "3c"), (3, "Ac"), (0, "4c"), (3, "9s")])
        let h = hint(state)
        #expect(Set(c("2s 5s 7s")).contains(h.cards[0]), "hinted \(h.cards) — \(h.reason)")
    }

    @Test func lastOnACleanTrickWinsHigh() throws {
        let state = try position(
            me: "2c 3c 4c Kd 10d 2s 3s 4s 5s 2h 3h 4h 5h",
            fixed: [1: "Ac 5d", 2: "5c 6d", 3: "6c 7d"],
            plays: [(0, "2c"), (1, "Ac"), (2, "5c"), (3, "6c"), (1, "5d"), (2, "6d"), (3, "7d")])
        let h = hint(state)
        #expect(h.cards[0] == Card(.king, .diamonds), "hinted \(h.cards) — \(h.reason)")
    }

    @Test func emptyAShortSuit() throws {
        let state = try position(
            me: "Ac Kc Qs 4s 5s 2d 5d 8d 9d 2h 3h 4h 5h",
            fixed: [1: "2c", 2: "3c", 3: "4c"],
            plays: [(1, "2c"), (2, "3c"), (3, "4c"), (0, "Ac")])
        let h = hint(state)
        #expect(Set(c("Kc 2d")).contains(h.cards[0]), "hinted \(h.cards) — \(h.reason)")
    }

    @Test func dontLeadIntoAKnownVoid() throws {
        let state = try position(
            me: "2c 5c 6c 7c Ad Kd 4d 6d 4s 5s 2h 3h 4h",
            fixed: [1: "Ac 2d", 2: "3c Js", 3: "4c 3d"],
            void: [2: [.diamonds]],
            plays: [(0, "2c"), (1, "Ac"), (2, "3c"), (3, "4c"),
                    (1, "2d"), (2, "Js"), (3, "3d"), (0, "Ad")])
        let h = hint(state)
        #expect(h.cards[0].suit != .diamonds, "hinted \(h.cards) — \(h.reason)")
    }

    // MARK: - Behavior

    @Test func sameSeedSameHint() throws {
        let state = try position(
            me: "Ac 9c 4c 3s 5s 8s Ad Kd 6d 3d 4h 7h 10h",
            fixed: [1: "2c", 2: "5c", 3: "7c"],
            plays: [(1, "2c"), (2, "5c"), (3, "7c"), (0, "Ac")])
        #expect(hint(state, seed: 9) == hint(state, seed: 9))
    }

    @Test func equivalentCardsAreGrouped() throws {
        let state = try position(
            me: "Ac 9c 4c 3s 5s 8s Ad Kd 6d 3d 4h 7h 10h",
            fixed: [1: "2c", 2: "5c", 3: "7c"],
            plays: [(1, "2c"), (2, "5c"), (3, "7c"), (0, "Ac")])
        let options = state.legalPlays(for: 0)
        #expect(Set(Coach.equivalents(of: Card(.king, .diamonds), among: options, state: state)) == Set(c("Ad Kd")))
        #expect(Coach.equivalents(of: Card(.six, .diamonds), among: options, state: state) == c("6d"))
        // 4♣ and 9♣ touch only if 5–8♣ are gone: 5♣ and 7♣ are, 6♣ and 8♣ aren't.
        #expect(Coach.equivalents(of: Card(.four, .clubs), among: options, state: state) == c("4c"))
    }

    @Test func queenNeverGroupedWithNeighbors() {
        var state = GameState(seed: 1)
        state.debugSetHands([c("Js Qs Ks 2c 3c 4c 5c 6c 7c 8c 9c 10c Jc"),
                             c("2s 3s 4s 5s 6s 7s 8s 9s 10s As Qc Kc Ac"),
                             Card.fullDeck.filter { $0.suit == .diamonds },
                             Card.fullDeck.filter { $0.suit == .hearts }])
        #expect(Coach.equivalents(of: .queenOfSpades, among: c("Js Qs Ks"), state: state) == [.queenOfSpades])
    }

    /// Reported (screenshot): playing last with only higher cards, the hint said it "will probably win".
    /// It's certain: say so, and say what the trick is worth instead of "a cheap trick".
    @Test func lastToPlayWithOnlyWinnersIsCertain() throws {
        let state = try position(
            me: "3c 6c 7c 2s 3s 4s 5s 6s 7s 8s 9s 10s Js",
            fixed: [1: "Kc 4c", 2: "2c 5c", 3: "2d 2h"], void: [3: [.clubs]],
            plays: [(2, "2c"), (3, "2d"), (0, "3c"), (1, "Kc"), (1, "4c"), (2, "5c"), (3, "2h")])
        let six = CardAnalysis(card: c("6c")[0], value: 0, expectedPoints: 1, takesQueen: 0, winsTrick: 1)
        #expect(Coach.certainlyWins(c("6c")[0], state: state))
        #expect(Coach.reasonFor(six, principles: [], state: state)
            == "You can't avoid winning this trick, so play the 6♣. It's only 1 point.")
        let h = hint(state)
        #expect(h.reason.hasPrefix("You can't avoid winning this trick, so play the "), "\(h.reason)")
        #expect(!h.reason.contains("probably") && !h.reason.contains("cheap"))
    }

    @Test func aSureWinnerThatYouCouldAvoidSaysWinsNotProbably() throws {
        // You win trick 1 with the A♣ and lead. The A♦ can't be beaten; the 3♦ can.
        let state = try position(me: "Ac Ad 3d 2s 3s 4s 5s 6s 7s 8s 9s 10s Js", fixed: [1: "2c", 2: "3c", 3: "4c"],
                                 plays: [(1, "2c"), (2, "3c"), (3, "4c"), (0, "Ac")])
        // You won trick 1 and lead now; the A♦ is the top diamond.
        let lead = CardAnalysis(card: c("Ad")[0], value: 0, expectedPoints: 0, takesQueen: 0, winsTrick: 1)
        #expect(Coach.certainlyWins(c("Ad")[0], state: state))
        #expect(!Coach.certainlyWins(c("3d")[0], state: state))
        #expect(Coach.reasonFor(lead, principles: [], state: state)
            == "Play the A♦. It wins this trick, and there are no points in it so far.")
    }

    @Test func reasonNeverPromisesLosingATrickYouUsuallyWin() {
        let duck = Principle(kind: .safeLowLead, cards: [Card(.nine, .diamonds)], priority: 50) { _ in
            "someone else will probably win the trick"
        }
        let likelyWin = CardAnalysis(card: Card(.nine, .diamonds), value: 0, expectedPoints: 2.4,
                                     takesQueen: 0.1, winsTrick: 0.8)
        let text = Coach.reasonFor(likelyWin, principles: [duck])
        #expect(!text.contains("someone else"))
        #expect(text.contains("probably win this trick"))
        let likelyLose = CardAnalysis(card: Card(.nine, .diamonds), value: 0, expectedPoints: 1,
                                      takesQueen: 0, winsTrick: 0.2)
        #expect(Coach.reasonFor(likelyLose, principles: [duck]).contains("someone else"))
    }

    @Test func analysisStatisticsAreConsistent() throws {
        let state = try position(
            me: "Ac 9c 4c 3s 5s 8s Ad Kd 6d 3d 4h 7h 10h",
            fixed: [1: "2c", 2: "5c", 3: "7c"],
            plays: [(1, "2c"), (2, "5c"), (3, "7c"), (0, "Ac")])
        var rng = SeededRNG(seed: 3)
        let analysis = SearchBot(minSamples: 40, maxSamples: 40, timeBudget: nil).analyze(state: state, seat: 0, rng: &rng)
        #expect(analysis.samples == 40)
        #expect(analysis.cards.map(\.card) == state.legalPlays(for: 0))
        for card in analysis.cards {
            #expect((0...1).contains(card.winsTrick))
            #expect((0...1).contains(card.takesQueen))
            #expect((0...26).contains(card.expectedPoints))
        }
        // Leading the A♦ on trick 2 always wins it.
        #expect(analysis.cards.first { $0.card == Card(.ace, .diamonds) }?.winsTrick == 1)
        #expect(analysis.closeToBest().contains { $0.card == analysis.best.card })
        #expect(analysis.standardError(analysis.best.card, versus: analysis.best.card) == 0)
    }
}
