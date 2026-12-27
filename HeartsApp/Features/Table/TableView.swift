import SwiftUI
import UIKit
import HeartsEngine

struct TableView: View {
    @State var game: GameController
    @Environment(\.openURL) private var openURL
    @State private var showSettings = false
    @State private var showScoreboard = false
    /// The table's width, measured: the played cards are sized from it.
    @State private var tableWidth: CGFloat = 393
    /// Where your hand is, so the cards you pass leave from their places in it.
    @State private var handFrame: CGRect = .zero
    /// The table's coordinate space.
    nonisolated static let space = "table"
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
                        // On a small phone with Large text the table may run out of height while the pass
                        // button (or "Start round") shows: the trick area, empty then, gives up some room so
                        // the top bar stays clear of the status bar.
                        .frame(minHeight: TrickView.areaHeight(forTable: tableWidth) * 0.6,
                               maxHeight: TrickView.areaHeight(forTable: tableWidth))
                    Spacer(minLength: 0)
                    SeatView(player: game.players[3], game: game)
                }
                .padding(.horizontal, 8)
                // Takes the room it needs before the free space below it does.
                .layoutPriority(1)
                // Drawn over the rows below it, so a card you play flies over your hand, not under it.
                .zIndex(1)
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
                    // A long hint covers the table above it.
                    .zIndex(2)
                statusArea
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        if game.coachEnabled && (game.isMyTurn || game.isPassing) {
                            HintButton(game: game)
                                .padding(.trailing, 16)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    // Sitting on your first pass or play of the game: after a while the hint button pulses.
                    .task(id: game.awaitingFirstMove) { await game.waitToNudgeHint() }
                YouStrip(game: game)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 22)
                HandView(game: game, cardSpace: cardSpace)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { handFrame = $0 }
                    .padding(.bottom, 4)
            }
            .modifier(TableShake(trigger: game.shakes))
            // VoiceOver stays on the scoreboard while it's open.
            .accessibilityHidden(showScoreboard)

            PassFlightView(game: game, handFrame: handFrame)

            if let moment = game.moment {
                MomentView(moment: moment, players: game.players, rules: game.state.rules)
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

            if game.showHandSummary, game.state.phase == .gameOver {
                // The end of the game gets its own page.
                GameResultsView(game: game, onExit: onExit, onPlayAgain: onPlayAgain)
                    .transition(.move(edge: .bottom))
                    .zIndex(2)
            } else if game.showHandSummary, let result = game.lastHandResult {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .transition(.opacity)
                HandSummaryView(game: game, result: result)
                    .padding(24)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }

            if showScoreboard {
                ScoreboardView(players: game.players, state: game.state) { showScoreboard = false }
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    .zIndex(1)
            }
        }
        .animation(Theme.bouncy, value: game.showHandSummary)
        .animation(Theme.bouncy, value: showScoreboard)
        // Settings at the table; what can change mid-game applies when it closes.
        .sheet(isPresented: $showSettings, onDismiss: { game.applySettings() }) {
            SettingsView(inGame: true)
        }
        .coordinateSpace(.named(Self.space))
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

    /// Two round buttons each side and the hand's status in the middle. The sides are the same width,
    /// so the status sits in the true center of the screen; it shrinks its text rather than crowd them.
    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: Self.barSpacing) {
                Button(action: onExit) {
                    TopBarIcon(systemName: "xmark")
                }
                .accessibilityLabel("Exit")
                .accessibilityIdentifier("table.exit")
                Button { showScoreboard = true } label: {
                    TopBarIcon(systemName: "list.number")
                }
                .accessibilityLabel("Scoreboard")
                .accessibilityIdentifier("table.scoreboard")
                Spacer(minLength: 0)
            }
            .frame(width: Self.sideWidth)

            // Just the hand: who you pass to is on the pass button and their seat, not repeated up here.
            Text("Hand \(game.state.handNumber + 1)")
                .minimumScaleFactor(0.7)
            .font(.rounded(14, .semibold))
            .lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.handInfoLabel(handNumber: game.state.handNumber))
            .accessibilityIdentifier("table.handInfo")

            HStack(spacing: Self.barSpacing) {
                Spacer(minLength: 0)
                Button { game.toggleCoach() } label: {
                    TopBarIcon(systemName: game.coachEnabled ? "graduationcap.fill" : "graduationcap",
                               color: game.coachEnabled ? Theme.gold : .white.opacity(0.7))
                }
                .accessibilityLabel(game.coachEnabled ? "Coach on" : "Coach off")
                .accessibilityIdentifier("table.coach")
                Button { showSettings = true } label: {
                    TopBarIcon(systemName: "gearshape.fill")
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("table.settings")
            }
            .frame(width: Self.sideWidth)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Room between the two round buttons on each side, and the width of each side.
    static let barSpacing: CGFloat = 4
    static let sideWidth = 2 * TopBarIcon.size + barSpacing

    /// What VoiceOver reads for the status: "Hand 3".
    static func handInfoLabel(handNumber: Int) -> String {
        "Hand \(handNumber + 1)"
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
                Text(game.passButtonTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .buttonStyle(PillButtonStyle(color: game.selectedPass.count == 3 ? Theme.red : .white.opacity(0.25)))
            .disabled(game.selectedPass.count < 3)
            .accessibilityIdentifier("table.pass")
            .padding(.horizontal, 64)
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

/// A round button in the table's top bar.
struct TopBarIcon: View {
    let systemName: String
    var color: Color = .white
    static let size: CGFloat = 38

    var body: some View {
        Image(systemName: systemName)
            .font(.rounded(16, .bold))
            .foregroundStyle(color)
            .frame(width: Self.size, height: Self.size)
            .background(.ultraThinMaterial, in: Circle())
    }
}

// MARK: - Opponent seat

struct SeatView: View {
    let player: PlayerInfo
    let game: GameController

    private var isTurn: Bool { game.state.turn == player.id }
    /// This player gets the three cards you're picking.
    private var getsYourPass: Bool { game.passRecipient == player.id }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(player.tint.gradient)
                    .frame(width: 56, height: 56)
                Text(player.face).font(.system(size: 30))
            }
            .overlay {
                Circle()
                    .strokeBorder(Theme.gold, lineWidth: 3)
                    .opacity(isTurn || getsYourPass ? 1 : 0)
                    .scaleEffect(isTurn || getsYourPass ? 1.12 : 1)
            }
            .animation(Theme.bouncy, value: isTurn)
            .animation(Theme.bouncy, value: getsYourPass)

            // Scores are on the scoreboard (top bar), not under each player.
            Text(player.name)
                .font(.rounded(13, .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            // While you pass nobody has taken anything, so the chips' place says who gets your cards.
            Group {
                if getsYourPass {
                    // A little wider than the seat if it needs to be (there's room even at the screen's edge).
                    Text("Gets your cards")
                        .font(.rounded(11, .bold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Theme.gold, in: Capsule())
                        .frame(width: 84)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    HaulChips(haul: game.haul(for: player.id))
                }
            }
            .frame(height: 20)
        }
        .frame(width: 84)
        // Its full height always: on a short screen the trick area gives up room, not the name.
        .fixedSize(horizontal: false, vertical: true)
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
    /// How far each seat's card sits from the middle (as in `areaSize`).
    private var reach: CGFloat { cardWidth * 0.76 }

    /// Set once the table is on screen: cards already in the trick then (a resumed game) don't animate in.
    @State private var isShown = false

    /// The room the trick needs: four cards, one toward each seat.
    static func areaSize(forTable width: CGFloat) -> CGSize {
        let card = cardWidth(forTable: width)
        let reach = card * 0.76
        return CGSize(width: card + 2 * reach + 8, height: card * 1.42 + 2 * reach + 8)
    }
    static func areaHeight(forTable width: CGFloat) -> CGFloat { areaSize(forTable: width).height }

    var body: some View {
        let size = Self.areaSize(forTable: tableWidth)
        ZStack {
            if let trick = game.visibleTrick {
                ForEach(trick.plays, id: \.card) { play in
                    let offset = position(for: play.seat)
                    // Your card leaves the hand at its tilt in the fan and turns to its tilt on the table as it
                    // glides in, instead of snapping straight first.
                    let startTilt = isShown && play.seat == GameController.you
                        ? FanLayout.tilt(ofCardLeaving: play.card, remaining: game.myHand, containerWidth: tableWidth)
                        : nil
                    TrickCard(card: play.card, width: cardWidth, tilt: rotation(for: play.seat), startTilt: startTilt)
                        // Placed (not offset) so the frame matched with your hand's card is this card's own:
                        // with an offset, the card would start its flight away from where it sat in the hand.
                        .matchedGeometryEffect(id: play.card, in: cardSpace)
                        .position(x: size.width / 2 + offset.width, y: size.height / 2 + offset.height)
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
        .frame(width: size.width, height: size.height)
        .onAppear { isShown = true }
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

/// A card in the trick, at its tilt on the table. One you just played starts at `startTilt`, its tilt in
/// your hand, and turns while it flies in.
struct TrickCard: View {
    let card: Card
    let width: CGFloat
    let tilt: Double
    @State private var angle: Double

    init(card: Card, width: CGFloat, tilt: Double, startTilt: Double?) {
        self.card = card
        self.width = width
        self.tilt = tilt
        _angle = State(initialValue: startTilt ?? tilt)
    }

    var body: some View {
        CardView(card: card, width: width)
            .rotationEffect(.degrees(angle))
            .onAppear {
                guard angle != tilt else { return }
                withAnimation(Theme.snappy) { angle = tilt }
            }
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
        let inFlight = game.cardsInFlight
        let raised = selectedPass.union(game.cardsArriving)

        let fan = FanLayout(count: cards.count, containerWidth: containerWidth)
        let width = fan.cardWidth

        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element) { index, card in
                let slot = fan.slots[index]
                let center = fan.center(of: index)
                // Everything drawn on the card (the received and hint outlines, the 2♣'s bounce and glow)
                // is part of the card before it tilts, so it tilts with it and always fits it.
                CardView(card: card, width: width, dimmed: dimmed.contains(card))
                    .overlay {
                        if received.contains(card) {
                            RoundedRectangle(cornerRadius: width * 0.16, style: .continuous)
                                .strokeBorder(Theme.gold, lineWidth: 3)
                        }
                    }
                    // Hinted cards keep their place in the fan (no lift, no reordering) so every card stays visible.
                    .modifier(HintGlow(active: hinted.contains(card), width: width))
                    .modifier(StartPulse(active: pulseTwo && card == .twoOfClubs, width: width))
                    // Turned about its center, which `center(of:)` has already moved to where tilting about
                    // the bottom edge puts it: the frame stays on the card, for the flight to the trick too.
                    .rotationEffect(.degrees(slot.angle))
                    .matchedGeometryEffect(id: card, in: cardSpace)
                    .offset(y: Self.lift(card, selected: raised))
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
                    .position(x: center.x, y: center.y + Self.topRoom)
                    // Passed to you and still flying in (PassFlightView draws it): its place waits, empty.
                    .opacity(inFlight.contains(card) ? 0 : 1)
                    .allowsHitTesting(!inFlight.contains(card))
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

/// Bobs and glows the 2♣ so it's obvious you start the game. Applied to the card before it tilts in the
/// fan, so the outline stays on the card and it bobs along its own tilt.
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

/// What you've taken this hand, just above your cards (scores are on the scoreboard).
struct YouStrip: View {
    let game: GameController

    var body: some View {
        let haul = game.haul(for: GameController.you)
        HStack(spacing: 8) {
            Text(game.players[GameController.you].face)
                .font(.system(size: 18))
                .frame(width: 30, height: 30)
                .background(Theme.red.gradient, in: Circle())
            Text("You")
                .font(.rounded(14, .bold))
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

/// The pass: your three cards leave your hand from exactly where they sat (raised, at their tilt) and
/// the others' leave their seats; all gather face down in the middle, then each pile goes to its
/// receiver. The pile for you lands on the places the new cards take in your hand, turning face up.
struct PassFlightView: View {
    let game: GameController
    /// Where the hand is, in the table's coordinate space ("table").
    var handFrame: CGRect = .zero

    var body: some View {
        // Read state outside the GeometryReader so changes always redraw.
        let flight = game.passFlight
        // Until the exchange is applied this is the hand your cards left; after it, the hand they land in.
        let hand = game.state.hands[GameController.you]
        GeometryReader { geo in
            if let flight {
                let origin = geo.frame(in: .named(TableView.space)).origin
                let width = FanLayout.cardWidth(forContainer: handFrame.width > 0 ? handFrame.width : geo.size.width)
                ForEach(Self.pieces(of: flight), id: \.slot) { piece in
                    let spot = Self.spot(of: piece, in: flight, hand: hand, size: geo.size,
                                         handFrame: handFrame, origin: origin, cardWidth: width)
                    FlippingCard(front: piece.card, width: width, faceDown: spot.faceDown ? 1 : 0)
                        .scaleEffect(spot.scale)
                        .rotationEffect(.degrees(spot.angle))
                        .opacity(spot.opacity)
                        .position(spot.point)
                        .animation(Self.animation(for: flight.stage, slot: piece.slot), value: flight.stage)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// One card in flight: the `index`th of the three that `giver` passes. `card` is its face when
    /// it's one you can see (yours, or one passed to you once it's dealt).
    struct Piece: Hashable {
        let giver: Int
        let index: Int
        let card: Card?
        /// Stays the same when a face-down card is revealed, so it animates instead of being replaced.
        var slot: Int { giver * GameState.passCount + index }
    }

    static func pieces(of flight: PassFlight) -> [Piece] {
        (0..<4).flatMap { giver in
            (0..<GameState.passCount).map { index in
                let card: Card? = if giver == GameController.you {
                    flight.yours[index]
                } else if flight.direction.target(from: giver) == GameController.you, index < flight.incoming.count {
                    flight.incoming[index]
                } else {
                    nil
                }
                return Piece(giver: giver, index: index, card: card)
            }
        }
    }

    struct Spot: Equatable {
        var point: CGPoint
        var angle: Double
        var scale: CGFloat
        var opacity: Double
        var faceDown: Bool
    }

    /// Where a piece is drawn at the flight's current stage.
    static func spot(of piece: Piece, in flight: PassFlight, hand: [Card], size: CGSize,
                     handFrame: CGRect, origin: CGPoint, cardWidth: CGFloat) -> Spot {
        let spread = CGFloat(piece.index - 1)
        let receiver = flight.direction.target(from: piece.giver)
        switch flight.stage {
        case .lifted:
            if piece.giver == GameController.you, let card = piece.card,
               let start = start(of: card, in: hand, handFrame: handFrame, origin: origin) {
                return Spot(point: start.point, angle: start.angle, scale: 1, opacity: 1, faceDown: false)
            }
            let seat = seatPoint(piece.giver, in: size, handFrame: handFrame, origin: origin)
            return Spot(point: seat, angle: Double(spread) * 6, scale: 0.45, opacity: piece.giver == GameController.you ? 1 : 0,
                        faceDown: piece.giver != GameController.you)
        case .gathered:
            let pile = pilePoint(of: piece.giver, in: size, cardWidth: cardWidth)
            return Spot(point: CGPoint(x: pile.x + spread * cardWidth * 0.12, y: pile.y),
                        angle: Double(spread) * 7, scale: 0.6, opacity: 1, faceDown: true)
        case .dealt:
            // Raised over its place, where the hand takes it over (see GameController.cardsArriving).
            if receiver == GameController.you, let card = piece.card,
               let landing = start(of: card, in: hand, handFrame: handFrame, origin: origin) {
                return Spot(point: landing.point, angle: landing.angle, scale: 1, opacity: 1, faceDown: false)
            }
            let seat = seatPoint(receiver, in: size, handFrame: handFrame, origin: origin)
            return Spot(point: CGPoint(x: seat.x + spread * 8, y: seat.y), angle: Double(spread) * 6,
                        scale: 0.45, opacity: 0.0, faceDown: true)
        }
    }

    /// Each card moves a beat after the one before, smoothly, so the piles ripple in and out.
    static func animation(for stage: PassFlight.Stage, slot: Int) -> Animation? {
        let duration: Double = switch stage {
        case .lifted: 0
        case .gathered: GameController.passGather
        case .dealt: GameController.passDeal
        }
        guard duration > 0 else { return nil }
        return .smooth(duration: duration, extraBounce: 0.05).delay(Double(slot) * GameController.passStagger)
    }

    /// The middle of the table, where the piles gather.
    static func center(in size: CGSize) -> CGPoint { CGPoint(x: size.width / 2, y: size.height * 0.40) }

    /// A giver's pile in the middle: nudged from the centre toward their seat, so the four don't overlap.
    static func pilePoint(of giver: Int, in size: CGSize, cardWidth: CGFloat) -> CGPoint {
        let c = center(in: size)
        let gap = cardWidth * 0.62
        return switch giver {
        case 0: CGPoint(x: c.x, y: c.y + gap)
        case 1: CGPoint(x: c.x - gap * 1.25, y: c.y)
        case 2: CGPoint(x: c.x, y: c.y - gap)
        default: CGPoint(x: c.x + gap * 1.25, y: c.y)
        }
    }

    /// Where a card sits in your hand (raised, as a selected card is, unless `raised` is false), in this
    /// view's coordinates, and its tilt. Nil when the hand hasn't been measured yet.
    static func start(of card: Card, in hand: [Card], handFrame: CGRect, origin: CGPoint,
                      raised: Bool = true) -> (point: CGPoint, angle: Double)? {
        guard handFrame.width > 0, let index = hand.firstIndex(of: card) else { return nil }
        let fan = FanLayout(count: hand.count, containerWidth: handFrame.width)
        let center = fan.center(of: index)
        let lift = raised ? HandView.lift(card, selected: [card]) : 0
        let point = CGPoint(x: handFrame.minX - origin.x + center.x,
                            y: handFrame.minY - origin.y + HandView.topRoom + center.y + lift)
        return (point, fan.slots[index].angle)
    }

    /// Approximate centre of each player's spot: the opponents' avatars, and your hand.
    static func seatPoint(_ seat: Int, in size: CGSize, handFrame: CGRect = .zero, origin: CGPoint = .zero) -> CGPoint {
        switch seat {
        case 0: handFrame.width > 0 ? CGPoint(x: handFrame.midX - origin.x, y: handFrame.midY - origin.y)
                                    : CGPoint(x: size.width / 2, y: size.height * 0.85)
        case 1: CGPoint(x: 46, y: size.height * 0.38)
        case 2: CGPoint(x: size.width / 2, y: size.height * 0.15)
        default: CGPoint(x: size.width - 46, y: size.height * 0.38)
        }
    }
}

/// A card that turns over: `faceDown` animates from 0 (face up) to 1 (face down), squeezing the card
/// to an edge and swapping its face halfway. Without a `front` it's always a card back.
struct FlippingCard: View, Animatable {
    let front: Card?
    let width: CGFloat
    var faceDown: Double

    nonisolated var animatableData: Double {
        get { faceDown }
        set { faceDown = newValue }
    }

    var body: some View {
        let showBack = front == nil || faceDown >= 0.5
        Group {
            if showBack {
                CardBackView(width: width)
            } else if let front {
                CardView(card: front, width: width)
            }
        }
        .scaleEffect(x: max(0.02, abs(cos(faceDown * .pi))), y: 1)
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
            .modifier(HintNudge(active: game.nudgesHint))
        }
        .disabled(game.isFetchingHint)
        .accessibilityLabel(game.hint == nil ? "Hint" : "Hide hint")
        .accessibilityValue(game.nudgesHint ? "suggested" : "")
        .accessibilityIdentifier("table.hint")
    }
}

/// Bobs and glows the hint button, like the 2♣ at the start of a game, when a new player has sat on
/// their first move for a while: "stuck? ask the coach".
struct HintNudge: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content
                .phaseAnimator([false, true]) { view, up in
                    view
                        .scaleEffect(up ? 1.18 : 1)
                        .offset(y: up ? -8 : 0)
                        .shadow(color: Theme.gold.opacity(up ? 0.95 : 0.4), radius: up ? 18 : 8)
                } animation: { _ in .easeInOut(duration: 0.55) }
        } else {
            content
        }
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
