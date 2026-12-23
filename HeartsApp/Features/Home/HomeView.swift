import SwiftUI
import HeartsEngine

struct HomeView: View {
    let progress: PlayerProgress
    var canContinue: Bool
    /// An unfinished practice game, offered in the practice picker.
    var practiceInProgress: PracticeInProgress? = nil
    var onPlay: (GameMode) -> Void
    var onContinue: () -> Void
    var onContinuePractice: () -> Void = {}
    @State private var showSettings = false
    @State private var showPractice = false
    @State private var showGuide = false
    @State private var bounce = false

    var body: some View {
        ZStack {
            Theme.tableBackground

            VStack(spacing: 20) {
                HStack {
                    Spacer()
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.rounded(18, .bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Settings")
                    .accessibilityIdentifier("home.settings")
                }
                .padding(.horizontal)

                Spacer()
                logo
                Spacer()

                // Tap your league for what LP and XP mean.
                Button { showGuide = true } label: {
                    LeagueCard(progress: progress)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: "info.circle")
                                .font(.rounded(13, .bold))
                                .foregroundStyle(.white.opacity(0.6))
                                .padding(8)
                        }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Explains leagues, LP and XP")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("home.league")

                VStack(spacing: 12) {
                    if canContinue {
                        Button(action: onContinue) {
                            Label("Continue", systemImage: "play.fill")
                        }
                        .buttonStyle(PillButtonStyle(color: .white, foreground: Theme.red))
                        .accessibilityIdentifier("home.continue")
                        Button { onPlay(.ranked) } label: {
                            Label("New Game", systemImage: "plus")
                        }
                        .buttonStyle(PillButtonStyle(color: .white.opacity(0.18)))
                        .accessibilityIdentifier("home.newGame")
                    } else {
                        Button { onPlay(.ranked) } label: {
                            Label("Play", systemImage: "play.fill")
                        }
                        .buttonStyle(PillButtonStyle(color: .white, foreground: Theme.red))
                        .accessibilityIdentifier("home.play")
                    }

                    Button { showPractice = true } label: {
                        Label("Practice", systemImage: "graduationcap.fill")
                            .font(.rounded(15, .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.vertical, 6)
                    }
                    .accessibilityIdentifier("home.practice")
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 24)
                AdBanner()
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .fullScreenCover(isPresented: $showGuide) {
            ProgressGuideView(progress: progress) { showGuide = false }
        }
        // The game's own picker, not a system menu.
        .overlay {
            if showPractice {
                PracticePicker(inProgress: practiceInProgress, onPick: { tier in
                    showPractice = false
                    onPlay(.practice(tier))
                }, onContinue: {
                    showPractice = false
                    onContinuePractice()
                }, onCancel: { showPractice = false })
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(Theme.bouncy, value: showPractice)
    }

    private var logo: some View {
        VStack(spacing: 4) {
            HStack(spacing: -18) {
                CardView(card: Card(.ace, .hearts), width: 78)
                    .rotationEffect(.degrees(-12))
                CardView(card: .queenOfSpades, width: 78)
                    .rotationEffect(.degrees(4))
                    .offset(y: -10)
                CardView(card: Card(.king, .hearts), width: 78)
                    .rotationEffect(.degrees(14))
            }
            .scaleEffect(bounce ? 1 : 0.85)
            .padding(.bottom, 16)

            Text("Hearts")
                .font(.rounded(52, .heavy))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            Text("Dodge the hearts. Duck the queen.")
                .font(.rounded(16, .medium))
                .foregroundStyle(.white.opacity(0.8))
        }
        .onAppear { withAnimation(Theme.bouncy.delay(0.1)) { bounce = true } }
    }
}
