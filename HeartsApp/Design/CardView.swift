import SwiftUI
import HeartsEngine

/// A playing card drawn entirely in SwiftUI (no image assets).
struct CardView: View {
    let card: Card
    var width: CGFloat = 64
    var dimmed = false

    private var height: CGFloat { width * 1.42 }
    private var color: Color { Theme.suitColor(card.suit) }

    var body: some View {
        RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
            .fill(.white)
            .overlay(alignment: .topLeading) { corner.padding(.leading, width * 0.07).padding(.top, width * 0.06) }
            .overlay(alignment: .bottomTrailing) {
                corner.rotationEffect(.degrees(180)).padding(.trailing, width * 0.07).padding(.bottom, width * 0.06)
            }
            .overlay {
                SuitIcon(suit: card.suit, size: width * 0.36)
                    .offset(x: width * 0.03, y: width * 0.04)
            }
            .overlay {
                RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                    .strokeBorder(.black.opacity(0.08), lineWidth: 1)
            }
            .overlay {
                if dimmed {
                    RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                        .fill(.black.opacity(0.22))
                }
            }
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
            .accessibilityElement()
            .accessibilityLabel(accessibilityName)
    }

    private var corner: some View {
        VStack(spacing: width * 0.015) {
            // "10" is two digits: a touch smaller and tighter so it fits the strip a fanned card shows.
            Text(card.rank.label)
                .font(.roundedFixed(width * (card.rank == .ten ? 0.27 : 0.31), .heavy))
                .tracking(card.rank == .ten ? -width * 0.025 : 0)
                .foregroundStyle(color)
                .fixedSize()
            SuitIcon(suit: card.suit, size: width * 0.21)
        }
        .frame(width: width * 0.3)
    }

    private var accessibilityName: String {
        let rank: String = switch card.rank {
        case .jack: "Jack"
        case .queen: "Queen"
        case .king: "King"
        case .ace: "Ace"
        default: String(card.rank.rawValue)
        }
        let suit: String = switch card.suit {
        case .clubs: "Clubs"
        case .diamonds: "Diamonds"
        case .spades: "Spades"
        case .hearts: "Hearts"
        }
        return "\(rank) of \(suit)"
    }
}

/// A crisp vector suit symbol (SF Symbols), clearly distinct for ♣ and ♠.
struct SuitIcon: View {
    let suit: Suit
    var size: CGFloat
    var color: Color?

    var body: some View {
        Image(systemName: suit.sfSymbol)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(color ?? Theme.suitColor(suit))
    }
}

extension Suit {
    var sfSymbol: String {
        switch self {
        case .clubs: "suit.club.fill"
        case .diamonds: "suit.diamond.fill"
        case .spades: "suit.spade.fill"
        case .hearts: "suit.heart.fill"
        }
    }
}

/// The back of a card, in your chosen card back (or `style`, a card back id, for previews).
struct CardBackView: View {
    var width: CGFloat = 40
    var style: String?
    /// Colors only, no symbol (a locked look's preview).
    var plain = false

    var body: some View {
        let look = CardBackStyle.of(style ?? Appearance.shared.cardBack)
        RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
            .fill(LinearGradient(colors: look.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                if look.pattern != .none {
                    CardBackPattern(pattern: look.pattern, width: width)
                        .clipShape(RoundedRectangle(cornerRadius: width * 0.16, style: .continuous))
                }
            }
            .overlay {
                if !plain {
                    Image(systemName: look.symbol)
                        .font(.system(size: width * 0.34))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: width * 0.12, style: .continuous)
                    .strokeBorder(.white.opacity(0.7), lineWidth: max(1.5, width * 0.04))
                    .padding(width * 0.07)
            }
            .frame(width: width, height: width * 1.42)
            .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
    }
}

#Preview {
    HStack {
        CardView(card: .queenOfSpades)
        CardView(card: Card(.ten, .hearts))
        CardView(card: Card(.ace, .diamonds), dimmed: true)
        CardBackView(width: 64)
    }
    .padding()
    .background(Theme.tableBackground)
}

extension Card {
    /// Stable id for UI tests, e.g. "Q-spades".
    var testID: String { "\(rank.label)-\(suit)" }
}
