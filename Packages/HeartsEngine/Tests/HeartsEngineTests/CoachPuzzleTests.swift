import Testing
@testable import HeartsEngine

/// Positions where strong players agree on the right card. The coach must find an acceptable card
/// and give a reason that names the idea. When a player disagrees with a hint, add the position here.
@Suite("Coach puzzles")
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

    // MARK: - Reported from the app (GitHub issues)

    /// Deals these exact hands (seat 0 first, as they were after the pass) and plays `plays` in order.
    private func exact(_ hands: [String], plays: [(Int, String)], turn: Int = 0) throws -> GameState {
        var state = GameState(seed: 1)
        state.debugSetHands(hands.map(c))
        for (who, card) in plays { try state.apply(.play(seat: who, card: c(card)[0])) }
        #expect(state.turn == turn, "puzzle should end on seat \(turn)'s move")
        return state
    }

    /// The first hand of issues #1 and #2 (Leo, seat 2, holds the Q♠ and A♠).
    private let reportedHandOne = [
        "10c 3c 7c 9c 2s 6s Ks 2h 5h 6h 9h Qh Ah",
        "2c 8c Jc Qc Kc 3d 8d 9d Kd Ad 4s 5s 9s",
        "4c Ac 4d Qd 7s 8s Js Qs As 3h 8h 10h Jh",
        "6c 5c 2d 5d 6d 7d 10d Jd 3s 10s 4h 7h Kh",
    ]

    /// Issue #1: leading the K♠ on trick 2 was hinted as "probably wins, no points so far". With the
    /// Q♠ still out, whoever holds her drops her on it for free. The playouts used to duck with
    /// another spade instead, so the search thought the K♠ was safe.
    @Test func dontLeadTheKingOfSpadesWhileTheQueenIsOut() throws {
        let state = try exact(reportedHandOne, plays: [(1, "2c"), (2, "4c"), (3, "6c"), (0, "10c")])
        for seed: UInt64 in [1, 2, 3] {
            let h = hint(state, seed: seed)
            #expect(h.cards[0] != Card(.king, .spades), "hinted \(h.cards) — \(h.reason)")
            #expect(!h.reason.contains("K♠"), "\(h.reason)")
        }
        var rng = SeededRNG(seed: 1)
        let analysis = search.analyze(state: state, seat: 0, rng: &rng)
        let king = try #require(analysis.cards.first { $0.card == Card(.king, .spades) })
        #expect(king.takesQueen > 0.8, "leading the K♠ should usually eat the Q♠ (\(king.takesQueen))")
        #expect(!analysis.closeToBest().contains { $0.card == king.card })
    }

    /// Whoever holds the Q♠ drops it on a winning K♠ or A♠ in the playouts, rather than ducking.
    @Test func playoutsDropTheQueenOnAHighSpade() throws {
        let state = try exact(reportedHandOne, plays: [(1, "2c"), (2, "4c"), (3, "6c"), (0, "10c"),
                                                       (0, "Ks"), (1, "4s")], turn: 2)
        #expect(Rollout.choose(state, seat: 2) == .queenOfSpades)
    }

    /// If a high spade is ever the hint with the Q♠ out, don't call the trick pointless: say why now.
    @Test func aHighSpadeWithTheQueenOutWarnsAboutHer() throws {
        let state = try exact(reportedHandOne, plays: [(1, "2c"), (2, "4c"), (3, "6c"), (0, "10c")])
        let king = CardAnalysis(card: Card(.king, .spades), value: 0, expectedPoints: 0, takesQueen: 0, winsTrick: 0.95)
        let principles = Principles.detect(state: state, seat: 0, names: names)
        #expect(Coach.reasonFor(king, principles: principles, state: state)
            == "Lead the K♠ to get rid of it now. Kept for later, it could still catch the Q♠.")
        #expect(principles.contains { $0.kind == .highSpadeUnderQueen && $0.cards == [Card(.king, .spades)] && $0.priority < 0 })
        // A low spade or a club isn't bait.
        #expect(!principles.contains { $0.kind == .highSpadeUnderQueen && $0.cards.contains(Card(.two, .spades)) })
        // Following a spade lead the same way, but not when you play last or can't win.
        let tracker = CardTracker(state: state, seat: 0)
        #expect(Principles.queenCanLand(on: Card(.king, .spades), state: state, tracker: tracker))
        #expect(!Principles.queenCanLand(on: Card(.six, .spades), state: state, tracker: tracker))
    }

    /// Issue #2: "go for the moon, lead the A♥" with two low clubs still in hand (J♣ Q♣ K♣ out) and no
    /// spades to win the Q♠ with. The playout defenders threw their K♥ under the A♥ and their high
    /// clubs on your tricks, handing you the moon. Real defenders keep their stoppers.
    @Test func noMoonWithLowClubsAndNoWayToWinTheQueen() throws {
        let state = try exact(reportedHandOne, plays: [
            (1, "2c"), (2, "4c"), (3, "6c"), (0, "10c"),
            (0, "6s"), (1, "5s"), (2, "8s"), (3, "10s"),
            (3, "5c"), (0, "9c"), (1, "8c"), (2, "Ac"),
            (2, "7s"), (3, "3s"), (0, "2s"), (1, "4s"),
            (2, "Js"), (3, "4h"), (0, "Ks"), (1, "9s"),
        ])
        #expect(Moon.isWorthConsidering(state: state, seat: 0))
        for seed: UInt64 in [1, 2, 3] {
            let h = hint(state, seed: seed)
            #expect(!h.reason.contains("moon"), "\(h.reason)")
            #expect(!h.details.contains { $0.contains("shoot the moon anymore") }, "\(h.details)")
        }
        var rng = SeededRNG(seed: 1)
        let moon = search.analyze(state: state, seat: 0, rng: &rng, shooter: 0)
        let odds = moon.cards.map(\.ownMoon).max() ?? 1
        #expect(odds < 0.1, "the moon is all but impossible here (\(odds))")
    }

    /// Issue #3: "Play the Q♦ now…" while holding the A♦ too (K♦ out). Cash the sure winner first; the
    /// Q♦ keeps its chance to lose to the K♦ on a later, riskier diamond trick.
    @Test func cashTheAceBeforeTheQueen() throws {
        let state = try exact([
            "Ac 4d 6d Qd Ad 5s 8s 9s 10s Qs Ks Qh Kh",
            "2c 4c 8c 10c Jc 2d 8d 10d 3s 5h 8h 9h Jh",
            "Kc 3c 6c Qc 3d 5d 7d Jd 4s As 2h 6h Ah",
            "5c 7c 9c 9d Kd 2s 6s 7s Js 3h 4h 7h 10h",
        ], plays: [(1, "2c"), (2, "Kc"), (3, "5c"), (0, "Ac")])
        for seed: UInt64 in [1, 2, 3] {
            let h = hint(state, seed: seed)
            #expect(h.cards == [Card(.ace, .diamonds)], "hinted \(h.cards) — \(h.reason)")
            #expect(h.reason == "Play the A♦ now, while everyone still has diamonds and can't dump points on it. Keep the Q♦ for later: it can still lose to the K♦ then.")
            #expect(!h.details.contains { $0.contains("Q♦") }, "\(h.details)")
        }
    }

    /// The hand of issues #4–#6 (Leo, seat 2, holds the Q♠; Kai has the A♠ and is short in diamonds).
    private let reportedHandFive = [
        "4c 7c 8c 10c Jc Kc 2d 6d Qd Ad 3s Ks 5h",
        "2c 9c 3d 7d 8d 10d 2s 4s 10s Js 2h 3h 4h",
        "6c Qc 4d 5d Jd 5s 6s 8s 9s Qs 7h 9h 10h",
        "3c 5c Ac 9d Kd 7s As 6h 8h Jh Qh Kh Ah",
    ]
    private let handFiveTricks: [(Int, String)] = [
        (1, "2c"), (2, "6c"), (3, "5c"), (0, "Kc"),
        (0, "Ad"), (1, "10d"), (2, "Jd"), (3, "Kd"),
        (0, "Qd"), (1, "8d"), (2, "5d"), (3, "9d"),
    ]

    /// Issue #4: last to play on the first trick, the coach said duck with the 4♣. No points can be
    /// played on the first trick, so winning it with the K♣ is free and sheds a dangerous club.
    @Test func winTheFirstTrickWithYourHighestClubWhenLast() throws {
        let state = try exact(reportedHandFive, plays: Array(handFiveTricks.prefix(3)))
        for seed: UInt64 in [1, 2, 3, 4, 5, 6] {
            let h = hint(state, seed: seed)
            #expect(h.cards == [Card(.king, .clubs)], "seed \(seed): hinted \(h.cards) — \(h.reason)")
            #expect(h.reason == "No points can be played on the first trick and you play last, so win it with the K♣ and get rid of a high card.")
            #expect(!h.details.contains { $0.contains("Close call") }, "\(h.details)")
        }
    }

    /// The free first trick only stretches so far: a card the search rates far worse still loses.
    @Test func theFirstTrickToleranceIsLimited() throws {
        let state = try exact(reportedHandFive, plays: Array(handFiveTricks.prefix(3)))
        let rule = try #require(Principles.detect(state: state, seat: 0, names: names).first { $0.kind == .winCleanTrickLast })
        #expect(rule.cards == [Card(.king, .clubs)] && rule.tolerance > 0 && rule.tolerance <= 2)
        // Later tricks get no extra room: the search's noise only.
        let later = try exact(reportedHandFive, plays: handFiveTricks + [(0, "2d"), (1, "3d"), (2, "4d"), (3, "As"),
                                                                       (2, "5s"), (3, "7s")])
        #expect(Principles.detect(state: later, seat: 0, names: names).allSatisfy { $0.tolerance == 0 })
    }

    /// Issue #5: "Also reasonable: getting rid of your short suit." named an idea, not a card, and the
    /// card it meant (the 6♦) is clearly worse here. Alternatives now name the card, and only when it's close.
    @Test func alternativesNameTheirCardAndOnlyWhenClose() throws {
        let state = try exact(reportedHandFive, plays: handFiveTricks)
        for seed: UInt64 in [1, 2, 3] {
            let h = hint(state, seed: seed)
            #expect(h.cards == [Card(.two, .diamonds)], "hinted \(h.cards) — \(h.reason)")
            #expect(!h.details.contains { $0.hasPrefix("Also") }, "\(h.details)")
        }
        #expect(PrincipleKind.voidShortSuit.alternative(Card(.six, .diamonds)) == "the 6♦, to start running out of diamonds")
        #expect(PrincipleKind.fishForQueen.alternative(Card(.three, .spades)) == "the 3♠, a low spade to flush out the Q♠")
        #expect(PrincipleKind.duck.alternative(Card(.three, .spades)) == nil)
    }

    /// Issue #6: "Play the K♠. It wins this trick, but the Q♠ is still out and could land on it."
    /// recommended the card and warned against it in one breath. The K♠ is right (only Maya is left to
    /// play; kept, it's a target for everyone), so the hint now says why.
    @Test func aHighSpadeHintSaysWhyNowIsTheTime() throws {
        let state = try exact(reportedHandFive, plays: handFiveTricks + [(0, "2d"), (1, "3d"), (2, "4d"), (3, "As"),
                                                                       (2, "5s"), (3, "7s")])
        var rng = SeededRNG(seed: 1)
        let analysis = SearchBot(minSamples: 1000, maxSamples: 1000, timeBudget: nil).analyze(state: state, seat: 0, rng: &rng)
        #expect(analysis.best.card == Card(.king, .spades))
        let king = try #require(analysis.cards.first { $0.card == Card(.king, .spades) })
        let principles = Principles.detect(state: state, seat: 0, names: names)
        let reason = Coach.reasonFor(king, principles: principles, state: state, names: names)
        #expect(reason == "Get rid of the K♠ now, while only Maya can drop the Q♠ on it. Kept for later, it could still catch the Q♠.")
        var kingHints = 0
        for seed: UInt64 in [1, 2, 3, 4] {
            let h = hint(state, seed: seed)
            #expect(!h.reason.contains("but the Q♠"), "\(h.reason)")
            if h.cards == [Card(.king, .spades)] { kingHints += 1; #expect(h.reason == reason) }
        }
        #expect(kingHints >= 2)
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
