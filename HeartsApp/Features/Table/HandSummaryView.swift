import SwiftUI
import UIKit
import HeartsEngine

struct HandSummaryView: View {
    let game: GameController
    let result: HandResult

    @Environment(\.openURL) private var openURL

    /// TESTING ONLY (remove before release): open a pre-filled GitHub issue about this review.
    private func reportReview() {
        guard let report = game.reviewReport(note: "") else { return }
        let link = HintReportLink.link(for: report)
        if let position = link.clipboard { UIPasteboard.general.string = position }
        openURL(link.url)
    }

    var body: some View {
        // Scrolls only when the notes don't fit (a moon review plus three insights on a small phone).
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollBounceBehavior(.basedOnSize)
        }
        .background(.white, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
    }

    private var content: some View {
        VStack(spacing: 18) {
            header

            VStack(spacing: 10) {
                ForEach(game.state.standings, id: \.self) { seat in
                    row(seat: seat)
                }
            }

            if game.coachEnabled {
                CoachReview(review: game.handReview, players: game.players,
                            onReport: AppEnvironment.showsHintReports ? { reportReview() } : nil)
            }

            Button("Next Hand") { game.nextHand() }.buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("summary.nextHand")
        }
        .padding(24)
    }

    @ViewBuilder private var header: some View {
        if let shooter = result.moonShooter {
            Text("🌙").font(.system(size: 54))
            Text(shooter == GameController.you ? "You shot the moon!" : "\(game.players[shooter].name) shot the moon!")
                .font(.rounded(24, .heavy))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
        } else {
            Text("Hand \(game.state.handNumber + 1)")
                .font(.rounded(26, .heavy))
                .foregroundStyle(Theme.ink)
        }
    }

    /// How a hand's points read at a glance: under 4 is a good hand (green), 4–8 is ordinary (grey),
    /// more is a bad one (red). Negative (the J♦ bonus) counts as good.
    static func deltaColor(_ delta: Int) -> Color {
        switch delta {
        case ..<4: .green
        case 4...8: Theme.ink.opacity(0.45)
        default: Theme.red
        }
    }

    private func row(seat: Int) -> some View {
        ScoreRow(player: game.players[seat], delta: result.scoreDeltas[seat], total: game.state.scores[seat])
    }
}

