import SwiftUI
import HeartsEngine

/// The penalty cards a seat has taken this hand.
struct Haul: Equatable {
    var hearts = 0
    var queen = false
    var jack = false
    var isEmpty: Bool { hearts == 0 && !queen && !jack }
}

struct PlayerInfo: Identifiable, Hashable {
    let id: Int
    let name: String
    let avatar: String
    let tint: Color
    let tier: BotTier?
}

/// Drives one game: owns the engine state, runs the CPU turns with friendly pacing,
/// and exposes exactly what the table needs to draw.
@MainActor @Observable
final class GameController {
    static let you = 0

    private(set) var state: GameState
    let players: [PlayerInfo]
    private let bots: [Int: any Bot]
    private let seed: UInt64
    private let tiers: [BotTier]
    /// Ranked games count toward your league; practice games don't.
    let ranked: Bool
    /// Called once when a game ends; returns the league/XP update to show.
    var onGameFinished: ((GameState) -> ProgressUpdate?)?
    private(set) var progressUpdate: ProgressUpdate?
    private var rng: SeededRNG

    // UI state
    var selectedPass: Set<Card> = []
    private(set) var recentlyReceived: Set<Card> = []
    /// A finished trick held on screen briefly before it sweeps away.
    private(set) var heldTrick: Trick?
    /// Seat the held trick sweeps toward.
    private(set) var sweepTarget: Int?
    private(set) var isBusy = false
    var showHandSummary = false
    private(set) var lastHandResult: HandResult?
    private(set) var toast: String?

    // Pass animation
    /// While set, the hand shows these cards instead of the engine's hand (mid-pass).
    private(set) var handOverride: [Card]?
    /// Cards you passed, drawn flying from your hand to `outgoingTarget`.
    private(set) var outgoingCards: [Card] = []
    private(set) var outgoingTarget = 1
    private(set) var outgoingLaunched = false
    /// Where new cards in your hand fly in from.
    private(set) var handEntryOffset = CGSize(width: 0, height: 160)
    /// Shown in the status line right after the exchange.
    private(set) var passBanner: String?

    /// Seconds between CPU plays.
    var cpuDelay: Double
    /// Seconds a finished trick stays on the table (tap to skip).
    var trickPause: Double
    private var holdTask: Task<Void, Never>?
    var autoPlayForcedMoves: Bool
    /// Debug: a bot that plays your seat (for automated screenshots).
    var autopilot: (any Bot)?
    var autopilotPassOnly = false
    /// Debug: let an autopilot game count toward your league (to test the results screen).
    var autopilotRecordsProgress = false

    init(rules: RuleSet, tiers: [BotTier], ranked: Bool = false, seed: UInt64 = .random(in: 0...UInt64.max),
         cpuDelay: Double = 0.4, trickPause: Double = 1.1, autoPlayForcedMoves: Bool = false) {
        precondition(tiers.count == 3)
        self.seed = seed
        self.tiers = tiers
        self.ranked = ranked
        state = GameState(rules: rules, seed: seed)
        var rng = SeededRNG(seed: seed ^ 0x5EED)
        self.cpuDelay = cpuDelay
        self.trickPause = trickPause
        self.autoPlayForcedMoves = autoPlayForcedMoves

        let cast = [("Maya", "🦊", Color.orange), ("Leo", "🐻", Color.brown),
                    ("Kai", "🐼", Color.indigo), ("Zoe", "🐨", Color.teal),
                    ("Finn", "🐸", Color.green), ("Ruby", "🐰", Color.pink)]
            .shuffled(using: &rng)
        players = [PlayerInfo(id: 0, name: "You", avatar: "😎", tint: Theme.red, tier: nil)]
            + (1...3).map { seat in
                let c = cast[seat - 1]
                return PlayerInfo(id: seat, name: c.0, avatar: c.1, tint: c.2, tier: tiers[seat - 1])
            }
        self.rng = rng
        bots = Dictionary(uniqueKeysWithValues: (1...3).map { seat in
            let tier = tiers[seat - 1]
            return (seat, tier.makeBot())
        })
    }

