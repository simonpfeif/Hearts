public enum Phase: String, Codable, Sendable {
    case passing, playing, handOver, gameOver
}

public enum Action: Hashable, Codable, Sendable {
    case pass(seat: Int, cards: [Card])
    case play(seat: Int, card: Card)
}

public enum EngineError: Error, Equatable, Sendable {
    case wrongPhase
    case notYourTurn
    case illegalCard
    case invalidPass
    case alreadyPassed
}

/// Things that happened while applying an action, in order, for the UI to animate.
public enum GameEvent: Hashable, Sendable {
    case passSubmitted(seat: Int)
    case cardsExchanged(direction: PassDirection)
    case cardPlayed(seat: Int, card: Card)
    case heartsBroken
    case trickWon(seat: Int, trick: Trick, points: Int)
    case handScored(HandResult)
    case gameOver(winners: [Int])
}

public struct HandResult: Hashable, Codable, Sendable {
    /// Points each seat took in tricks this hand, before moon adjustment.
    public let rawPoints: [Int]
    public let moonShooter: Int?
    /// What was added to each seat's game score.
    public let scoreDeltas: [Int]
}

public struct GameState: Codable, Hashable, Sendable {
    public static let seatCount = 4
    public static let passCount = 3

    public let rules: RuleSet
    public private(set) var rng: SeededRNG
    public private(set) var phase: Phase = .passing
    public private(set) var handNumber = 0
    public private(set) var scores = [0, 0, 0, 0]
    public private(set) var hands: [[Card]] = Array(repeating: [], count: 4)

    /// Cards each seat chose to pass this hand (nil until submitted).
    public private(set) var passes: [[Card]?] = Array(repeating: nil, count: 4)
    /// Cards each seat received in the exchange this hand.
    public private(set) var received: [[Card]] = Array(repeating: [], count: 4)

    public private(set) var currentTrick: Trick?
    public private(set) var completedTricks: [Trick] = []
    public private(set) var heartsBroken = false
    /// Points taken in tricks so far this hand.
    public private(set) var handPoints = [0, 0, 0, 0]
    public private(set) var handHistory: [HandResult] = []

    public init(rules: RuleSet = .standard, seed: UInt64) {
        self.rules = rules
        rng = SeededRNG(seed: seed)
        dealHand()
    }

    // MARK: - Queries

    public var passDirection: PassDirection { .forHand(handNumber) }

    /// Whose turn it is to play, or nil outside the playing phase.
    public var turn: Int? {
        guard phase == .playing, let trick = currentTrick else { return nil }
        return (trick.leader + trick.plays.count) % 4
    }

    public var isFirstTrick: Bool { completedTricks.isEmpty }

    public var winners: [Int] {
        guard phase == .gameOver, let best = scores.min() else { return [] }
        return scores.indices.filter { scores[$0] == best }
    }

    /// Seats ordered best (lowest score) to worst; ties keep seat order.
    public var standings: [Int] {
        scores.indices.sorted { scores[$0] != scores[$1] ? scores[$0] < scores[$1] : $0 < $1 }
    }

    /// Every card that has been played this hand, including the current trick.
    public var playedCards: [Card] {
        completedTricks.flatMap(\.cards) + (currentTrick?.cards ?? [])
    }

    public func legalPlays(for seat: Int) -> [Card] {
        guard seat == turn, let trick = currentTrick else { return [] }
        let hand = hands[seat]

        if let lead = trick.leadSuit {
            let following = hand.filter { $0.suit == lead }
            if !following.isEmpty { return following }
            if isFirstTrick {
                let safe = hand.filter { !$0.isPenalty }
                if !safe.isEmpty { return safe }
            }
            return hand
        }

        // Leading.
        if isFirstTrick { return hand.contains(.twoOfClubs) ? [.twoOfClubs] : hand }
        if heartsBroken { return hand }
        let nonHearts = hand.filter { $0.suit != .hearts }
        return nonHearts.isEmpty ? hand : nonHearts
    }

    /// A copy of this state with the hands replaced (same sizes): used by search bots to
    /// try out one possible arrangement of the hidden cards.
    public func replacingHands(_ newHands: [[Card]]) -> GameState {
        precondition(newHands.map(\.count) == hands.map(\.count), "hand sizes must match")
        var copy = self
        copy.hands = newHands
        return copy
    }

    // MARK: - Actions

    @discardableResult
    public mutating func apply(_ action: Action) throws(EngineError) -> [GameEvent] {
        switch action {
        case let .pass(seat, cards): try submitPass(seat: seat, cards: cards)
        case let .play(seat, card): try play(seat: seat, card: card)
        }
    }

