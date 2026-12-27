/// A suggestion from the coach: which card(s) and why.
public struct Hint: Hashable, Sendable, Codable {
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
func listed(_ cards: [Card]) -> String { listed(cards.map(\.description)) }

/// "Ruby", "Ruby and Kai", "Ruby, Leo and Kai".
func listed(_ names: [String]) -> String {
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
    /// The better card would have shot the moon. Then `pointsSaved` (your own points) undersells it:
    /// the real gain is the 26 points everyone else takes, so show the moon, not the number.
    public let shootsMoon: Bool

    public init(trickNumber: Int, played: Card, better: Card, pointsSaved: Int, reason: String, shootsMoon: Bool = false) {
        self.trickNumber = trickNumber
        self.played = played
        self.better = better
        self.pointsSaved = pointsSaved
        self.reason = reason
        self.shootsMoon = shootsMoon
    }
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

        // Same deals for the normal and the moon line, so the two compare fairly.
        var moonRNG = rng
        // If an opponent may be shooting the moon, play them out as a shooter so stopping them is valued.
        let threat = Moon.threat(state: state, against: seat)
        let analysis = search.analyze(state: state, seat: seat, rng: &rng, shooter: threat)
        let principles = Principles.detect(state: state, seat: seat, names: names)

        var moonLine: SearchAnalysis?
        // Also when the search's own favorite already shoots the moon most of the time: then the hint is a
        // moon play and should say so, not pass it off as dodging points.
        if Moon.isWorthConsidering(state: state, seat: seat) || analysis.best.ownMoon >= 0.5 {
            let moon = search.analyze(state: state, seat: seat, rng: &moonRNG, shooter: seat)
            if let hint = moonHint(moon, normal: analysis, state: state, seat: seat) { return hint }
            moonLine = moon
        }
        // Within the search's noise, plus any card whose principle allows a little more (a free first trick).
        let top = analysis.best
        let tolerated = analysis.cards.filter { option in
            principles.contains { principle in
                principle.tolerance > 0 && principle.cards.contains(option.card)
                    && option.value - top.value <= principle.tolerance + 1.5 * analysis.standardError(option.card, versus: top.card)
            }
        }
        let close = analysis.closeToBest() + tolerated.filter { option in !analysis.closeToBest().contains { $0.card == option.card } }
        // Highest principle score first; the search's value breaks remaining ties.
        let pick = close.max { a, b in
            let sa = Principles.score(a.card, in: principles), sb = Principles.score(b.card, in: principles)
            return sa != sb ? sa < sb : a.value > b.value
        }!
        let group = equivalents(of: pick.card, among: options, state: state)

        let reason = reasonFor(pick, principles: principles, state: state, names: names)
        var details: [String] = moonOver(state: state, seat: seat, names: names)
            + moonEndsThisTrick(state: state, seat: seat, pick: pick.card)
        if let moonLine { details += moonDoubts(moonLine, state: state, seat: seat, pick: pick.card) }
        details += takingPointsOnPurpose(pick, analysis: analysis, group: group, state: state, seat: seat)
        if group.count > 1 {
            let others = group.filter { $0 != pick.card }
            details.append("The \(listed(others)) \(others.count == 1 ? "works" : "work") exactly the same.")
        }
        let best = analysis.best
        // Not when the reason already weighed the two (cash the A♦, keep the Q♦): same idea, same suit.
        let pickIdea = Principles.strongest(for: pick.card, in: principles)
        // Nor when the pick's own principle is sure of itself (a free first trick).
        if !group.contains(best.card), let bestIdea = Principles.strongest(for: best.card, in: principles),
           !(bestIdea.kind == pickIdea?.kind && best.card.suit == pick.card.suit), (pickIdea?.tolerance ?? 0) == 0 {
            details.append("Close call: the \(best.card) is about as good.")
        }
        // A stronger idea the search rated a little worse here: name its card, so the hint doesn't hide it.
        // Not when the search rated it clearly worse: then it isn't a good choice.
        let pickPriority = pickIdea?.priority ?? 0
        if let other = principles.filter({ $0.priority > pickPriority && $0.cards.isDisjoint(with: group) })
            .max(by: { $0.priority < $1.priority }),
           let card = analysis.cards.filter({ other.cards.contains($0.card) }).min(by: { $0.value < $1.value }),
           card.value - top.value <= 1.5, let alternative = other.kind.alternative(card.card) {
            details.append("Also a good choice: \(alternative).")
        }
        return Hint(cards: [pick.card] + group.filter { $0 != pick.card }, reason: reason, details: details)
    }

