/// Named rules of good Hearts play. The coach uses them two ways: to choose between cards the
/// search rates as equally good (within its noise), and to say *why* a card is right in words a
/// player would use. They never override a card the search clearly prefers.
public enum PrincipleKind: String, Sendable, CaseIterable {
    case stopTheMoon
    case queenOnHigherSpade
    case dumpQueen
    case fishForQueen
    case dumpHighSpade
    case dumpHighHeart
    case voidShortSuit
    case winCleanTrickLast
    case duck
    case cashSafeHighCard
    case cantDuckPlayLow
    case shedHighCard
    case leadLowHeart
    case safeLowLead
    case leadIntoVoid

    /// The idea in a few words, for mentioning it as an alternative ("…is also a good plan").
    var plan: String? {
        switch self {
        case .fishForQueen: "leading a low spade to flush out the Q♠"
        case .voidShortSuit: "getting rid of your short suit"
        case .cashSafeHighCard: "playing a high card while everyone can still follow suit"
        case .dumpQueen: "dumping the Q♠"
        case .dumpHighSpade: "throwing away a high spade"
        case .stopTheMoon: "stopping the moon shot"
        default: nil
        }
    }
}

public struct Principle: Sendable {
    public let kind: PrincipleKind
    /// The legal cards that follow this principle.
    public let cards: Set<Card>
    /// Higher wins ties; negative means "avoid".
    public let priority: Int
    let reason: @Sendable (Card) -> String

    public func reason(for card: Card) -> String { reason(card) }
}

public enum Principles {
    /// Every principle that applies to `seat`'s move right now.
    public static func detect(state: GameState, seat: Int, names: [String]) -> [Principle] {
        guard state.phase == .playing, state.turn == seat, let trick = state.currentTrick else { return [] }
        let options = state.legalPlays(for: seat)
        guard !options.isEmpty else { return [] }
        let tracker = CardTracker(state: state, seat: seat)
        return trick.leadSuit == nil
            ? leading(options: options, state: state, tracker: tracker, names: names)
            : following(options: options, trick: trick, state: state, tracker: tracker, names: names)
    }

    /// The most important principle a card follows (nil: none, or only "avoid" ones).
    public static func strongest(for card: Card, in principles: [Principle]) -> Principle? {
        principles.filter { $0.cards.contains(card) && $0.priority > 0 }.max { $0.priority < $1.priority }
    }

    /// Net preference for a card: its strongest principle, minus anything it should avoid.
    static func score(_ card: Card, in principles: [Principle]) -> Int {
        let matching = principles.filter { $0.cards.contains(card) }
        let best = matching.filter { $0.priority > 0 }.map(\.priority).max() ?? 0
        let avoid = matching.filter { $0.priority < 0 }.map(\.priority).reduce(0, +)
        return best + avoid
    }

    // MARK: - Leading

    private static func leading(options: [Card], state: GameState, tracker: CardTracker, names: [String]) -> [Principle] {
        var found: [Principle] = []
        let me = tracker.seat
        let opponents = (0..<4).filter { $0 != me }
        let voidSuits = Set(opponents.flatMap { tracker.voids[$0] })
        func voidOwners(_ suit: Suit) -> String {
            opponents.filter { tracker.voids[$0].contains(suit) }.map { names[$0] }.joined(separator: " and ")
        }

        // Leading a suit someone can't follow lets them dump points (or the Q♠) on you.
        for suit in voidSuits {
            let cards = Set(options.filter { $0.suit == suit })
            guard !cards.isEmpty else { continue }
            let owners = voidOwners(suit)
            found.append(Principle(kind: .leadIntoVoid, cards: cards, priority: -40) { _ in
                "\(owners) \(owners.contains(" and ") ? "have" : "has") no \(suit.name) left, so leading one lets them dump points on you."
            })
        }

        // Fish for the queen: low spades are safe when you hold nothing that can catch her.
        let mySpades = tracker.hand(in: .spades)
        let holdsBigSpade = mySpades.contains { $0.rank >= .queen }
        let lowSpades = Set(options.filter { $0.suit == .spades && $0.rank < .queen })
        if tracker.queenOfSpadesOut, !holdsBigSpade, !lowSpades.isEmpty, !voidSuits.contains(.spades) {
            found.append(Principle(kind: .fishForQueen, cards: lowSpades, priority: 85) { card in
                "Lead the \(card) to flush out the Q♠. You have no spade higher than the queen, so she can't land on you."
            })
        }

        // Empty a short club or diamond suit so you can discard points later.
        for suit in [Suit.clubs, .diamonds] where !voidSuits.contains(suit) {
            let mine = tracker.hand(in: suit)
            guard (1...2).contains(mine.count), tracker.unseen(in: suit).count >= 3,
                  let top = mine.max(by: { $0.rank < $1.rank }), options.contains(top) else { continue }
            found.append(Principle(kind: .voidShortSuit, cards: [top], priority: 70) { card in
                let goal = mine.count == 1 ? "short-suit yourself in \(suit.name)" : "start short-suiting yourself in \(suit.name)"
                return "Lead the \(card) to \(goal). Then you can play any card when \(suit.name) are led."
            })
        }

        // Cash a high club or diamond early, while everyone still follows suit.
        let ledBefore: (Suit) -> Int = { suit in state.completedTricks.filter { $0.leadSuit == suit }.count }
        for suit in [Suit.clubs, .diamonds] where !voidSuits.contains(suit) && ledBefore(suit) <= 1 {
            let high = Set(options.filter { $0.suit == suit && $0.rank >= .jack })
            guard !high.isEmpty else { continue }
            found.append(Principle(kind: .cashSafeHighCard, cards: high, priority: 60) { card in
                "Play the \(card) now, while everyone still has \(suit.name) and can't dump points on it."
            })
        }

        // A low heart when plenty of higher ones are still out.
        if let lowHeart = options.filter({ $0.suit == .hearts }).min(by: { $0.rank < $1.rank }) {
            let higher = tracker.unseen(in: .hearts).filter { $0.rank > lowHeart.rank }.count
            if higher >= 2 {
                found.append(Principle(kind: .leadLowHeart, cards: [lowHeart], priority: 55) { card in
                    "Lead the \(card). With \(higher) higher hearts still out, someone else should win the trick."
                })
            }
        }

        // Otherwise: a low card that others will probably beat.
        for suit in Suit.allCases where suit != .hearts {
            guard let low = options.filter({ $0.suit == suit }).min(by: { $0.rank < $1.rank }), low != .queenOfSpades else { continue }
            let higher = tracker.unseen(in: suit).filter { $0.rank > low.rank }.count
            guard higher >= 2 else { continue }
            found.append(Principle(kind: .safeLowLead, cards: [low], priority: 50) { card in
                "Lead the \(card). With \(higher) higher \(suit.name) still out, someone else will probably win the trick."
            })
        }
        return found
    }

