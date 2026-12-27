/// What the coach says about a moon shot after the hand: yours, a missed chance, or an opponent's.
public struct MoonReview: Hashable, Sendable {
    public let headline: String
    public let points: [String]

    public init(headline: String, points: [String]) {
        self.headline = headline
        self.points = points
    }
}

/// The coach's notes on a finished hand.
public struct HandReview: Hashable, Sendable {
    /// Your plays where another card would have saved points, in trick order.
    public let insights: [Insight]
    public let moon: MoonReview?
    /// A clear-cut weak pass, if there was one.
    public let pass: PassReview?

    public init(insights: [Insight], moon: MoonReview?, pass: PassReview? = nil) {
        self.insights = insights
        self.moon = moon
        self.pass = pass
    }

    public static let empty = HandReview(insights: [], moon: nil)

    /// The review as plain lines, the way it reads on screen (for reports).
    public var lines: [String] {
        var lines: [String] = []
        if let moon { lines += ["🌙 " + moon.headline] + moon.points.map { "  • " + $0 } }
        if let pass { lines += ["🔄 " + pass.headline] + pass.points.map { "  • " + $0 } }
        for insight in insights {
            let badge = insight.shootsMoon ? "🌙 Moon" : "−\(insight.pointsSaved) pts"
            lines.append("Trick \(insight.trickNumber): \(insight.better) instead of \(insight.played) (\(badge)): \(insight.reason)")
        }
        return lines.isEmpty ? ["Nicely played, no notes this hand."] : lines
    }
    public var isEmpty: Bool { insights.isEmpty && moon == nil && pass == nil }
}

extension Coach {
    /// Reviews a finished hand from `handStart` (the state before the first card).
    ///
    /// Each of your plays is compared with every other legal card. For a different card, the rest of
    /// the hand is replayed with everyone (you included) playing the cards they really played, in the
    /// same order, wherever those are still legal; only when a seat has no such card does a simple
    /// policy choose. So a choice is judged by what it would have changed in *this* hand, and your
    /// real play is judged by your real result.
    /// Would the live coach, seeing only your cards at the time, have rated `card` about as good as its
    /// best? Same search as the hints, on fixed deals so a review always reads the same.
    static func playedCardLookedFine(_ card: Card, state: GameState, seat: Int, seed: UInt64) -> Bool {
        var rng = SeededRNG(seed: seed)
        let analysis = SearchBot(minSamples: 80, maxSamples: 80, timeBudget: nil)
            .analyze(state: state, seat: seat, rng: &rng, shooter: Moon.threat(state: state, against: seat))
        return analysis.closeToBest().contains { $0.card == card }
    }

