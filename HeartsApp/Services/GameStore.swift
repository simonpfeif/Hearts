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

/// Keeps the game in progress in a small JSON file so it survives the app closing.
struct GameStore: Sendable {
    let url: URL

    init(directory: URL) {
        url = directory.appending(path: "current-game.json")
    }

    /// The app's real store (or the UI test sandbox).
    static let live = GameStore(directory: AppEnvironment.storeDirectory)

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
