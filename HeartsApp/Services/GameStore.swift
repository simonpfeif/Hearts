import Foundation
import HeartsEngine

/// Everything needed to resume a game exactly where it was left.
struct SavedGame: Codable {
    /// Recreates the same opponents (names, avatars) and bots.
    var seed: UInt64
    var tiers: [BotTier]
    var state: GameState
    var rng: SeededRNG
    /// Counts toward your league (nil in saves from before leagues existed = practice).
    var ranked: Bool?
}

/// Keeps the game in progress in a small JSON file so it survives the app closing.
enum GameStore {
    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "current-game.json")
    }

    static func save(_ game: SavedGame) {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(game).write(to: url, options: .atomic)
        } catch {
            print("GameStore save failed: \(error)")
        }
    }

    static func load() -> SavedGame? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SavedGame.self, from: data)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
    }
}
