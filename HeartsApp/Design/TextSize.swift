import SwiftUI
import UIKit

/// The text size setting: Small (the original size), Medium (default) and Large. Every
/// `.rounded(...)` font follows it; cards keep their own size. Views redraw when it changes
/// because they read `TextScale.shared` while drawing (Observation tracks it).
enum TextSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var factor: CGFloat {
        switch self {
        case .small: 1
        case .medium: 1.12
        case .large: 1.25
        }
    }

    static let key = "display.textSize"

    /// First launch: Medium, or Large if the iPhone's own text size is set above normal.
    static func initial(systemCategory: UIContentSizeCategory) -> TextSize {
        systemCategory > .large ? .large : .medium
    }
}

@MainActor @Observable
final class TextScale {
    static let shared = TextScale(defaults: AppEnvironment.defaults,
                                  system: UIApplication.shared.preferredContentSizeCategory)

    private let defaults: UserDefaults

    var size: TextSize {
        didSet { defaults.set(size.rawValue, forKey: TextSize.key) }
    }

    var factor: CGFloat { size.factor }

    init(defaults: UserDefaults, system: UIContentSizeCategory) {
        self.defaults = defaults
        if let saved = defaults.string(forKey: TextSize.key).flatMap(TextSize.init(rawValue:)) {
            size = saved
        } else {
            size = TextSize.initial(systemCategory: system)
        }
    }
}

/// The four-color deck setting (♣ green, ♦ blue), observable like the text size so cards on screen
/// recolor the moment it changes, even mid-game.
@MainActor @Observable
final class DeckStyle {
    static let key = "deck.fourColor"
    static let shared = DeckStyle(defaults: AppEnvironment.defaults)

    private let defaults: UserDefaults

    var fourColor: Bool {
        didSet { defaults.set(fourColor, forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        fourColor = defaults.object(forKey: Self.key) as? Bool ?? true
    }
}
