import Foundation
import Testing
@testable import HeartsEngine

/// Reports #7–#19 (GitHub issues), replayed from their positions (embedded in ReportedPositions.swift).
@Suite("Reported hints #7–#19")
struct ReportedHintTests {
    private let search = SearchBot(minSamples: 160, maxSamples: 160, timeBudget: nil)

    private func report(_ issue: Int) throws -> HintReport {
        let base64 = try #require(ReportedPositions.base64[issue])
        let data = try #require(Data(base64Encoded: base64))
        return try JSONDecoder().decode(HintReport.self, from: data)
    }

    private func hint(_ issue: Int, seed: UInt64 = 1) throws -> Hint {
        let r = try report(issue)
        var rng = SeededRNG(seed: seed)
        return try #require(Coach.playHint(state: r.state, seat: r.seat, names: r.names, rng: &rng, search: search))
    }

    /// #7: you hold no hearts, so "the A♥ and 9♥ are still out" needs the why.
    @Test func moonLongShotWithNoHeartsSaysWhy() throws {
        let hint = try hint(7)
        let moon = try #require(hint.details.first { $0.contains("moon") })
        #expect(moon.contains("with no hearts of your own you'd need someone to throw them on your tricks"))
    }

    /// #8: the K♥ is right; the count includes Ruby's heart, and the reason isn't just "only 3 points".
    @Test func takingAHeartTrickOnPurposeExplainsWhy() throws {
        let hint = try hint(8)
        #expect(hint.cards.first == Card(.king, .hearts))
        #expect(hint.reason == "Play the K♥. It wins this trick, but it's 3 points so far, up to 4 points if Ruby adds a heart.")
        #expect(hint.details.contains("Your A♥ can't lose to another heart either, so you'll likely win a heart trick sooner or later anyway."))
        #expect(hint.details.contains { $0.hasPrefix("Ducking with the 4♥ costs you about") })
    }

    /// #9: the first trick is free from any seat, so shed the high club rather than "hope someone plays higher".
    @Test func theFirstTrickIsFreeFromAnySeat() throws {
        let hint = try hint(9)
        #expect(hint.cards.first == Card(.king, .clubs))
        #expect(hint.reason.contains("No points can be played on the first trick"))
        #expect(!hint.reason.contains("hope someone plays higher"))
    }

    /// #10: leading the A♥ picks up a heart from everyone who has one, not "only 1 point".
    @Test func leadingAHighHeartCountsTheFollowersHearts() throws {
        let hint = try hint(10)
        #expect(hint.cards.first == Card(.ace, .hearts))
        #expect(hint.reason.contains("up to 4 points"))
        #expect(!hint.reason.contains("only 1 point"))
        #expect(hint.details.contains { $0.hasPrefix("Any other card costs you about") })
    }

    /// #12: holding the Q♠, your K♠ can't catch her, so a high diamond is the card to shed.
    @Test func withTheQueenInHandShedAnotherSuitFirst() throws {
        let hint = try hint(12)
        #expect(hint.cards.first?.suit == .diamonds)
        #expect(!hint.cards.contains(Card(.king, .spades)))
    }

