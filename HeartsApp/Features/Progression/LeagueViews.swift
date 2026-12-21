import SwiftUI
import HeartsEngine

extension League {
    var color: Color {
        switch self {
        case .bronze: Color(red: 0.80, green: 0.50, blue: 0.30)
        case .silver: Color(red: 0.66, green: 0.72, blue: 0.79)
        case .gold: Color(red: 0.98, green: 0.77, blue: 0.25)
        case .platinum: Color(red: 0.36, green: 0.84, blue: 0.79)
        case .diamond: Color(red: 0.45, green: 0.66, blue: 1.0)
        case .champion: Color(red: 0.72, green: 0.48, blue: 1.0)
        }
    }

    var symbol: String { self == .champion ? "crown.fill" : "shield.fill" }
}

/// League emblem: a colored shield (crown for Champion) with the division numeral.
struct LeagueBadge: View {
    let rank: LeagueRank
    var size: CGFloat = 64
    /// The numeral; off for a whole league rather than one division.
    var showsDivision = true

    var body: some View {
        ZStack {
            Image(systemName: rank.league.symbol)
                .resizable()
                .scaledToFit()
                .foregroundStyle(rank.league.color.gradient)
                .shadow(color: rank.league.color.opacity(0.6), radius: size * 0.12)
            if rank.league != .champion, showsDivision {
                Text(["I", "II", "III"][rank.division - 1])
                    .font(.rounded(size * 0.3, .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .offset(y: -size * 0.03)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Home screen summary: league, LP progress (or series), and level.
struct LeagueCard: View {
    let progress: PlayerProgress

    var body: some View {
        HStack(spacing: 16) {
            LeagueBadge(rank: progress.rank, size: 62)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(progress.rank.description)
                        .font(.rounded(20, .heavy))
                    Spacer()
                    Text("Lv \(progress.level)")
                        .font(.rounded(13, .bold))
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(.white.opacity(0.22), in: Capsule())
                }
                if let series = progress.series {
                    SeriesPips(series: series)
                } else if progress.rank.league != .champion {
                    ProgressBar(value: Double(progress.lp) / Double(progress.lpToAdvance()),
                                tint: progress.rank.league.color)
                    Text("\(progress.lp) / \(progress.lpToAdvance()) LP")
                        .font(.rounded(12, .semibold))
                        .opacity(0.8)
                } else {
                    Text("\(progress.lp) LP")
                        .font(.rounded(13, .semibold))
                        .opacity(0.8)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.18)))
    }
}

struct ProgressBar: View {
    let value: Double
    var tint: Color = .white

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(tint.gradient)
                    .frame(width: max(8, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 8)
        .animation(Theme.bouncy, value: value)
    }
}

/// Promotion series: one pip per game, filled green for a top-2 finish, red for a miss.
struct SeriesPips: View {
    let series: PromotionSeries

    var body: some View {
        let config = ProgressionConfig.standard
        HStack(spacing: 6) {
            Text("Promotion series")
                .font(.rounded(12, .bold))
                .opacity(0.85)
            ForEach(0..<(config.seriesWinsNeeded + config.seriesLossesAllowed - 1), id: \.self) { i in
                Circle()
                    .fill(i < series.wins ? Color.green
                          : i < series.wins + series.losses ? Theme.red : .white.opacity(0.25))
                    .frame(width: 12, height: 12)
            }
        }
    }
}
