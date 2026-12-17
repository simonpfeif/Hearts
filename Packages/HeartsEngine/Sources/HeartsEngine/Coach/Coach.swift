/// A suggestion from the coach: which card(s) and why.
public struct Hint: Hashable, Sendable {
    public let cards: [Card]
    /// The main point, one or two short sentences.
    public let reason: String
    /// Supporting points, shown as bullets under the reason.
    public let details: [String]

    public init(cards: [Card], reason: String, details: [String] = []) {
        self.cards = cards
        self.reason = reason
        self.details = details
    }
}

extension Suit {
    /// Plural name for prose: "clubs", "diamonds"…
    var name: String {
        switch self {
        case .clubs: "clubs"
        case .diamonds: "diamonds"
        case .spades: "spades"
        case .hearts: "hearts"
        }
    }

    /// Singular name: "club", "diamond"…
    var singular: String { String(name.dropLast()) }
}

/// "A", "A and B", "A, B and C".
func listed(_ cards: [Card]) -> String {
    let names = cards.map(\.description)
    guard names.count > 1 else { return names.first ?? "" }
    return names.dropLast().joined(separator: ", ") + " and " + names.last!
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

/// The coach: live hints from the search, settled and explained by named principles of good play,
/// and a post-hand review with perfect information.
public enum Coach {
    // MARK: Hints

    /// What to play, and why. The search measures every legal card; among the cards it rates as
    /// equally good (within its noise), the coach prefers the one a strong player would choose on
    /// principle, and explains the pick with that principle or with what the search measured.
    public static func playHint(state: GameState, seat: Int, names: [String], rng: inout SeededRNG,
                                search: SearchBot = SearchBot(minSamples: 40, maxSamples: 400,
                                                              timeBudget: .milliseconds(350))) -> Hint? {
        let options = state.legalPlays(for: seat)
        guard !options.isEmpty else { return nil }
        if options.count == 1 { return Hint(cards: options, reason: "It's your only legal card.") }

        let analysis = search.analyze(state: state, seat: seat, rng: &rng)
        let principles = Principles.detect(state: state, seat: seat, names: names)
        let close = analysis.closeToBest()
        // Highest principle score first; the search's value breaks remaining ties.
        let pick = close.max { a, b in
            let sa = Principles.score(a.card, in: principles), sb = Principles.score(b.card, in: principles)
            return sa != sb ? sa < sb : a.value > b.value
        }!
        let group = equivalents(of: pick.card, among: options, state: state)

        let reason = reasonFor(pick, principles: principles)
        var details: [String] = []
        if group.count > 1 {
            let others = group.filter { $0 != pick.card }
            details.append("The \(listed(others)) \(others.count == 1 ? "works" : "work") exactly the same.")
        }
        let best = analysis.best
        if !group.contains(best.card), Principles.strongest(for: best.card, in: principles) != nil {
            details.append("Close call: the \(best.card) is about as good.")
        }
        // A clearly stronger idea the search measured as worse here: name it, so the hint doesn't hide it.
        let pickPriority = Principles.strongest(for: pick.card, in: principles)?.priority ?? 0
        if let other = principles.filter({ $0.priority > pickPriority && $0.cards.isDisjoint(with: group) })
            .max(by: { $0.priority < $1.priority }), let plan = other.kind.plan {
            details.append("Also reasonable: \(plan). It came out slightly worse when the coach played this hand out.")
        }
        return Hint(cards: [pick.card] + group.filter { $0 != pick.card }, reason: reason, details: details)
    }

    /// The reason for a hinted card: its principle, unless what the search measured contradicts it.
    static func reasonFor(_ pick: CardAnalysis, principles: [Principle]) -> String {
        if let principle = Principles.strongest(for: pick.card, in: principles) {
            // These reasons promise someone else wins the trick; don't say that if they usually won't.
            let promisesLosing: Set<PrincipleKind> = [.safeLowLead, .leadLowHeart, .duck, .cantDuckPlayLow]
            if !(promisesLosing.contains(principle.kind) && pick.winsTrick > 0.6) {
                return principle.reason(for: pick.card)
            }
        }
        let rounded = Int(pick.expectedPoints.rounded())
        let points = rounded == 1 ? "1 point" : "\(rounded) points"
        if pick.winsTrick > 0.6 {
            return "Play the \(pick.card). It usually wins this trick, but this is a cheap trick to take. It came out best when the coach played this hand out many ways (about \(points) for you)."
        }
        return "Play the \(pick.card). It came out best when the coach played this hand out many ways (about \(points) for you)."
    }

    /// Cards that play exactly alike: same suit, with nothing still in play between them
    /// (e.g. A♦ and K♦). Point cards that differ (Q♠, J♦ when it counts) stand alone.
    static func equivalents(of card: Card, among options: [Card], state: GameState) -> [Card] {
        let special: (Card) -> Bool = { $0 == .queenOfSpades || ($0 == .jackOfDiamonds && state.rules.jackOfDiamonds) }
        guard !special(card) else { return [card] }
        let gone = Set(state.completedTricks.flatMap(\.cards))
        let suit = options.filter { $0.suit == card.suit && !special($0) }.sorted()
        func touching(_ a: Card, _ b: Card) -> Bool {
            let lo = min(a.rank.rawValue, b.rank.rawValue), hi = max(a.rank.rawValue, b.rank.rawValue)
            return (lo + 1 ..< hi).allSatisfy { gone.contains(Card(Rank(rawValue: $0)!, card.suit)) }
        }
        guard var i = suit.firstIndex(of: card) else { return [card] }
        var j = i
        while i > 0, touching(suit[i - 1], suit[i]) { i -= 1 }
        while j < suit.count - 1, touching(suit[j], suit[j + 1]) { j += 1 }
        return Array(suit[i...j])
    }

    public static func passHint(state: GameState, seat: Int, rng: inout SeededRNG) -> Hint? {
        guard state.phase == .passing else { return nil }
        let picks = SolidBot().choosePass(state: state, seat: seat, rng: &rng)
        let hand = state.hands[seat]
        let ordered = picks.sorted { $0.suit != $1.suit ? $0.suit > $1.suit : $0.rank > $1.rank }
        return Hint(cards: picks, reason: "Pass the \(listed(ordered)).", details: passReasons(ordered, hand: hand))
    }

    /// One bullet per idea: the Q♠ and high spades on their own, cards that empty a suit together.
    static func passReasons(_ picks: [Card], hand: [Card]) -> [String] {
        var bullets: [String] = []
        var rest = picks
        let lowSpades = hand.filter { $0.suit == .spades && $0.rank < .queen }.count

        if rest.contains(.queenOfSpades) {
            let cover = lowSpades == 0 ? "no low spades" : lowSpades == 1 ? "only 1 low spade" : "only \(lowSpades) low spades"
            bullets.append("Q♠: with \(cover) to protect it, you could be forced to take it.")
            rest.removeAll { $0 == .queenOfSpades }
        }
        let bigSpades = rest.filter { $0.suit == .spades && $0.rank > .queen }
        if !bigSpades.isEmpty {
            let plural = bigSpades.count > 1
            bullets.append("\(listed(bigSpades)): \(plural ? "high spades like these" : "a high spade like this") can get stuck winning the Q♠.")
            rest.removeAll { bigSpades.contains($0) }
        }
        for suit in [Suit.clubs, .diamonds, .spades, .hearts] {
            let cards = rest.filter { $0.suit == suit }
            guard !cards.isEmpty else { continue }
            let keeping = hand.filter { $0.suit == suit && !picks.contains($0) }
            if keeping.isEmpty && suit != .hearts {
                bullets.append("\(listed(cards)): short-suits you in \(suit.name), so you can play any card when \(suit.name) are led.")
            } else if suit == .hearts {
                bullets.append("\(listed(cards)): high hearts win tricks that are full of points.")
            } else if cards.allSatisfy({ $0.rank >= .ten }) {
                bullets.append("\(listed(cards)): high cards win tricks you'd rather lose.")
            } else {
                bullets.append("\(listed(cards)): gets you closer to running out of \(suit.name).")
            }
        }
        return bullets
    }

    // MARK: Explanations

    /// Why `card` is a good play right now, in one friendly sentence (used by the review).
    public static func explain(card: Card, state: GameState, seat: Int, names: [String]) -> String {
        let principles = Principles.detect(state: state, seat: seat, names: names)
        if let principle = Principles.strongest(for: card, in: principles) {
            return principle.reason(for: card)
        }
        return "The \(card) would have worked out better over the rest of the hand."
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