    public static func reviewHand(handStart: GameState, tricks: [Trick], seat: Int, names: [String],
                                  threshold: Int = 3, limit: Int = 3) -> HandReview {
        let rules = handStart.rules
        let actual = Scoring.handResult(tricks: tricks, rules: rules)
        let mine = actual.scoreDeltas[seat]
        let plans = (0..<4).map { s in tricks.flatMap(\.plays).filter { $0.seat == s }.map(\.card) }
        let discards = Self.discards(in: tricks)
        var used = [0, 0, 0, 0]

        var state = handStart
        var insights: [Insight] = []
        var moonChance: (trick: Int, card: Card)?
        var moonStopper: (trick: Int, card: Card)?
        var signals = MoonSignals()

        for (index, trick) in tricks.enumerated() {
            for play in trick.plays {
                if play.seat == seat {
                    let options = state.legalPlays(for: seat)
                    signals.record(play: play.card, options: options, trick: trick, index: index,
                                   state: state, seat: seat)
                    if options.count > 1 {
                        let remaining = (0..<4).map { Array(plans[$0][used[$0]...]) }
                        var outcomes: [(card: Card, result: HandResult, tricks: [Trick])] = []
                        for option in options where option != play.card {
                            // Two ways the others might react where their real card no longer fits. A card
                            // only counts as better if it is under both; keep the less flattering result.
                            let runs = ReplayStyle.allCases.map { style in
                                var sim = state
                                try! sim.apply(.play(seat: seat, card: option))
                                replay(&sim, plans: remaining, discards: discards, style: style)
                                return (result: sim.handHistory.last!, tricks: sim.completedTricks)
                            }
                            let worst = runs.max { relative($0.result, seat) < relative($1.result, seat) }!
                            outcomes.append((option, worst.result, worst.tricks))
                        }
                        if moonChance == nil, actual.moonShooter != seat,
                           let shot = outcomes.first(where: { $0.result.moonShooter == seat }) {
                            moonChance = (index + 1, shot.card)
                        }
                        if moonStopper == nil, let shooter = actual.moonShooter, shooter != seat,
                           let stop = outcomes.filter({ $0.result.moonShooter == nil })
                            .min(by: { $0.result.scoreDeltas[seat] < $1.result.scoreDeltas[seat] }) {
                            moonStopper = (index + 1, stop.card)
                        }
                        let principles = Principles.detect(state: state, seat: seat, names: names)
                        // Best alternative: fewest points; ties go to a card a principle explains.
                        // It must also be better against the table, so a card that saves you a few points
                        // but hands someone else (or costs you) a moon shot never counts.
                        if let best = outcomes.filter({ relative($0.result, seat) < relative(actual, seat) }).min(by: { a, b in
                            let pa = a.result.scoreDeltas[seat], pb = b.result.scoreDeltas[seat]
                            if pa != pb { return pa < pb }
                            return Principles.score(a.card, in: principles) > Principles.score(b.card, in: principles)
                        }), mine - best.result.scoreDeltas[seat] >= threshold,
                           // A lesson you could have learned: not when the live coach, seeing only your own
                           // cards, would have called your card fine (hindsight only, and it would
                           // contradict the hint you got). Moon chances are hindsight on purpose.
                           best.result.moonShooter == seat
                            || !playedCardLookedFine(play.card, state: state, seat: seat, seed: UInt64(index + 1)) {
                            let outcome = outcomeText(actual: (actual, tricks), alternative: (best.result, best.tricks),
                                                      seat: seat, names: names, rules: rules)
                            let why = Principles.strongest(for: best.card, in: principles)?.reason(for: best.card)
                            insights.append(Insight(
                                trickNumber: index + 1, played: play.card, better: best.card,
                                pointsSaved: mine - best.result.scoreDeltas[seat],
                                reason: [why, outcome].compactMap { $0 }.joined(separator: " "),
                                shootsMoon: best.result.moonShooter == seat))
                        }
                    }
                }
                try! state.apply(.play(seat: play.seat, card: play.card))
                used[play.seat] += 1
            }
        }
        // "You could have shot the moon" only for a hand that really had one, or when you went for it.
        // Otherwise it's a lucky replay (the others' real cards happening to fall your way).
        let moonPlausible = wentForMoon(signals: signals, tricks: tricks, seat: seat)
            || Moon.penaltyTaken(tricks)[seat] >= 13 || Moon.couldShoot(handStart.hands[seat])
        if !moonPlausible {
            insights.removeAll(where: \.shootsMoon)
            moonChance = nil
        }
        // One note per lesson: the same better card at several tricks (keeping the Q♠ three times running)
        // is one idea; keep its biggest (then earliest) instance.
        // Every card that would have led to a moon shot is the same lesson too: keep the earliest.
        var lessons: [String: Insight] = [:]
        for insight in insights {
            if insight.shootsMoon {
                if let seen = lessons["moon"], seen.trickNumber <= insight.trickNumber { continue }
                lessons["moon"] = insight
                continue
            }
            let key = insight.better.description
            if let seen = lessons[key], seen.pointsSaved >= insight.pointsSaved { continue }
            lessons[key] = insight
        }
        // The moon section and the rows name the same moon play.
        if let moonLesson = lessons["moon"] { moonChance = (moonLesson.trickNumber, moonLesson.better) }
        // A missed moon shot counts as its real size (26 to everyone else), not the few points you took.
        func weight(_ insight: Insight) -> Int { insight.shootsMoon ? max(26, insight.pointsSaved) : insight.pointsSaved }
        var top = Array(lessons.values.sorted { weight($0) != weight($1) ? weight($0) > weight($1) : $0.trickNumber < $1.trickNumber }
            .prefix(limit).sorted { $0.trickNumber < $1.trickNumber })
        let moon = moonReview(seat: seat, names: names, handStart: handStart, tricks: tricks, actual: actual,
                              signals: signals, chance: moonChance, stopper: moonStopper, insights: top)
        // Said once: if the moon section names this card and trick, drop the matching row.
        if let chance = moonChance, let moon, moon.points.contains(where: { $0.contains("\(chance.card) on trick \(chance.trick) ") }) {
            top.removeAll { $0.shootsMoon && $0.trickNumber == chance.trick && $0.better == chance.card }
        }
        let pass = passReview(handStart: handStart, tricks: tricks, seat: seat, actual: actual)
        return HandReview(insights: top, moon: moon, pass: pass)
    }

