// xcode: set sdk=iOS

public enum Scoring {
    /// Scores a finished hand from its 13 tricks, applying shoot-the-moon.
    public static func handResult(tricks: [Trick], rules: RuleSet) -> HandResult {
        var raw = [0, 0, 0, 0]
        var penaltyCards = [0, 0, 0, 0]
        for trick in tricks {
            let winner = trick.winner!
            raw[winner] += trick.points(rules: rules)
            penaltyCards[winner] += trick.cards.filter(\.isPenalty).count
        }

        // Took all 13 hearts and the Q♠.
        let shooter = penaltyCards.firstIndex(of: 14)
        var deltas = raw
        if let shooter {
            for seat in 0..<4 {
                // Keep any J♦ bonus; replace penalty points with the moon result.
                let bonus = raw[seat] - (seat == shooter ? 26 : 0)
                switch rules.moonStyle {
                case .addToOthers: deltas[seat] = bonus + (seat == shooter ? 0 : 26)
                case .subtractFromSelf: deltas[seat] = bonus + (seat == shooter ? -26 : 0)
                }
            }
        }
        return HandResult(rawPoints: raw, moonShooter: shooter, scoreDeltas: deltas)
    }
}
