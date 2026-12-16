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

    static func suitColor(_ suit: Suit) -> Color { suit.isRed ? red : ink }

    static let snappy = Animation.spring(response: 0.32, dampingFraction: 0.78)
    static let bouncy = Animation.spring(response: 0.45, dampingFraction: 0.62)
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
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
