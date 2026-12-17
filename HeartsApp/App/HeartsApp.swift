import SwiftUI
import HeartsEngine

@main
struct HeartsApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Player preferences, persisted with @AppStorage.
struct Preferences {
    @AppStorage("rules.jackOfDiamonds") var jackOfDiamonds = false
    @AppStorage("rules.endScore") var endScore = 100
    @AppStorage("rules.moonSubtracts") var moonSubtracts = false
    @AppStorage("rules.queenBreaksHearts") var queenBreaksHearts = true
    @AppStorage("cpu.speed") var cpuSpeed = 1.0
    @AppStorage("play.autoForced.v2") var autoPlayForced = false
    @AppStorage("haptics") var haptics = true

    var rules: RuleSet {
        RuleSet(jackOfDiamonds: jackOfDiamonds, endScore: endScore,
                moonStyle: moonSubtracts ? .subtractFromSelf : .addToOthers,
                queenBreaksHearts: queenBreaksHearts)
    }
}

/// What kind of game to start.
enum GameMode: Equatable {
    /// Counts toward your league; opponents come from your rank.
    case ranked
    /// Any difficulty, no league changes.
    case practice(BotTier)
}

struct RootView: View {
    @State private var game: GameController?
    @State private var lastMode: GameMode = .ranked
    @State private var savedGame: SavedGame? = GameStore.load()
    @State private var progress = ProgressStore.load()
    private let prefs = Preferences()

    var body: some View {
        ZStack {
            if let game {
                TableView(game: game, onExit: exitToHome, onPlayAgain: { newGame(lastMode) })
                    .id(ObjectIdentifier(game))
                    .transition(.move(edge: .bottom))
            } else {
                HomeView(progress: progress, canContinue: savedGame != nil,
                         onPlay: { newGame($0) }, onContinue: continueGame)
                    .transition(.opacity)
            }
        }
        #if DEBUG
        .onAppear {
            // Debug launch arguments for screenshots/testing:
            // -autostart: jump into a game. -autopilot: a CPU plays your seat. -autopass: a CPU only passes for you.
            // -deal2c: deal you the 2♣. -continue: resume the saved game.
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-continue") { continueGame(); return }
            guard args.contains("-autostart") || args.contains("-autopilot") || args.contains("-autopass") else { return }
            var seed = UInt64.random(in: 0...UInt64.max)
            if args.contains("-deal2c") {
                while !GameState(seed: seed).hands[0].contains(.twoOfClubs) { seed &+= 1 }
            }
            newGame(.ranked, seed: seed)
            if args.contains("-autopilot") {
                game?.autopilot = SolidBot()
                game?.cpuDelay = 0.05
                game?.trickPause = 0.1
                game?.autopilotRecordsProgress = args.contains("-record")
            }
            if args.contains("-autopass") { game?.autopilot = SolidBot(); game?.autopilotPassOnly = true }
        }
        #endif
    }

    private func continueGame() {
        guard let savedGame else { return newGame(.ranked) }
        Haptics.enabled = prefs.haptics
        let controller = GameController(saved: savedGame,
                                        cpuDelay: 0.4 / prefs.cpuSpeed,
                                        trickPause: 1.1 / prefs.cpuSpeed,
                                        autoPlayForcedMoves: prefs.autoPlayForced)
        lastMode = controller.ranked ? .ranked : .practice(savedGame.tiers.max() ?? .casual)
        show(controller)
    }

    private func exitToHome() {
        savedGame = GameStore.load()
        withAnimation(Theme.bouncy) { game = nil }
    }

    private func newGame(_ mode: GameMode, seed: UInt64 = .random(in: 0...UInt64.max)) {
        GameStore.clear()
        Haptics.enabled = prefs.haptics
        lastMode = mode
        let tiers: [BotTier] = switch mode {
        case .ranked: ProgressionConfig.standard.opponents(for: progress.rank).shuffled()
        case .practice(let tier): [tier, tier, tier]
        }
        show(GameController(rules: prefs.rules, tiers: tiers, ranked: mode == .ranked, seed: seed,
                            cpuDelay: 0.4 / prefs.cpuSpeed,
                            trickPause: 1.1 / prefs.cpuSpeed,
                            autoPlayForcedMoves: prefs.autoPlayForced))
    }

    private func show(_ controller: GameController) {
        controller.onGameFinished = { state in
            let update = progress.record(game: state)
            ProgressStore.save(progress)
            return update
        }
        withAnimation(Theme.bouncy) { game = controller }
    }
}
