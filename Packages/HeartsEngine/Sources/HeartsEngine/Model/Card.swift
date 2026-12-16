public enum Suit: Int, CaseIterable, Codable, Hashable, Sendable, Comparable {
    case clubs, diamonds, spades, hearts

    public static func < (lhs: Suit, rhs: Suit) -> Bool { lhs.rawValue < rhs.rawValue }

    public var symbol: String {
        switch self {
        case .clubs: "♣"
        case .diamonds: "♦"
        case .spades: "♠"
        case .hearts: "♥"
        }
    }

    public var isRed: Bool { self == .diamonds || self == .hearts }
}

public enum Rank: Int, CaseIterable, Codable, Hashable, Sendable, Comparable {
    case two = 2, three, four, five, six, seven, eight, nine, ten, jack, queen, king, ace

    public static func < (lhs: Rank, rhs: Rank) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .jack: "J"
        case .queen: "Q"
        case .king: "K"
        case .ace: "A"
        default: String(rawValue)
        }
    }
}

public struct Card: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    public let suit: Suit
    public let rank: Rank

    public init(_ rank: Rank, _ suit: Suit) {
        self.rank = rank
        self.suit = suit
    }

    /// Hand-sorting order: by suit, then rank.
    public static func < (lhs: Card, rhs: Card) -> Bool {
        lhs.suit != rhs.suit ? lhs.suit < rhs.suit : lhs.rank < rhs.rank
    }

    public var description: String { rank.label + suit.symbol }

    public static let twoOfClubs = Card(.two, .clubs)
    public static let queenOfSpades = Card(.queen, .spades)
    public static let jackOfDiamonds = Card(.jack, .diamonds)

    public static let fullDeck: [Card] = Suit.allCases.flatMap { suit in
        Rank.allCases.map { Card($0, suit) }
    }

    /// True for cards that count toward shooting the moon (hearts and Q♠).
    public var isPenalty: Bool { suit == .hearts || self == .queenOfSpades }

    public func points(rules: RuleSet) -> Int {
        if suit == .hearts { return 1 }
        if self == .queenOfSpades { return 13 }
        if rules.jackOfDiamonds && self == .jackOfDiamonds { return -10 }
        return 0
    }
}
