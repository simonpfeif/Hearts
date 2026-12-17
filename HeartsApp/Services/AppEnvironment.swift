import Foundation

/// Where the app keeps its data, and how it was launched.
///
/// UI tests launch with `-uitest`, which moves preferences, progress and the saved game into a
/// separate sandbox that is wiped on every launch (unless `-keepState` is also passed), so tests never
/// touch a real player's data and always start from the same place.
enum AppEnvironment {
    static let arguments = ProcessInfo.processInfo.arguments

    /// Launched by the UI test runner.
    static let isUITest = arguments.contains("-uitest")

    /// Hosting the unit tests: the app shows nothing so tests run against a quiet process.
    static let isUnitTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil && !isUITest

    private static let uiTestSuite = "com.example.hearts.uitest"

    /// Preferences and progress.
    nonisolated(unsafe) static let defaults: UserDefaults = isUITest
        ? UserDefaults(suiteName: uiTestSuite) ?? .standard
        : .standard

    /// Folder for the saved game.
    static let storeDirectory: URL = isUITest
        ? URL.temporaryDirectory.appending(path: "uitest-store")
        : URL.applicationSupportDirectory

    /// A fixed seed for new games (`-seed 42`), so UI tests always see the same deal.
    static var fixedSeed: UInt64? { value(after: "-seed").flatMap(UInt64.init) }

    /// Multiplies animation pauses; UI tests run at a fraction of normal pacing
    /// unless they pass `-timeScale 1` (e.g. to watch an animation at full length).
    static var timeScale: Double {
        if let custom = value(after: "-timeScale").flatMap(Double.init) { return custom }
        return isUITest ? 0.15 : 1
    }

    /// Clears the UI test sandbox. Called once at launch.
    static func resetUITestStateIfNeeded() {
        guard isUITest, !arguments.contains("-keepState") else { return }
        defaults.removePersistentDomain(forName: uiTestSuite)
        try? FileManager.default.removeItem(at: storeDirectory)
    }

    static func value(after flag: String) -> String? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }
}