/// League and XP changes after a ranked game. With `onExplain`, LP and XP are buttons that open
/// the guide to what they mean.
struct ResultsPanel: View {
    let update: ProgressUpdate
    var onExplain: ((ProgressTopic) -> Void)? = nil
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                stat(placeText, label: "Place")
                explained(.league, id: "results.lp") {
                    stat(update.lpChange == 0 ? "—" : (update.lpChange > 0 ? "+\(update.lpChange)" : "\(update.lpChange)"),
                         label: "LP", color: update.lpChange > 0 ? .green : update.lpChange < 0 ? Theme.red : Theme.ink,
                         info: onExplain != nil)
                }
                explained(.xp, id: "results.xp") {
                    stat("+\(update.xpGained)", label: "XP", color: .indigo, info: onExplain != nil)
                }
            }
            ForEach(Array(update.events.enumerated()), id: \.offset) { _, event in
                eventRow(event)
                    .scaleEffect(appeared ? 1 : 0.6)
                    .opacity(appeared ? 1 : 0)
            }
        }
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.3)) { appeared = true } }
    }

    private var placeText: String { ["1st", "2nd", "3rd", "4th"][update.place - 1] }

    /// A tile that opens the guide at `topic` when there's somewhere to open it.
    @ViewBuilder private func explained(_ topic: ProgressTopic, id: String, @ViewBuilder tile: () -> some View) -> some View {
        if let onExplain {
            Button { onExplain(topic) } label: { tile() }
                .buttonStyle(.plain)
                .accessibilityHint(topic == .league ? "Explains League Points" : "Explains XP and levels")
                .accessibilityIdentifier(id)
        } else {
            tile()
        }
    }

    private func stat(_ value: String, label: String, color: Color = Theme.ink, info: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.rounded(20, .heavy)).foregroundStyle(color)
            HStack(spacing: 3) {
                Text(label)
                if info { Image(systemName: "info.circle") }
            }
            .font(.rounded(11, .semibold)).foregroundStyle(Theme.ink.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private func eventRow(_ event: ProgressUpdate.Event) -> some View {
        switch event {
        case .promoted(let rank), .seriesWon(let rank):
            banner(rank: rank, text: "Promoted to \(rank)!", color: rank.league.color)
        case .demoted(let rank):
            banner(rank: rank, text: "Dropped to \(rank)", color: .gray)
        case .seriesStarted:
            banner(icon: "flag.checkered", text: "Promotion series! Finish top 2 in 2 of 3 games", color: .orange)
        case .seriesFailed:
            banner(icon: "arrow.uturn.backward", text: "Series missed. You'll get another shot", color: .gray)
        case .leveledUp(let level):
            banner(icon: "star.fill", text: "Level \(level)!", color: .indigo)
        }
    }

    private func banner(rank: LeagueRank? = nil, icon: String = "", text: String, color: Color) -> some View {
        HStack(spacing: 10) {
            if let rank {
                LeagueBadge(rank: rank, size: 30)
            } else {
                Image(systemName: icon).font(.rounded(16, .bold)).foregroundStyle(color)
            }
            Text(text).font(.rounded(15, .bold)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// "In retrospect": up to three moments where another card would have saved points.
struct CoachReview: View {
    let review: HandReview
    let players: [PlayerInfo]
    /// TESTING ONLY (remove before release): a flag that reports this review as a GitHub issue.
    var onReport: (() -> Void)? = nil

    private var insights: [Insight] { review.insights }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Coach review", systemImage: "graduationcap.fill")
                    .font(.rounded(14, .bold))
                    .foregroundStyle(Theme.ink.opacity(0.7))
                Spacer()
                if let onReport {
                    Button(action: onReport) {
                        Image(systemName: "flag")
                            .font(.rounded(13, .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.4))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Seems wrong? Report this review")
                    .accessibilityIdentifier("summary.reportReview")
                }
            }
            if let moon = review.moon {
                MoonReviewCard(moon: moon)
            }
            if let pass = review.pass {
                ReviewNoteCard(icon: "🔄", headline: pass.headline, points: pass.points, tint: Theme.diamondBlue)
                    .accessibilityIdentifier("summary.pass")
            }
            if review.isEmpty {
                Text("Nicely played, no notes this hand.")
                    .font(.rounded(14, .medium))
                    .foregroundStyle(Theme.ink.opacity(0.75))
            } else {
                ForEach(insights) { insight in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text("Trick \(insight.trickNumber):").bold()
                            Text("\(insight.better.description)")
                                .bold()
                                .foregroundStyle(Theme.suitColor(insight.better.suit))
                            Text(suitColored("instead of \(insight.played.description)"))
                            Spacer(minLength: 0)
                            // A missed moon shot isn't about your own few points (it's 26 to everyone else),
                            // so it gets the moon, not a misleading "−4 pts".
                            Text(insight.shootsMoon ? "🌙 Moon" : "−" + points(insight.pointsSaved))
                                .font(.rounded(13, .heavy))
                                .foregroundStyle(insight.shootsMoon ? Color.indigo : .green)
                        }
                        .font(.rounded(14, .medium))
                        .foregroundStyle(Theme.ink)
                        Text(suitColored(insight.reason))
                            .font(.rounded(12, .medium))
                            .foregroundStyle(Theme.ink.opacity(0.65))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(Theme.gold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The coach on a moon shot this hand: yours that fell short, one within reach, or stopping someone else's.
struct MoonReviewCard: View {
    let moon: MoonReview

    var body: some View {
        ReviewNoteCard(icon: "🌙", headline: moon.headline, points: moon.points, tint: .indigo)
            .accessibilityIdentifier("summary.moon")
    }
}

/// A headline with bullet points, tinted: the moon and pass sections of the coach review.
struct ReviewNoteCard: View {
    let icon: String
    let headline: String
    let points: [String]
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(icon + " " + headline)
                .font(.rounded(14, .bold))
                .foregroundStyle(Theme.ink)
            ForEach(points, id: \.self) { point in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•")
                    Text(suitColored(point))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.rounded(12, .medium))
                .foregroundStyle(Theme.ink.opacity(0.75))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
