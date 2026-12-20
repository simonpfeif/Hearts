/// Shooting the moon: one player takes all 13 hearts and the Q♠ (the 14 "penalty cards").
/// The J♦ bonus, when played, doesn't count either way.
public enum Moon {
    public static let penaltyCardCount = 14

    /// Penalty cards each seat has taken in completed tricks.
    public static func penaltyTaken(_ tricks: [Trick]) -> [Int] {
        var taken = [0, 0, 0, 0]
        for trick in tricks where trick.isComplete {
            taken[trick.winner!] += trick.cards.filter(\.isPenalty).count
        }
        return taken
    }

    /// True while `seat` can still shoot the moon: nobody else has taken a penalty card.
    /// (Penalty cards in the unfinished trick still go to whoever wins it.)
    public static func isAlive(for seat: Int, tricks: [Trick]) -> Bool {
        tricks.allSatisfy { trick in
            !trick.isComplete || trick.winner == seat || !trick.cards.contains(where: \.isPenalty)
        }
    }

    /// How a moon shot ended: the first trick someone else took with a penalty card in it.
    public struct Stop: Hashable, Sendable {
        /// 0-based index into the hand's tricks.
        public let trickIndex: Int
        public let winner: Int
        /// The card that won the trick.
        public let winningCard: Card
        /// The penalty cards that went to the winner.
        public let penaltyCards: [Card]
        /// Seats that threw a penalty card on it without following suit.
        public let discarders: [Int]
    }

    /// The trick that ended `seat`'s moon shot, if one did.
    public static func stop(for seat: Int, tricks: [Trick]) -> Stop? {
        for (index, trick) in tricks.enumerated() where trick.isComplete {
            guard let winner = trick.winner, winner != seat else { continue }
            let penalty = trick.cards.filter(\.isPenalty)
            guard !penalty.isEmpty, let lead = trick.leadSuit else { continue }
            let winning = trick.plays.first { $0.seat == winner }!.card
            let discarders = trick.plays.filter { $0.card.isPenalty && $0.card.suit != lead }.map(\.seat)
            return Stop(trickIndex: index, winner: winner, winningCard: winning,
                        penaltyCards: penalty.sorted { a, b in
                            a == .queenOfSpades || (b != .queenOfSpades && a.rank > b.rank)
                        }, discarders: discarders)
        }
        return nil
    }

    /// An opponent of `seat` who has taken every penalty card so far, and enough of them that a
    /// moon shot is a real danger. Nil once every penalty card is already theirs (nothing left to stop).
    public static func threat(state: GameState, against seat: Int) -> Int? {
        let taken = penaltyTaken(state.completedTricks)
        let takers = (0..<4).filter { taken[$0] > 0 }
        guard takers.count == 1, let shooter = takers.first, shooter != seat else { return nil }
        let hasQueen = state.completedTricks.contains { $0.winner == shooter && $0.cards.contains(.queenOfSpades) }
        guard taken[shooter] >= 5 || (hasQueen && taken[shooter] >= 4) else { return nil }
        guard taken[shooter] < penaltyCardCount else { return nil }
        return shooter
    }

    /// Why the trick in play ends `seat`'s moon shot whatever they do, or nil if it doesn't (yet).
    /// It does when `seat` can't win it and a point card is in it, or every card they could play is one.
    static func endsThisTrick(state: GameState, seat: Int) -> String? {
        guard state.turn == seat, let trick = state.currentTrick, let lead = trick.leadSuit,
              let winner = TrickMath.winningCard(trick) else { return nil }
        let options = state.legalPlays(for: seat)
        guard !options.contains(where: { $0.suit == lead && $0.rank > winner.rank }) else { return nil }
        let points = trick.cards.filter(\.isPenalty).sorted { a, b in
            a == .queenOfSpades || (b != .queenOfSpades && a.rank > b.rank)
        }
        if !points.isEmpty { return "you can't win this trick, and the \(listed(points)) \(points.count == 1 ? "is" : "are") in it" }
        if options.allSatisfy(\.isPenalty) { return "you can't win this trick, and every card you could play is a point card" }
        return nil
    }

    /// Whether `seat` is far enough into a moon shot (or holds a strong enough hand) that the coach
    /// should weigh going for it. Cheap; the search decides whether it's actually worth it.
    public static func isWorthConsidering(state: GameState, seat: Int) -> Bool {
        guard state.phase == .playing, isAlive(for: seat, tricks: state.completedTricks),
              endsThisTrick(state: state, seat: seat) == nil else { return false }
        let taken = penaltyTaken(state.completedTricks)[seat]
        if taken >= penaltyCardCount { return false } // already shot it: nothing left to decide
        if taken >= 2 { return true }
        return couldShoot(state.hands[seat])
    }

    /// A hand with a real moon shot in it: the A♥ with high hearts and plenty of them, or a moonish hand.
    static func couldShoot(_ hand: [Card]) -> Bool {
        let hearts = hand.filter { $0.suit == .hearts }
        let topHearts = hearts.filter { $0.rank >= .queen }.count
        if hearts.contains(Card(.ace, .hearts)) && topHearts >= 2 && hearts.count >= 5 { return true }
        return looksMoonish(hand)
    }

    /// A hand that tempts a moon shot: lots of hearts, with high ones.
    static func looksMoonish(_ hand: [Card]) -> Bool {
        let hearts = hand.filter { $0.suit == .hearts }
        return hearts.count >= 6 && hearts.filter { $0.rank >= .queen }.count >= 2
    }

