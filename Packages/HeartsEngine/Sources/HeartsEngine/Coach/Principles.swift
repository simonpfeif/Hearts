/// Named rules of good Hearts play. The coach uses them two ways: to choose between cards the
/// search rates as equally good (within its noise), and to say *why* a card is right in words a
/// player would use. They never override a card the search clearly prefers.
public enum PrincipleKind: String, Sendable, CaseIterable {
    case stopTheMoon
    case spoilTheMoon
    case dontFeedTheMoon
    case leadToStopMoon
    case queenOnHigherSpade
    case dumpQueen
    case fishForQueen
    case dumpHighSpade
    case dumpHighHeart
    case voidShortSuit
    case winCleanTrickLast
    case winHoldingQueen
    case duck
    case cashSafeHighCard
    case cantDuckPlayLow
    case shedHighCard
    case leadLowHeart
    case safeLowLead
    case leadIntoVoid
    case highSpadeUnderQueen

    /// The idea as an alternative card, finishing "Also a good choice: …" (nil: not worth naming).
    func alternative(_ card: Card) -> String? {
        switch self {
        case .fishForQueen: "the \(card), a low spade to flush out the Q♠"
        case .voidShortSuit: "the \(card), to start running out of \(card.suit.name)"
        case .cashSafeHighCard: "the \(card), while everyone can still follow suit"
        case .dumpQueen: "dumping the Q♠"
        case .dumpHighSpade: "the \(card), to get rid of a high spade"
        case .stopTheMoon, .spoilTheMoon, .leadToStopMoon: "the \(card), to stop the moon shot"
        case .dontFeedTheMoon: "the \(card), to keep your points away from the moon shooter"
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
    /// Points the search may rate this card worse than the best and it still gets picked, for plays
    /// that are right for a reason the playouts undervalue (0: only within the search's noise).
    public var tolerance: Double = 0
    let reason: @Sendable (Card) -> String

    init(kind: PrincipleKind, cards: Set<Card>, priority: Int, tolerance: Double = 0,
         reason: @escaping @Sendable (Card) -> String) {
        self.kind = kind
        self.cards = cards
        self.priority = priority
        self.tolerance = tolerance
        self.reason = reason
    }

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

    /// True when `card` is the A♠ or K♠, it would be winning the trick, the Q♠ is still with another
    /// player, and someone still has to play: they can drop the queen on it without any risk.
    static func queenCanLand(on card: Card, state: GameState, tracker: CardTracker) -> Bool {
        guard card.suit == .spades, card.rank > .queen, tracker.queenOfSpadesOut,
              let trick = state.currentTrick, trick.plays.count < 3 else { return false }
        if let lead = trick.leadSuit {
            guard lead == .spades, let winner = TrickMath.winningCard(trick), card.rank > winner.rank else { return false }
        }
        return true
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

        // Stop a moon shot: a heart nobody can beat takes a point away from the shooter.
        if let shooter = Moon.threat(state: state, against: me),
           let heart = options.filter({ $0.suit == .hearts && MoonPolicy.isBoss($0, state: state, seat: me) })
            .max(by: { $0.rank < $1.rank }) {
            found.append(Principle(kind: .leadToStopMoon, cards: [heart], priority: 100) { card in
                "\(names[shooter]) has taken every point so far and may be going for the moon. Lead the \(card): nobody can beat it, so you take a heart and stop them."
            })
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

        // A♠ or K♠ led while the Q♠ is still out: whoever holds her drops her on it for free.
        let queenBait = Set(options.filter { queenCanLand(on: $0, state: state, tracker: tracker) })
        if !queenBait.isEmpty {
            found.append(Principle(kind: .highSpadeUnderQueen, cards: queenBait, priority: -50) { card in
                "The Q♠ is still out, so whoever holds it can drop it on the \(card)."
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
            let cash: @Sendable (Card) -> String = { card in
                "Play the \(card) now, while everyone still has \(suit.name) and can't dump points on it."
            }
            // Holding a sure winner and a lower high card (A♦ and Q♦ with the K♦ out): cash the sure one
            // first. It wins this safe trick just the same, and the lower one keeps its chance to lose later.
            let bosses = high.filter { MoonPolicy.isBoss($0, state: state, seat: me) }
            if !bosses.isEmpty,
               let kept = high.subtracting(bosses).max(by: { $0.rank < $1.rank }) {
                let beaters = tracker.unseen(in: suit).filter { $0.rank > kept.rank }
                let beater = beaters.count == 1 ? "the \(beaters[0])" : "a higher \(suit.singular)"
                found.append(Principle(kind: .cashSafeHighCard, cards: bosses, priority: 62) { card in
                    cash(card) + " Keep the \(kept) for later: it can still lose to \(beater) then."
                })
                found.append(Principle(kind: .cashSafeHighCard, cards: high.subtracting(bosses), priority: 60, reason: cash))
            } else {
                found.append(Principle(kind: .cashSafeHighCard, cards: high, priority: 60, reason: cash))
            }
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

        if let shooter = Moon.threat(state: state, against: tracker.seat) {
            let going = "\(names[shooter]) has taken every point so far and may be going for the moon."
            let cost = state.rules.moonStyle == .addToOthers
                ? "It costs you a few points but saves you 26."
                : "It costs you a few points, but a moon shot would take 26 off their score."
            let penalties = trick.cards.filter(\.isPenalty)
            if winnerSeat == shooter, options[0].suit == lead, !penalties.isEmpty {
                // Taking a trick with a point in it ends the moon shot.
                let stealers = Set(options.filter { $0.rank > winner.rank })
                if !stealers.isEmpty {
                    found.append(Principle(kind: .stopTheMoon, cards: stealers, priority: 100) { card in
                        "\(going) Take this trick with the \(card) to stop them. \(cost)"
                    })
                }
            }
            if options[0].suit != lead {
                let shooterPlayed = trick.plays.contains { $0.seat == shooter }
                let pointCards = Set(options.filter(\.isPenalty))
                if winnerSeat == shooter || !shooterPlayed {
                    // Don't feed the shooter: a heart or the Q♠ on their trick helps them.
                    if !pointCards.isEmpty, pointCards.count < options.count {
                        found.append(Principle(kind: .dontFeedTheMoon, cards: pointCards, priority: -80) { _ in
                            "\(going) Don't give them points."
                        })
                        if let high = options.filter({ !$0.isPenalty }).max(by: byRank) {
                            let target = winnerSeat == shooter ? "on their trick" : "while they can still win this trick"
                            found.append(Principle(kind: .dontFeedTheMoon, cards: [high], priority: 92) { card in
                                "\(going) Don't throw them a point card \(target). Get rid of the \(card) instead."
                            })
                        }
                    }
                } else if !pointCards.isEmpty {
                    // The shooter has played and isn't winning: one point to someone else ends the moon.
                    found.append(Principle(kind: .spoilTheMoon, cards: pointCards, priority: 100) { card in
                        "\(going) Throw the \(card) on \(names[winnerSeat])'s trick: once someone else takes a point, \(names[shooter]) can't shoot the moon."
                    })
                }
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
            // With the Q♠ in your own hand, your K♠ and A♠ can't catch her from anyone, so they aren't
            // the urgent card to shed: prefer a high card of another suit.
            let holdsQueen = tracker.hand.contains(.queenOfSpades)
            let sheddable = options.filter { !$0.isPenalty && !(holdsQueen && $0.suit == .spades && $0.rank > .queen) }
            if let high = (sheddable.isEmpty ? options.filter { !$0.isPenalty } : sheddable).max(by: byRank) {
                found.append(Principle(kind: .shedHighCard, cards: [high], priority: 45) { card in
                    "\(lacking) throw away the \(card). High cards like it can win you tricks you don't want."
                })
            }
            return found
        }

        // Following suit.
        let queenBait = Set(options.filter { queenCanLand(on: $0, state: state, tracker: tracker) })
        if !queenBait.isEmpty {
            found.append(Principle(kind: .highSpadeUnderQueen, cards: queenBait, priority: -50) { card in
                "The Q♠ is still out, so a player after you can drop it on the \(card)."
            })
        }
        if lead == .spades, winner.rank > .queen, options.contains(.queenOfSpades) {
            found.append(Principle(kind: .queenOnHigherSpade, cards: [.queenOfSpades], priority: 95) { _ in
                "The \(winner) is winning this trick, so drop the Q♠ on it!"
            })
        }
        let isLast = trick.plays.count == 3
        let ducks = options.filter { $0.rank < winner.rank && $0 != .queenOfSpades }
        if isLast, points <= 0,
           let top = options.filter({ $0 != .queenOfSpades }).max(by: byRank), top.rank > winner.rank {
            if state.completedTricks.isEmpty {
                // No points are allowed on the first trick: winning it last is free, whatever the playouts say.
                found.append(Principle(kind: .winCleanTrickLast, cards: [top], priority: 65, tolerance: 1.5) { card in
                    "No points can be played on the first trick and you play last, so win it with the \(card) and get rid of a high card."
                })
            } else {
                found.append(Principle(kind: .winCleanTrickLast, cards: [top], priority: 65) { card in
                    "You play last and this trick has no points, so win it with the \(card) and get rid of a high card."
                })
            }
        }
        // The first trick has no points in it whoever wins (standard rules), so from any seat it's a free
        // chance to get rid of a high club. (Playing last is handled above.)
        let freeFirstTrick = state.completedTricks.isEmpty && !isLast && points <= 0
        if freeFirstTrick, let top = options.filter({ !$0.isPenalty }).max(by: byRank), top.rank > winner.rank {
            found.append(Principle(kind: .winCleanTrickLast, cards: [top], priority: 65, tolerance: 1.5) { card in
                "No points can be played on the first trick, so it's a free chance to get rid of a high \(lead.singular) like the \(card)."
            })
        }
        // Holding the Q♠ yourself, nobody can drop it on your trick, so an early clean trick in another suit
        // is a cheap one to win: a chance to get rid of a high card. Not once a player still to play is
        // known to be out of the suit (they could throw a heart on it).
        let later = (trick.plays.count + 1..<4).map { (trick.leader + $0) % 4 }
        if tracker.hand.contains(.queenOfSpades), lead != .spades, lead != .hearts, !isLast, !freeFirstTrick,
           points <= 0, !later.contains(where: { tracker.voids[$0].contains(lead) }),
           let top = options.filter({ !$0.isPenalty }).max(by: byRank), top.rank > winner.rank {
            found.append(Principle(kind: .winHoldingQueen, cards: [top], priority: 65) { card in
                "You hold the Q♠, so nobody can drop it on you. Win with the \(card) to get rid of a high \(lead.singular) while this trick has no points."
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
        } else if !isLast, !freeFirstTrick, let low = options.filter({ $0 != .queenOfSpades }).min(by: byRank) {
            found.append(Principle(kind: .cantDuckPlayLow, cards: [low], priority: 55) { card in
                "You can't go under the \(winner), so play your lowest \(lead.singular) and hope someone plays higher."
            })
        }
        return found
    }
}
