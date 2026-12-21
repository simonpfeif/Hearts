import SwiftUI
import HeartsEngine

/// The looks you've chosen (card back, table felt and avatar), observable so the table recolors the moment
/// you pick one, even mid-game. Only unlocked looks can be chosen (see `Rewards`).
@MainActor @Observable
final class Appearance {
    static let cardBackKey = "look.cardBack"
    static let tableKey = "look.table"
    static let avatarKey = "look.avatar"
    static let shared = Appearance(defaults: AppEnvironment.defaults)

    private let defaults: UserDefaults

    private(set) var cardBack: String {
        didSet { defaults.set(cardBack, forKey: Self.cardBackKey) }
    }
    private(set) var table: String {
        didSet { defaults.set(table, forKey: Self.tableKey) }
    }
    private(set) var avatar: String {
        didSet { defaults.set(avatar, forKey: Self.avatarKey) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        cardBack = Self.saved(defaults, Self.cardBackKey, kind: .cardBack)
        table = Self.saved(defaults, Self.tableKey, kind: .table)
        avatar = Self.saved(defaults, Self.avatarKey, kind: .avatar)
    }

    /// A saved look that no longer exists falls back to the starter.
    private static func saved(_ defaults: UserDefaults, _ key: String, kind: RewardKind) -> String {
        if let id = defaults.string(forKey: key), Rewards.reward(id: id)?.kind == kind { return id }
        return Rewards.starter(kind).id
    }

    func selected(_ kind: RewardKind) -> String {
        switch kind {
        case .cardBack: cardBack
        case .table: table
        case .avatar: avatar
        }
    }

    /// The face you show at the table.
    var avatarEmoji: String { AvatarStyle.emoji(avatar) }

    func isSelected(_ reward: Reward) -> Bool { selected(reward.kind) == reward.id }

    /// Uses `reward` if it's unlocked at `level`; returns whether it was applied.
    @discardableResult
    func select(_ reward: Reward, level: Int) -> Bool {
        guard reward.isUnlocked(atLevel: level) else { return false }
        switch reward.kind {
        case .cardBack: cardBack = reward.id
        case .table: table = reward.id
        case .avatar: avatar = reward.id
        }
        return true
    }
}

/// How each table felt is drawn.
struct FeltStyle {
    let top: Color
    let bottom: Color

