import Foundation
import HeartsEngine

/// Everything needed to resume a game exactly where it was left.
struct SavedGame: Codable, Equatable {
    /// Recreates the same opponents (names, avatars) and bots.
    var seed: UInt64
    var tiers: [BotTier]
    var state: GameState
    var rng: SeededRNG
    /// Counts toward your league (nil in saves from before leagues existed = practice).
    var ranked: Bool?
    /// State before the first card of the current hand, for the coach's review.
    var handStart: GameState?
    /// The beginners' mistake rate at this table (Bronze gets sharper each division; nil: the default).
    var beginnerMistakeRate: Double? = nil
}

/// Keeps a game in progress in a small JSON file so it survives the app closing.
/// Ranked and practice games each have their own file, so a practice game never disturbs
/// (or forfeits) the ranked game you left unfinished.
struct GameStore: Sendable {
    let url: URL

    init(directory: URL, file: String = "current-game.json") {
        url = directory.appending(path: file)
    }

    /// The app's real ranked-game store (or the UI test sandbox).
    static let live = GameStore(directory: AppEnvironment.storeDirectory)
    /// The app's real practice-game store.
    static let livePractice = GameStore(directory: AppEnvironment.storeDirectory, file: "practice-game.json")

    /// Where a ranked or a practice game is kept.
    static func live(ranked: Bool) -> GameStore { ranked ? live : livePractice }

    /// Before practice had its own file, it shared the ranked one. Moves such a practice game
    /// over (unless a newer one is already there) so it shows up under Practice.
    static func moveOldPracticeGame(from rankedStore: GameStore, to practiceStore: GameStore) {
        guard let saved = rankedStore.load(), saved.ranked != true else { return }
        if practiceStore.load() == nil { practiceStore.save(saved) }
        rankedStore.clear()
    }

    func save(_ game: SavedGame) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(game).write(to: url, options: .atomic)
        } catch {
            print("GameStore save failed: \(error)")
        }
    }

    func load() -> SavedGame? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SavedGame.self, from: data)
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
