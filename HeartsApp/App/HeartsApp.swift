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
    @AppStorage("cpu.tier") var tier = BotTier.casual.rawValue
    @AppStorage("cpu.speed") var cpuSpeed = 1.0
    @AppStorage("play.autoForced.v2") var autoPlayForced = false
    @AppStorage("haptics") var haptics = true

    var rules: RuleSet {
        RuleSet(jackOfDiamonds: jackOfDiamonds, endScore: endScore,
                moonStyle: moonSubtracts ? .subtractFromSelf : .addToOthers,
                queenBreaksHearts: queenBreaksHearts)
    }
}

struct RootView: View {
    @State private var game: GameController?
    private let prefs = Preferences()

    var body: some View {
        ZStack {
            if let game {
                TableView(game: game, onExit: { withAnimation(Theme.bouncy) { self.game = nil } },
                          onPlayAgain: { newGame() })
                    .id(ObjectIdentifier(game))
                    .transition(.move(edge: .bottom))
            } else {
                HomeView(onPlay: newGame)
                    .transition(.opacity)
            }
        }
        #if DEBUG
        .onAppear {
            // `-autostart` launch argument jumps straight into a game (for screenshots/testing).
            // -autopilot: a CPU plays your seat. -autopass: a CPU only does your passing.
            // -deal2c: deal you the 2♣.
            let args = ProcessInfo.processInfo.arguments
            guard args.contains("-autostart") || args.contains("-autopilot") || args.contains("-autopass") else { return }
            var seed = UInt64.random(in: 0...UInt64.max)
            if args.contains("-deal2c") {
                while !GameState(seed: seed).hands[0].contains(.twoOfClubs) { seed &+= 1 }
            }
            newGame(seed: seed)
            if args.contains("-autopilot") { game?.autopilot = SolidBot(); game?.cpuDelay = 0.15 }
            if args.contains("-autopass") { game?.autopilot = SolidBot(); game?.autopilotPassOnly = true }
        }
        #endif
    }

    private func newGame() { newGame(seed: .random(in: 0...UInt64.max)) }

    private func newGame(seed: UInt64) {
        Haptics.enabled = prefs.haptics
        let tier = BotTier(rawValue: prefs.tier) ?? .casual
        withAnimation(Theme.bouncy) {
            game = GameController(rules: prefs.rules, tiers: [tier, tier, tier], seed: seed,
                                  cpuDelay: 0.4 / prefs.cpuSpeed,
                                  trickPause: 1.1 / prefs.cpuSpeed,
                                  autoPlayForcedMoves: prefs.autoPlayForced)
        }
    }
}
