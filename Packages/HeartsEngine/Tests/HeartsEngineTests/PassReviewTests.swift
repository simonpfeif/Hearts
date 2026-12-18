import Testing
@testable import HeartsEngine

/// The post-hand pass note: only a clear-cut weak pass (low cards that didn't short-suit you,
/// while high cards stayed in your hand).
@Suite("Pass review")
struct PassReviewTests {
    private let names = ["You", "Maya", "Leo", "Kai"]

    /// Always passes its three lowest cards (never the 2♣).
    struct LowPasser: Bot {
        func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
            Array(state.hands[seat].filter { $0 != .twoOfClubs }
                .sorted { $0.rank != $1.rank ? $0.rank < $1.rank : $0.suit < $1.suit }.prefix(3))
        }
        func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
            SolidBot().choosePlay(state: state, seat: seat, rng: &rng)
        }
    }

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

    /// Passes (you pass `mine` if given, else your bot's choice), plays the hand out, reviews it.
    private func review(state start: GameState, you: any Bot, mine: [Card]? = nil, seed: UInt64 = 1)
        -> (review: HandReview, start: GameState, end: GameState) {
        var state = start
        var rng = SeededRNG(seed: seed)
        let bots: [any Bot] = [you, SolidBot(), SolidBot(), SolidBot()]
        for seat in 0..<4 {
            let cards = seat == 0 ? (mine ?? you.choosePass(state: state, seat: 0, rng: &rng))
                                  : bots[seat].choosePass(state: state, seat: seat, rng: &rng)
            try! state.apply(.pass(seat: seat, cards: cards))
        }
        let handStart = state
        while state.phase == .playing, let seat = state.turn {
            try! state.apply(.play(seat: seat, card: bots[seat].choosePlay(state: state, seat: seat, rng: &rng)))
        }
        let review = Coach.reviewHand(handStart: handStart, tricks: state.completedTricks, seat: 0, names: names)
        return (review, handStart, state)
    }

    private func dealt(_ mine: String) -> GameState {
        let me = c(mine)
        var hands: [[Card]] = [me, [], [], []]
        for (i, card) in Card.fullDeck.filter({ !me.contains($0) }).enumerated() { hands[1 + i % 3].append(card) }
        var state = GameState(seed: 1)
        state.debugSetHands(hands, skipPassing: false)
        return state
    }

    @Test func theCoachsOwnPassIsNeverFlagged() {
        for seed in UInt64(0)..<60 {
            let r = review(state: GameState(seed: seed), you: SolidBot(), seed: seed)
            #expect(r.review.pass == nil, "seed \(seed): \(String(describing: r.review.pass))")
        }
    }

    @Test func lowCardsPassedWhileKeepingHighOnesIsCalledOut() throws {
        let state = dealt("2c 3c 4c 5c 6c 3d 4d 5d Qs As Ks Ah Kh")
        let r = review(state: state, you: SolidBot(), mine: c("3c 4c 3d"))
        let note = try #require(r.review.pass)
        #expect(note.headline == "Your pass")
        #expect(note.points[0] == "You passed the 3♣, 3♦ and 4♣ but kept the Q♠, A♥ and K♥. Passing high cards (or emptying a short suit) usually helps you more than passing low ones.")
        if note.points.count > 1 {
            #expect(note.points[1].hasPrefix("Passing the Q♠, A♥ and K♥ instead of the 3♣, 3♦ and 4♣ would likely have "))
        }
    }

    /// Passing low cards to empty a suit is a good pass: no note.
    @Test func shortSuitingWithLowCardsIsFine() {
        let state = dealt("2c 3c 4c 5c 6c 3d 4d Qs As Ks Ah Kh Qh")
        let r = review(state: state, you: SolidBot(), mine: c("3d 4d 3c"))
        #expect(r.review.pass == nil, "\(String(describing: r.review.pass))")
    }

    /// One low card is a judgment call: no note.
    @Test func oneLowCardIsNotEnough() {
        let state = dealt("2c 3c 4c 5c 6c 3d 4d 5d Qs As Ks Ah Kh")
        let r = review(state: state, you: SolidBot(), mine: c("3c Ah Kh"))
        #expect(r.review.pass == nil)
    }

    @Test func noPassNoNote() {
        var state = GameState(seed: 3)
        state.debugSetHands(state.hands)  // straight to play: nothing was passed
        let start = state
        var rng = SeededRNG(seed: 3)
        while state.phase == .playing, let seat = state.turn {
            try! state.apply(.play(seat: seat, card: SolidBot().choosePlay(state: state, seat: seat, rng: &rng)))
        }
        #expect(Coach.reviewHand(handStart: start, tricks: state.completedTricks, seat: 0, names: names).pass == nil)
    }

    /// Low passers get called out often; when the note names a result, it's honest about it.
    @Test func lowPassersAreCalledOutAndClaimsHoldUp() {
        var flagged = 0
        for seed in UInt64(0)..<60 {
            let r = review(state: GameState(seed: seed), you: LowPasser(), seed: seed)
            guard let note = r.review.pass else { continue }
            flagged += 1
            for line in note.points {
                #expect(!line.contains(";") && line.hasSuffix("."), "\(line)")
            }
            if let result = note.points.dropFirst().first {
                #expect(result.contains("would likely have"))
                if result.contains("kept the Q♠ off you") {
                    let tookQueen = r.end.completedTricks.contains { $0.winner == 0 && $0.cards.contains(.queenOfSpades) }
                    #expect(tookQueen, "can't keep the Q♠ off you if you didn't take it")
                    #expect(result.split(separator: "instead")[0].contains("♠"), "the Q♠ claim needs a spade in the swap")
                }
            }
        }
        #expect(flagged >= 20, "low passes should usually be called out (\(flagged)/60)")
    }
}
