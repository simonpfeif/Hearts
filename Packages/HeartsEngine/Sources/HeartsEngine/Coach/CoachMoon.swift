/// The coach on your own moon shot: when to go for it, when it's a long shot, and when it's over.
extension Coach {
    /// The moon line must beat playing it safe by this much (own points minus the others' average)…
    static let moonMargin = 1.5
    /// …and actually work this often in the playouts.
    static let moonMinOdds = 0.4


    /// A hint to go for the moon: when the moon line is clearly better than playing it safe, or when
    /// you're shooting it anyway (a hand that takes everything) and going for it costs nothing.
    static func moonHint(_ moon: SearchAnalysis, normal: SearchAnalysis, state: GameState, seat: Int) -> Hint? {
        let best = moon.best
        let clearlyBetter = best.value <= normal.best.value - moonMargin
        let shootingAnyway = normal.best.ownMoon >= 0.5 && best.value <= normal.best.value + 0.5
        guard best.ownMoon >= moonMinOdds, clearlyBetter || shootingAnyway else { return nil }
        // Among cards the moon line rates alike, the one that shoots most often.
        let pick = moon.closeToBest().max { a, b in
            a.ownMoon != b.ownMoon ? a.ownMoon < b.ownMoon : a.value > b.value
        }!
        let options = state.legalPlays(for: seat)
        let group = equivalents(of: pick.card, among: options, state: state)

        // Kept short: the reason already says go for it (the app explains what the moon is on tap).
        // Only a real gamble earns a word about the odds, in the reason itself. No figures: against
        // strong defenders the real chance runs lower than the playouts say.
        var details: [String] = []
        let certain = pick.ownMoon >= 0.95
        var reason = moonReason(pick.card, state: state, seat: seat)
        if pick.ownMoon < 0.6 { reason += " It's a gamble, but worth it here." }
        if group.count > 1 {
            let others = group.filter { $0 != pick.card }
            details.append("The \(listed(others)) \(others.count == 1 ? "works" : "work") exactly the same.")
        }
        if !certain {
            details.append("If anyone else takes a point card, the moon is off. Then switch back to avoiding points.")
        }
        return Hint(cards: [pick.card] + group.filter { $0 != pick.card }, reason: reason, details: details)
    }

    /// Why `card` is the right moon play, in one or two sentences.
    static func moonReason(_ card: Card, state: GameState, seat: Int) -> String {
        let taken = Moon.penaltyTaken(state.completedTricks)[seat]
        let opener = taken > 0 ? "You've taken every point so far, so go for the moon!"
                               : "Your hand is strong enough to shoot the moon."
        guard let trick = state.currentTrick, let lead = trick.leadSuit, let winner = TrickMath.winningCard(trick) else {
            if MoonPolicy.isBoss(card, state: state, seat: seat) {
                let pull = card.suit == .hearts ? " so it pulls in everyone's hearts" : " so you keep the lead"
                return "\(opener) Lead the \(card). Nobody can beat it,\(pull)."
            }
            let tracker = CardTracker(state: state, seat: seat)
            let someoneVoid = (0..<4).contains { $0 != seat && tracker.voids[$0].contains(card.suit) }
            if card.suit != .hearts, !someoneVoid {
                return "\(opener) Lead the \(card) now, while everyone still has \(card.suit.name) and can't throw points on it."
            }
            return "\(opener) Lead the \(card)."
        }
        if card.suit == lead {
            if card.rank > winner.rank {
                let points = trick.cards.contains(where: \.isPenalty) ? " You need the points in it." : ""
                return "\(opener) Win this trick with the \(card).\(points)"
            }
            return "\(opener) You can't win this trick, so play the \(card) and hope nobody throws a point card on it."
        }
        if card.isPenalty { return "\(opener) Play the \(card)." }
        return "\(opener) Throw away the \(card), not a point card: you need to win every heart and the Q♠ yourself."
    }

    /// When the moon is on your mind but not worth it: say so, and why. That's once you've been
    /// collecting points, or when your hand looks like a moon hand and the hint throws away a point card.
    static func moonDoubts(_ moon: SearchAnalysis, state: GameState, seat: Int, pick: Card) -> [String] {
        guard moonOnYourMind(state: state, seat: seat, pick: pick) else { return [] }
        let share = moon.cards.map(\.ownMoon).max() ?? 0
        var text: String
        if share < 0.1 {
            text = "Shooting the moon is very unlikely from here."
        } else if share < 0.3 {
            text = "Shooting the moon is a long shot here."
        } else if share >= 0.5 {
            text = "Going for the moon and playing it safe come out about even here."
        } else {
            text = "Going for the moon isn't worth the risk here."
        }
        let missing = Moon.missingTopHearts(state: state, seat: seat).prefix(2)
        if !missing.isEmpty, share < 0.5 {
            let verb = missing.count == 1 ? "is" : "are"
            if !state.hands[seat].contains(where: { $0.suit == .hearts }) {
                // With no hearts you can't win them yourself: someone would have to throw them on your tricks.
                let them = missing.count == 1 ? "it" : "them"
                text += " The \(listed(Array(missing))) \(verb) still out, and with no hearts of your own you'd need someone to throw \(them) on your tricks."
            } else {
                text += " The \(listed(Array(missing))) \(verb) still out."
            }
        }
        return [text]
    }

    /// You've been collecting points, or hold a moon-looking hand and are told to throw a point card away.
    static func moonOnYourMind(state: GameState, seat: Int, pick: Card) -> Bool {
        Moon.penaltyTaken(state.completedTricks)[seat] >= 3 || (Moon.looksMoonish(state.hands[seat]) && pick.isPenalty)
    }

    /// When this very trick ends the moon for you (a point card in it you can't win), say so plainly
    /// rather than "very unlikely".
    static func moonEndsThisTrick(state: GameState, seat: Int, pick: Card) -> [String] {
        guard Moon.isAlive(for: seat, tricks: state.completedTricks),
              let reason = Moon.endsThisTrick(state: state, seat: seat),
              moonOnYourMind(state: state, seat: seat, pick: pick) else { return [] }
        return ["The moon is off: \(reason)."]
    }

    /// Right after your moon shot ends: say so, so you switch back to avoiding points.
    static func moonOver(state: GameState, seat: Int, names: [String]) -> [String] {
        let tricks = state.completedTricks
        guard let stop = Moon.stop(for: seat, tricks: tricks),
              tricks.count - 1 - stop.trickIndex <= 1,
              Moon.penaltyTaken(Array(tricks.prefix(stop.trickIndex)))[seat] >= 3 else { return [] }
        let who = names[stop.winner]
        return ["The moon is off: \(who) took the \(listed(stop.penaltyCards)) on trick \(stop.trickIndex + 1). Now keep your points down."]
    }
}