    // MARK: - Derived

    var myHand: [Card] { handOverride ?? state.hands[Self.you] }

    /// Screen direction of a seat relative to your hand, for card flights.
    static func flightOffset(toward seat: Int) -> CGSize {
        switch seat {
        case 1: CGSize(width: -320, height: -300)
        case 2: CGSize(width: 0, height: -520)
        case 3: CGSize(width: 320, height: -300)
        default: CGSize(width: 0, height: 160)
        }
    }
    var isMyTurn: Bool { state.turn == Self.you && !isBusy }
    var isPassing: Bool { state.phase == .passing && state.passes[Self.you] == nil && !isBusy }
    var legalCards: Set<Card> { isMyTurn ? Set(state.legalPlays(for: Self.you)) : [] }

    /// Cards to grey out in your hand. On your turn: anything illegal. Off-turn on the first trick:
    /// everything but the 2♣ if you hold it, otherwise hearts and the Q♠ ("no blood on the first trick").
    var dimmedCards: Set<Card> {
        guard state.phase == .playing else { return [] }
        let hand = Set(myHand)
        if isMyTurn { return hand.subtracting(legalCards) }
        guard state.isFirstTrick else { return [] }
        if hand.contains(.twoOfClubs) { return hand.subtracting([.twoOfClubs]) }
        let penalty = hand.filter(\.isPenalty)
        return penalty.count == hand.count ? [] : penalty
    }

    /// You hold the 2♣ and the game is waiting for you to start it.
    var mustLeadTwoOfClubs: Bool {
        isMyTurn && state.isFirstTrick && state.currentTrick?.plays.isEmpty == true
    }

    /// A finished trick is on display and can be tapped away.
    var isHoldingTrick: Bool { heldTrick != nil && sweepTarget == nil }

    func haul(for seat: Int) -> Haul {
        var haul = Haul()
        // Count only tricks that have finished sweeping, so chips update as the cards arrive.
        for trick in state.completedTricks where trick.winner == seat && trick != heldTrick {
            for card in trick.cards {
                if card.suit == .hearts { haul.hearts += 1 }
                if card == .queenOfSpades { haul.queen = true }
                if card == .jackOfDiamonds && state.rules.jackOfDiamonds { haul.jack = true }
            }
        }
        return haul
    }

    /// The trick to draw in the middle of the table.
    var visibleTrick: Trick? { heldTrick ?? state.currentTrick }

    var statusText: String {
        switch state.phase {
        case .passing:
            isPassing ? "Pick 3 cards to pass \(state.passDirection.rawValue)" : "Passing…"
        case .playing:
            if let passBanner {
                passBanner
            } else if let held = heldTrick, let winner = held.winner {
                winner == Self.you ? "You take the trick · tap to continue"
                    : "\(players[winner].name) takes the trick · tap to continue"
            } else if mustLeadTwoOfClubs {
                "Tap the 2♣ to start"
            } else if isMyTurn {
                "Your turn"
            } else if let turn = state.turn, turn != Self.you, !isBusy || heldTrick == nil {
                "\(players[turn].name) is thinking…"
            } else { "" }
        case .handOver: "Hand over"
        case .gameOver: "Game over"
        }
    }

    // MARK: - Lifecycle

    /// Resume a saved game.
    convenience init(saved: SavedGame, cpuDelay: Double, trickPause: Double, autoPlayForcedMoves: Bool) {
        self.init(rules: saved.state.rules, tiers: saved.tiers, ranked: saved.ranked ?? false, seed: saved.seed,
                  cpuDelay: cpuDelay, trickPause: trickPause, autoPlayForcedMoves: autoPlayForcedMoves)
        state = saved.state
        rng = saved.rng
        lastHandResult = state.handHistory.last
    }

    /// Saves after every change; a finished game is removed so Home offers a fresh one.
    private func persist() {
        guard autopilot == nil else { return } // debug runs don't overwrite your real game
        if state.phase == .gameOver {
            GameStore.clear()
        } else {
            GameStore.save(SavedGame(seed: seed, tiers: tiers, state: state, rng: rng, ranked: ranked))
        }
    }

