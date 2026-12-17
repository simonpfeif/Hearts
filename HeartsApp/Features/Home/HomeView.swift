import SwiftUI
import HeartsEngine

struct HomeView: View {
    let progress: PlayerProgress
    var canContinue: Bool
    var onPlay: (GameMode) -> Void
    var onContinue: () -> Void
    @State private var showSettings = false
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

                LeagueCard(progress: progress)
                    .padding(.horizontal, 24)
                    .accessibilityElement(children: .combine)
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

                    Menu {
                        Section("Practice · doesn't affect your league") {
                            ForEach(BotTier.allCases, id: \.rawValue) { tier in
                                Button(tier.displayName) { onPlay(.practice(tier)) }
                            }
                        }
                    } label: {
                        Label("Practice", systemImage: "graduationcap.fill")
                            .font(.rounded(15, .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.vertical, 6)
                    }
                    .accessibilityIdentifier("home.practice")
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 24)
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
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

struct SettingsView: View {
    @AppStorage("rules.jackOfDiamonds") private var jackOfDiamonds = false
    @AppStorage("rules.endScore") private var endScore = 100
    @AppStorage("rules.moonSubtracts") private var moonSubtracts = false
    @AppStorage("rules.queenBreaksHearts") private var queenBreaksHearts = true
    @AppStorage("cpu.speed") private var cpuSpeed = 1.0
    @AppStorage("play.autoForced.v2") private var autoPlayForced = false
    @AppStorage("deck.fourColor") private var fourColor = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("coach.enabled") private var coach = true
    @AppStorage("play.greyOut") private var greyOut = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Game ends at", selection: $endScore) {
                        Text("50").tag(50)
                        Text("100").tag(100)
                    }
                    Toggle("Jack of Diamonds −10", isOn: $jackOfDiamonds)
                    Toggle("Q♠ breaks hearts", isOn: $queenBreaksHearts)
                    Picker("Shooting the moon", selection: $moonSubtracts) {
                        Text("+26 to others").tag(false)
                        Text("−26 to you").tag(true)
                    }
                } header: {
                    Text("Practice rules")
                } footer: {
                    Text("Ranked games always use standard rules: game to 100, no J♦, Q♠ breaks hearts, moon gives +26 to others.")
                }
                Section {
                    Toggle("Coach", isOn: $coach)
                        .accessibilityIdentifier("settings.coach")
                } header: {
                    Text("Coach")
                } footer: {
                    Text("Hints during play and a short review after each hand. You can also toggle it with the cap icon at the table.")
                }
                Section("Gameplay") {
                    Picker("CPU speed", selection: $cpuSpeed) {
                        Text("Relaxed").tag(0.7)
                        Text("Normal").tag(1.0)
                        Text("Fast").tag(1.8)
                    }
                    Toggle("Four-color deck", isOn: $fourColor)
                    Toggle("Grey out unplayable cards", isOn: $greyOut)
                        .accessibilityIdentifier("settings.greyOut")
                    Toggle("Auto-play forced moves", isOn: $autoPlayForced)
                    Toggle("Haptics", isOn: $haptics)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("settings.done")
                }
            }
        }
    }
}
