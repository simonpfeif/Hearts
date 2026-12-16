import SwiftUI
import HeartsEngine

struct HandSummaryView: View {
    let game: GameController
    let result: HandResult
    var onExit: () -> Void
    var onPlayAgain: () -> Void

    private var isGameOver: Bool { game.state.phase == .gameOver }

    var body: some View {
        VStack(spacing: 18) {
            header

            VStack(spacing: 10) {
                ForEach(game.state.standings, id: \.self) { seat in
                    row(seat: seat)
                }
            }

            if isGameOver {
                Button("Play Again", action: onPlayAgain).buttonStyle(PillButtonStyle())
                Button("Home", action: onExit)
                    .font(.rounded(16, .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.7))
            } else {
                Button("Next Hand") { game.nextHand() }.buttonStyle(PillButtonStyle())
            }
        }
        .padding(24)
        .background(.white, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
    }

    @ViewBuilder private var header: some View {
        if isGameOver {
            let won = game.state.winners.contains(GameController.you)
            Text(won ? "🏆" : "🃏").font(.system(size: 54))
            Text(won ? "You win!" : "\(game.players[game.state.winners[0]].name) wins")
                .font(.rounded(28, .heavy))
                .foregroundStyle(Theme.ink)
        } else if let shooter = result.moonShooter {
            Text("🌙").font(.system(size: 54))
            Text(shooter == GameController.you ? "You shot the moon!" : "\(game.players[shooter].name) shot the moon!")
                .font(.rounded(24, .heavy))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
        } else {
            Text("Hand \(game.state.handNumber + 1)")
                .font(.rounded(26, .heavy))
                .foregroundStyle(Theme.ink)
        }
    }

    private func row(seat: Int) -> some View {
        let player = game.players[seat]
        let delta = result.scoreDeltas[seat]
        return HStack(spacing: 12) {
            ZStack {
                Circle().fill(player.tint.gradient).frame(width: 40, height: 40)
                Text(player.avatar).font(.system(size: 22))
            }
            Text(player.name)
                .font(.rounded(17, .bold))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text(delta == 0 ? "—" : (delta > 0 ? "+\(delta)" : "\(delta)"))
                .font(.rounded(15, .semibold))
                .foregroundStyle(delta > 0 ? Theme.red : .green)
                .frame(width: 44, alignment: .trailing)
            Text("\(game.state.scores[seat])")
                .font(.rounded(20, .heavy))
                .foregroundStyle(Theme.ink)
                .frame(width: 48, alignment: .trailing)
                .monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(seat == GameController.you ? Theme.red.opacity(0.08) : Color.black.opacity(0.03),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