    /// Hearts higher than any heart `seat` holds that are still out with other players (best first).
    static func missingTopHearts(state: GameState, seat: Int) -> [Card] {
        let mine = state.hands[seat].filter { $0.suit == .hearts }
        let myTop = mine.map(\.rank).max()
        let played = Set(state.playedCards)
        return Card.fullDeck
            .filter { card in
                card.suit == .hearts && !played.contains(card) && !mine.contains(card)
                    && (myTop.map { card.rank > $0 } ?? true)
            }
            .sorted { $0.rank > $1.rank }
    }
}

/// Playout policies for moon shots, used by the coach's search when it weighs a moon shot
/// (yours or an opponent's). The CPU players' own search keeps the plain playout.
enum MoonPolicy {
    /// Cards still held by other players, from `seat`'s point of view (no peeking: only what's been played).
    private static func outstanding(_ suit: Suit, state: GameState, seat: Int) -> [Card] {
        let played = Set(state.playedCards)
        let mine = Set(state.hands[seat])
        return Card.fullDeck.filter { $0.suit == suit && !played.contains($0) && !mine.contains($0) }
    }

    /// Higher than every card of its suit still out: it wins any trick led in its suit.
    static func isBoss(_ card: Card, state: GameState, seat: Int) -> Bool {
        outstanding(card.suit, state: state, seat: seat).allSatisfy { $0.rank < card.rank }
    }

    /// The shooter: win every trick with points in it, never give away a penalty card.
    static func shoot(_ state: GameState, seat: Int) -> Card {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return options[0] }
        let trick = state.currentTrick!
        let byRank: (Card, Card) -> Bool = { $0.rank < $1.rank }

        guard let lead = trick.leadSuit, let winner = TrickMath.winningCard(trick) else {
            // Leading: cash sure winners (hearts first once allowed, to pull everyone's hearts in),
            // otherwise the top card of the longest suit.
            let bosses = options.filter { isBoss($0, state: state, seat: seat) }
            if let heart = bosses.filter({ $0.suit == .hearts }).max(by: byRank) { return heart }
            if let boss = bosses.max(by: byRank) { return boss }
            let longest = Suit.allCases.max { a, b in
                options.filter { $0.suit == a }.count < options.filter { $0.suit == b }.count
            }!
            return options.filter { $0.suit == longest }.max(by: byRank)!
        }
        if options[0].suit == lead {
            let winners = options.filter { $0.rank > winner.rank }
            if winners.isEmpty {
                // Can't win it: never hand over the Q♠ yourself.
                let keep = options.filter { $0 != .queenOfSpades }
                return (keep.isEmpty ? options : keep).min(by: byRank)!
            }
            // Last to play: the cheapest winner does. Otherwise the highest, to hold off later players.
            return trick.plays.count == 3 ? winners.min(by: byRank)! : winners.max(by: byRank)!
        }
        // Void: throw away your least useful non-point card.
        let safe = options.filter { !$0.isPenalty }
        return (safe.isEmpty ? options : safe).min(by: byRank)!
    }

    /// A defender who has noticed the moon shot: take a point trick from the shooter when possible,
    /// and never feed them points.
    static func defend(_ state: GameState, seat: Int, shooter: Int) -> Card {
        let options = state.legalPlays(for: seat)
        if options.count == 1 { return options[0] }
        let trick = state.currentTrick!
        let byRank: (Card, Card) -> Bool = { $0.rank < $1.rank }
        guard let lead = trick.leadSuit, let winner = TrickMath.winningCard(trick), let winnerSeat = trick.winner else {
            // Leading: a heart nobody can beat takes a point and ends the moon.
            if let heart = options.filter({ $0.suit == .hearts && isBoss($0, state: state, seat: seat) }).max(by: byRank) {
                return heart
            }
            // Lead a suit the shooter has run out of: they can't win it, and may have to throw a heart.
            let tracker = CardTracker(state: state, seat: seat)
            let shooterVoids = tracker.voids[shooter]
            if let low = options.filter({ shooterVoids.contains($0.suit) && $0.suit != .hearts }).min(by: byRank) {
                return low
            }
            return Rollout.choose(state, seat: seat)
        }
        if options[0].suit == lead {
            guard winnerSeat == shooter else { return Rollout.choose(state, seat: seat) }
            if trick.cards.contains(where: \.isPenalty),
               let steal = options.filter({ $0.rank > winner.rank }).min(by: byRank) {
                return steal
            }
            // The shooter is winning it anyway: follow with your lowest card and keep the high ones,
            // the cards that can still beat them later. (Never the Q♠: that would hand it over.)
            let keep = options.filter { $0 != .queenOfSpades }
            return (keep.isEmpty ? options : keep).min(by: byRank)!
        }
        if winnerSeat == shooter {
            // No point cards for the shooter, and keep your high cards: they're what can still win a
            // trick from them (a high club when the shooter has to lead a low one).
            let safe = options.filter { !$0.isPenalty }
            if let low = safe.min(by: byRank) { return low }
        }
        // Someone else is winning: the plain policy dumps the Q♠ or a heart there, which spoils the moon.
        return Rollout.choose(state, seat: seat)
    }
}

extension Rollout {
    /// Plays the hand out with `shooter` (if any) going for the moon. Once anyone else takes a
    /// penalty card the shot is over and everyone plays normally. Until then the others defend from
    /// the start: strong opponents do, and a coach that assumes weaker ones would oversell the moon.
    static func finishHand(_ state: inout GameState, shooter: Int?) {
        guard let shooter else { finishHand(&state); return }
        while state.phase == .playing, let seat = state.turn {
            let card: Card
            if Moon.isAlive(for: shooter, tricks: state.completedTricks) {
                if seat == shooter {
                    card = MoonPolicy.shoot(state, seat: seat)
                } else {
                    card = MoonPolicy.defend(state, seat: seat, shooter: shooter)
                }
            } else {
                card = choose(state, seat: seat)
            }
            try! state.apply(.play(seat: seat, card: card))
        }
    }
}