    // MARK: - Following

    private static func following(options: [Card], trick: Trick, state: GameState, tracker: CardTracker,
                                  names: [String]) -> [Principle] {
        guard let lead = trick.leadSuit, let winner = TrickMath.winningCard(trick), let winnerSeat = trick.winner else { return [] }
        var found: [Principle] = []
        let points = trick.points(rules: state.rules)
        let byRank: (Card, Card) -> Bool = { $0.rank < $1.rank }

        if let shooter = SharpBot.moonThreat(tracker), winnerSeat == shooter, options[0].suit == lead {
            let stealers = Set(options.filter { $0.rank > winner.rank })
            if !stealers.isEmpty {
                found.append(Principle(kind: .stopTheMoon, cards: stealers, priority: 100) { card in
                    "\(names[shooter]) is going for the moon. Take this trick with the \(card) to stop them."
                })
            }
        }

        if options[0].suit != lead {
            // Void in the led suit: a free discard.
            let lacking = "You have no \(lead.name), so"
            if options.contains(.queenOfSpades) {
                found.append(Principle(kind: .dumpQueen, cards: [.queenOfSpades], priority: 90) { _ in
                    "\(lacking) dump the Q♠ on \(names[winnerSeat])!"
                })
            }
            let bigSpades = Set(options.filter { $0.suit == .spades && $0.rank > .queen })
            if tracker.queenOfSpadesOut, !bigSpades.isEmpty {
                found.append(Principle(kind: .dumpHighSpade, cards: bigSpades, priority: 80) { card in
                    "\(lacking) get rid of the \(card) now. If you keep it, it could end up winning the Q♠."
                })
            }
            if let heart = options.filter({ $0.suit == .hearts }).max(by: byRank) {
                found.append(Principle(kind: .dumpHighHeart, cards: [heart], priority: 70) { card in
                    "\(lacking) throw away the \(card) before it wins you a trick later."
                })
            }
            if let high = options.filter({ !$0.isPenalty }).max(by: byRank) {
                found.append(Principle(kind: .shedHighCard, cards: [high], priority: 45) { card in
                    "\(lacking) throw away the \(card). High cards like it can win you tricks you don't want."
                })
            }
            return found
        }

        // Following suit.
        if lead == .spades, winner.rank > .queen, options.contains(.queenOfSpades) {
            found.append(Principle(kind: .queenOnHigherSpade, cards: [.queenOfSpades], priority: 95) { _ in
                "The \(winner) is winning this trick, so drop the Q♠ on it!"
            })
        }
        let isLast = trick.plays.count == 3
        let ducks = options.filter { $0.rank < winner.rank && $0 != .queenOfSpades }
        if isLast, points <= 0,
           let top = options.filter({ $0 != .queenOfSpades }).max(by: byRank), top.rank > winner.rank {
            found.append(Principle(kind: .winCleanTrickLast, cards: [top], priority: 65) { card in
                "You play last and this trick has no points, so win it with the \(card) and get rid of a high card."
            })
        }
        if let duck = ducks.max(by: byRank) {
            let pts = points > 0 ? " The trick already has \(points) point\(points == 1 ? "" : "s") in it." : ""
            found.append(Principle(kind: .duck, cards: [duck], priority: 60) { card in
                "Play the \(card) to stay under the \(winner) and let someone else win.\(pts)"
            })
            let lower = Set(ducks).subtracting([duck])
            if !lower.isEmpty {
                found.append(Principle(kind: .duck, cards: lower, priority: 40) { card in
                    "The \(card) also stays under the \(winner), so you won't win the trick."
                })
            }
        } else if !isLast, let low = options.filter({ $0 != .queenOfSpades }).min(by: byRank) {
            found.append(Principle(kind: .cantDuckPlayLow, cards: [low], priority: 55) { card in
                "You can't go under the \(winner), so play your lowest \(lead.singular) and hope someone plays higher."
            })
        }
        return found
    }
}
