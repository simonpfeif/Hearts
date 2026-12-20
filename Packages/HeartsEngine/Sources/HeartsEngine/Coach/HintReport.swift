// TESTING ONLY: remove before the App Store release (see HintReportLink in the app).

/// A player's "this hint seems wrong" report: the exact position, what the coach said, and why the
/// player disagrees. The app saves it as JSON and shares it; dropped into the tests' HintReports
/// folder, it replays through the coach so the position can become a puzzle test.
public struct HintReport: Codable, Hashable, Sendable {
    /// Bump when the format changes, so old reports can still be read or skipped knowingly.
    /// 2: reports can be about the end-of-hand review (`tricks` and `review` set, `hint` nil).
    public static let currentFormat = 2

    public var format: Int
    public var appVersion: String
    /// When it was made, as the app formats it (ISO 8601).
    public var created: String
    /// The player's words: what seems wrong.
    public var note: String
    /// Whose hint it was (always you, seat 0, today).
    public var seat: Int
    public var names: [String]
    /// For a hint: the position. For a review: the hand's start (before the first card).
    public var state: GameState
    /// The hint reported (nil for a review report).
    public var hint: Hint?
    /// For a review report: the hand's 13 tricks, and the review as it read.
    public var tricks: [Trick]?
    public var review: [String]?

    public var isReview: Bool { tricks != nil }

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

    /// A report about the end-of-hand review: replays from `handStart` through `tricks`.
    public init(appVersion: String, created: String, note: String, seat: Int, names: [String],
                handStart: GameState, tricks: [Trick], review: [String]) {
        format = Self.currentFormat
        self.appVersion = appVersion
        self.created = created
        self.note = note
        self.seat = seat
        self.names = names
        self.state = handStart
        self.tricks = tricks
        self.review = review
    }
}