    /// The insights alone (see `reviewHand`).
    public static func review(handStart: GameState, tricks: [Trick], seat: Int, names: [String],
                              threshold: Int = 3, limit: Int = 3) -> [Insight] {
        reviewHand(handStart: handStart, tricks: tricks, seat: seat, names: names,
                   threshold: threshold, limit: limit).insights
    }

    /// Your points minus the others' average: what a moon shot changes even when your own score doesn't.
    static func relative(_ result: HandResult, _ seat: Int) -> Double {
        let others = (0..<4).filter { $0 != seat }.map { Double(result.scoreDeltas[$0]) }
        return Double(result.scoreDeltas[seat]) - others.reduce(0, +) / 3
    }

    /// Cards played off-suit (thrown away while void) in a hand.
    static func discards(in tricks: [Trick]) -> Set<Card> {
        Set(tricks.flatMap { trick in trick.plays.filter { $0.card.suit != trick.leadSuit }.map(\.card) })
    }

    /// Finishes the hand with each seat playing the card it really played next, when that card still
    /// fits: it's legal, and used the same way (a card thrown away while void is only thrown away again,
    /// never played to follow suit). Otherwise the seat chooses by `style`. Pulling cards forward or
    /// out of their role would have players do things they never would, like playing the A♠ they
    /// really dumped on a diamond under a spade lead, straight onto your Q♠.
    static func replay(_ sim: inout GameState, plans: [[Card]], discards: Set<Card>, style: ReplayStyle = .simple) {
        var queue = plans
        var rng = SeededRNG(seed: 0xC0AC4)
        while sim.phase == .playing, let seat = sim.turn {
            // Skip planned cards this seat doesn't hold here (after a different pass, say).
            while let next = queue[seat].first, !sim.hands[seat].contains(next) { queue[seat].removeFirst() }
            let legal = Set(sim.legalPlays(for: seat))
            let lead = sim.currentTrick?.leadSuit
            let fits: (Card) -> Bool = { card in
                legal.contains(card) && discards.contains(card) == (lead != nil && card.suit != lead)
            }
            let card = queue[seat].first.flatMap { fits($0) ? $0 : nil } ?? {
                switch style {
                case .simple: Rollout.choose(sim, seat: seat)
                case .solid: SolidBot().choosePlay(state: sim, seat: seat, rng: &rng)
                }
            }()
            queue[seat].removeAll { $0 == card }
            try! sim.apply(.play(seat: seat, card: card))
        }
    }

    /// What a moon shot of yours is worth, in words.
    /// What the better card would have changed, in plain words.
    static func outcomeText(actual: (result: HandResult, tricks: [Trick]), alternative: (result: HandResult, tricks: [Trick]),
                            seat: Int, names: [String], rules: RuleSet) -> String {
        // Moon claims depend on everyone else playing the same cards; say so rather than promise it.
        if alternative.result.moonShooter == seat, actual.result.moonShooter != seat {
            // No payoff explanation: players know what the moon is worth.
            return "If the others had played the same cards, you'd have shot the moon."
        }
        if let shooter = actual.result.moonShooter, shooter != seat, alternative.result.moonShooter == nil {
            return "If the others had played the same cards, that would have stopped \(names[shooter])'s moon shot."
        }
        func taken(_ tricks: [Trick]) -> [Card] { tricks.filter { $0.winner == seat }.flatMap(\.cards) }
        let had = taken(actual.tricks), would = taken(alternative.tricks)
        var parts: [String] = []
        if had.contains(.queenOfSpades), !would.contains(.queenOfSpades) {
            let trick = actual.tricks.firstIndex { $0.cards.contains(.queenOfSpades) }! + 1
            parts.append("avoided taking the Q♠ (trick \(trick))")
        }
        let fewerHearts = had.filter { $0.suit == .hearts }.count - would.filter { $0.suit == .hearts }.count
        if fewerHearts > 0 {
            parts.append("taken \(fewerHearts) fewer heart\(fewerHearts == 1 ? "" : "s")")
        }
        if rules.jackOfDiamonds, would.contains(.jackOfDiamonds), !had.contains(.jackOfDiamonds) {
            parts.append("won the J♦")
        }
        let saved = actual.result.scoreDeltas[seat] - alternative.result.scoreDeltas[seat]
        // "Probably": the others might not have played the way the replay assumes.
        guard !parts.isEmpty else { return "You'd probably have taken \(saved) fewer points by the end of the hand." }
        let joined = parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: ", ") + " and " + parts.last!
        return "You'd probably have \(joined)."
    }
}

