// TESTING ONLY: remove before the App Store release (see HintReportLink in the app).

/// A player's "this hint seems wrong" report: the exact position, what the coach said, and why the
/// player disagrees. The app saves it as JSON and shares it; dropped into the tests' HintReports
/// folder, it replays through the coach so the position can become a puzzle test.
public struct HintReport: Codable, Hashable, Sendable {
    /// Bump when the format changes, so old reports can still be read or skipped knowingly.
    public static let currentFormat = 1

    public var format: Int
    public var appVersion: String
    /// When it was made, as the app formats it (ISO 8601).
    public var created: String
    /// The player's words: what seems wrong.
    public var note: String
    /// Whose hint it was (always you, seat 0, today).
    public var seat: Int
    public var names: [String]
    public var state: GameState
    public var hint: Hint

    public init(appVersion: String, created: String, note: String, seat: Int, names: [String],
                state: GameState, hint: Hint) {
        format = Self.currentFormat
        self.appVersion = appVersion
        self.created = created
        self.note = note
        self.seat = seat
        self.names = names
        self.state = state
        self.hint = hint
    }
}
