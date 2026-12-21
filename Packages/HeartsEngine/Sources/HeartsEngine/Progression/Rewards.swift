// Level rewards: XP raises your level, and levels unlock new looks (card backs and table felts).
// LP is the other track: it's your league rank and goes up and down with how you place.
// This file holds only what unlocks when; how each look is drawn lives in the app.

public enum RewardKind: String, CaseIterable, Codable, Sendable {
    case cardBack, table

    public var displayName: String {
        switch self {
        case .cardBack: "Card back"
        case .table: "Table"
        }
    }
}

/// One unlockable look.
public struct Reward: Hashable, Sendable, Identifiable {
    public let id: String
    public let kind: RewardKind
    public let name: String
    /// The level that unlocks it; 1 means you start with it.
    public let level: Int

    public init(id: String, kind: RewardKind, name: String, level: Int) {
        self.id = id
        self.kind = kind
        self.name = name
        self.level = level
    }

    public func isUnlocked(atLevel level: Int) -> Bool { level >= self.level }
}

public enum Rewards {
    /// Every look, in unlock order. Early levels come every game or two; later ones are long-term goals.
    public static let all: [Reward] = [
        Reward(id: "back.classic", kind: .cardBack, name: "Classic", level: 1),
        Reward(id: "table.green", kind: .table, name: "Green", level: 1),
        Reward(id: "back.ocean", kind: .cardBack, name: "Ocean", level: 2),
        Reward(id: "table.midnight", kind: .table, name: "Midnight", level: 3),
        Reward(id: "back.sunset", kind: .cardBack, name: "Sunset", level: 4),
        Reward(id: "table.burgundy", kind: .table, name: "Burgundy", level: 6),
        Reward(id: "back.forest", kind: .cardBack, name: "Forest", level: 8),
        Reward(id: "table.plum", kind: .table, name: "Plum", level: 10),
        Reward(id: "back.galaxy", kind: .cardBack, name: "Galaxy", level: 13),
        Reward(id: "table.charcoal", kind: .table, name: "Charcoal", level: 16),
        Reward(id: "back.gold", kind: .cardBack, name: "Gold", level: 20),
    ]

    /// The look you start with for each kind.
    public static func starter(_ kind: RewardKind) -> Reward {
        all.first { $0.kind == kind && $0.level == 1 }!
    }

    public static func of(_ kind: RewardKind) -> [Reward] { all.filter { $0.kind == kind } }

    public static func reward(id: String) -> Reward? { all.first { $0.id == id } }

    /// Looks unlocked by going from `oldLevel` to `newLevel` (both ends: above old, up to new).
    public static func unlocked(from oldLevel: Int, to newLevel: Int) -> [Reward] {
        all.filter { $0.level > oldLevel && $0.level <= newLevel }
    }

    /// The next look still to unlock above `level`, or nil once you have them all.
    public static func next(after level: Int) -> Reward? {
        all.first { $0.level > level }
    }
}