/// How a seat picks a card in a replay when the card it really played no longer fits.
enum ReplayStyle: CaseIterable {
    /// Duck when you can, dump the Q♠ and high hearts when you can't follow.
    case simple
    /// The card-counting CPU.
    case solid
}

/// Evidence, gathered play by play, that a player was going for the moon.
struct MoonSignals {
    /// Tricks (1-based) where you won points you could have ducked, while the moon was still possible.
    var grabs: [Int] = []
    /// Tricks where you could have thrown away the Q♠ but kept it, while the moon was still possible,
    /// with who was winning the trick (who would have taken her).
    var keptQueen: [(trick: Int, winner: Int)] = []
    /// Tricks where you led a high heart (10 or better) when you didn't have to, while the moon was still possible.
    var highHeartLeads: [Int] = []
    /// Tricks where you won points you could have ducked after your moon was already over.
    var grabsAfterStop: [Int] = []

    /// Two or more moon-style choices. (The caller also requires points collected while it was possible.)
    var count: Int { grabs.count + keptQueen.count + highHeartLeads.count }

    mutating func record(play card: Card, options: [Card], trick: Trick, index: Int, state: GameState, seat: Int) {
        let alive = Moon.isAlive(for: seat, tricks: state.completedTricks)
        let others = trick.plays.filter { $0.seat != seat }
        let lead = trick.leadSuit!
        func winner(with mine: Card) -> Int? {
            let lead = trick.leader == seat ? mine.suit : lead
            let plays = trick.plays.map { $0.seat == seat ? Play(seat: seat, card: mine) : $0 }
            return plays.filter { $0.card.suit == lead }.max { $0.card.rank < $1.card.rank }?.seat
        }
        if trick.winner == seat, trick.cards.contains(where: \.isPenalty) {
            // Could another card (same suit when you led, so the others' cards still fit) have lost it?
            let alternatives = options.filter { $0 != card && (trick.leader != seat || $0.suit == card.suit) }
            if alternatives.contains(where: { winner(with: $0) != seat }) {
                if alive { grabs.append(index + 1) } else { grabsAfterStop.append(index + 1) }
            }
        }
        if alive, card.suit != lead, card != .queenOfSpades, options.contains(.queenOfSpades),
           !others.isEmpty, let winner = trick.winner, winner != seat {
            keptQueen.append((index + 1, winner))
        }
        if alive, trick.leader == seat, card.suit == .hearts, card.rank >= .ten,
           options.contains(where: { $0.suit != .hearts }) {
            highHeartLeads.append(index + 1)
        }
    }
}