    func start() {
        persist()
        if state.phase == .handOver || state.phase == .gameOver {
            showHandSummary = true
            return
        }
        submitBotPasses()
        if let autopilot, isPassing {
            selectedPass = Set(autopilot.choosePass(state: state, seat: Self.you, rng: &rng))
            confirmPass()
            return
        }
        Task { await runCPUs() }
    }

    /// Skip the rest of the pause on a finished trick.
    func skipTrickPause() {
        holdTask?.cancel()
    }

    func togglePass(_ card: Card) {
        guard isPassing else { return }
        if selectedPass.contains(card) {
            selectedPass.remove(card)
        } else if selectedPass.count < GameState.passCount {
            selectedPass.insert(card)
        } else {
            return
        }
        Haptics.select()
    }

    func confirmPass() {
        guard isPassing, selectedPass.count == GameState.passCount else { return }
        let cards = Array(selectedPass)
        let direction = state.passDirection
        let target = direction.target(from: Self.you)
        // The seat whose pass lands with you.
        let giver = (0..<4).first { direction.target(from: $0) == Self.you }!
        let keep = state.hands[Self.you].filter { !cards.contains($0) }

        isBusy = true
        Task {
            // 1. Your three cards lift out of the hand and fly to the receiver.
            outgoingTarget = target
            outgoingLaunched = false
            outgoingCards = cards.sorted()
            withAnimation(.smooth(duration: 0.3)) {
                handOverride = keep
                selectedPass = []
            }
            try? await Task.sleep(for: .seconds(0.15)) // a beat with the cards lifted
            Haptics.thud()
            withAnimation(.smooth(duration: 0.55)) { outgoingLaunched = true }
            try? await Task.sleep(for: .seconds(0.6))
            outgoingCards = []
            outgoingLaunched = false

            // 2. The exchange happens; the new cards fly in from the giver.
            handEntryOffset = Self.flightOffset(toward: giver)
            passBanner = "\(players[giver].name) passed you 3 cards"
            _ = try? state.apply(.pass(seat: Self.you, cards: cards))
            persist()
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(.smooth(duration: 0.5)) {
                handOverride = nil
                recentlyReceived = Set(state.received[Self.you])
            }
            Haptics.tap()

            // 3. A moment to look at them before play starts.
            try? await Task.sleep(for: .seconds(1.3))
            handEntryOffset = CGSize(width: 0, height: 160)
            withAnimation(.easeOut(duration: 0.2)) {
                passBanner = nil
                isBusy = false
            }
            await runCPUs()
        }
    }

    func play(_ card: Card) {
        guard isMyTurn, legalCards.contains(card) else {
            if isMyTurn { Haptics.warning(); flashToast(illegalReason(card)) }
            return
        }
        Task {
            await perform(.play(seat: Self.you, card: card))
            await runCPUs()
        }
    }

    func nextHand() {
        guard state.phase == .handOver else { return }
        showHandSummary = false
        withAnimation(Theme.bouncy) {
            try? state.startNextHand()
            recentlyReceived = []
        }
        submitBotPasses()
        persist()
        Task { await runCPUs() }
    }

    // MARK: - Engine driving

    private func submitBotPasses() {
        guard state.phase == .passing else { return }
        for (seat, bot) in bots where state.passes[seat] == nil {
            let cards = bot.choosePass(state: state, seat: seat, rng: &rng)
            _ = try? state.apply(.pass(seat: seat, cards: cards))
        }
    }