    /// #11: no "lead your own Q♠" (it relied on Maya playing the A♠ she really dumped on a diamond),
    /// and every claim says "probably".
    @Test func reviewDoesNotRelyOnCardsPlayedOutOfTheirRole() throws {
        let r = try report(11)
        let review = Coach.reviewHand(handStart: r.state, tricks: try #require(r.tricks), seat: r.seat, names: r.names)
        #expect(!review.insights.contains { $0.better == .queenOfSpades })
        #expect(review.insights.allSatisfy { $0.reason.contains("probably") })
    }

    /// #14: "the moon is off" was unclear; say plainly that you can't shoot the moon anymore.
    @Test func endOfTheMoonIsSaidPlainly() throws {
        let hint = try hint(14)
        #expect(hint.details.contains("You can't shoot the moon anymore: you can't win this trick, and the 5♥ is in it."))
        #expect(!hint.details.contains { $0.contains("moon is off") })
    }

    /// #15: the review blamed the 5♦ (trick 4) with hindsight, though the live coach recommended it.
    @Test func reviewDoesNotContradictWhatTheCoachSaidAtTheTime() throws {
        let r = try report(15)
        let review = Coach.reviewHand(handStart: r.state, tricks: try #require(r.tricks), seat: r.seat, names: r.names)
        #expect(!review.insights.contains { $0.trickNumber == 4 })
    }

    /// #16: holding the Q♠, nobody can drop it on you, so win the early diamond trick with the J♦.
    @Test func holdingTheQueenWinTheEarlyCleanTrick() throws {
        let hint = try hint(16)
        #expect(hint.cards.first == Card(.jack, .diamonds))
        #expect(hint.reason.hasPrefix("You hold the Q♠, so nobody can drop it on you."))
    }

    /// #17: a hand full of high cards: the safe pass stays the hint, with a moon pass as a bullet.
    @Test func aStrongHandMentionsTheMoonPass() throws {
        let r = try report(17)
        var rng = SeededRNG(seed: 1)
        let hint = try #require(Coach.passHint(state: r.state, seat: r.seat, rng: &rng))
        #expect(Set(hint.cards) == [Card(.ace, .spades), Card(.king, .spades), Card(.ace, .clubs)])
        let idea = try #require(hint.details.first { $0.hasPrefix("Moon idea:") })
        #expect(idea.contains("keep the high ones"))
        // An ordinary hand (few high cards) gets no moon idea.
        let plain = GameState(seed: 2)
        #expect(plain.phase == .passing)
        let seat = try #require((0..<4).min { a, b in
            plain.hands[a].filter { $0.rank >= .jack }.count < plain.hands[b].filter { $0.rank >= .jack }.count
        })
        let ordinary = try #require(Coach.passHint(state: plain, seat: seat, rng: &rng))
        #expect(!ordinary.details.contains { $0.hasPrefix("Moon idea:") })
    }

    /// #18: the hint was a moon play, so it says so.
    @Test func aMoonPlaySaysItsForTheMoon() throws {
        let hint = try hint(18)
        #expect(hint.reason.hasPrefix("Your hand is strong enough to shoot the moon."))
        #expect(hint.reason.contains("draw out the Q♣"))
    }

    /// #19: going for the moon, lead a spade nobody can beat (from the top), not the 9♠ the 10♠ beats.
    @Test func shootingTheMoonLeadFromTheTop() throws {
        let hint = try hint(19)
        #expect(hint.cards.first == Card(.ace, .spades))
        #expect(!hint.cards.contains(Card(.nine, .spades)))
        #expect(hint.reason.contains("Nobody can beat it, so you keep the lead and draw out everyone's spades."))
        #expect(!hint.reason.contains("can't throw points"))
    }

    // MARK: - The pieces

    @Test func aCardDumpedWhileVoidIsOnlyDumpedAgainInAReplay() {
        // Seat 1 really threw the A♠ on a diamond; following a spade lead, the replay won't use it.
        var state = GameState(seed: 4)
        state.debugSetHands([
            Card.fullDeck.filter { $0.suit == .clubs },
            [Card(.ace, .spades), Card(.three, .spades)] + Card.fullDeck.filter { $0.suit == .hearts }.prefix(11),
            Card.fullDeck.filter { $0.suit == .diamonds },
            Card.fullDeck.filter { $0.suit == .spades && $0.rank != .ace && $0.rank != .three } + [Card.fullDeck.filter { $0.suit == .hearts }.last!, Card.fullDeck.filter { $0.suit == .hearts }[11]],
        ])
        let discards: Set<Card> = [Card(.ace, .spades)]
        var sim = state
        // Seat 0 leads 2♣ (the only legal lead); seat 1 can't follow clubs, so the A♠ is a discard here: used.
        Coach.replay(&sim, plans: [[], [Card(.ace, .spades)], [], []], discards: discards)
        #expect(sim.completedTricks.first?.plays.first { $0.seat == 1 }?.card == Card(.ace, .spades))
    }

    @Test func heartTrickPointsCountWhoStillHasToFollow() throws {
        let r = try report(10)
        let leading = Coach.pointsText(r.state, adding: Card(.ace, .hearts), names: r.names)
        #expect(leading.text == "everyone who still has a heart must add one, so it can be up to 4 points.")
        let r8 = try report(8)
        let following = Coach.pointsText(r8.state, adding: Card(.king, .hearts), names: r8.names)
        #expect(following.text == "it's 3 points so far, up to 4 points if Ruby adds a heart.")
        // A trick that isn't hearts still only counts what's in it.
        let r9 = try report(9)
        #expect(Coach.pointsText(r9.state, adding: Card(.king, .clubs)).text == "there are no points in it so far.")
    }
}

