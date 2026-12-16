public struct Play: Codable, Hashable, Sendable {
    public let seat: Int
    public let card: Card
}

public struct Trick: Codable, Hashable, Sendable {
    public let leader: Int
    public private(set) var plays: [Play] = []

    public init(leader: Int) { self.leader = leader }

    public var leadSuit: Suit? { plays.first?.card.suit }
    public var isComplete: Bool { plays.count == 4 }
    public var cards: [Card] { plays.map(\.card) }

    mutating func add(_ play: Play) { plays.append(play) }

    /// Seat currently winning the trick: highest card of the led suit.
    public var winner: Int? {
        guard let lead = leadSuit else { return nil }
        return plays.filter { $0.card.suit == lead }.max { $0.card.rank < $1.card.rank }?.seat
    }

    public func points(rules: RuleSet) -> Int {
        cards.reduce(0) { $0 + $1.points(rules: rules) }
    }
}