    /// Lets the CPUs take turns until it's the human's move or the hand ends.
    private func runCPUs() async {
        guard !isBusy else { return }
        while state.phase == .playing, let turn = state.turn {
            if turn == Self.you, let autopilot, !autopilotPassOnly {
                try? await Task.sleep(for: .seconds(cpuDelay))
                await perform(.play(seat: turn, card: autopilot.choosePlay(state: state, seat: turn, rng: &rng)))
                continue
            }
            if turn == Self.you {
                let legal = state.legalPlays(for: Self.you)
                // Never auto-play the opening 2♣: the player starts the game themselves.
                guard autoPlayForcedMoves, legal.count == 1, !mustLeadTwoOfClubs else { return }
                try? await Task.sleep(for: .seconds(0.35))
                await perform(.play(seat: Self.you, card: legal[0]))
                continue
            }
            guard let bot = bots[turn] else { return }
            isBusy = true
            // Think in the background while the "thinking" pause runs, so search bots never stall animations.
            let snapshot = state
            let botRNG = rng
            let thinking = Task.detached(priority: .userInitiated) {
                var r = botRNG
                let card = bot.choosePlay(state: snapshot, seat: turn, rng: &r)
                return (card, r)
            }
            try? await Task.sleep(for: .seconds(cpuDelay))
            let (card, nextRNG) = await thinking.value
            rng = nextRNG
            isBusy = false
            await perform(.play(seat: turn, card: card))
        }
        if state.phase == .handOver || state.phase == .gameOver {
            showHandSummary = true
            if autopilot != nil, !autopilotPassOnly, state.phase == .handOver {
                try? await Task.sleep(for: .seconds(0.8))
                nextHand()
                if let autopilot, isPassing {
                    selectedPass = Set(autopilot.choosePass(state: state, seat: Self.you, rng: &rng))
                    confirmPass()
                }
            }
        }
    }

    private func perform(_ action: Action) async {
        isBusy = true
        defer {
            isBusy = false
            persist()
        }

        var events: [GameEvent] = []
        withAnimation(Theme.snappy) {
            events = (try? state.apply(action)) ?? []
            if case .play(Self.you, _) = action { recentlyReceived = [] }
            // Keep a just-finished trick on screen in the same update that completes it.
            for case let .trickWon(_, trick, _) in events { heldTrick = trick }
        }

        for event in events {
            switch event {
            case .cardPlayed(_, .queenOfSpades):
                flashToast("The Queen of Spades!")
                Haptics.warning()
            case .cardPlayed(let seat, _):
                if seat == Self.you { Haptics.tap() }
            case .heartsBroken:
                flashToast("Hearts broken! 💔")
            case let .trickWon(seat, _, points):
                let pause = trickPause
                let hold = Task { _ = try? await Task.sleep(for: .seconds(pause)) }
                holdTask = hold
                await hold.value
                holdTask = nil
                sweepTarget = seat
                // Let the new transition target render before removing the cards.
                try? await Task.sleep(for: .milliseconds(30))
                withAnimation(.smooth(duration: 0.3)) { heldTrick = nil }
                try? await Task.sleep(for: .seconds(0.22))
                sweepTarget = nil
                if seat == Self.you && points >= 13 { Haptics.warning() }
                else if seat == Self.you && points > 0 { Haptics.thud() }
            case .handScored(let result):
                lastHandResult = result
                if result.moonShooter == Self.you { Haptics.success() }
            case .gameOver(let winners):
                if winners.contains(Self.you) { Haptics.success() }
                if ranked, autopilot == nil || autopilotRecordsProgress { progressUpdate = onGameFinished?(state) }
            default:
                break
            }
        }
    }

    private func flashToast(_ text: String) {
        withAnimation(Theme.snappy) { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if toast == text { withAnimation(Theme.snappy) { toast = nil } }
        }
    }

    private func illegalReason(_ card: Card) -> String {
        guard let trick = state.currentTrick else { return "Not now" }
        if let lead = trick.leadSuit, myHand.contains(where: { $0.suit == lead }), card.suit != lead {
            return "You must follow \(lead.symbol)"
        }
        if state.isFirstTrick {
            return trick.plays.isEmpty ? "Lead with the 2♣" : "No points on the first trick"
        }
        if trick.plays.isEmpty && card.suit == .hearts { return "Hearts aren't broken yet" }
        return "You can't play that"
    }
}