    /// Deals the next hand after a hand has been scored.
    public mutating func startNextHand() throws(EngineError) {
        guard phase == .handOver else { throw .wrongPhase }
        handNumber += 1
        dealHand()
    }

    // MARK: - Internals

    private mutating func dealHand() {
        let deck = Card.fullDeck.shuffled(using: &rng)
        hands = (0..<4).map { seat in deck[(seat * 13)..<(seat * 13 + 13)].sorted() }
        passes = Array(repeating: nil, count: 4)
        received = Array(repeating: [], count: 4)
        completedTricks = []
        heartsBroken = false
        handPoints = [0, 0, 0, 0]
        if passDirection == .hold {
            beginPlay()
        } else {
            phase = .passing
            currentTrick = nil
        }
    }

    private mutating func beginPlay() {
        phase = .playing
        let leader = hands.firstIndex { $0.contains(.twoOfClubs) }!
        currentTrick = Trick(leader: leader)
    }

    private mutating func submitPass(seat: Int, cards: [Card]) throws(EngineError) -> [GameEvent] {
        guard phase == .passing else { throw .wrongPhase }
        guard passes[seat] == nil else { throw .alreadyPassed }
        guard cards.count == Self.passCount,
              Set(cards).count == Self.passCount,
              cards.allSatisfy(hands[seat].contains)
        else { throw .invalidPass }

        // Sorted, so the same three cards always make the same game: callers often pick them from a Set,
        // whose order changes from run to run, and the bots' card tracking reads passes in order.
        passes[seat] = cards.sorted()
        var events: [GameEvent] = [.passSubmitted(seat: seat)]
        guard passes.allSatisfy({ $0 != nil }) else { return events }

        let direction = passDirection
        var newHands = hands
        for from in 0..<4 {
            let given = passes[from]!
            let to = direction.target(from: from)
            newHands[from].removeAll { given.contains($0) }
            received[to] = given
        }
        for seat in 0..<4 { newHands[seat] = (newHands[seat] + received[seat]).sorted() }
        hands = newHands
        events.append(.cardsExchanged(direction: direction))
        beginPlay()
        return events
    }

    private mutating func play(seat: Int, card: Card) throws(EngineError) -> [GameEvent] {
        guard phase == .playing else { throw .wrongPhase }
        guard seat == turn else { throw .notYourTurn }
        guard legalPlays(for: seat).contains(card) else { throw .illegalCard }

        hands[seat].removeAll { $0 == card }
        currentTrick!.add(Play(seat: seat, card: card))
        var events: [GameEvent] = [.cardPlayed(seat: seat, card: card)]

        if !heartsBroken && (card.suit == .hearts || (rules.queenBreaksHearts && card == .queenOfSpades)) {
            heartsBroken = true
            events.append(.heartsBroken)
        }

        guard let trick = currentTrick, trick.isComplete else { return events }

        let winner = trick.winner!
        let points = trick.points(rules: rules)
        handPoints[winner] += points
        completedTricks.append(trick)
        events.append(.trickWon(seat: winner, trick: trick, points: points))

        if completedTricks.count == 13 {
            currentTrick = nil
            events.append(contentsOf: scoreHand())
        } else {
            currentTrick = Trick(leader: winner)
        }
        return events
    }

    private mutating func scoreHand() -> [GameEvent] {
        let result = Scoring.handResult(tricks: completedTricks, rules: rules)
        let deltas = result.scoreDeltas
        for seat in 0..<4 { scores[seat] += deltas[seat] }
        handHistory.append(result)

        var events: [GameEvent] = [.handScored(result)]
        if scores.contains(where: { $0 >= rules.endScore }) {
            phase = .gameOver
            events.append(.gameOver(winners: winners))
        } else {
            phase = .handOver
        }
        return events
    }
}

extension GameState {
    /// Test hook (internal, visible to @testable tests): replace the dealt hands and reset play.
    mutating func debugSetHands(_ newHands: [[Card]], skipPassing: Bool = true) {
        hands = newHands.map { $0.sorted() }
        passes = Array(repeating: nil, count: 4)
        received = Array(repeating: [], count: 4)
        completedTricks = []
        heartsBroken = false
        handPoints = [0, 0, 0, 0]
        if skipPassing { beginPlay() } else { phase = .passing; currentTrick = nil }
    }

    /// Test hook: replace the finished tricks (for checks that only read the history).
    mutating func debugSetCompletedTricks(_ tricks: [Trick]) {
        completedTricks = tricks
    }
}
