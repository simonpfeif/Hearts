import SwiftUI
import HeartsEngine

/// Which tab of the progress page to open at.
enum ProgressTopic: String, Identifiable, Hashable {
    /// League rank and LP.
    case league
    /// Level, XP and the looks levels unlock.
    case xp
    var id: String { rawValue }
}

/// "Progress": two tracks, shown the way a game shows them rather than spelled out.
/// - League (LP): a path from Bronze up to Champion with you on it. LP go up and down with your place.
/// - Level (XP): a reward track. XP only go up, and levels unlock card backs and table felts.
/// Opened from your league card on Home, or LP/XP on the results page. Every number comes from
/// `ProgressionConfig` and `Rewards`, so the page can't drift from the real rules.
struct ProgressGuideView: View {
    let progress: PlayerProgress
    var config: ProgressionConfig = .standard
    var onClose: () -> Void

    @State private var tab: ProgressTopic
    @State private var showRules = false
    private let appearance = Appearance.shared

    init(progress: PlayerProgress, topic: ProgressTopic = .league, config: ProgressionConfig = .standard,
         onClose: @escaping () -> Void) {
        self.progress = progress
        self.config = config
        self.onClose = onClose
        _tab = State(initialValue: topic)
    }

    var body: some View {
        ZStack {
            Theme.tableBackground
            VStack(spacing: 0) {
                topBar
                ScrollView {
                    Group {
                        switch tab {
                        case .league: leaguePage
                        case .xp: levelPage
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Each tab opens at its top.
                .id(tab)
                AdBanner()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide")
    }

    /// Back, then the League | Level switch: no title, the tabs say what this is.
    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: onClose) {
                Image(systemName: "chevron.left")
                    .font(.rounded(17, .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.18), in: Circle())
            }
            .accessibilityLabel("Back")
            .accessibilityIdentifier("guide.close")
            tabs
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// League | Level, each with the points that drive it.
    private var tabs: some View {
        HStack(spacing: 6) {
            tabButton(.league, icon: progress.rank.league.symbol, title: "League", unit: "LP",
                      tint: progress.rank.league.color)
            tabButton(.xp, icon: "star.fill", title: "Level", unit: "XP", tint: .indigo)
        }
        .padding(4)
        .background(.black.opacity(0.18), in: Capsule())
    }

    private func tabButton(_ topic: ProgressTopic, icon: String, title: String, unit: String, tint: Color) -> some View {
        let chosen = tab == topic
        return Button { withAnimation(Theme.snappy) { tab = topic } } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(chosen ? tint : .white.opacity(0.7))
                Text(title)
                Text(unit)
                    .font(.rounded(11, .heavy))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((chosen ? Theme.ink : Color.white).opacity(0.12), in: Capsule())
            }
            .font(.rounded(15, .heavy))
            .foregroundStyle(chosen ? Theme.ink : .white)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(chosen ? Color.white : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("guide.tab.\(topic.rawValue)")
    }

    // MARK: - League

    private var leaguePage: some View {
        VStack(spacing: 18) {
            leagueHero
            PlaceChips(title: "LP each game", values: config.lpForPlace[progress.rank.league] ?? [])
            LeaguePath(progress: progress, config: config)
            rules
            record
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.lp")
    }

    /// Your badge, big, with how far you are to the next rank.
    private var leagueHero: some View {
        VStack(spacing: 10) {
            LeagueBadge(rank: progress.rank, size: 104)
                .modifier(Glow(color: progress.rank.league.color))
            Text(progress.rank.description)
                .font(.rounded(30, .heavy))
                .foregroundStyle(.white)
            if let series = progress.series {
                SeriesPips(series: series)
                Text("Finish top 2 in \(config.seriesWinsNeeded) games to move up")
                    .font(.rounded(13, .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            } else if let next = nextRank {
                ProgressBar(value: Double(progress.lp) / Double(progress.lpToAdvance(config)),
                            tint: progress.rank.league.color)
                    .frame(maxWidth: 260)
                HStack(spacing: 4) {
                    Text("\(progress.lp) / \(progress.lpToAdvance(config)) LP")
                        .monospacedDigit()
                    Image(systemName: "arrow.right")
                    Text(next.description)
                }
                .font(.rounded(14, .bold))
                .foregroundStyle(.white.opacity(0.85))
            } else {
                Text("\(progress.lp) LP · the top league")
                    .font(.rounded(14, .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("guide.standing")
    }

    private var nextRank: LeagueRank? {
        let r = progress.rank
        if r.league == .champion { return nil }
        if r.division > 1 { return LeagueRank(r.league, r.division - 1) }
        return League(rawValue: r.league.rawValue + 1).map { LeagueRank($0, 3) }
    }

    /// The fine print, folded away.
    private var rules: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(Theme.snappy) { showRules.toggle() } } label: {
                HStack {
                    Label("How it works", systemImage: "questionmark.circle.fill")
                        .font(.rounded(15, .heavy))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.rounded(13, .bold))
                        .rotationEffect(.degrees(showRules ? 180 : 0))
                }
                .foregroundStyle(.white)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("guide.rules")
            if showRules {
                VStack(alignment: .leading, spacing: 8) {
                    RuleLine(icon: "arrow.up.arrow.down", text: "Place well to gain LP, badly to lose them. Gains shrink and losses grow as you climb.")
                    RuleLine(icon: "shield.lefthalf.filled", text: "You never drop below 0 LP in a division, and never out of \(protectedLeaguesText).")
                    RuleLine(icon: "checkmark.shield.fill", text: "A new league protects you for \(config.newLeagueShieldGames) games.")
                    RuleLine(icon: "flag.2.crossed.fill", text: "To leave \(seriesLeaguesText), finish top 2 in \(config.seriesWinsNeeded) of \(config.seriesWinsNeeded + config.seriesLossesAllowed - 1) games.")
                    RuleLine(icon: "door.left.hand.open", text: "Quitting a ranked game counts as 4th.")
                    RuleLine(icon: "graduationcap.fill", text: "Practice games don't count.")
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var record: some View {
        HStack(spacing: 10) {
            FeltStat(value: "\(progress.gamesPlayed)", label: "Games")
            FeltStat(value: "\(progress.gamesWon)", label: "Wins")
            FeltStat(value: progress.bestRank.description, label: "Best")
        }
        .accessibilityIdentifier("guide.record")
    }

    /// "Platinum I and Diamond I": the divisions that end in a promotion series.
    private var seriesLeaguesText: String {
        listed(League.allCases.map { LeagueRank($0, 1) }.filter(\.needsSeriesToAdvance).map(\.description))
    }

    private var protectedLeaguesText: String {
        listed(League.allCases.filter { config.protectedLeagues.contains($0) }.map(\.displayName))
    }

    private func listed(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " or " + names.last!
    }

    // MARK: - Level

    private var levelPage: some View {
        VStack(spacing: 18) {
            levelHero
            if let next = Rewards.next(after: progress.level) {
                NextReward(reward: next, progress: progress, config: config)
            }
            PlaceChips(title: "XP each game", values: config.xpForPlace, tint: .indigo)
            HStack(spacing: 8) {
                BonusChip(icon: "rectangle.portrait.on.rectangle.portrait.fill", text: "+\(config.xpPerHand) a hand")
                BonusChip(icon: "sparkles", text: "+\(config.xpCleanHandBonus) no points")
                BonusChip(icon: "moon.stars.fill", text: "+\(config.xpMoonBonus) moon")
            }
            RewardTrack(level: progress.level, appearance: appearance)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("guide.xp")
    }

    private var levelHero: some View {
        let needed = config.xpToNextLevel(from: progress.level)
        return VStack(spacing: 10) {
            LevelRing(level: progress.level, fraction: Double(progress.xp) / Double(needed), size: 104)
            Text("Level \(progress.level)")
                .font(.rounded(30, .heavy))
                .foregroundStyle(.white)
            HStack(spacing: 4) {
                Text("\(progress.xp) / \(needed) XP").monospacedDigit()
                Image(systemName: "arrow.right")
                Text("Level \(progress.level + 1)")
            }
            .font(.rounded(14, .bold))
            .foregroundStyle(.white.opacity(0.85))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("guide.level")
    }
}

// MARK: - League path

/// Bronze at the bottom, Champion at the top, with you on it: leagues below you lit and checked,
/// yours highlighted with its divisions, and the ones above locked. The CPU meter shows each
/// league's opponents getting stronger.
struct LeaguePath: View {
    let progress: PlayerProgress
    var config: ProgressionConfig = .standard

    enum Stage { case done, current, locked }

    static func stage(of league: League, for rank: LeagueRank) -> Stage {
        league < rank.league ? .done : league == rank.league ? .current : .locked
    }

    /// 1–6: how strong a league's CPUs are. Each league's line-up is stronger on average than the one
    /// below (checked by tests against `ProgressionConfig.opponents`), so the meter counts up by league.
    static func cpuSkill(_ league: League) -> Int { league.rawValue + 1 }

    /// The average CPU tier over a league's divisions.
    static func averageTier(_ league: League, config: ProgressionConfig = .standard) -> Double {
        let tiers = [3, 2, 1].flatMap { config.opponents(for: LeagueRank(league, $0)) }
        return Double(tiers.map(\.rawValue).reduce(0, +)) / Double(tiers.count)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(League.allCases.reversed().enumerated()), id: \.element) { index, league in
                if index > 0 {
                    // The road between this league and the one above it: lit once you're past it.
                    Capsule()
                        .fill(Self.stage(of: league, for: progress.rank) == .done ? league.color : .white.opacity(0.2))
                        .frame(width: 6, height: 22)
                }
                node(league)
            }
        }
    }

    private func node(_ league: League) -> some View {
        let stage = Self.stage(of: league, for: progress.rank)
        let current = stage == .current
        let badgeRank = current ? progress.rank : LeagueRank(league, 1)
        return HStack(spacing: 14) {
            LeagueBadge(rank: badgeRank, size: current ? 62 : 46, showsDivision: current)
                .saturation(stage == .locked ? 0 : 1)
                .opacity(stage == .locked ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(league.displayName)
                        .font(.rounded(current ? 19 : 16, .heavy))
                        .foregroundStyle(current ? Theme.ink : .white)
                    if current {
                        Text("YOU")
                            .font(.rounded(10, .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.red, in: Capsule())
                    }
                }
                if current, league != .champion {
                    DivisionSteps(rank: progress.rank, tint: league.color)
                }
                SkillMeter(skill: Self.cpuSkill(league), dark: current)
            }
            Spacer(minLength: 4)
            switch stage {
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.green, .white)
            case .current:
                EmptyView()
            case .locked:
                Image(systemName: "lock.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, current ? 14 : 10)
        .background(current ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(stage == .done ? 0.16 : 0.08)),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            if current {
                RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(league.color, lineWidth: 3)
            }
        }
        .shadow(color: current ? league.color.opacity(0.5) : .clear, radius: 12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(league.displayName), \(stage == .done ? "passed" : stage == .current ? "your league" : "locked")")
        .accessibilityIdentifier("guide.league.\(league.displayName)")
    }
}

/// III → II → I for your league: passed divisions filled, yours ringed.
struct DivisionSteps: View {
    let rank: LeagueRank
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            ForEach([3, 2, 1], id: \.self) { division in
                let passed = division > rank.division
                let here = division == rank.division
                Text(["I", "II", "III"][division - 1])
                    .font(.rounded(11, .heavy))
                    .foregroundStyle(passed || here ? .white : Theme.ink.opacity(0.4))
                    .frame(width: 30, height: 20)
                    .background(passed || here ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.black.opacity(0.07)),
                                in: Capsule())
                    .overlay { if here { Capsule().strokeBorder(Theme.ink.opacity(0.6), lineWidth: 1.5) } }
                if division > 1 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(Theme.ink.opacity(0.3))
                }
            }
        }
    }
}

/// CPU strength as a row of six pips.
struct SkillMeter: View {
    let skill: Int
    var dark = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "cpu")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(dark ? Theme.ink.opacity(0.5) : .white.opacity(0.6))
                .padding(.trailing, 2)
            ForEach(1...6, id: \.self) { i in
                Capsule()
                    .fill(i <= skill ? (dark ? Theme.red : Color.white) : (dark ? Theme.ink.opacity(0.12) : .white.opacity(0.2)))
                    .frame(width: 10, height: 5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CPU skill \(skill) of 6")
    }
}

// MARK: - Rewards

/// The next look to earn, with how far off it is.
struct NextReward: View {
    let reward: Reward
    let progress: PlayerProgress
    var config: ProgressionConfig = .standard

    var body: some View {
        HStack(spacing: 14) {
            RewardPreview(reward: reward, size: 58)
            VStack(alignment: .leading, spacing: 3) {
                Text("NEXT UNLOCK")
                    .font(.rounded(11, .heavy))
                    .tracking(0.6)
                    .foregroundStyle(.indigo)
                Text("\(reward.name) \(reward.kind.displayName.lowercased())")
                    .font(.rounded(17, .heavy))
                    .foregroundStyle(Theme.ink)
                Text("Level \(reward.level) · \(xpToGo) XP to go")
                    .font(.rounded(13, .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .indigo.opacity(0.35), radius: 12)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("guide.nextReward")
    }

    /// XP still needed to reach the reward's level.
    var xpToGo: Int {
        var total = config.xpToNextLevel(from: progress.level) - progress.xp
        if reward.level > progress.level + 1 {
            for level in (progress.level + 1)..<reward.level { total += config.xpToNextLevel(from: level) }
        }
        return max(0, total)
    }
}

/// The reward track: how many looks you've collected, then the stretch around where you are (the
/// last two you unlocked and the next five to earn). "Show all" opens the whole track.
struct RewardTrack: View {
    let level: Int
    let appearance: Appearance
    @State private var showAll = false

    /// The looks shown when the track is folded: two behind you and five ahead.
    static func window(atLevel level: Int, behind: Int = 2, ahead: Int = 5) -> [Reward] {
        let all = Rewards.all
        let firstLocked = all.firstIndex { !$0.isUnlocked(atLevel: level) } ?? all.count
        let start = max(0, firstLocked - behind)
        let end = min(all.count, firstLocked + ahead)
        return Array(all[start..<end])
    }

    var body: some View {
        let unlocked = Rewards.all.filter { $0.isUnlocked(atLevel: level) }.count
        VStack(spacing: 8) {
            HStack {
                Text("REWARDS")
                    .font(.rounded(12, .heavy))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Text("\(unlocked) / \(Rewards.all.count) unlocked")
                    .font(.rounded(12, .heavy))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
                    .accessibilityIdentifier("guide.rewards.count")
            }
            .padding(.horizontal, 4)
            ForEach(showAll ? Rewards.all : Self.window(atLevel: level)) { reward in
                row(reward)
            }
            Button { withAnimation(Theme.snappy) { showAll.toggle() } } label: {
                Label(showAll ? "Show less" : "Show all \(Rewards.all.count)", systemImage: showAll ? "chevron.up" : "chevron.down")
                    .font(.rounded(14, .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(.white.opacity(0.16), in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            .accessibilityIdentifier("guide.rewards.toggle")
        }
    }

    private func row(_ reward: Reward) -> some View {
        let unlocked = reward.isUnlocked(atLevel: level)
        let inUse = appearance.isSelected(reward)
        return HStack(spacing: 12) {
            Text("\(reward.level)")
                .font(.rounded(14, .heavy))
                .foregroundStyle(unlocked ? .white : .white.opacity(0.5))
                .frame(width: 32, height: 32)
                .background(unlocked ? AnyShapeStyle(Color.indigo.gradient) : AnyShapeStyle(Color.white.opacity(0.12)), in: Circle())
            RewardPreview(reward: reward, size: 46)
                .saturation(unlocked ? 1 : 0.15)
                .opacity(unlocked ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 1) {
                Text(reward.name)
                    .font(.rounded(16, .heavy))
                    .foregroundStyle(.white)
                Text(reward.kind.displayName)
                    .font(.rounded(12, .semibold))
                    .foregroundStyle(.white.opacity(0.65))
            }
            Spacer(minLength: 4)
            if !unlocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
            } else if inUse {
                Label("In use", systemImage: "checkmark")
                    .font(.rounded(13, .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.green.opacity(0.85), in: Capsule())
            } else {
                Button { withAnimation(Theme.snappy) { appearance.select(reward, level: level) } } label: {
                    Text("Use")
                        .font(.rounded(13, .heavy))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white.opacity(unlocked ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityValue(!unlocked ? "Locked, level \(reward.level)" : inUse ? "In use" : "Unlocked")
        .accessibilityIdentifier("guide.reward.\(reward.id)")
    }
}

/// Your level in a ring that fills with XP.
struct LevelRing: View {
    let level: Int
    let fraction: Double
    var size: CGFloat = 104

    var body: some View {
        ZStack {
            Circle().fill(Color.indigo.gradient).padding(size * 0.11)
            Circle().stroke(.white.opacity(0.2), lineWidth: size * 0.07)
            Circle()
                .trim(from: 0, to: max(0.02, min(1, fraction)))
                .stroke(Theme.gold, style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(level)")
                .font(.roundedFixed(size * 0.38, .heavy))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .modifier(Glow(color: .indigo))
    }
}

// MARK: - Small pieces on the felt

/// 🥇 +35  🥈 +15  🥉 −5  4th −10
struct PlaceChips: View {
    let title: String
    let values: [Int]
    var tint: Color = .green

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.rounded(11, .heavy))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 8) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 2) {
                        Text(["🥇", "🥈", "🥉", "4th"][index])
                            .font(.rounded(index == 3 ? 13 : 18, .heavy))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(height: 24)
                        Text(value > 0 ? "+\(value)" : "\(value)")
                            .font(.rounded(17, .heavy))
                            .foregroundStyle(value > 0 ? .white : value < 0 ? Color(red: 1, green: 0.6, blue: 0.65) : .white)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background((value > 0 ? tint : value < 0 ? Theme.red : .white).opacity(0.28),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

struct BonusChip: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(Theme.gold)
            Text(text).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.rounded(12, .bold))
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(.white.opacity(0.14), in: Capsule())
    }
}

struct RuleLine: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .font(.rounded(13, .bold))
                .foregroundStyle(Theme.gold)
                .frame(width: 20)
            Text(text)
                .font(.rounded(14, .medium))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct FeltStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.rounded(17, .heavy))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.rounded(11, .semibold))
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A soft, slowly breathing glow behind a badge.
struct Glow: ViewModifier {
    let color: Color
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .background {
                Circle()
                    .fill(color.opacity(on ? 0.55 : 0.3))
                    .blur(radius: 28)
                    .scaleEffect(on ? 1.25 : 1.05)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

// MARK: - Building blocks (shared with the results page)

/// A white card with an icon and a title.
struct GuideCard<Content: View>: View {
    let icon: String
    let tint: Color
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(title).font(.rounded(18, .heavy)).foregroundStyle(Theme.ink)
            } icon: {
                Image(systemName: icon).foregroundStyle(tint)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
    }
}

struct Paragraph: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.rounded(15, .medium))
            .foregroundStyle(Theme.ink.opacity(0.8))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A value over a label, on a light tile.
struct StatTile: View {
    let value: String
    let label: String
    var color: Color = Theme.ink

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.rounded(18, .heavy))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.rounded(11, .semibold))
                .foregroundStyle(Theme.ink.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A progress bar for light backgrounds (LeagueCard's ProgressBar is for the felt).
struct MeterBar: View {
    let value: Double
    var tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.08))
                Capsule().fill(tint.gradient)
                    .frame(width: max(8, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 10)
    }
}
