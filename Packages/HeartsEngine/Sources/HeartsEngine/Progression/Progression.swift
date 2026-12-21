// Leagues, League Points (LP) and XP. All tuning numbers live in `ProgressionConfig`.

public enum League: Int, CaseIterable, Codable, Sendable, Comparable {
    case bronze, silver, gold, platinum, diamond, champion

    public static func < (lhs: League, rhs: League) -> Bool { lhs.rawValue < rhs.rawValue }

    public var displayName: String {
        switch self {
        case .bronze: "Bronze"
        case .silver: "Silver"
        case .gold: "Gold"
        case .platinum: "Platinum"
        case .diamond: "Diamond"
        case .champion: "Champion"
        }
    }

    var next: League? { League(rawValue: rawValue + 1) }
    var previous: League? { League(rawValue: rawValue - 1) }
}

/// A league plus a division: III (entry) → II → I (top). Champion has a single division.
public struct LeagueRank: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    public let league: League
    /// 3, 2 or 1. Always 1 for Champion.
    public let division: Int

    public init(_ league: League, _ division: Int) {
        self.league = league
        self.division = league == .champion ? 1 : division
    }

    public static let start = LeagueRank(.bronze, 3)

    public static func < (lhs: LeagueRank, rhs: LeagueRank) -> Bool {
        lhs.league != rhs.league ? lhs.league < rhs.league : lhs.division > rhs.division
    }

    public var description: String {
        league == .champion ? "Champion" : "\(league.displayName) \(["I", "II", "III"][division - 1])"
    }

    /// The next rank up, or nil at Champion.
    var promoted: LeagueRank? {
        if league == .champion { return nil }
        if division > 1 { return LeagueRank(league, division - 1) }
        return league.next.map { LeagueRank($0, 3) }
    }

    /// The next rank down, or nil at Bronze III.
    var demoted: LeagueRank? {
        if league == .champion { return LeagueRank(.diamond, 1) }
        if division < 3 { return LeagueRank(league, division + 1) }
        return league.previous.map { LeagueRank($0, 1) }
    }

    /// Moving up from here into a new league requires a promotion series.
    public var needsSeriesToAdvance: Bool { division == 1 && league >= .platinum && league < .champion }
}

public struct ProgressionConfig: Sendable {
    /// LP needed to leave each division of a league.
    public var lpPerDivision: [League: Int] = [
        .bronze: 100, .silver: 120, .gold: 150, .platinum: 180, .diamond: 200, .champion: .max,
    ]
    /// LP change for finishing 1st, 2nd, 3rd, 4th: gains shrink and losses grow as you climb.
    public var lpForPlace: [League: [Int]] = [
        .bronze: [35, 15, -5, -10],
        .silver: [30, 12, -8, -15],
        .gold: [28, 10, -10, -22],
        .platinum: [25, 8, -12, -28],
        .diamond: [22, 5, -15, -32],
        .champion: [20, 3, -18, -35],
    ]
    /// Leagues where you can't lose LP below 0 or drop a division.
    public var protectedLeagues: Set<League> = [.bronze, .silver]
    /// LP you land on after a demotion or a failed promotion series.
    public var lpAfterSetback = 60
    /// Games after reaching a new league during which you can't be demoted out of it.
    public var newLeagueShieldGames = 5
    /// Promotion series: first to this many top-2 finishes wins, first to this many misses fails.
    public var seriesWinsNeeded = 2
    public var seriesLossesAllowed = 2

    /// XP for finishing 1st–4th, per hand played, and bonuses.
    public var xpForPlace = [100, 60, 40, 25]
    public var xpPerHand = 10
    public var xpCleanHandBonus = 10
    public var xpMoonBonus = 50

    public init() {}

    public static let standard = ProgressionConfig()

    /// The most XP any one level asks for, so late levels stay a few games apart.
    public var maxXPPerLevel = 500