    /// When the hint wins a trick with points on purpose, say why that beats ducking: a sure-winning
    /// heart takes a heart trick sooner or later anyway, and what the other cards cost on average.
    static func takingPointsOnPurpose(_ pick: CardAnalysis, analysis: SearchAnalysis, group: [Card],
                                      state: GameState, seat: Int) -> [String] {
        guard certainlyWins(pick.card, state: state), pointsText(state, adding: pick.card).hasPoints else { return [] }
        var lines: [String] = []
        if pick.card.suit == .hearts {
            let bosses = state.hands[seat].filter { $0.suit == .hearts && $0 != pick.card
                && MoonPolicy.isBoss($0, state: state, seat: seat) }
            if let other = bosses.max(by: { $0.rank < $1.rank }) {
                lines.append("Your \(other) can't lose to another heart either, so you'll likely win a heart trick sooner or later anyway.")
            } else if MoonPolicy.isBoss(pick.card, state: state, seat: seat),
                      state.hands[seat].filter({ $0.suit == .hearts }).count == 1 {
                lines.append("The \(pick.card) can't lose to another heart, so it would likely win a trick full of hearts sooner or later anyway.")
            }
        }
        let others = analysis.cards.filter { !group.contains($0.card) }
        if let next = others.min(by: { $0.value < $1.value }) {
            let gap = (next.expectedPoints - pick.expectedPoints).rounded()
            if gap >= 2 {
                let lead = state.currentTrick?.leadSuit
                let ducking = lead != nil && next.winsTrick < 0.5
                let who = ducking ? "Ducking with the \(next.card)" : others.count == 1 ? "The \(next.card)" : "Any other card"
                lines.append("\(who) costs you about \(Int(gap)) more points by the end of the hand, on average.")
            }
        }
        return lines
    }

    /// The reason for a hinted card: its principle, unless what the search measured contradicts it.
    static func reasonFor(_ pick: CardAnalysis, principles: [Principle], state: GameState? = nil,
                          names: [String]? = nil) -> String {
        let card = pick.card
        let sure = state.map { certainlyWins(card, state: $0) } ?? false
        // A K♠ or A♠ the Q♠ could still land on: when it's the best card anyway, say why (now is the safest time).
        if let state, let seat = state.turn, let trick = state.currentTrick,
           Principles.queenCanLand(on: card, state: state, tracker: CardTracker(state: state, seat: seat)),
           !state.legalPlays(for: seat).allSatisfy({ certainlyWins($0, state: state) }) {
            let later = "Kept for later, it could still catch the Q♠."
            guard trick.leadSuit != nil else { return "Lead the \(card) to get rid of it now. \(later)" }
            let after = (trick.plays.count + 1..<4).map { (trick.leader + $0) % 4 }
            let who = names.map { names in listed(after.map { names[$0] }) }
                ?? (after.count == 1 ? "one player" : "\(after.count) players")
            return "Get rid of the \(card) now, while only \(who) can drop the Q♠ on it. \(later)"
        }
        if let principle = Principles.strongest(for: card, in: principles) {
            // These reasons promise someone else wins the trick; don't say that if they usually won't.
            let promisesLosing: Set<PrincipleKind> = [.safeLowLead, .leadLowHeart, .duck, .cantDuckPlayLow]
            if !(promisesLosing.contains(principle.kind) && (pick.winsTrick > 0.6 || sure)) {
                return principle.reason(for: card)
            }
        }
        guard pick.winsTrick > 0.6 || sure else { return "Play the \(card). It's your safest option here." }
        guard let state else { return "Play the \(card). It will probably win this trick." }
        let (points, hasPoints) = pointsText(state, adding: card, names: names)
        var worth = points
        // ", but it's only 4 points." / ", and there are no points in it so far."
        var tail = (hasPoints ? ", but " : ", and ") + worth
        // "No points so far" undersells a high spade: the Q♠ can still land on it.
        if let seat = state.turn, Principles.queenCanLand(on: card, state: state, tracker: CardTracker(state: state, seat: seat)) {
            worth = "the Q♠ is still out and could land on it."
            tail = ", but " + worth
        }
        guard sure else { return "Play the \(card). It will probably win this trick" + tail }
        // Certain: say so. When every card you can play wins it, there's nothing to choose but which.
        let forced = state.legalPlays(for: state.turn ?? 0).allSatisfy { certainlyWins($0, state: state) }
        if forced {
            return "You can't avoid winning this trick, so play the \(card). " + worth.prefix(1).uppercased() + worth.dropFirst()
        }
        return "Play the \(card). It wins this trick" + tail
    }

