import UIKit

/// By default the phone buzzes only for the big moments: the Q♠, hearts breaking, and a moon shot.
/// "Buzz on every card" (off by default) adds a light tap when you play or pick a card.
@MainActor
enum Haptics {
    static var enabled = true

    enum Moment: Equatable { case queen, heartsBroken, moon, card }

    /// Settings keys: the master switch, and the light tap on every card.
    static let enabledKey = "haptics"
    static let everyCardKey = "haptics.everyCard"

    static func buzz(_ moment: Moment) {
        guard enabled else { return }
        switch moment {
        case .queen:
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .heartsBroken:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .moon:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .card:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}
