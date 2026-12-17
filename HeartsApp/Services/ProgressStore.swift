import Foundation
import HeartsEngine

/// Saves your league, LP and level between launches.
enum ProgressStore {
    private static let key = "progress.v1"

    static func load() -> PlayerProgress {
        guard let data = UserDefaults.standard.data(forKey: key),
              let progress = try? JSONDecoder().decode(PlayerProgress.self, from: data)
        else { return PlayerProgress() }
        return progress
    }

    static func save(_ progress: PlayerProgress) {
        if let data = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
