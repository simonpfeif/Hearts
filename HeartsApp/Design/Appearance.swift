import SwiftUI
import HeartsEngine

/// The looks you've chosen (card back and table felt), observable so the table recolors the moment
/// you pick one, even mid-game. Only unlocked looks can be chosen (see `Rewards`).
@MainActor @Observable
final class Appearance {
    static let cardBackKey = "look.cardBack"
    static let tableKey = "look.table"
    static let shared = Appearance(defaults: AppEnvironment.defaults)

    private let defaults: UserDefaults

    private(set) var cardBack: String {
        didSet { defaults.set(cardBack, forKey: Self.cardBackKey) }
    }
    private(set) var table: String {
        didSet { defaults.set(table, forKey: Self.tableKey) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        cardBack = Self.saved(defaults, Self.cardBackKey, kind: .cardBack)
        table = Self.saved(defaults, Self.tableKey, kind: .table)
    }

    /// A saved look that no longer exists falls back to the starter.
    private static func saved(_ defaults: UserDefaults, _ key: String, kind: RewardKind) -> String {
        if let id = defaults.string(forKey: key), Rewards.reward(id: id)?.kind == kind { return id }
        return Rewards.starter(kind).id
    }

    func selected(_ kind: RewardKind) -> String { kind == .cardBack ? cardBack : table }

    func isSelected(_ reward: Reward) -> Bool { selected(reward.kind) == reward.id }

    /// Uses `reward` if it's unlocked at `level`; returns whether it was applied.
    @discardableResult
    func select(_ reward: Reward, level: Int) -> Bool {
        guard reward.isUnlocked(atLevel: level) else { return false }
        switch reward.kind {
        case .cardBack: cardBack = reward.id
        case .table: table = reward.id
        }
        return true
    }
}

/// How each table felt is drawn.
struct FeltStyle {
    let top: Color
    let bottom: Color

    static func of(_ id: String) -> FeltStyle {
        switch id {
        case "table.midnight": FeltStyle(top: Color(red: 0.20, green: 0.25, blue: 0.48), bottom: Color(red: 0.07, green: 0.08, blue: 0.20))
        case "table.burgundy": FeltStyle(top: Color(red: 0.62, green: 0.17, blue: 0.27), bottom: Color(red: 0.30, green: 0.06, blue: 0.14))
        case "table.plum": FeltStyle(top: Color(red: 0.46, green: 0.29, blue: 0.64), bottom: Color(red: 0.21, green: 0.10, blue: 0.34))
        case "table.charcoal": FeltStyle(top: Color(red: 0.30, green: 0.32, blue: 0.36), bottom: Color(red: 0.11, green: 0.12, blue: 0.14))
        default: FeltStyle(top: Color(red: 0.13, green: 0.55, blue: 0.45), bottom: Color(red: 0.05, green: 0.30, blue: 0.33))
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
}

/// How each card back is drawn.
struct CardBackStyle {
    let colors: [Color]
    let symbol: String

    static func of(_ id: String) -> CardBackStyle {
        switch id {
        case "back.ocean": CardBackStyle(colors: [Color(red: 0.12, green: 0.55, blue: 0.95), Color(red: 0.05, green: 0.75, blue: 0.75)], symbol: "drop.fill")
        case "back.sunset": CardBackStyle(colors: [Color(red: 1.0, green: 0.60, blue: 0.20), Color(red: 0.95, green: 0.25, blue: 0.50)], symbol: "sun.max.fill")
        case "back.forest": CardBackStyle(colors: [Color(red: 0.20, green: 0.65, blue: 0.35), Color(red: 0.05, green: 0.35, blue: 0.25)], symbol: "leaf.fill")
        case "back.galaxy": CardBackStyle(colors: [Color(red: 0.25, green: 0.15, blue: 0.60), Color(red: 0.70, green: 0.25, blue: 0.85)], symbol: "sparkles")
        case "back.gold": CardBackStyle(colors: [Color(red: 1.0, green: 0.84, blue: 0.35), Color(red: 0.85, green: 0.55, blue: 0.10)], symbol: "crown.fill")
        default: CardBackStyle(colors: [Theme.red, Color(red: 0.75, green: 0.15, blue: 0.45)], symbol: "heart.fill")
        }
    }
}

/// The table felt behind every screen: your chosen look, or a given one (for previews).
struct TableFelt: View {
    var id: String?

    var body: some View {
        ZStack {
            FeltStyle.of(id ?? Appearance.shared.table).gradient
            RadialGradient(colors: [.white.opacity(0.16), .clear], center: .center, startRadius: 20, endRadius: 380)
        }
        .ignoresSafeArea()
    }
}

/// A small picture of a look: a card back, or a felt swatch with a card on it.
struct RewardPreview: View {
    let reward: Reward
    var size: CGFloat = 56
    /// Draw the colors only, leaving room for a lock on top.
    var plain = false

    var body: some View {
        switch reward.kind {
        case .cardBack:
            CardBackView(width: size * 0.7, style: reward.id, plain: plain)
                .frame(width: size, height: size)
        case .table:
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(FeltStyle.of(reward.id).gradient)
                .overlay {
                    if !plain {
                        Image(systemName: "suit.heart.fill")
                            .font(.system(size: size * 0.32))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
        }
    }
}
