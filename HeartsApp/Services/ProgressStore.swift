import Foundation
import HeartsEngine

/// Saves your league, LP and level between launches.
struct ProgressStore: @unchecked Sendable {
    static let key = "progress.v1"
    let defaults: UserDefaults

    /// The app's real store (or the UI test sandbox).
    static let live = ProgressStore(defaults: AppEnvironment.defaults)

    func load() -> PlayerProgress {
        guard let data = defaults.data(forKey: Self.key),
              let progress = try? JSONDecoder().decode(PlayerProgress.self, from: data)
        else { return PlayerProgress() }
        return progress
    }

    func save(_ progress: PlayerProgress) {
        if let data = try? JSONEncoder().encode(progress) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
