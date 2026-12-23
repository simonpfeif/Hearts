import Foundation

/// When a full-screen ad may show: after a completed game, as you leave the results page.
/// Never during play, never in your first games, and never twice within a few minutes
/// (a quick forfeit right after an ad doesn't bring another one).
struct AdPolicy: Codable, Equatable {
    /// No full-screen ads until this many games are finished: let new players enjoy the game first.
    static let freeGames = 2
    /// The least time between two full-screen ads.
    static let minimumGap: TimeInterval = 3 * 60

    /// Games finished (or forfeited) since install.
    var gamesFinished = 0
    /// A game has ended and its ad hasn't been decided yet (shown or skipped when you leave the results).
    var pending = false
    var lastShown: Date?

    mutating func gameFinished() {
        gamesFinished += 1
        pending = true
    }

    /// Whether to show an ad now (only right after a finished game).
    func isDue(now: Date) -> Bool {
        guard pending, gamesFinished > Self.freeGames else { return false }
        guard let lastShown else { return true }
        return now.timeIntervalSince(lastShown) >= Self.minimumGap
    }

    /// The finished game's ad moment has passed: shown (`at` a time) or skipped.
    mutating func settle(shownAt date: Date?) {
        pending = false
        if let date { lastShown = date }
    }
}