    /// XP needed to go from `level` to `level + 1`: 150, 200, 250 … then flat at `maxXPPerLevel`.
    public func xpToNextLevel(from level: Int) -> Int { min(150 + 50 * (level - 1), maxXPPerLevel) }

    /// CPU opponents for each rank (division I swaps in a stronger bot than III).
    /// Bronze is all beginners (they never go for the moon); they get sharper each division,
    /// see `beginnerMistakeRate(for:)`. From Silver up, each division swaps in one stronger CPU.
    public func opponents(for rank: LeagueRank) -> [BotTier] {
        switch (rank.league, rank.division) {
        case (.bronze, _): [.rookie, .rookie, .rookie]
        case (.silver, 3): [.casual, .casual, .solid]
        case (.silver, 2): [.casual, .solid, .solid]
        case (.silver, _): [.solid, .solid, .solid]
        case (.gold, 3): [.solid, .solid, .sharp]
        case (.gold, 2): [.solid, .sharp, .sharp]
        case (.gold, _): [.sharp, .sharp, .sharp]
        case (.platinum, 3): [.sharp, .sharp, .sharp]
        case (.platinum, 2): [.sharp, .sharp, .expert]
        case (.platinum, _): [.sharp, .expert, .expert]
        case (.diamond, 3): [.expert, .expert, .expert]
        case (.diamond, 2): [.expert, .expert, .master]
        case (.diamond, _): [.expert, .master, .master]
        case (.champion, _): [.master, .master, .master]
        }
    }

    /// How often the Bronze beginners make a mistake, by division, so Bronze gets harder like
    /// every other league. With no mistakes a beginner plays about as well as a Casual CPU,
    /// which leads into Silver III. nil: the tier's default (outside Bronze).
    public func beginnerMistakeRate(for rank: LeagueRank) -> Double? {
        guard rank.league == .bronze else { return nil }
        return switch rank.division {
        case 3: 0.40
        case 2: 0.30
        default: 0.20
        }
    }

    /// The bots for a ranked table at this rank.
    public func makeOpponentBots(for rank: LeagueRank) -> [any Bot] {
        opponents(for: rank).map { $0.makeBot(blunderRate: $0 == .rookie ? beginnerMistakeRate(for: rank) : nil) }
    }
}

/// A promotion series in progress.
public struct PromotionSeries: Hashable, Codable, Sendable {
    public var wins = 0
    public var losses = 0
}

/// What one finished game did to your progress, for the results screen.
public struct ProgressUpdate: Hashable, Sendable {
    public enum Event: Hashable, Sendable {
        case promoted(to: LeagueRank)
        case demoted(to: LeagueRank)
        case seriesStarted
        case seriesWon(to: LeagueRank)
        case seriesFailed
        case leveledUp(to: Int)
    }

    public let place: Int
    public let lpChange: Int
    public let xpGained: Int
    public let events: [Event]
}

/// The player's long-term progress. Pure value type: the app saves it, the engine updates it.
public struct PlayerProgress: Hashable, Codable, Sendable {
    public private(set) var rank: LeagueRank = .start
    public private(set) var lp = 0
    public private(set) var series: PromotionSeries?
    /// Remaining games of demotion protection after entering a new league.
    public private(set) var shieldGames = 0
    public private(set) var level = 1
    /// XP earned toward the next level.
    public private(set) var xp = 0
    public private(set) var gamesPlayed = 0
    public private(set) var gamesWon = 0
    public private(set) var bestRank: LeagueRank = .start

    public init() {}

    public func lpToAdvance(_ config: ProgressionConfig = .standard) -> Int {
        config.lpPerDivision[rank.league] ?? 100
    }

    /// Your finishing place (1–4) in a finished game; ties share the better place.
    public static func place(of seat: Int, in state: GameState) -> Int {
        let mine = state.scores[seat]
        return 1 + state.scores.filter { $0 < mine }.count
    }

