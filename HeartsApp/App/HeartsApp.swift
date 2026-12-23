import SwiftUI
import HeartsEngine

@main
struct HeartsApp: App {
    init() {
        AppEnvironment.resetUITestStateIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            if AppEnvironment.isUnitTest {
                Color.clear // unit tests drive the code directly
            } else {
                RootView()
                    .defaultAppStorage(AppEnvironment.defaults)
            }
        }
    }
}

/// Player preferences, persisted with @AppStorage.
struct Preferences {
    @AppStorage("rules.jackOfDiamonds", store: AppEnvironment.defaults) var jackOfDiamonds = false
    @AppStorage("rules.endScore", store: AppEnvironment.defaults) var endScore = 100
    @AppStorage("rules.moonSubtracts", store: AppEnvironment.defaults) var moonSubtracts = false
    @AppStorage("rules.queenBreaksHearts", store: AppEnvironment.defaults) var queenBreaksHearts = true
    @AppStorage("cpu.speed", store: AppEnvironment.defaults) var cpuSpeed = 1.0
    @AppStorage("play.autoForced.v2", store: AppEnvironment.defaults) var autoPlayForced = false
    @AppStorage("haptics", store: AppEnvironment.defaults) var haptics = true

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

/// Asked before a new game replaces one in progress. Leaving a ranked game counts as a last-place
/// finish, so a losing game can't be dodged by starting over.
struct NewGamePrompt: Equatable {
    let mode: GameMode
    let forfeitsRanked: Bool

    static let title = "Are you sure you want to start a new game?"

    var message: String {
        if forfeitsRanked {
            "Your ranked game in progress will end and count as a last-place finish in your league."
        } else if mode == .ranked {
            "Your game in progress will be lost."
        } else {
            "Your practice game in progress will be lost. Your ranked game isn't affected."
        }
    }

    /// Nil when there's no unfinished game to lose. `saved` is the game in the same slot as `mode`
    /// (ranked or practice): starting practice never touches a ranked game, and vice versa.
    static func before(_ mode: GameMode, saved: SavedGame?) -> NewGamePrompt? {
        guard let saved, saved.state.phase != .gameOver else { return nil }
        return NewGamePrompt(mode: mode, forfeitsRanked: saved.ranked == true)
    }
}

struct RootView: View {
    @State private var game: GameController?
    @State private var pendingNewGame: NewGamePrompt?
    @State private var lastMode: GameMode = .ranked
    @State private var rankedSave: SavedGame? = RootView.loadRankedSave()
    @State private var practiceSave: SavedGame? = GameStore.livePractice.load()
    @State private var progress = ProgressStore.live.load()
    private let prefs = Preferences()
    private let ads = Ads.shared