extension Coach {
    static func moonReview(seat: Int, names: [String], handStart: GameState, tricks: [Trick], actual: HandResult,
                           signals: MoonSignals, chance: (trick: Int, card: Card)?, stopper: (trick: Int, card: Card)?,
                           insights: [Insight]) -> MoonReview? {
        // An opponent shot the moon: could you have stopped it?
        if let shooter = actual.moonShooter, shooter != seat {
            let who = names[shooter]
            var lines: [String] = []
            if let stopper {
                lines.append("Playing the \(stopper.card) on trick \(stopper.trick) could have stopped it. If the others had played the same cards, \(who) wouldn't have taken every point.")
            } else {
                lines.append("Given how the others played, no single different card of yours would have stopped it.")
            }
            lines.append("When one player has taken every point, take a trick with a point in it, or throw a heart on someone else's trick. One point ends the moon shot.")
            return MoonReview(headline: "Stopping \(who)'s moon", points: lines)
        }
        // You shot it: the hand summary already celebrates.
        if actual.moonShooter == seat { return nil }

        let taken = Moon.penaltyTaken(tricks)[seat]
        let stop = Moon.stop(for: seat, tricks: tricks)
        guard wentForMoon(signals: signals, tricks: tricks, seat: seat) || taken >= 13 else {
            if let chance {
                return MoonReview(headline: "A moon shot was within reach", points: [
                    "Playing the \(chance.card) on trick \(chance.trick) could have let you shoot the moon, if the others had played the same cards.",
                ])
            }
            return nil
        }

        var lines: [String] = []
        if let stop {
            lines.append(describe(stop, tricks: tricks, names: names))
        }
        // The gamble that cost the most: keeping the Q♠ instead of dumping it.
        let tookQueen = tricks.contains { $0.winner == seat && $0.cards.contains(.queenOfSpades) }
        if tookQueen, let kept = signals.keptQueen.first {
            lines.append("You kept the Q♠ on trick \(kept.trick) when you could have dumped it on \(names[kept.winner]). When the moon fell through, that cost you 13 points.")
        }
        // Moon shots need the top hearts; say which ones you were missing.
        let startingHearts = handStart.hands[seat].filter { $0.suit == .hearts }
        let myTop = startingHearts.map(\.rank).max()
        let missing = Rank.allCases.reversed().map { Card($0, .hearts) }
            .filter { card in !startingHearts.contains(card) && (myTop.map { card.rank > $0 } ?? true) }
        if !missing.isEmpty, taken < 13 {
            lines.append("Moon shots usually need the top hearts, and you didn't have the \(listed(Array(missing.prefix(2)))).")
        }
        if let chance {
            lines.append("The \(chance.card) on trick \(chance.trick) could have kept it alive. If the others had played the same cards, you'd have made it.")
        }
        if !signals.grabsAfterStop.isEmpty {
            let list = signals.grabsAfterStop.map(String.init)
            let tricksText = list.count == 1 ? "trick \(list[0])" : "tricks " + list.dropLast().joined(separator: ", ") + " and " + list.last!
            lines.append("Once the moon was off, you still won points you could have avoided (\(tricksText)). Switch to ducking as soon as someone else takes a point.")
        }
        lines.append("You ended up with \(Self.points(actual.scoreDeltas[seat])).")
        // A way to cut your losses, not the moon shot itself (that's said above).
        if !(tookQueen && !signals.keptQueen.isEmpty),
           let best = insights.filter({ !$0.shootsMoon }).max(by: { $0.pointsSaved < $1.pointsSaved }) {
            lines.append("Your best way out: the \(best.better) on trick \(best.trickNumber) would have saved \(Self.points(best.pointsSaved)).")
        }
        let headline = taken == 13 ? "So close to the moon!" : "Your moon shot fell short"
        return MoonReview(headline: headline, points: lines)
    }

    /// Two or more moon-style choices, with points collected while the moon was still possible.
    static func wentForMoon(signals: MoonSignals, tricks: [Trick], seat: Int) -> Bool {
        let stop = Moon.stop(for: seat, tricks: tricks)
        let takenWhileAlive = Moon.penaltyTaken(Array(tricks.prefix(stop?.trickIndex ?? tricks.count)))[seat]
        return signals.count >= 2 && takenWhileAlive >= 4
    }

    /// "1 point" / "N points".
    static func points(_ n: Int) -> String { n == 1 ? "1 point" : "\(n) points" }

    /// How the moon shot ended, in one sentence.
    static func describe(_ stop: Moon.Stop, tricks: [Trick], names: [String]) -> String {
        let trick = tricks[stop.trickIndex]
        let number = stop.trickIndex + 1
        let winner = names[stop.winner]
        if let thrower = stop.discarders.first(where: { $0 != stop.winner }), let lead = trick.leadSuit {
            let card = trick.plays.first { $0.seat == thrower }!.card
            return "On trick \(number), \(names[thrower]) had no \(lead.name) and threw the \(card) on \(winner)'s trick. That ended the moon shot."
        }
        let others = stop.penaltyCards.filter { $0 != stop.winningCard }
        if others.isEmpty {
            return "On trick \(number), \(winner) won with the \(stop.winningCard). That one point ended the moon shot."
        }
        let also = stop.winningCard.isPenalty ? "also took" : "took"
        return "On trick \(number), \(winner) won with the \(stop.winningCard) and \(also) the \(listed(others)). That ended the moon shot."
    }
}
