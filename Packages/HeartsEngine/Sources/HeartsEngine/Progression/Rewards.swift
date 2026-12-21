// Level rewards: XP raises your level, and levels unlock new looks (card backs, table felts and avatars).
// LP is the other track: it's your league rank and goes up and down with how you place.
// This file holds only what unlocks when; how each look is drawn lives in the app.

public enum RewardKind: String, CaseIterable, Codable, Sendable {
    case cardBack, table, avatar

    public var displayName: String {
        switch self {
        case .cardBack: "Card back"
        case .table: "Table"
        case .avatar: "Avatar"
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
    /// Every look, in unlock order: something new nearly every level up to 40, then every other level to 50.
    public static let all: [Reward] = [
        Reward(id: "back.classic", kind: .cardBack, name: "Classic", level: 1),
        Reward(id: "table.green", kind: .table, name: "Green", level: 1),
        Reward(id: "avatar.cool", kind: .avatar, name: "Cool", level: 1),
        Reward(id: "back.ocean", kind: .cardBack, name: "Ocean", level: 2),
        Reward(id: "table.midnight", kind: .table, name: "Midnight", level: 3),
        Reward(id: "back.sunset", kind: .cardBack, name: "Sunset", level: 4),
        Reward(id: "avatar.cowboy", kind: .avatar, name: "Cowboy", level: 5),
        Reward(id: "table.burgundy", kind: .table, name: "Burgundy", level: 6),
        Reward(id: "back.mint", kind: .cardBack, name: "Mint", level: 7),
        Reward(id: "back.forest", kind: .cardBack, name: "Forest", level: 8),
        Reward(id: "avatar.lion", kind: .avatar, name: "Lion", level: 9),
        Reward(id: "table.plum", kind: .table, name: "Plum", level: 10),
        Reward(id: "back.candy", kind: .cardBack, name: "Candy", level: 11),
        Reward(id: "avatar.octopus", kind: .avatar, name: "Octopus", level: 12),
        Reward(id: "back.galaxy", kind: .cardBack, name: "Galaxy", level: 13),
        Reward(id: "table.lagoon", kind: .table, name: "Lagoon", level: 14),
        Reward(id: "avatar.robot", kind: .avatar, name: "Robot", level: 15),
        Reward(id: "table.charcoal", kind: .table, name: "Charcoal", level: 16),
        Reward(id: "back.ember", kind: .cardBack, name: "Ember", level: 17),
        Reward(id: "avatar.penguin", kind: .avatar, name: "Penguin", level: 18),
        Reward(id: "table.desert", kind: .table, name: "Desert", level: 19),
        Reward(id: "back.gold", kind: .cardBack, name: "Gold", level: 20),
        Reward(id: "avatar.owl", kind: .avatar, name: "Owl", level: 21),
        Reward(id: "back.frost", kind: .cardBack, name: "Frost", level: 22),
        Reward(id: "table.pine", kind: .table, name: "Pine", level: 23),
        Reward(id: "avatar.ghost", kind: .avatar, name: "Ghost", level: 24),
        Reward(id: "back.royal", kind: .cardBack, name: "Royal", level: 25),
        Reward(id: "table.rosewood", kind: .table, name: "Rosewood", level: 26),
        Reward(id: "avatar.unicorn", kind: .avatar, name: "Unicorn", level: 27),
        Reward(id: "back.neon", kind: .cardBack, name: "Neon", level: 28),
        Reward(id: "table.aurora", kind: .table, name: "Aurora", level: 29),
        Reward(id: "avatar.wizard", kind: .avatar, name: "Wizard", level: 30),
        Reward(id: "back.blossom", kind: .cardBack, name: "Blossom", level: 31),
        Reward(id: "table.copper", kind: .table, name: "Copper", level: 32),
        Reward(id: "avatar.shark", kind: .avatar, name: "Shark", level: 33),
        Reward(id: "back.storm", kind: .cardBack, name: "Storm", level: 34),
        Reward(id: "table.glacier", kind: .table, name: "Glacier", level: 35),
        Reward(id: "avatar.alien", kind: .avatar, name: "Alien", level: 36),
        Reward(id: "back.jade", kind: .cardBack, name: "Jade", level: 37),
        Reward(id: "table.velvet", kind: .table, name: "Velvet", level: 38),
        Reward(id: "avatar.tiger", kind: .avatar, name: "Tiger", level: 39),
        Reward(id: "back.prism", kind: .cardBack, name: "Prism", level: 40),
        Reward(id: "table.sapphire", kind: .table, name: "Sapphire", level: 42),
        Reward(id: "avatar.dragon", kind: .avatar, name: "Dragon", level: 44),
        Reward(id: "back.phoenix", kind: .cardBack, name: "Phoenix", level: 46),
        Reward(id: "table.obsidian", kind: .table, name: "Obsidian", level: 48),
        Reward(id: "avatar.crown", kind: .avatar, name: "Royalty", level: 50),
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
