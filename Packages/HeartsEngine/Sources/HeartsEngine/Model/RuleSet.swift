public struct RuleSet: Codable, Hashable, Sendable {
    public enum MoonStyle: String, Codable, Sendable, CaseIterable {
        /// Everyone else gets +26.
        case addToOthers
        /// The shooter gets −26.
        case subtractFromSelf
    }

    /// J♦ is worth −10 to whoever takes it.
    public var jackOfDiamonds: Bool
    /// The game ends when anyone reaches this score.
    public var endScore: Int
    public var moonStyle: MoonStyle
    /// Playing the Q♠ also breaks hearts.
    public var queenBreaksHearts: Bool

    public init(
        jackOfDiamonds: Bool = false,
        endScore: Int = 100,
        moonStyle: MoonStyle = .addToOthers,
        queenBreaksHearts: Bool = true
    ) {
        self.jackOfDiamonds = jackOfDiamonds
        self.endScore = endScore
        self.moonStyle = moonStyle
        self.queenBreaksHearts = queenBreaksHearts
    }

    public static let standard = RuleSet()
}

public enum PassDirection: String, Codable, Sendable, CaseIterable {
    case left, right, across, hold

    /// Hands cycle left, right, across, hold.
    public static func forHand(_ handNumber: Int) -> PassDirection {
        [.left, .right, .across, .hold][handNumber % 4]
    }

    /// Seats run clockwise 0 (you, bottom), 1 (left), 2 (top), 3 (right).
    public func target(from seat: Int) -> Int {
        switch self {
        case .left: (seat + 1) % 4
        case .across: (seat + 2) % 4
        case .right: (seat + 3) % 4
        case .hold: seat
        }
    }
}
