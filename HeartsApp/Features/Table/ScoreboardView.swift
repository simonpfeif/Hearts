import SwiftUI
import HeartsEngine

/// One player's line on a scorecard: avatar, name, what this hand added (optional) and the game total.
/// Shared by the scorecard between hands and the scoreboard at the table.
struct ScoreRow: View {
    let player: PlayerInfo
    /// Points this hand added; nil hides the column.
    var delta: Int?
    let total: Int

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(player.tint.gradient).frame(width: 40, height: 40)
                Text(player.avatar).font(.system(size: 22))
            }
            Text(player.name)
                .font(.rounded(17, .bold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1) // no shrinking: every player's name is the same size (a long one gets "…")
            Spacer(minLength: 4)
            if let delta {
                Text(ScoreRow.deltaText(delta))
                    .font(.rounded(15, .semibold))
                    .foregroundStyle(HandSummaryView.deltaColor(delta))
                    .frame(minWidth: 44, alignment: .trailing)
            }
            Text("\(total)")
                .font(.rounded(20, .heavy))
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 48, alignment: .trailing)
                .monospacedDigit()
        }
        .lineLimit(1)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(player.id == GameController.you ? Theme.red.opacity(0.08) : Color.black.opacity(0.03),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// "+5", "-10", or "—" for nothing.
    static func deltaText(_ delta: Int) -> String {
        delta == 0 ? "—" : (delta > 0 ? "+\(delta)" : "\(delta)")
    }
}

/// The scores during a game, opened from the table's top bar: everyone's total, best first, and what
/// each hand added. In the game's own dialog style, not a system sheet.
struct ScoreboardView: View {
    let players: [PlayerInfo]
    let state: GameState
    var onClose: () -> Void

    var body: some View {
        GameDialog(onDismiss: onClose) {
            VStack(spacing: 4) {
                Text("Scoreboard")
                    .font(.rounded(24, .heavy))
                    .foregroundStyle(Theme.ink)
                Text("Game to \(state.rules.endScore) · lowest score wins")
                    .font(.rounded(13, .medium))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                ForEach(state.standings, id: \.self) { seat in
                    ScoreRow(player: players[seat], total: state.scores[seat])
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("scoreboard.total.\(seat)")
                }
            }
            history
            Button("Back to Game", action: onClose)
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("scoreboard.close")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scoreboard")
    }

    /// Hand by hand, or a note until the first hand is done.
    @ViewBuilder private var history: some View {
        if state.handHistory.isEmpty {
            Text("Scores for each hand show here once the first hand is done.")
                .font(.rounded(13, .medium))
                .foregroundStyle(Theme.ink.opacity(0.6))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("scoreboard.empty")
        } else {
            HandHistoryGrid(players: players, history: state.handHistory)
        }
    }
}

/// Hand by hand: a column per player (in seat order), a row per finished hand, each cell colored like
/// the scorecard. Shared by the scoreboard at the table and the results page after a game.
struct HandHistoryGrid: View {
    let players: [PlayerInfo]
    let history: [HandResult]
    /// Grows to fit every hand (on a page that scrolls itself) instead of scrolling inside.
    var fitsAllRows = false

    var body: some View {
        VStack(spacing: 6) {
            Text("HAND BY HAND")
                .font(.rounded(12, .heavy))
                .tracking(0.8)
                .foregroundStyle(Theme.ink.opacity(0.5))
                .frame(maxWidth: .infinity, alignment: .leading)
            header
            if fitsAllRows {
                rows
            } else {
                // Scrolls only once a long game no longer fits.
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView { rows }
                        .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Color.clear.frame(width: Self.labelWidth, height: 1)
            ForEach(players) { player in
                VStack(spacing: 2) {
                    Text(player.avatar).font(.system(size: 18))
                    Text(player.name)
                        .font(.rounded(11, .bold))
                        .foregroundStyle(Theme.ink.opacity(0.7))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var rows: some View {
        VStack(spacing: 4) {
            ForEach(Array(history.enumerated()), id: \.offset) { index, result in
                HStack(spacing: 4) {
                    Text(result.moonShooter != nil ? "\(index + 1) 🌙" : "\(index + 1)")
                        .font(.rounded(13, .bold))
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: Self.labelWidth, alignment: .leading)
                    ForEach(players) { player in
                        let delta = result.scoreDeltas[player.id]
                        Text(ScoreRow.deltaText(delta))
                            .font(.rounded(15, .bold))
                            .foregroundStyle(HandSummaryView.deltaColor(delta))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 5)
                .background(index.isMultiple(of: 2) ? Color.black.opacity(0.03) : .clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(rowLabel(index: index, result: result))
                .accessibilityIdentifier("scoreboard.hand.\(index + 1)")
            }
        }
    }

    /// "Hand 2: You +3, Maya +13, …", for VoiceOver.
    private func rowLabel(index: Int, result: HandResult) -> String {
        let scores = players.map { "\($0.name) \(ScoreRow.deltaText(result.scoreDeltas[$0.id]))" }
        let moon = result.moonShooter.map { ", \(players[$0].name) shot the moon" } ?? ""
        return "Hand \(index + 1)\(moon): " + scores.joined(separator: ", ")
    }

    private static let labelWidth: CGFloat = 40
}