    var body: some View {
        ZStack {
            if let game {
                TableView(game: game, onExit: exitToHome,
                          onPlayAgain: { ads.showIfDue { newGame(lastMode) } })
                    .id(ObjectIdentifier(game))
                    .transition(.move(edge: .bottom))
            } else {
                HomeView(progress: progress, canContinue: rankedSave != nil,
                         practiceInProgress: practiceSave.map(PracticeInProgress.init),
                         onPlay: requestNewGame, onContinue: { continueGame(ranked: true) },
                         onContinuePractice: { continueGame(ranked: false) })
                    .transition(.opacity)
            }
        }
        // The game's own dialog, not a system alert (which looks like an iPhone notification).
        .overlay {
            if let prompt = pendingNewGame {
                NewGameDialog(prompt: prompt, onConfirm: { startOver(prompt) },
                              onKeepPlaying: keepPlaying,
                              onCancel: { pendingNewGame = nil })
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(Theme.bouncy, value: pendingNewGame)
        // The stand-in full-screen ad (UI tests); Google's own covers everything by itself.
        .overlay {
            if ads.showingFakeInterstitial { FakeInterstitialView(ads: ads) }
        }
        .task { ads.start() }
        #if DEBUG
        .onAppear {
            // Debug launch arguments for screenshots/testing:
            // -autostart: jump into a game. -autopilot: a CPU plays your seat. -autopass: a CPU only passes for you.
            // -deal2c: deal you the 2♣. -continue: resume the saved game.
            let args = ProcessInfo.processInfo.arguments
            // -progress gold,2,80,7: start at Gold II with 80 LP, level 7 (screenshots and UI tests).
            if let spec = AppEnvironment.value(after: "-progress")?.split(separator: ","), spec.count == 4,
               let league = League.allCases.first(where: { $0.displayName.lowercased() == spec[0] }),
               let division = Int(spec[1]), let lp = Int(spec[2]), let level = Int(spec[3]) {
                progress.debugSet(rank: LeagueRank(league, division), lp: lp, level: level)
                ProgressStore.live.save(progress)
            }
            // -adsGamesFinished 2: start past the ad-free first games (UI tests with -ads).
            if let finished = AppEnvironment.value(after: "-adsGamesFinished").flatMap(Int.init) {
                ads.debugSetGamesFinished(finished)
            }
            if args.contains("-continue") { continueGame(ranked: true); return }
            guard args.contains("-autostart") || args.contains("-autopilot") || args.contains("-autopass") else { return }
            var seed = UInt64.random(in: 0...UInt64.max)
            if args.contains("-deal2c") {
                while !GameState(seed: seed).hands[0].contains(.twoOfClubs) { seed &+= 1 }
            }
            newGame(.ranked, seed: seed)
            if args.contains("-autopilot") {
                game?.autopilot = args.contains("-rookie") ? RookieBot() as any Bot : SolidBot()
                game?.cpuDelay = 0.05
                game?.trickPause = 0.1
                game?.autopilotRecordsProgress = args.contains("-record")
            }
            if args.contains("-autopass") { game?.autopilot = SolidBot(); game?.autopilotPassOnly = true }
            if args.contains("-hint") {
                Task { try? await Task.sleep(for: .seconds(4)); game?.requestHint() }
            }
        }
        #endif
    }

    /// The ranked game left unfinished (an old shared-file practice game is moved to Practice first).
    private static func loadRankedSave() -> SavedGame? {
        GameStore.moveOldPracticeGame(from: .live, to: .livePractice)
        return GameStore.live.load()
    }

    private func save(for mode: GameMode) -> SavedGame? { mode == .ranked ? rankedSave : practiceSave }

    private func requestNewGame(_ mode: GameMode) {
        if let prompt = NewGamePrompt.before(mode, saved: save(for: mode)) {
            pendingNewGame = prompt
        } else {
            newGame(mode)
        }
    }

    /// "Keep Playing" in the new-game dialog: back into the game you were asked about.
    private func keepPlaying() {
        guard let prompt = pendingNewGame else { return }
        pendingNewGame = nil
        continueGame(ranked: prompt.mode == .ranked)
    }

    private func startOver(_ prompt: NewGamePrompt) {
        pendingNewGame = nil
        if prompt.forfeitsRanked {
            progress.recordForfeit()
            ProgressStore.live.save(progress)
            // A forfeited game counts as finished, so starting over doesn't skip its ad.
            ads.gameFinished()
        }
        if prompt.mode == .ranked { rankedSave = nil } else { practiceSave = nil }
        ads.showIfDue { newGame(prompt.mode) }
    }

    private func continueGame(ranked: Bool) {
        guard let saved = ranked ? rankedSave : practiceSave else { return newGame(.ranked) }
        Haptics.enabled = prefs.haptics
        let controller = GameController(saved: saved,
                                        cpuDelay: 0.4 / prefs.cpuSpeed,
                                        trickPause: 1.1 / prefs.cpuSpeed,
                                        autoPlayForcedMoves: prefs.autoPlayForced,
                                        store: .live(ranked: ranked))
        lastMode = ranked ? .ranked : .practice(saved.tiers.max() ?? .casual)
        show(controller)
    }

    /// Leaving the table: from a finished game, its full-screen ad (if due) comes first.
    private func exitToHome() {
        rankedSave = GameStore.live.load()
        practiceSave = GameStore.livePractice.load()
        ads.showIfDue { withAnimation(Theme.bouncy) { game = nil } }
    }

    private func newGame(_ mode: GameMode, seed: UInt64? = nil) {
        let seed = seed ?? AppEnvironment.fixedSeed ?? .random(in: 0...UInt64.max)
        let store = GameStore.live(ranked: mode == .ranked)
        store.clear()
        Haptics.enabled = prefs.haptics
        lastMode = mode
        let tiers: [BotTier] = switch mode {
        case .ranked: ProgressionConfig.standard.opponents(for: progress.rank).shuffled()
        case .practice(let tier): [tier, tier, tier]
        }
        // Ranked games always use standard rules so LP is comparable; custom rules are for practice.
        let rules = mode == .ranked ? RuleSet.standard : prefs.rules
        let mistakeRate = mode == .ranked ? ProgressionConfig.standard.beginnerMistakeRate(for: progress.rank) : nil
        show(GameController(rules: rules, tiers: tiers, ranked: mode == .ranked, seed: seed,
                            beginnerMistakeRate: mistakeRate,
                            cpuDelay: 0.4 / prefs.cpuSpeed,
                            trickPause: 1.1 / prefs.cpuSpeed,
                            autoPlayForcedMoves: prefs.autoPlayForced,
                            store: store))
    }

    private func show(_ controller: GameController) {
        // Every finished game, ranked or practice, can bring a full-screen ad as you leave its results.
        controller.onGameOver = { ads.gameFinished() }
        controller.onGameFinished = { state in
            let before = progress
            let update = progress.record(game: state)
            ProgressStore.live.save(progress)
            return FinishedGame(update: update, before: before, after: progress)
        }
        withAnimation(Theme.bouncy) { game = controller }
    }
}