    /// True when `card` is sure to win the trick in play: it beats everything played in the led suit
    /// (or leads it), and no card still out in that suit is higher. Off-suit cards can't win.
    static func certainlyWins(_ card: Card, state: GameState) -> Bool {
        guard let seat = state.turn, let trick = state.currentTrick else { return false }
        if let lead = trick.leadSuit {
            guard card.suit == lead, let winner = TrickMath.winningCard(trick), card.rank > winner.rank else { return false }
            if trick.plays.count == 3 { return true }
        }
        return MoonPolicy.isBoss(card, state: state, seat: seat)
    }

    /// "it's only 4 points." / "there are no points in it so far.", counting the card you'd add, and
    /// (in a heart trick) the heart each player still to play must add if they have one.
    static func pointsText(_ state: GameState, adding card: Card, names: [String]? = nil) -> (text: String, hasPoints: Bool) {
        let trick = state.currentTrick
        let points = (trick?.points(rules: state.rules) ?? 0) + card.points(rules: state.rules)
        let played = trick?.plays.count ?? 0
        let complete = played == 3
        // Hearts led (or you lead one): everyone after you who may still have a heart must follow with one.
        var followers: [Int] = []
        if let seat = state.turn, (trick?.leadSuit ?? card.suit) == .hearts, !complete {
            let tracker = CardTracker(state: state, seat: seat)
            let after = (played + 1..<4).map { (seat + $0 - played) % 4 }
            followers = Array(after.filter { !tracker.voids[$0].contains(.hearts) }
                .prefix(tracker.unseen(in: .hearts).count))
        }
        func pts(_ n: Int) -> String { n == 1 ? "1 point" : "\(n) points" }
        if !followers.isEmpty {
            let most = points + followers.count
            if played == 0 {
                return ("everyone who still has a heart must add one, so it can be up to \(pts(most)).", true)
            }
            let who = names.map { names in listed(followers.map { names[$0] }) }
            let adds = who.map { followers.count == 1 ? "if \($0) adds a heart" : "if \($0) add hearts" }
                ?? "once everyone follows"
            return ("it's \(pts(points)) so far, up to \(pts(most)) \(adds).", true)
        }
        if points <= 0 { return (complete ? "there are no points in it." : "there are no points in it so far.", false) }
        return ("it's only \(pts(points)).", true)
    }

    /// Cards that play exactly alike: same suit, with nothing still in play between them
    /// (e.g. A♦ and K♦). Point cards that differ (Q♠, J♦ when it counts) stand alone.
    static func equivalents(of card: Card, among options: [Card], state: GameState) -> [Card] {
        let special: (Card) -> Bool = { $0 == .queenOfSpades || ($0 == .jackOfDiamonds && state.rules.jackOfDiamonds) }
        guard !special(card) else { return [card] }
        // A card between them in your own hand doesn't separate them either (your Q♠ between J♠ and K♠).
        let held = state.turn.map { Set(state.hands[$0]) } ?? []
        let gone = Set(state.completedTricks.flatMap(\.cards)).union(held)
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
        var details = passReasons(ordered, hand: hand)
        // A strong hand: the safe pass stays the hint, with the moon pass as an idea beside it.
        if let moon = moonPass(state: state, seat: seat, rng: &rng), Set(moon.cards) != Set(picks) {
            details.append(moonPassIdea(moon.cards))
        }
        return Hint(cards: picks, reason: "Pass the \(listed(ordered)).", details: details)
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
}
