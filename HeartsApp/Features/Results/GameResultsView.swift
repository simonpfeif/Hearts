import SwiftUI
import UIKit
import HeartsEngine

/// The page after a game: who won, the final standings, what the game did to your league and level
/// (LP and XP open the "Leagues & XP" guide), every hand's points, a few stats, and the coach's look
/// back at the last hand.
struct GameResultsView: View {
    let game: GameController
    var onExit: () -> Void
    var onPlayAgain: () -> Void

    @State private var guide: ProgressTopic?
    @Environment(\.openURL) private var openURL

    private var state: GameState { game.state }
    private var youWon: Bool { state.winners.contains(GameController.you) }
    private var place: Int { PlayerProgress.place(of: GameController.you, in: state) }

    var body: some View {
        ZStack {
            Theme.tableBackground
            ScrollView {
                VStack(spacing: 16) {
                    header
                    standings
                    if let finished = game.finishedGame {
                        progressCard(finished)
                    } else {
                        practiceNote
                    }
                    GuideCard(icon: "list.number", tint: Theme.red, title: "Every hand") {
                        HandHistoryGrid(players: game.players, history: state.handHistory, fitsAllRows: true)
                    }
                    statsCard
                    if game.coachEnabled, !game.handReview.lines.isEmpty {
                        // The last hand's review (it has its own "Coach review" heading).
                        CoachReview(review: game.handReview, players: game.players,
                                    onReport: AppEnvironment.showsHintReports ? { reportReview() } : nil)
                            .padding(18)
                            .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
                    }
                    buttons
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .fullScreenCover(item: $guide) { topic in
            ProgressGuideView(progress: game.finishedGame?.after ?? PlayerProgress(), topic: topic) { guide = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("results")
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: 6) {
            Text(youWon ? "🏆" : "🃏").font(.system(size: 64))
            Text(MomentView.winnerText(state.winners, players: game.players))
                .font(.rounded(32, .heavy))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("results.title")
            Text("You finished \(Self.ordinal(place)) with \(state.scores[GameController.you]) points")
                .font(.rounded(16, .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var standings: some View {
        GuideCard(icon: "flag.checkered", tint: Theme.ink.opacity(0.7), title: "Final scores") {
            VStack(spacing: 8) {
                ForEach(state.standings, id: \.self) { seat in
                    HStack(spacing: 8) {
                        Text(Self.medal(PlayerProgress.place(of: seat, in: state)))
                            .font(.system(size: 22))
                            .frame(width: 30)
                        ScoreRow(player: game.players[seat], total: state.scores[seat])
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("results.total.\(seat)")
                }
            }
        }
    }

    private func progressCard(_ finished: FinishedGame) -> some View {
        GuideCard(icon: "chart.line.uptrend.xyaxis", tint: finished.after.rank.league.color, title: "Your progress") {
            ResultsPanel(update: finished.update, onExplain: { guide = $0 })
            LeagueProgressRow(before: finished.before, after: finished.after)
            LevelProgressRow(before: finished.before, after: finished.after)
            ForEach(Rewards.unlocked(from: finished.before.level, to: finished.after.level)) { reward in
                UnlockedRow(reward: reward, level: finished.after.level)
            }
            Button { guide = .league } label: {
                Label("See your leagues and rewards", systemImage: "info.circle")
                    .font(.rounded(14, .bold))
                    .foregroundStyle(Theme.diamondBlue)
            }
            .accessibilityIdentifier("results.howItWorks")
        }
    }

    private var practiceNote: some View {
        GuideCard(icon: "graduationcap.fill", tint: Theme.ink.opacity(0.7), title: "Practice game") {
            Paragraph("Practice games don't change your league or level. Play a ranked game from Home to earn LP and XP.")
        }
        .accessibilityIdentifier("results.practice")
    }

    private var statsCard: some View {
        let stats = GameStats(history: state.handHistory, seat: GameController.you)
        return GuideCard(icon: "chart.bar.fill", tint: Theme.diamondBlue, title: "Your game") {
            HStack(spacing: 10) {
                StatTile(value: "\(stats.hands)", label: "Hands")
                StatTile(value: "\(stats.cleanHands)", label: "No points")
                StatTile(value: stats.bestHand.map { "\($0)" } ?? "—", label: "Best hand")
                StatTile(value: "\(stats.moons)", label: stats.moons == 1 ? "Moon" : "Moons")
            }
        }
        .accessibilityIdentifier("results.stats")
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button("Play Again", action: onPlayAgain)
                .buttonStyle(PillButtonStyle(color: .white, foreground: Theme.red))
                .accessibilityIdentifier("summary.playAgain")
            Button("Home", action: onExit)
                .font(.rounded(16, .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.vertical, 6)
                .accessibilityIdentifier("summary.home")
        }
        .padding(.top, 4)
        .padding(.horizontal, 20)
    }

    /// TESTING ONLY (remove before release): open a pre-filled GitHub issue about the last hand's review.
    private func reportReview() {
        guard let report = game.reviewReport(note: "") else { return }
        let link = HintReportLink.link(for: report)
        if let position = link.clipboard { UIPasteboard.general.string = position }
        openURL(link.url)
    }

    static func ordinal(_ place: Int) -> String { ["1st", "2nd", "3rd", "4th"][place - 1] }
    static func medal(_ place: Int) -> String { ["🥇", "🥈", "🥉", "4"][place - 1] }
}

/// Your numbers across a game's hands.
struct GameStats: Equatable {
    let hands: Int
    /// Hands where you took no points.
    let cleanHands: Int
    /// Your fewest points in a hand (the J♦ can make it negative); nil before any hand.
    let bestHand: Int?
    let moons: Int

    init(history: [HandResult], seat: Int) {
        hands = history.count
        cleanHands = history.filter { $0.rawPoints[seat] == 0 }.count
        bestHand = history.map { $0.scoreDeltas[seat] }.min()
        moons = history.filter { $0.moonShooter == seat }.count
    }
}

// MARK: - Progress bars

/// Your league and LP, filling from where you were before the game to where you are now.
struct LeagueProgressRow: View {
    let before: PlayerProgress
    let after: PlayerProgress
    @State private var filled = false

    /// Where the bar starts: your LP before the game, or empty when the game moved you to a new rank.
    static func startFraction(before: PlayerProgress, after: PlayerProgress) -> Double {
        guard before.rank == after.rank else { return 0 }
        return fraction(before)
    }

    static func fraction(_ progress: PlayerProgress) -> Double {
        guard progress.rank.league != .champion else { return 1 }
        return Double(progress.lp) / Double(progress.lpToAdvance())
    }

    var body: some View {
        HStack(spacing: 12) {
            LeagueBadge(rank: after.rank, size: 44)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(after.rank.description).font(.rounded(16, .heavy)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(detail)
                        .font(.rounded(13, .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.6))
                        .monospacedDigit()
                }
                if let series = after.series {
                    LightSeriesPips(series: series)
                } else {
                    MeterBar(value: filled ? Self.fraction(after) : Self.startFraction(before: before, after: after),
                             tint: after.rank.league.color)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("results.league")
        .onAppear { withAnimation(.smooth(duration: 0.9).delay(0.4)) { filled = true } }
    }

    private var detail: String {
        if after.series != nil { return "Promotion series" }
        if after.rank.league == .champion { return "\(after.lp) LP" }
        return "\(after.lp) / \(after.lpToAdvance()) LP"
    }
}

/// Your level and XP, filling from before the game to now.
struct LevelProgressRow: View {
    let before: PlayerProgress
    let after: PlayerProgress
    @State private var filled = false

    static func fraction(_ progress: PlayerProgress) -> Double {
        Double(progress.xp) / Double(ProgressionConfig.standard.xpToNextLevel(from: progress.level))
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.indigo.gradient).frame(width: 44, height: 44)
                Text("\(after.level)").font(.rounded(18, .heavy)).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Level \(after.level)").font(.rounded(16, .heavy)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("\(after.xp) / \(ProgressionConfig.standard.xpToNextLevel(from: after.level)) XP")
                        .font(.rounded(13, .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.6))
                        .monospacedDigit()
                }
                MeterBar(value: filled ? Self.fraction(after) : (before.level == after.level ? Self.fraction(before) : 0),
                         tint: .indigo)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("results.level")
        .onAppear { withAnimation(.smooth(duration: 0.9).delay(0.6)) { filled = true } }
    }
}

/// "New card back: Ocean", with a button to use it straight away.
struct UnlockedRow: View {
    let reward: Reward
    let level: Int
    private let appearance = Appearance.shared

    var body: some View {
        HStack(spacing: 12) {
            RewardPreview(reward: reward, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text("UNLOCKED")
                    .font(.rounded(11, .heavy))
                    .tracking(0.6)
                    .foregroundStyle(.indigo)
                Text("\(reward.name) \(reward.kind.displayName.lowercased())")
                    .font(.rounded(16, .heavy))
                    .foregroundStyle(Theme.ink)
            }
            Spacer(minLength: 4)
            if appearance.isSelected(reward) {
                Label("In use", systemImage: "checkmark")
                    .font(.rounded(13, .heavy))
                    .foregroundStyle(.green)
            } else {
                Button { withAnimation(Theme.snappy) { appearance.select(reward, level: level) } } label: {
                    Text("Use it")
                        .font(.rounded(13, .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Color.indigo, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("results.use.\(reward.id)")
            }
        }
        .padding(12)
        .background(Color.indigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("results.unlocked.\(reward.id)")
    }
}

/// Promotion series pips for a white card.
struct LightSeriesPips: View {
    let series: PromotionSeries

    var body: some View {
        let config = ProgressionConfig.standard
        HStack(spacing: 6) {
            ForEach(0..<(config.seriesWinsNeeded + config.seriesLossesAllowed - 1), id: \.self) { i in
                Circle()
                    .fill(i < series.wins ? Color.green
                          : i < series.wins + series.losses ? Theme.red : Color.black.opacity(0.12))
                    .frame(width: 12, height: 12)
            }
        }
    }
}
