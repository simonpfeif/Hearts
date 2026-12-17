/// A suggestion from the coach: which card(s) and why.
public struct Hint: Hashable, Sendable {
    public let cards: [Card]
    public let reason: String
}

/// A moment in a finished hand where another card would have saved points.
public struct Insight: Hashable, Sendable, Identifiable {
    public var id: Int { trickNumber * 100 + played.hashValue % 100 }
    /// 1-based trick number.
    public let trickNumber: Int
    public let played: Card
    public let better: Card
    /// Points you'd have saved by the end of the hand, playing it out the same way.
    public let pointsSaved: Int
    public let reason: String
}

/// The coach: live hints using the Expert search, plain-English reasons from rules of thumb,
/// and a post-hand review with perfect information.
public enum Coach {
    // MARK: Hints

    public static func playHint(state: GameState, seat: Int, names: [String], rng: inout SeededRNG,
                                search: SearchBot = SearchBot(minSamples: 24, maxSamples: 300, timeBudget: .milliseconds(300))) -> Hint? {
        let options = state.legalPlays(for: seat)
        guard !options.isEmpty else { return nil }
        let best = options.count == 1
            ? options[0]
            : search.evaluate(state: state, seat: seat, rng: &rng).min { $0.value < $1.value }!.card
        let reason = options.count == 1
            ? "It's your only legal card."
            : explain(card: best, state: state, seat: seat, names: names)
        return Hint(cards: [best], reason: reason)
    }

    public static func passHint(state: GameState, seat: Int, rng: inout SeededRNG) -> Hint? {
        guard state.phase == .passing else { return nil }
        let picks = SolidBot().choosePass(state: state, seat: seat, rng: &rng)
        let hand = state.hands[seat]
        let reasons = picks.sorted().reversed().map { "\($0) \(passReason($0, hand: hand, picks: picks))" }
        return Hint(cards: picks, reason: "Pass " + reasons.joined(separator: "; ") + ".")
    }

    static func passReason(_ card: Card, hand: [Card], picks: [Card]) -> String {
        let lowSpades = hand.filter { $0.suit == .spades && $0.rank < .queen }.count
        if card == .queenOfSpades { return "is risky with only \(lowSpades) low spade\(lowSpades == 1 ? "" : "s") to protect it" }
        if card.suit == .spades && card.rank > .queen { return "can get stuck catching the Q♠" }
        let suitLeft = hand.filter { $0.suit == card.suit && !picks.contains($0) }
        if suitLeft.isEmpty && card.suit != .hearts {
            return "empties your \(card.suit.symbol) so you can dump points when they're led"
        }
        if card.suit == .hearts { return "would win tricks full of points" }
        return "is a high card that wins tricks you'd rather lose"
    }

    // MARK: Explanations

    /// Why `card` is a good play right now, in one friendly sentence.
    public static func explain(card: Card, state: GameState, seat: Int, names: [String]) -> String {
        guard let trick = state.currentTrick else { return "" }
        let tracker = CardTracker(state: state, seat: seat)
        let hand = state.hands[seat]
        let points = trick.points(rules: state.rules)
        let suit = card.suit.symbol

        if let shooter = SharpBot.moonThreat(tracker), let w = TrickMath.winningCard(trick),
           card.suit == trick.leadSuit, card.rank > w.rank, trick.winner == shooter {
            return "\(names[shooter]) is going for the moon. Take this trick with the \(card) to stop them."
        }

        guard let lead = trick.leadSuit, let winner = TrickMath.winningCard(trick) else {
            // Leading.
            if card.suit == .spades && card.rank < .queen && tracker.queenOfSpadesOut && !hand.contains(.queenOfSpades) {
                return "Lead a low spade to smoke out the Q♠: whoever has it may be forced to play it."
            }
            let higher = tracker.unseen(in: card.suit).filter { $0.rank > card.rank }.count
            if card.suit == .hearts {
                return "Lead the \(card): \(higher) higher heart\(higher == 1 ? " is" : "s are") still out, so you probably won't win it."
            }
            if higher >= 2 {
                return "Lead the \(card): \(higher) higher \(suit) are still out, so someone else will probably win the trick."
            }
            return "The \(card) is your safest lead: it's least likely to win a trick with points."
        }

        if card.suit != lead {
            if card == .queenOfSpades { return "You're out of \(lead.symbol). Dump the Q♠ on someone else!" }
            if card.suit == .hearts { return "You're out of \(lead.symbol). Unload the \(card) now so you don't get stuck with it later." }
            if card.suit == .spades && card.rank > .queen && tracker.queenOfSpadesOut {
                return "You're out of \(lead.symbol). Get rid of the \(card) while you can: high spades can catch the Q♠."
            }
            return "You're out of \(lead.symbol). Shed a high card like the \(card)."
        }

        let isLast = trick.plays.count == 3
        if card.rank < winner.rank {
            let pts = points > 0 ? " It already has \(points) point\(points == 1 ? "" : "s") in it." : ""
            return "Duck under the \(winner) with the \(card) so you don't win the trick.\(pts)"
        }
        if isLast && points <= 0 {
            return "No points in this trick, so win it with the \(card) and get rid of a high card."
        }
        let lowest = hand.filter { $0.suit == lead }.min { $0.rank < $1.rank }
        if card == lowest {
            return "You can't get under the \(winner). Play your lowest \(suit) and hope someone goes higher."
        }
        return "You'll probably take this trick anyway, so use it to shed the \(card)."
    }

    // MARK: Post-hand review

    /// Replays a finished hand from `handStart` (the state before the first card) and finds your
    /// plays where another card would have saved at least `threshold` points, judged with every
    /// card known and the rest of the hand played out the same way for both choices.
    public static func review(handStart: GameState, tricks: [Trick], seat: Int, names: [String],
                              threshold: Int = 3, limit: Int = 3) -> [Insight] {
        var state = handStart
        var insights: [Insight] = []
        for (index, trick) in tricks.enumerated() {
            for play in trick.plays {
                if play.seat == seat {
                    let options = state.legalPlays(for: seat)
                    if options.count > 1 {
                        let outcomes = options.map { option -> (Card, Int) in
                            var sim = state
                            try! sim.apply(.play(seat: seat, card: option))
                            Rollout.finishHand(&sim)
                            return (option, sim.handHistory.last!.scoreDeltas[seat])
                        }
                        let actual = outcomes.first { $0.0 == play.card }!.1
                        let best = outcomes.min { $0.1 < $1.1 }!
                        if actual - best.1 >= threshold {
                            insights.append(Insight(
                                trickNumber: index + 1, played: play.card, better: best.0,
                                pointsSaved: actual - best.1,
                                reason: explain(card: best.0, state: state, seat: seat, names: names)))
                        }
                    }
                }
                try? state.apply(.play(seat: play.seat, card: play.card))
            }
        }
        return insights.sorted { $0.pointsSaved > $1.pointsSaved }.prefix(limit).sorted { $0.trickNumber < $1.trickNumber }
    }
}
