import UIKit

/// By default the phone buzzes only for the big moments: the Q♠, hearts breaking, and a moon shot.
/// "Buzz on every card" (off by default) adds a light tap when you play or pick a card.
///
/// The generators live for the whole app and are warmed up (`prepare()`) as soon as haptics are on.
/// A cold generator starts the haptic hardware on first use, on the main thread, which stuttered the
/// hearts-broken animation when haptics were switched on mid-game.
@MainActor
enum Haptics {
    static var enabled = true {
        didSet { if enabled { prepare() } }
    }

    enum Moment: Equatable { case queen, heartsBroken, moon, gameOver, card }

    /// Settings keys: the master switch, and the light tap on every card.
    static let enabledKey = "haptics"
    static let everyCardKey = "haptics.everyCard"

    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let notification = UINotificationFeedbackGenerator()

    #if DEBUG
    /// How often the generators were warmed up (for tests).
    private(set) static var preparedCount = 0
    #endif

    /// Wakes the haptic hardware so the next buzz plays without a hitch.
    static func prepare() {
        guard enabled else { return }
        #if DEBUG
        preparedCount += 1
        #endif
        heavy.prepare()
        medium.prepare()
        light.prepare()
        notification.prepare()
    }

    static func buzz(_ moment: Moment) {
        guard enabled else { return }
        switch moment {
        case .queen:
            heavy.impactOccurred()
            notification.notificationOccurred(.warning)
        case .heartsBroken:
            medium.impactOccurred()
        case .moon, .gameOver:
            notification.notificationOccurred(.success)
        case .card:
            light.impactOccurred()
        }
        // Stay warm for the next one (a prepared generator only stays ready for a few seconds).
        prepare()
    }
}
