import SwiftUI
import UIKit
import HeartsEngine

struct TableView: View {
    @State var game: GameController
    @Environment(\.openURL) private var openURL
    @State private var showSettings = false
    /// The table's width, measured: the played cards are sized from it.
    @State private var tableWidth: CGFloat = 393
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
                    TrickView(game: game, cardSpace: cardSpace, tableWidth: tableWidth)
                    Spacer(minLength: 0)
                    SeatView(player: game.players[3], game: game)
                }
                .padding(.horizontal, 8)
                // The hint floats over this free space instead of taking room in the layout, so a long
                // hint never pushes your hand down (it may overlap the table above it).
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if let hint = game.hint {
                            HintBubble(hint: hint, rules: game.state.rules,
                                       onReport: AppEnvironment.showsHintReports ? { reportHint() } : nil) {
                                game.requestHint()
                            }
                            .padding(.horizontal, 20)
                            .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
                        }
                    }
                statusArea
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        if game.coachEnabled && (game.isMyTurn || game.isPassing) {
                            HintButton(game: game)
                                .padding(.trailing, 16)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                YouStrip(game: game)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 22)
                HandView(game: game, cardSpace: cardSpace)
                    .padding(.bottom, 4)
            }
            .modifier(TableShake(trigger: game.shakes))

            PassFlightView(game: game)

            if let moment = game.moment {
                MomentView(moment: moment, players: game.players)
                    .transition(.opacity)
            }

            if let toast = game.toast {
                Text(suitColored(toast))
                    .font(.rounded(16, .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.white, in: Capsule())
                    .shadow(radius: 8, y: 4)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                    .offset(y: -40)
                    .accessibilityIdentifier("table.toast")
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
        // Settings at the table; what can change mid-game applies when it closes.
        .sheet(isPresented: $showSettings, onDismiss: { game.applySettings() }) {
            SettingsView(inGame: true)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { tableWidth = $0 }

        .onAppear { game.start() }
    }

    /// TESTING ONLY (remove before release): open a pre-filled GitHub issue for the hint on screen.
    private func reportHint() {
        guard let report = game.hintReport(note: "") else { return }
        let link = HintReportLink.link(for: report)
        if let position = link.clipboard { UIPasteboard.general.string = position }
        openURL(link.url)
    }

    private var topBar: some View {
        HStack {
            Button(action: onExit) {
                Image(systemName: "xmark")
                    .font(.rounded(16, .bold))
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Exit")
            .accessibilityIdentifier("table.exit")
            Spacer()
            HStack(spacing: 6) {
                Text("Hand \(game.state.handNumber + 1)")
                Text("·").opacity(0.6)
                Image(systemName: passIcon)
                Text(game.state.passDirection == .hold ? "Hold" : "Pass \(game.state.passDirection.rawValue)")
            }
            .font(.rounded(14, .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("table.handInfo")
            Spacer()
            Button { game.toggleCoach() } label: {
                Image(systemName: game.coachEnabled ? "graduationcap.fill" : "graduationcap")
                    .font(.rounded(16, .bold))
                    .foregroundStyle(game.coachEnabled ? Theme.gold : .white.opacity(0.7))
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(game.coachEnabled ? "Coach on" : "Coach off")
            .accessibilityIdentifier("table.coach")
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.rounded(16, .bold))
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("table.settings")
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
        if game.awaitingHoldStart {
            // In place of the pass prompt on a no-pass hand, so the hand doesn't start abruptly.
            VStack(spacing: 10) {
                Label("No passing this round", systemImage: "hand.raised.fill")
                    .font(.rounded(15, .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .accessibilityIdentifier("table.status")
                Button("Start round") { game.startRound() }
                    .buttonStyle(PillButtonStyle(color: Theme.red))
                    .accessibilityIdentifier("table.startRound")
                    .padding(.horizontal, 80)
            }
            .transition(.scale.combined(with: .opacity))
        } else if game.isPassing {
            Button {
                game.confirmPass()
            } label: {
                Label("Pass \(game.selectedPass.count)/3", systemImage: passIcon)
            }
            .buttonStyle(PillButtonStyle(color: game.selectedPass.count == 3 ? Theme.red : .white.opacity(0.25)))
            .disabled(game.selectedPass.count < 3)
            .accessibilityIdentifier("table.pass")
            .padding(.horizontal, 80)
            .transition(.scale.combined(with: .opacity))
        } else {
            Text(game.statusText)
                .font(.rounded(15, .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(height: 24)
                .contentTransition(.opacity)
                .accessibilityLabel(game.statusText.isEmpty ? game.turnAnnouncement : game.statusText)
                .accessibilityIdentifier("table.status")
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
            Text(points(game.state.scores[player.id]))
                .font(.rounded(11, .medium))
                .foregroundStyle(.white.opacity(0.75))
            HaulChips(haul: game.haul(for: player.id))
                .frame(height: 20)
        }
        .frame(width: 84)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("seat.\(player.id)")
    }
}

// MARK: - Trick in the middle

struct TrickView: View {
    let game: GameController
    let cardSpace: Namespace.ID
    /// Played cards are sized from the table's width (about 80pt on most phones; they were 58).
    var tableWidth: CGFloat = 393

    static func cardWidth(forTable width: CGFloat) -> CGFloat { min(84, max(56, width * 0.2)) }
    private var cardWidth: CGFloat { Self.cardWidth(forTable: tableWidth) }
    /// How far each seat's card sits from the middle.
    private var reach: CGFloat { cardWidth * 0.76 }

    var body: some View {
        ZStack {
            if let trick = game.visibleTrick {
                ForEach(trick.plays, id: \.card) { play in
                    CardView(card: play.card, width: cardWidth)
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
        .frame(width: cardWidth + 2 * reach + 8, height: cardWidth * 1.42 + 2 * reach + 8)
    }

    private func position(for seat: Int) -> CGSize {
        switch seat {
        case 0: CGSize(width: 0, height: reach)
        case 1: CGSize(width: -reach, height: 0)
        case 2: CGSize(width: 0, height: -reach)
        default: CGSize(width: reach, height: 0)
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
    /// The hand's width, measured (the card size and fan follow it).
    @State private var containerWidth: CGFloat = 393

    var body: some View {
        // Read all game state up front, so SwiftUI reliably redraws the hand when any of it
        // changes (e.g. greying cards when your turn starts).
        let cards = game.myHand
        let dimmed = game.dimmedCards
        let selectedPass = game.selectedPass
        let received = game.recentlyReceived
        let hinted = Set(game.hint?.cards ?? [])
        let pulseTwo = game.mustLeadTwoOfClubs
        let entryOffset = game.handEntryOffset
        let isMyTurn = game.isMyTurn
        let legal = game.legalCards

        let fan = FanLayout(count: cards.count, containerWidth: containerWidth)
        let width = fan.cardWidth

        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element) { index, card in
                let slot = fan.slots[index]
                CardView(card: card, width: width, dimmed: dimmed.contains(card))
                    .overlay {
                        if received.contains(card) {
                            RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                                .strokeBorder(Theme.gold, lineWidth: 3)
                        }
                    }
                    // The outline is drawn on the card itself, so it moves with it when selected. Hinted cards
                    // keep their place in the fan (no lift, no reordering) so every card stays visible.
                    .modifier(HintGlow(active: hinted.contains(card), width: width))
                    .matchedGeometryEffect(id: card, in: cardSpace)
                    .rotationEffect(.degrees(slot.angle), anchor: .bottom)
                    .offset(y: Self.lift(card, selected: selectedPass))
                    .modifier(StartPulse(active: pulseTwo && card == .twoOfClubs, width: width))
                    .onTapGesture { tap(card) }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("hand.\(card.testID)")
                    .accessibilityValue([
                        selectedPass.contains(card) ? "selected" : legal.contains(card) ? "playable" : "waiting",
                        hinted.contains(card) ? "hinted" : nil,
                    ].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityAddTraits(.isButton)
                    // Cards overlap: point VoiceOver (and UI tests) at the part of each card you can see.
                    .accessibilityActivationPoint(UnitPoint(x: fan.visiblePoint(of: index).x, y: fan.visiblePoint(of: index).y))
                    .position(x: slot.x, y: fan.cardHeight / 2 + slot.y + Self.topRoom)
                    .transition(.asymmetric(
                        insertion: AnyTransition.offset(entryOffset).combined(with: .opacity)
                            .animation(.smooth(duration: 0.4).delay(Double(index) * 0.03)),
                        // Played cards glide to the trick via matched geometry; passed cards use PassFlightView.
                        removal: .identity
                    ))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: fan.height + Self.topRoom)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
        .animation(Theme.snappy, value: selectedPass)
        .animation(.easeOut(duration: 0.15), value: isMyTurn)
        .animation(Theme.snappy, value: cards.count)
    }

    /// Room above the cards for the selected ones to rise into.
    static let topRoom: CGFloat = 6

    /// How far a card rises. Only cards selected to pass rise, so what's raised always matches the
    /// "Pass n/3" count; a hint never moves a card, it only outlines it.
    static func lift(_ card: Card, selected: Set<Card>) -> CGFloat {
        selected.contains(card) ? -26 : 0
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
                // No zIndex lift: in the overlapping fan a raised 2♣ would cover its neighbors'
                // strips, and tapping one of them would play the 2♣ instead.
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
            Text(points(game.state.scores[GameController.you]))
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
        // Read state outside the GeometryReader so changes always redraw.
        let launched = game.outgoingLaunched
        let target = game.outgoingTarget
        let outgoing = game.outgoingCards
        GeometryReader { geo in
            // The passed cards lift out of the hand at its size, from about where the hand sits.
            let width = FanLayout.cardWidth(forContainer: geo.size.width)
            let start = CGPoint(x: geo.size.width / 2, y: geo.size.height - width * 1.42 * 0.75)
            let end = seatPoint(target, in: geo.size)
            ForEach(Array(outgoing.enumerated()), id: \.element) { index, card in
                let spread = CGFloat(index - 1)
                CardView(card: card, width: width)
                    .rotationEffect(.degrees(Double(spread) * (launched ? 6 : 9)))
                    .scaleEffect(launched ? 0.45 : 1)
                    .opacity(launched ? 0.85 : 1)
                    .position(launched
                              ? CGPoint(x: end.x + spread * 8, y: end.y)
                              : CGPoint(x: start.x + spread * width * 0.75, y: start.y + abs(spread) * 8))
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
// MARK: - Coach

struct HintButton: View {
    let game: GameController

    var body: some View {
        Button { game.requestHint() } label: {
            Group {
                if game.isFetchingHint {
                    ProgressView().tint(Theme.ink)
                } else {
                    Image(systemName: game.hint == nil ? "lightbulb.fill" : "lightbulb.slash.fill")
                }
            }
            .font(.rounded(17, .bold))
            .foregroundStyle(Theme.ink)
            .frame(width: 44, height: 44)
            .background(Theme.gold, in: Circle())
            .shadow(color: Theme.gold.opacity(0.5), radius: 8)
        }
        .disabled(game.isFetchingHint)
        .accessibilityLabel(game.hint == nil ? "Hint" : "Hide hint")
        .accessibilityIdentifier("table.hint")
    }
}

struct HintBubble: View {
    let hint: Hint
    let rules: RuleSet
    /// Shows a "Seems wrong?" button (Xcode and TestFlight builds).
    var onReport: (() -> Void)? = nil
    var onDismiss: () -> Void
    @State private var showMoonInfo = false

    /// The reason and bullets, with the first mention of the moon linked to its explainer.
    private var texts: (reason: AttributedString, details: [AttributedString]) {
        var linked = false
        func link(_ text: String) -> AttributedString {
            guard !linked else { return suitColored(text) }
            let result = moonLinked(suitColored(text))
            linked = result.linked
            return result.text
        }
        let reason = link(hint.reason)
        return (reason, hint.details.map(link))
    }

    var body: some View {
        let texts = texts
        HStack(alignment: .top, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill")
                .foregroundStyle(Theme.gold)
                .font(.rounded(16, .bold))
            VStack(alignment: .leading, spacing: 6) {
                Text(texts.reason)
                    .font(.rounded(15, .semibold))
                ForEach(Array(texts.details.enumerated()), id: \.offset) { _, point in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•")
                        Text(point)
                    }
                    .font(.rounded(14, .medium))
                    .foregroundStyle(Theme.ink.opacity(0.85))
                }
            }
            .foregroundStyle(Theme.ink)
            .tint(.indigo)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            }
            // Tapping the hint dismisses it; tapping the flag must not.
            .contentShape(Rectangle())
            .onTapGesture(perform: onDismiss)
            // A corner flag, not an extra row.
            if let onReport {
                Button(action: onReport) {
                    Image(systemName: "flag")
                        .font(.rounded(13, .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.4))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -6)
                .padding(.trailing, -6)
                .accessibilityLabel("Seems wrong? Report this hint")
                .accessibilityIdentifier("table.reportHint")
            }
        }
        .padding(14)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
        .environment(\.openURL, OpenURLAction { url in
            guard url == moonInfoURL else { return .systemAction }
            showMoonInfo = true
            return .handled
        })
        .popover(isPresented: $showMoonInfo) {
            MoonInfo(rules: rules)
                .presentationCompactAdaptation(.popover)
        }
        // .contain, not .combine: the moon link must stay reachable (VoiceOver and UI tests).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table.hintBubble")
    }
}

/// What shooting the moon is, for players who haven't met it (opened from the ⓘ in a hint).
struct MoonInfo: View {
    let rules: RuleSet

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("🌙 Shooting the moon")
                .font(.rounded(16, .bold))
            Text(suitColored(rules.moonStyle == .addToOthers
                ? "Take all 13 hearts and the Q♠ in one hand. Instead of you getting 26 points, everyone else does."
                : "Take all 13 hearts and the Q♠ in one hand. Instead of getting 26 points, you get −26."))
            Text("It's all or nothing: if anyone else takes even one heart or the Q♠, it's off, and you keep the points you took.")
        }
        .font(.rounded(14, .medium))
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("moonInfo")
    }
}

/// The coach's suggested card(s): a gold outline on the card only. No outer glow, which would spill
/// onto the neighboring cards in the fan.
struct HintGlow: ViewModifier {
    let active: Bool
    let width: CGFloat

    func body(content: Content) -> some View {
        content
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                        .strokeBorder(Theme.gold, lineWidth: 3.5)
                }
            }
    }
}