    /// Records a finished game and returns what changed.
    public mutating func record(game state: GameState, seat: Int = 0,
                                config: ProgressionConfig = .standard) -> ProgressUpdate {
        precondition(state.phase == .gameOver)
        return record(place: Self.place(of: seat, in: state), hands: state.handHistory, seat: seat, config: config)
    }

    /// Records a finish in `place` (1–4) after the given hands.
    /// Leaving a ranked game unfinished (starting a new one over it) counts as a last-place finish,
    /// so a game you're losing can't be dodged. No hand bonuses: the hands weren't finished.
    @discardableResult
    public mutating func recordForfeit(config: ProgressionConfig = .standard) -> ProgressUpdate {
        record(place: 4, hands: [], config: config)
    }

    public mutating func record(place: Int, hands: [HandResult], seat: Int = 0,
                                config: ProgressionConfig = .standard) -> ProgressUpdate {
        precondition((1...4).contains(place), "place is 1–4")
        var events: [ProgressUpdate.Event] = []
        gamesPlayed += 1
        if place == 1 { gamesWon += 1 }

        // XP
        var xpGained = config.xpForPlace[place - 1] + config.xpPerHand * hands.count
        for hand in hands {
            if hand.rawPoints[seat] == 0 { xpGained += config.xpCleanHandBonus }
            if hand.moonShooter == seat { xpGained += config.xpMoonBonus }
        }
        xp += xpGained
        while xp >= config.xpToNextLevel(from: level) {
            xp -= config.xpToNextLevel(from: level)
            level += 1
            events.append(.leveledUp(to: level))
        }

        // League
        let lpBefore = lp
        let shielded = shieldGames > 0
        if shielded { shieldGames -= 1 }
        if var current = series {
            if place <= 2 { current.wins += 1 } else { current.losses += 1 }
            if current.wins >= config.seriesWinsNeeded, let up = rank.promoted {
                series = nil
                setRank(up)
                lp = 0
                events.append(.seriesWon(to: up))
            } else if current.losses >= config.seriesLossesAllowed {
                series = nil
                lp = config.lpAfterSetback
                events.append(.seriesFailed)
            } else {
                series = current
            }
            return ProgressUpdate(place: place, lpChange: 0, xpGained: xpGained, events: events)
        }

        let change = (config.lpForPlace[rank.league] ?? [0, 0, 0, 0])[place - 1]
        lp += change
        let threshold = lpToAdvance(config)
        if lp >= threshold {
            if rank.needsSeriesToAdvance {
                lp = threshold
                series = PromotionSeries()
                events.append(.seriesStarted)
            } else if let up = rank.promoted {
                lp -= threshold
                setRank(up)
                events.append(.promoted(to: up))
            }
        } else if lp < 0 {
            // Within a league LP just stops at 0; you can only fall out of a league from its
            // lowest division, and not while protected or freshly promoted.
            let canDropLeague = rank.division == 3 && !shielded
                && !config.protectedLeagues.contains(rank.league) && rank != .start
            if canDropLeague, let down = rank.demoted {
                setRank(down)
                lp = config.lpAfterSetback
                events.append(.demoted(to: down))
            } else {
                lp = 0
            }
        }
        return ProgressUpdate(place: place, lpChange: lp - lpBefore, xpGained: xpGained, events: events)
    }

    private mutating func setRank(_ new: LeagueRank) {
        if new.league > rank.league { shieldGames = ProgressionConfig.standard.newLeagueShieldGames }
        rank = new
        if new > bestRank { bestRank = new }
    }

    /// Debug/test hook to jump to a rank (and optionally a level).
    public mutating func debugSet(rank: LeagueRank, lp: Int = 0, level: Int? = nil, xp: Int = 0) {
        self.rank = rank
        self.lp = lp
        series = nil
        shieldGames = 0
        if rank > bestRank { bestRank = rank }
        if let level {
            self.level = max(1, level)
            self.xp = xp
        }
    }
}
