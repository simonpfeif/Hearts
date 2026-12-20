import SwiftUI
import HeartsEngine

enum Theme {
    static let red = Color(red: 1.0, green: 0.23, blue: 0.36)
    static let ink = Color(red: 0.11, green: 0.12, blue: 0.23)
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.25)

    static let tableTop = Color(red: 0.13, green: 0.55, blue: 0.45)
    static let tableBottom = Color(red: 0.05, green: 0.30, blue: 0.33)

    static var tableBackground: some View {
        ZStack {
            LinearGradient(colors: [tableTop, tableBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [.white.opacity(0.16), .clear], center: .center, startRadius: 20, endRadius: 380)
        }
        .ignoresSafeArea()
    }

    static let clubGreen = Color(red: 0.05, green: 0.58, blue: 0.30)
    static let diamondBlue = Color(red: 0.10, green: 0.42, blue: 0.93)

    /// Four-color deck: ♠ black, ♣ green, ♥ red, ♦ blue (on by default; toggle in Settings).
    @MainActor static var fourColorDeck: Bool { DeckStyle.shared.fourColor }

    /// `fourColor`: force the four-color look (e.g. to show what the setting does); nil follows the setting.
    @MainActor static func suitColor(_ suit: Suit, fourColor: Bool? = nil) -> Color {
        guard fourColor ?? fourColorDeck else { return suit.isRed ? red : ink }
        switch suit {
        case .spades: return ink
        case .clubs: return clubGreen
        case .hearts: return red
        case .diamonds: return diamondBlue
        }
    }

    /// Card movement: smooth, no wobble.
    static let snappy = Animation.smooth(duration: 0.3)
    /// UI pops (sheets, badges): a gentle spring with a little life.
    static let bouncy = Animation.spring(response: 0.4, dampingFraction: 0.82)
}

extension Font {
    /// The app's text font, scaled by the Text size setting.
    @MainActor
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size * TextScale.shared.factor, weight: weight, design: .rounded)
    }

    /// The same font at a fixed size: for things drawn to scale, like a card's rank.
    static func roundedFixed(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// A big, squishy capsule button.
struct PillButtonStyle: ButtonStyle {
    var color: Color = Theme.red
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.rounded(19, .bold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 28)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity)
            .background(color, in: Capsule())
            .shadow(color: color.opacity(0.35), radius: 10, y: 5)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Theme.snappy, value: configuration.isPressed)
    }
}

/// "1 pt", "5 pts".
func points(_ value: Int) -> String {
    abs(value) == 1 ? "\(value) pt" : "\(value) pts"
}

/// Text with every card ("10♣", "Q♠") and suit symbol ("♣") drawn in that suit's color,
/// matching the cards in your hand (four-color deck or not). Everything else keeps the
/// surrounding color.
@MainActor func suitColored(_ text: String, fourColor: Bool? = nil) -> AttributedString {
    var result = AttributedString()
    var plain = ""
    var index = text.startIndex
    func flushPlain() {
        if !plain.isEmpty { result += AttributedString(plain); plain = "" }
    }
    while index < text.endIndex {
        // A card token: rank (10, 2–9, J, Q, K, A) directly followed by a suit symbol.
        let rest = text[index...]
        var rankLength = 0
        if rest.hasPrefix("10") {
            rankLength = 2
        } else if let first = rest.first, "23456789JQKA".contains(first) {
            rankLength = 1
        }
        let symbolIndex = text.index(index, offsetBy: rankLength, limitedBy: text.endIndex) ?? text.endIndex
        let startsWord = index == text.startIndex || !(text[text.index(before: index)].isLetter || text[text.index(before: index)].isNumber)
        if symbolIndex < text.endIndex, let suit = Suit(symbol: text[symbolIndex]), rankLength == 0 || startsWord {
            flushPlain()
            var token = AttributedString(String(text[index...symbolIndex]))
            token.foregroundColor = Theme.suitColor(suit, fourColor: fourColor)
            result += token
            index = text.index(after: symbolIndex)
        } else {
            plain.append(text[index])
            index = text.index(after: index)
        }
    }
    flushPlain()
    return result
}

extension Suit {
    init?(symbol: Character) {
        guard let suit = Suit.allCases.first(where: { $0.symbol == String(symbol) }) else { return nil }
        self = suit
    }
}

/// Tapping this link in a hint opens the "shooting the moon" explainer.
let moonInfoURL = URL(string: "hearts-coach://moon")!

/// Links the first mention of the moon in `text` and adds an ⓘ after it, so a player who doesn't know
/// the term can tap for an explanation (instead of every moon hint spelling it out).
func moonLinked(_ text: AttributedString) -> (text: AttributedString, linked: Bool) {
    let phrases = ["shoot the moon", "Shooting the moon", "going for the moon", "Going for the moon",
                   "go for the moon", "moon shot", "the moon"]
    var result = text
    for phrase in phrases {
        guard let range = result.range(of: phrase) else { continue }
        result[range].link = moonInfoURL
        var info = AttributedString(" ⓘ")
        info.link = moonInfoURL
        result.insert(info, at: range.upperBound)
        return (result, true)
    }
    return (result, false)
}