    static func of(_ id: String) -> FeltStyle {
        func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        return switch id {
        case "table.midnight": FeltStyle(top: rgb(0.20, 0.25, 0.48), bottom: rgb(0.07, 0.08, 0.20))
        case "table.burgundy": FeltStyle(top: rgb(0.62, 0.17, 0.27), bottom: rgb(0.30, 0.06, 0.14))
        case "table.plum": FeltStyle(top: rgb(0.46, 0.29, 0.64), bottom: rgb(0.21, 0.10, 0.34))
        case "table.lagoon": FeltStyle(top: rgb(0.08, 0.48, 0.62), bottom: rgb(0.03, 0.22, 0.36))
        case "table.charcoal": FeltStyle(top: rgb(0.30, 0.32, 0.36), bottom: rgb(0.11, 0.12, 0.14))
        case "table.desert": FeltStyle(top: rgb(0.58, 0.44, 0.24), bottom: rgb(0.30, 0.19, 0.08))
        case "table.pine": FeltStyle(top: rgb(0.14, 0.40, 0.22), bottom: rgb(0.04, 0.17, 0.10))
        case "table.rosewood": FeltStyle(top: rgb(0.62, 0.29, 0.39), bottom: rgb(0.28, 0.10, 0.18))
        case "table.aurora": FeltStyle(top: rgb(0.12, 0.52, 0.46), bottom: rgb(0.24, 0.12, 0.42))
        case "table.copper": FeltStyle(top: rgb(0.66, 0.34, 0.15), bottom: rgb(0.30, 0.12, 0.05))
        case "table.glacier": FeltStyle(top: rgb(0.27, 0.53, 0.66), bottom: rgb(0.08, 0.22, 0.34))
        case "table.velvet": FeltStyle(top: rgb(0.44, 0.10, 0.32), bottom: rgb(0.18, 0.03, 0.14))
        case "table.sapphire": FeltStyle(top: rgb(0.12, 0.28, 0.70), bottom: rgb(0.03, 0.08, 0.30))
        case "table.obsidian": FeltStyle(top: rgb(0.19, 0.15, 0.23), bottom: rgb(0.03, 0.02, 0.05))
        default: FeltStyle(top: rgb(0.13, 0.55, 0.45), bottom: rgb(0.05, 0.30, 0.33))
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
}

/// How each card back is drawn: a two-color gradient, an optional pattern, and a symbol in the middle.
struct CardBackStyle {
    enum Pattern { case none, stripes, dots, grid }

    let colors: [Color]
    let symbol: String
    var pattern: Pattern = .none

    static func of(_ id: String) -> CardBackStyle {
        func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        return switch id {
        case "back.ocean": CardBackStyle(colors: [rgb(0.12, 0.55, 0.95), rgb(0.05, 0.75, 0.75)], symbol: "drop.fill")
        case "back.sunset": CardBackStyle(colors: [rgb(1.0, 0.60, 0.20), rgb(0.95, 0.25, 0.50)], symbol: "sun.max.fill")
        case "back.mint": CardBackStyle(colors: [rgb(0.30, 0.85, 0.70), rgb(0.10, 0.55, 0.55)], symbol: "wind", pattern: .stripes)
        case "back.forest": CardBackStyle(colors: [rgb(0.20, 0.65, 0.35), rgb(0.05, 0.35, 0.25)], symbol: "leaf.fill")
        case "back.candy": CardBackStyle(colors: [rgb(1.0, 0.55, 0.75), rgb(0.70, 0.45, 0.95)], symbol: "star.fill", pattern: .dots)
        case "back.galaxy": CardBackStyle(colors: [rgb(0.25, 0.15, 0.60), rgb(0.70, 0.25, 0.85)], symbol: "sparkles")
        case "back.ember": CardBackStyle(colors: [rgb(0.95, 0.35, 0.10), rgb(0.60, 0.05, 0.10)], symbol: "flame.fill", pattern: .stripes)
        case "back.gold": CardBackStyle(colors: [rgb(1.0, 0.84, 0.35), rgb(0.85, 0.55, 0.10)], symbol: "crown.fill")
        case "back.frost": CardBackStyle(colors: [rgb(0.70, 0.88, 1.0), rgb(0.35, 0.55, 0.90)], symbol: "snowflake", pattern: .grid)
        case "back.royal": CardBackStyle(colors: [rgb(0.10, 0.15, 0.45), rgb(0.30, 0.10, 0.45)], symbol: "suit.spade.fill", pattern: .grid)
        case "back.neon": CardBackStyle(colors: [rgb(0.10, 0.95, 0.60), rgb(0.10, 0.35, 0.95)], symbol: "bolt.fill", pattern: .stripes)
        case "back.blossom": CardBackStyle(colors: [rgb(1.0, 0.75, 0.80), rgb(0.90, 0.40, 0.55)], symbol: "camera.macro", pattern: .dots)
        case "back.storm": CardBackStyle(colors: [rgb(0.40, 0.45, 0.55), rgb(0.15, 0.18, 0.28)], symbol: "cloud.bolt.fill", pattern: .stripes)
        case "back.jade": CardBackStyle(colors: [rgb(0.20, 0.70, 0.50), rgb(0.05, 0.30, 0.30)], symbol: "hexagon.fill", pattern: .grid)
        case "back.prism": CardBackStyle(colors: [rgb(0.35, 0.80, 1.0), rgb(0.85, 0.40, 1.0)], symbol: "suit.diamond.fill", pattern: .dots)
        case "back.phoenix": CardBackStyle(colors: [rgb(1.0, 0.75, 0.15), rgb(0.85, 0.15, 0.15)], symbol: "bird.fill", pattern: .grid)
        default: CardBackStyle(colors: [Theme.red, rgb(0.75, 0.15, 0.45)], symbol: "heart.fill")
        }
    }
}

/// A faint repeating pattern drawn over a card back.
struct CardBackPattern: View {
    let pattern: CardBackStyle.Pattern
    let width: CGFloat

    var body: some View {
        Canvas { context, size in
            let ink = GraphicsContext.Shading.color(.white.opacity(0.18))
            let step = max(4, width * 0.14)
            switch pattern {
            case .none:
                break
            case .stripes:
                var path = Path()
                var x = -size.height
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += step
                }
                context.stroke(path, with: ink, lineWidth: max(1, step * 0.3))
            case .dots:
                let r = step * 0.16
                for row in stride(from: step / 2, to: size.height, by: step) {
                    for col in stride(from: step / 2, to: size.width, by: step) {
                        context.fill(Path(ellipseIn: CGRect(x: col - r, y: row - r, width: r * 2, height: r * 2)), with: ink)
                    }
                }
            case .grid:
                var path = Path()
                for x in stride(from: 0, to: size.width, by: step) {
                    path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: 0, to: size.height, by: step) {
                    path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(path, with: ink, lineWidth: max(0.75, step * 0.08))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The emoji for each avatar. None of them are the CPUs' faces (🦊🐻🐼🐨🐸🐰).
enum AvatarStyle {
    static func emoji(_ id: String) -> String {
        switch id {
        case "avatar.cowboy": "🤠"
        case "avatar.lion": "🦁"
        case "avatar.octopus": "🐙"
        case "avatar.robot": "🤖"
        case "avatar.penguin": "🐧"
        case "avatar.owl": "🦉"
        case "avatar.ghost": "👻"
        case "avatar.unicorn": "🦄"
        case "avatar.wizard": "🧙"
        case "avatar.shark": "🦈"
        case "avatar.alien": "👽"
        case "avatar.tiger": "🐯"
        case "avatar.dragon": "🐲"
        case "avatar.crown": "👑"
        default: "😎"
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

/// A small picture of a look: a card back, a felt swatch, or your avatar in its seat.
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
        case .avatar:
            Circle()
                .fill(Theme.red.gradient)
                .overlay {
                    if !plain {
                        Text(AvatarStyle.emoji(reward.id)).font(.system(size: size * 0.5))
                    }
                }
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
                .frame(width: size * 0.86, height: size * 0.86)
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
        }
    }
}
