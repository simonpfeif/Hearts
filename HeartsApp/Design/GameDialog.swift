import SwiftUI
import HeartsEngine

/// A pop-up in the game's own style: the table dims and a white rounded card appears. Used instead
/// of system alerts and menus, which look like iPhone notifications and feel out of place in a game.
struct GameDialog<Content: View>: View {
    var onDismiss: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
                .accessibilityHidden(true)
            VStack(spacing: 14) { content }
                .padding(24)
                .frame(maxWidth: 360)
                .background(.white, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
                .padding(.horizontal, 24)
                // A tall one (a long game's scoreboard) stays clear of the screen's edges.
                .padding(.vertical, 12)
        }
    }
}

/// The quiet second button in a dialog ("Keep Playing", "Not now").
struct DialogSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(16, .bold))
            .foregroundStyle(Theme.ink.opacity(0.6))
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// "Are you sure you want to start a new game?" over a game in progress.
struct NewGameDialog: View {
    let prompt: NewGamePrompt
    var onConfirm: () -> Void
    /// "Keep Playing": back into the game in progress.
    var onKeepPlaying: () -> Void
    /// Tapping outside: just close the dialog.
    var onCancel: () -> Void

    var body: some View {
        GameDialog(onDismiss: onCancel) {
            Text("🃏").font(.system(size: 44))
            Text(NewGamePrompt.title)
                .font(.rounded(21, .heavy))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("dialog.title")
            Text(prompt.message)
                .font(.rounded(15, .medium))
                .foregroundStyle(Theme.ink.opacity(0.7))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("dialog.message")
            Button("Start New Game", action: onConfirm)
                .buttonStyle(PillButtonStyle())
                .padding(.top, 4)
                .accessibilityIdentifier("dialog.confirm")
            Button("Keep Playing", action: onKeepPlaying)
                .buttonStyle(DialogSecondaryButtonStyle())
                .accessibilityIdentifier("dialog.cancel")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dialog.newGame")
    }
}

/// The practice game you left unfinished, as the picker shows it.
struct PracticeInProgress: Equatable {
    let tier: BotTier
    let yourScore: Int
    let hand: Int

    init(_ saved: SavedGame) {
        tier = saved.tiers.max() ?? .casual
        yourScore = saved.state.scores[0]
        hand = saved.state.handNumber + 1
    }

    var summary: String { "vs \(tier.displayName) · Hand \(hand) · you have \(yourScore) pts" }
}

/// Choosing a practice opponent: every tier with what it's like to play against. An unfinished
/// practice game is offered first; picking a tier instead asks before replacing it.
struct PracticePicker: View {
    var inProgress: PracticeInProgress? = nil
    var onPick: (BotTier) -> Void
    var onContinue: () -> Void = {}
    var onCancel: () -> Void

    var body: some View {
        GameDialog(onDismiss: onCancel) {
            VStack(spacing: 4) {
                Text("Practice")
                    .font(.rounded(24, .heavy))
                    .foregroundStyle(Theme.ink)
                Text("Pick your opponents. Practice games don't affect your league.")
                    .font(.rounded(14, .medium))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let inProgress {
                Button(action: onContinue) {
                    HStack(spacing: 12) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(Theme.red.gradient, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Continue practice")
                                .font(.rounded(16, .heavy))
                                .foregroundStyle(Theme.ink)
                            Text(inProgress.summary)
                                .font(.rounded(12, .medium))
                                .foregroundStyle(Theme.ink.opacity(0.6))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.red.opacity(0.5), lineWidth: 1.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("practice.continue")
                Text("OR START A NEW ONE")
                    .font(.rounded(11, .heavy))
                    .foregroundStyle(Theme.ink.opacity(0.45))
            }
            VStack(spacing: 8) {
                ForEach(BotTier.allCases, id: \.rawValue) { tier in
                    Button { onPick(tier) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tier.displayName)
                                    .font(.rounded(16, .bold))
                                    .foregroundStyle(Theme.ink)
                                Text(tier.practiceBlurb)
                                    .font(.rounded(12, .medium))
                                    .foregroundStyle(Theme.ink.opacity(0.55))
                            }
                            Spacer(minLength: 8)
                            DifficultyDots(level: tier.rawValue)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(Theme.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("practice.\(tier.displayName)")
                }
            }
            Button("Not now", action: onCancel)
                .buttonStyle(DialogSecondaryButtonStyle())
                .accessibilityIdentifier("practice.cancel")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dialog.practice")
    }
}

/// Six dots, `level` of them filled: how tough an opponent is.
struct DifficultyDots: View {
    let level: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...BotTier.allCases.count, id: \.self) { dot in
                Circle()
                    .fill(dot <= level ? Theme.red : Theme.ink.opacity(0.12))
                    .frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Difficulty \(level) of \(BotTier.allCases.count)")
    }
}

extension BotTier {
    /// What playing against this tier is like, for the practice picker.
    var practiceBlurb: String {
        switch self {
        case .rookie: "A beginner who makes mistakes"
        case .casual: "Simple rules of thumb"
        case .solid: "Counts cards and ducks well"
        case .sharp: "Also stops moon shots"
        case .expert: "Thinks ahead about every card"
        case .master: "Thinks ahead harder: the toughest"
        }
    }
}
