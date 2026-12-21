import Foundation
import Testing
@testable import HeartsEngine

/// Reports #7–#12 (GitHub issues), replayed from their saved positions in HintReports/.
@Suite("Reported hints #7–#12")
struct ReportedHintTests {
    private let search = SearchBot(minSamples: 160, maxSamples: 160, timeBudget: nil)

    private func report(_ issue: Int) throws -> HintReport {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "HintReports/issue-\(issue).md")
        return try #require(HintReportTests.report(fromIssueBody: String(contentsOf: url, encoding: .utf8)))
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
