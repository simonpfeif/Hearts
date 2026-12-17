import SwiftUI
import HeartsEngine

struct TableView: View {
    @State var game: GameController
    var onExit: () -> Void
    var onPlayAgain: () -> Void
    @Namespace private var cardSpace

    var body: some View {
        ZStack {
            Theme.tableBackground

            // Tapping empty table space while a finished trick is on display skips the pause.
            if game.isHoldingTrick {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { game.skipTrickPause() }
            }

            VStack(spacing: 8) {
                topBar
                SeatView(player: game.players[2], game: game)
                HStack(alignment: .center) {
                    SeatView(player: game.players[1], game: game)
                    Spacer(minLength: 0)
                    TrickView(game: game, cardSpace: cardSpace)
                    Spacer(minLength: 0)
                    SeatView(player: game.players[3], game: game)
                }
                .padding(.horizontal, 8)
                Spacer(minLength: 0)
                statusArea
                YouStrip(game: game)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 22)
                HandView(game: game, cardSpace: cardSpace)
                    .padding(.bottom, 4)
            }

            PassFlightView(game: game)

            if let toast = game.toast {
                Text(toast)
                    .font(.rounded(16, .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.white, in: Capsule())
                    .shadow(radius: 8, y: 4)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                    .offset(y: -40)
            }

            if game.showHandSummary, let result = game.lastHandResult {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .transition(.opacity)
                HandSummaryView(game: game, result: result, onExit: onExit, onPlayAgain: onPlayAgain)
                    .padding(24)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .animation(Theme.bouncy, value: game.showHandSummary)
        .onAppear { game.start() }
    }

    private var topBar: some View {
        HStack {
            Button(action: onExit) {
                Image(systemName: "xmark")
                    .font(.rounded(16, .bold))
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            Spacer()
            HStack(spacing: 6) {
                Text("Hand \(game.state.handNumber + 1)")
                Text("·").opacity(0.6)
                Image(systemName: passIcon)
                Text(game.state.passDirection == .hold ? "Hold" : "Pass \(game.state.passDirection.rawValue)")
            }
            .font(.rounded(14, .semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            Spacer()
            Color.clear.frame(width: 38, height: 38)
        }
        .foregroundStyle(.white)
        .padding(.horizontal)
    }

    private var passIcon: String {
        switch game.state.passDirection {
        case .left: "arrow.left"
        case .right: "arrow.right"
        case .across: "arrow.up"
        case .hold: "hand.raised.fill"
        }
    }

    @ViewBuilder private var statusArea: some View {
        if game.isPassing {
            Button {
                game.confirmPass()
            } label: {
                Label("Pass \(game.selectedPass.count)/3", systemImage: passIcon)
            }
            .buttonStyle(PillButtonStyle(color: game.selectedPass.count == 3 ? Theme.red : .white.opacity(0.25)))
            .disabled(game.selectedPass.count < 3)
            .padding(.horizontal, 60)
            .transition(.scale.combined(with: .opacity))
        } else {
            Text(game.statusText)
                .font(.rounded(15, .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(height: 24)
                .contentTransition(.opacity)
        }
    }
}

// MARK: - Opponent seat

struct SeatView: View {
    let player: PlayerInfo
    let game: GameController

    private var isTurn: Bool { game.state.turn == player.id }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(player.tint.gradient)
                    .frame(width: 56, height: 56)
                Text(player.avatar).font(.system(size: 30))
            }
            .overlay {
                Circle()
                    .strokeBorder(Theme.gold, lineWidth: 3)
                    .opacity(isTurn ? 1 : 0)
                    .scaleEffect(isTurn ? 1.12 : 1)
            }
            .animation(Theme.bouncy, value: isTurn)

            Text(player.name)
                .font(.rounded(13, .bold))
                .foregroundStyle(.white)
            Text("\(game.state.scores[player.id]) pts")
                .font(.rounded(11, .medium))
                .foregroundStyle(.white.opacity(0.75))
            HaulChips(haul: game.haul(for: player.id))
                .frame(height: 20)
        }
        .frame(width: 84)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Trick in the middle

struct TrickView: View {
    let game: GameController
    let cardSpace: Namespace.ID
    private let cardWidth: CGFloat = 58

    var body: some View {
        ZStack {
            if let trick = game.visibleTrick {
                ForEach(trick.plays, id: \.card) { play in
                    CardView(card: play.card, width: cardWidth)
                        .modifier(QueenPop(active: play.card == .queenOfSpades))
                        .rotationEffect(.degrees(rotation(for: play.seat)))
                        .matchedGeometryEffect(id: play.card, in: cardSpace)
                        .offset(position(for: play.seat))
                        .zIndex(Double(trick.plays.firstIndex(of: play) ?? 0))
                        .transition(.asymmetric(
                            // Your cards glide in from your hand via the matched geometry.
                            insertion: play.seat == GameController.you
                                ? .identity
                                : .offset(entry(for: play.seat)).combined(with: .scale(scale: 0.6)).combined(with: .opacity),
                            removal: .offset(sweep).combined(with: .scale(scale: 0.5)).combined(with: .opacity)
                        ))
                }
            }
        }
        .frame(width: 200, height: 230)
    }

    private func position(for seat: Int) -> CGSize {
        switch seat {
        case 0: CGSize(width: 0, height: 44)
        case 1: CGSize(width: -44, height: 0)
        case 2: CGSize(width: 0, height: -44)
        default: CGSize(width: 44, height: 0)
        }
    }

    private func rotation(for seat: Int) -> Double { [-3, 5, 2, -6][seat] }

    private func entry(for seat: Int) -> CGSize {
        switch seat {
        case 0: CGSize(width: 0, height: 320)
        case 1: CGSize(width: -180, height: 0)
        case 2: CGSize(width: 0, height: -220)
        default: CGSize(width: 180, height: 0)
        }
    }

    private var sweep: CGSize {
        guard let target = game.sweepTarget else { return .zero }
        return entry(for: target)
    }
}

// MARK: - Your hand

struct HandView: View {
    let game: GameController
    let cardSpace: Namespace.ID

    var body: some View {
        GeometryReader { geo in
            let cards = game.myHand
            let width = min(70, geo.size.width / 5.2)
            let spacing = cards.count > 1
                ? min(width * 0.9, (geo.size.width - 24 - width) / CGFloat(cards.count - 1)) - width
                : 0
            let dimmed = game.dimmedCards

            HStack(spacing: spacing) {
                ForEach(cards, id: \.self) { card in
                    let selected = game.selectedPass.contains(card)
                    let received = game.recentlyReceived.contains(card)
                    CardView(card: card, width: width,
                             dimmed: dimmed.contains(card))
                        .overlay {
                            if received {
                                RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                                    .strokeBorder(Theme.gold, lineWidth: 3)
                            }
                        }
                        .matchedGeometryEffect(id: card, in: cardSpace)
                        .offset(y: selected ? -26 : 0)
                        .modifier(StartPulse(active: game.mustLeadTwoOfClubs && card == .twoOfClubs, width: width))
                        .onTapGesture { tap(card) }
                        .transition(.asymmetric(
                            insertion: AnyTransition.offset(game.handEntryOffset).combined(with: .opacity)
                                .animation(.smooth(duration: 0.4).delay(Double(cards.firstIndex(of: card) ?? 0) * 0.03)),
                            // Played cards glide to the trick via matched geometry; passed cards use PassFlightView.
                            removal: .identity
                        ))
                }
            }
            .frame(maxWidth: .infinity)
            .animation(Theme.snappy, value: game.selectedPass)
            .animation(.easeOut(duration: 0.15), value: game.isMyTurn)
        }
        .frame(height: 120)
    }

    private func tap(_ card: Card) {
        if game.isHoldingTrick { game.skipTrickPause(); return }
        if game.isPassing { game.togglePass(card) } else { game.play(card) }
    }
}

/// Bobs and glows the 2♣ so it's obvious you start the game.
struct StartPulse: ViewModifier {
    let active: Bool
    let width: CGFloat

    func body(content: Content) -> some View {
        if active {
            content
                .overlay {
                    RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                        .strokeBorder(Theme.gold, lineWidth: 3)
                }
                .phaseAnimator([false, true]) { view, up in
                    view
                        .offset(y: up ? -24 : -10)
                        .shadow(color: Theme.gold.opacity(up ? 0.9 : 0.35), radius: up ? 16 : 6)
                } animation: { _ in .easeInOut(duration: 0.55) }
                .zIndex(1)
        } else {
            content
        }
    }
}

// MARK: - Points taken this hand

/// Small chips: ♥ × count, Q♠, and J♦ (when that rule is on).
struct HaulChips: View {
    let haul: Haul

    var body: some View {
        HStack(spacing: 4) {
            if haul.hearts > 0 {
                chip(background: Theme.red) {
                    SuitIcon(suit: .hearts, size: 10, color: .white)
                    Text("\(haul.hearts)")
                }
            }
            if haul.queen {
                chip(background: Theme.ink) {
                    Text("Q")
                    SuitIcon(suit: .spades, size: 10, color: .white)
                }
            }
            if haul.jack {
                chip(background: .green) {
                    Text("J")
                    SuitIcon(suit: .diamonds, size: 10, color: .white)
                }
            }
        }
        .animation(Theme.bouncy, value: haul)
    }

    private func chip<Content: View>(background: Color, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 2) { content() }
            .font(.rounded(12, .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.6), lineWidth: 1))
            .transition(.scale.combined(with: .opacity))
    }
}

/// Your own score and what you've taken this hand, just above your cards.
struct YouStrip: View {
    let game: GameController

    var body: some View {
        let haul = game.haul(for: GameController.you)
        HStack(spacing: 8) {
            Text(game.players[GameController.you].avatar)
                .font(.system(size: 18))
                .frame(width: 30, height: 30)
                .background(Theme.red.gradient, in: Circle())
            Text("You")
                .font(.rounded(14, .bold))
            Text("\(game.state.scores[GameController.you]) pts")
                .font(.rounded(12, .medium))
                .opacity(0.75)
            Spacer()
            if haul.isEmpty {
                Text("No points this hand")
                    .font(.rounded(12, .medium))
                    .opacity(0.6)
            } else {
                HaulChips(haul: haul)
            }
        }
        .foregroundStyle(.white)
        .frame(height: 30)
    }
}

// MARK: - Passing flight

/// Your passed cards: they lift out of your hand as a small fan, then fly to the receiver's seat.
struct PassFlightView: View {
    let game: GameController

    var body: some View {
        GeometryReader { geo in
            let launched = game.outgoingLaunched
            let start = CGPoint(x: geo.size.width / 2, y: geo.size.height - 95)
            let end = seatPoint(game.outgoingTarget, in: geo.size)
            ForEach(Array(game.outgoingCards.enumerated()), id: \.element) { index, card in
                let spread = CGFloat(index - 1)
                CardView(card: card, width: 66)
                    .rotationEffect(.degrees(Double(spread) * (launched ? 6 : 9)))
                    .scaleEffect(launched ? 0.45 : 1)
                    .opacity(launched ? 0.85 : 1)
                    .position(launched
                              ? CGPoint(x: end.x + spread * 8, y: end.y)
                              : CGPoint(x: start.x + spread * 52, y: start.y + abs(spread) * 8))
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
    }

    /// Approximate centre of each opponent's avatar in table coordinates.
    private func seatPoint(_ seat: Int, in size: CGSize) -> CGPoint {
        switch seat {
        case 1: CGPoint(x: 46, y: size.height * 0.38)
        case 2: CGPoint(x: size.width / 2, y: size.height * 0.15)
        default: CGPoint(x: size.width - 46, y: size.height * 0.38)
        }
    }
}

/// The Q♠ lands big with a red glow, then settles: the table should notice the queen.
struct QueenPop: ViewModifier {
    let active: Bool
    @State private var settled = false

    func body(content: Content) -> some View {
        if active {
            content
                .scaleEffect(settled ? 1 : 1.35)
                .shadow(color: Theme.red.opacity(settled ? 0.45 : 0.95), radius: settled ? 8 : 22)
                .onAppear {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.5).delay(0.3)) { settled = true }
                }
        } else {
            content
        }
    }
}
