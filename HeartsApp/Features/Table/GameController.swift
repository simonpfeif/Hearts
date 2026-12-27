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

    /// The face to draw: yours is the avatar you picked (it changes live), the CPUs keep theirs.
    @MainActor var face: String { id == GameController.you ? Appearance.shared.avatarEmoji : avatar }
}

/// Drives one game: owns the engine state, runs the CPU turns with friendly pacing,
/// and exposes exactly what the table needs to draw.
@MainActor @Observable
final class GameController {
    static let you = 0

    private(set) var state: GameState
    let players: [PlayerInfo]
    let bots: [Int: any Bot]
    private let seed: UInt64
    private let tiers: [BotTier]
    /// Overrides the beginners' mistake rate (Bronze divisions); nil: the tier's default.
    let beginnerMistakeRate: Double?
    /// Ranked games count toward your league; practice games don't.
    let ranked: Bool
    /// Called once when a ranked game ends: records it and returns what changed, for the results page.
    var onGameFinished: ((GameState) -> FinishedGame?)?
    /// Called once when any game ends, ranked or practice (a debug autopilot game only when it records).
    var onGameOver: (() -> Void)?
    /// What the finished game did to your league and level (ranked games only).
    private(set) var finishedGame: FinishedGame?
    var progressUpdate: ProgressUpdate? { finishedGame?.update }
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

    /// A big moment shown full-screen: the Q♠ landing, hearts breaking, a moon shot, or the game ending.
    struct Moment: Identifiable, Equatable {
        enum Kind: Equatable {
            case queen(playedBy: Int, breaksHearts: Bool)
            case heartsBroken(by: Int)
            /// Someone took every point: the hand's grand finale, before the scorecard.
            case moon(shooter: Int)
            /// You took 25 of the 26 points: missed the moon by one heart.
            case polishMoon
            case gameOver(winners: [Int])
        }
        let id = UUID()
        let kind: Kind
    }
    /// The moment on screen right now.
    private(set) var moment: Moment?
    /// The most recent moment (kept after it fades; for tests).
    private(set) var lastMoment: Moment.Kind?
    /// Bumps to shake the table.
    private(set) var shakes = 0
    /// How long the game holds for a moment, in seconds (scaled by `timeScale`).
    /// A big moment's pacing. The card lands first, then the moment plays, fades and leaves a calm beat
    /// before anything else happens (the next card, or the finished trick's own pause), so nothing is
    /// rushed and the trick can be read once the overlay is gone.
    static let momentLead = 0.45
    static let momentDuration = 1.5
    static let momentFade = 0.3
    static let momentSettle = 0.35
    /// Extra time the hand's last trick stays on the table, and the beat before the scorecard.
    static let lastTrickExtra = 0.9
    static let beforeSummary = 0.5
    /// The end of a game: a still beat after the last hand, then "Game over!" for longer than a
    /// hand's moments, before the results page.
    static let beforeGameOver = 0.6
    static let gameOverDuration = 2.4
    /// A moon shot is the biggest moment of all, so it stays up the longest.
    static let moonDuration = 3.2
    // The pass: slower and softer than a card play, so you can follow every pile.
    static let passGather = 0.75
    static let passHold = 0.45
    static let passDeal = 0.8
    /// Each card of a pile leaves a beat after the one before.
    static let passStagger = 0.05

    // Pass animation
    /// While set, the hand shows these cards instead of the engine's hand (mid-pass).
    private(set) var handOverride: [Card]?
    /// The pass on screen: everyone's three cards gather face down in the middle, then go to their
    /// receivers; yours fly into your hand and turn face up (drawn by PassFlightView).
    private(set) var passFlight: PassFlight?
    /// Cards you've been passed that are still flying in: their places in the hand are kept, but empty.
    private(set) var cardsInFlight: Set<Card> = []
    /// Cards just passed to you, landed raised over their places; they settle into the hand.
    private(set) var cardsArriving: Set<Card> = []
    #if DEBUG
    /// Each stage the pass went through (for tests).
    private(set) var passFlightLog: [PassFlight.Stage] = []
    #endif
    /// Where new cards in your hand fly in from.
    private(set) var handEntryOffset = CGSize(width: 0, height: 160)
    /// Shown in the status line right after the exchange.
    private(set) var passBanner: String?

    // Coach
    /// Hints and the post-hand review. Persisted as the "coach.enabled" preference.
    var coachEnabled: Bool {
        didSet { defaults.set(coachEnabled, forKey: "coach.enabled") }
    }
    private(set) var hint: Hint?
    private(set) var isFetchingHint = false
    /// "In retrospect" notes for the hand that just ended.
    private(set) var handReview: HandReview = .empty
    /// The state before the first card of the current hand.
    private var handStart: GameState?

    // Hint nudge: a new player who sits on their first pass (or first play) of a game without doing
    // anything sees the hint button pulse, the way the 2♣ does, so they don't get stuck.
    /// Seconds of doing nothing before the nudge.
    var hintNudgeDelay = AppEnvironment.hintNudgeDelay
    /// You've done something on your first pass of this game (picked a card, asked for a hint).
    private var startedFirstPass = false
    /// You've played a card, or asked for a hint, on your turn in this game.
    private var startedFirstPlay = false
    /// The wait ran out on this decision (cleared when the next one begins).
    private var nudgeDue = false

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

    /// Where the game is saved after every move (nil: not saved).
    private let store: GameStore?
    private let defaults: UserDefaults
    /// Multiplies every animation pause; tests use 0 to run instantly.
    let timeScale: Double
    /// The game-driving task in flight (CPU turns, pass exchange…), so tests can wait for it.
    private(set) var work: Task<Void, Never>?
    /// The coach's search in flight.
    private(set) var hintTask: Task<Void, Never>?

    init(rules: RuleSet, tiers: [BotTier], ranked: Bool = false, seed: UInt64 = .random(in: 0...UInt64.max),
         beginnerMistakeRate: Double? = nil, cpuDelay: Double = 0.4, trickPause: Double = 1.1, autoPlayForcedMoves: Bool = false,
         store: GameStore? = .live, defaults: UserDefaults = AppEnvironment.defaults,
         timeScale: Double = AppEnvironment.timeScale) {
        precondition(tiers.count == 3)
        self.store = store
        self.defaults = defaults
        self.timeScale = timeScale
        greyOutUnplayable = defaults.object(forKey: "play.greyOut") as? Bool ?? true
        buzzEveryCard = defaults.bool(forKey: Haptics.everyCardKey)
        self.seed = seed
        self.tiers = tiers
        self.beginnerMistakeRate = beginnerMistakeRate
        self.ranked = ranked
        state = GameState(rules: rules, seed: seed)
        var rng = SeededRNG(seed: seed ^ 0x5EED)
        self.cpuDelay = cpuDelay
        self.trickPause = trickPause
        self.autoPlayForcedMoves = autoPlayForcedMoves
        coachEnabled = defaults.object(forKey: "coach.enabled") as? Bool ?? true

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
            return (seat, tier.makeBot(blunderRate: tier == .rookie ? beginnerMistakeRate : nil))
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
    // Read every input before combining them: `&&` short-circuits, and a SwiftUI view only
    // re-renders for properties it actually read, so a skipped read leaves the hand stale.
    var isMyTurn: Bool {
        // Read every input first: a short-circuit would leave the view not tracking the rest.
        let turn = state.turn, busy = isBusy, waiting = awaitingHoldStart
        return turn == Self.you && !busy && !waiting
    }

    /// A no-pass hand waits for you to start it, the way a passing hand waits for your pass,
    /// so play doesn't begin the instant the cards land.
    private(set) var awaitingHoldStart = false

    /// A "Seems wrong?" report for the hint on screen: this exact position, the hint and the player's note.
    func hintReport(note: String, now: Date = .now) -> HintReport? {
        guard let hint else { return nil }
        return HintReport(appVersion: AppEnvironment.appVersion, created: now.ISO8601Format(),
                          note: note.trimmingCharacters(in: .whitespacesAndNewlines), seat: Self.you,
                          names: players.map(\.name), state: state, hint: hint)
    }

    /// TESTING ONLY: a report about the end-of-hand review (the hand from its start, every trick,
    /// and the review as it read). Nil before a hand has finished.
    func reviewReport(note: String, now: Date = .now) -> HintReport? {
        guard let start = handStart, state.completedTricks.count == 13,
              state.phase == .handOver || state.phase == .gameOver else { return nil }
        return HintReport(appVersion: AppEnvironment.appVersion, created: now.ISO8601Format(),
                          note: note.trimmingCharacters(in: .whitespacesAndNewlines), seat: Self.you,
                          names: players.map(\.name), handStart: start, tricks: state.completedTricks,
                          review: handReview.lines)
    }

    /// Start a no-pass hand.
    func startRound() {
        guard awaitingHoldStart else { return }
        withAnimation(Theme.snappy) { awaitingHoldStart = false }
        launch { await self.runCPUs() }
    }

    /// True for a no-pass hand that hasn't started (not when an autopilot is playing for you).
    private var isUnstartedHoldHand: Bool {
        state.phase == .playing && state.passDirection == .hold && state.completedTricks.isEmpty
            && state.currentTrick?.plays.isEmpty == true && (autopilot == nil || autopilotPassOnly)
    }
    /// Who gets your three cards (nil on a no-pass hand, or once you've passed). Named on the pass button
    /// and marked on their seat: clearer than "left", "right" or an arrow.
    var passRecipient: Int? {
        let passing = isPassing, direction = state.passDirection
        guard passing, direction != .hold else { return nil }
        return direction.target(from: Self.you)
    }

    /// "Pass to Maya · 1/3", then "Pass to Maya" once three cards are picked.
    var passButtonTitle: String {
        let name = passRecipient.map { players[$0].name } ?? ""
        let picked = selectedPass.count
        return picked == GameState.passCount ? "Pass to \(name)" : "Pass to \(name) · \(picked)/\(GameState.passCount)"
    }

    var isPassing: Bool {
        let phase = state.phase, passed = state.passes[Self.you] != nil, busy = isBusy
        return phase == .passing && !passed && !busy
    }
    var legalCards: Set<Card> { isMyTurn ? Set(state.legalPlays(for: Self.you)) : [] }

    /// Settings switch "Grey out unplayable cards" (on by default).
    var greyOutUnplayable: Bool

    /// Cards to grey out in your hand. On your turn: anything illegal. Off-turn on the first trick:
    /// everything but the 2♣ if you hold it, otherwise hearts and the Q♠ ("no blood on the first trick").
    var dimmedCards: Set<Card> {
        let waiting = awaitingHoldStart
        guard greyOutUnplayable, state.phase == .playing, !waiting else { return [] }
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

    /// Whose turn it is, for VoiceOver (the screen shows it with the glowing seat instead).
    var turnAnnouncement: String {
        guard state.phase == .playing, heldTrick == nil, let turn = state.turn else { return statusText }
        return turn == Self.you ? "Your turn" : "\(players[turn].name) is playing"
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
            isPassing ? "Pick 3 cards to pass to \(passRecipient.map { players[$0].name } ?? "")" : "Passing…"
        case .playing:
            if awaitingHoldStart {
                "No passing this round"
            } else if let passBanner {
                passBanner
            } else if let held = heldTrick, let winner = held.winner {
                winner == Self.you ? "You take the trick · tap to continue"
                    : "\(players[winner].name) takes the trick · tap to continue"
            } else if mustLeadTwoOfClubs {
                "Tap the 2♣ to start"
            } else {
                // Whose turn it is shows on the table (the glowing seat, playable cards);
                // a flashing "Kai is thinking…" line was too quick to read.
                ""
            }
        case .handOver: "Hand over"
        case .gameOver: "Game over"
        }
    }

    // MARK: - Lifecycle

    /// Resume a saved game.
    convenience init(saved: SavedGame, cpuDelay: Double, trickPause: Double, autoPlayForcedMoves: Bool,
                     store: GameStore? = .live, defaults: UserDefaults = AppEnvironment.defaults,
                     timeScale: Double = AppEnvironment.timeScale) {
        self.init(rules: saved.state.rules, tiers: saved.tiers, ranked: saved.ranked ?? false, seed: saved.seed,
                  beginnerMistakeRate: saved.beginnerMistakeRate, cpuDelay: cpuDelay, trickPause: trickPause, autoPlayForcedMoves: autoPlayForcedMoves,
                  store: store, defaults: defaults, timeScale: timeScale)
        state = saved.state
        rng = saved.rng
        handStart = saved.handStart
        lastHandResult = state.handHistory.last
        // Only a game saved before your first pass or play still nudges.
        let firstHand = state.handHistory.isEmpty
        startedFirstPass = !firstHand || state.phase != .passing || state.passes[Self.you] != nil
        startedFirstPlay = !firstHand || state.completedTricks.contains { $0.plays.contains { $0.seat == Self.you } }
            || state.currentTrick?.plays.contains { $0.seat == Self.you } == true
    }

    /// Waiting on your first pass or first play of the game, with nothing done yet: the hint nudge
    /// may start. Not when the 2♣ already pulses to show what to do, or a hint is on screen.
    var awaitingFirstMove: Bool {
        // Read every input first (see `isMyTurn`).
        let coach = coachEnabled, passing = isPassing, myTurn = isMyTurn, twoOfClubs = mustLeadTwoOfClubs
        let showing = hint != nil, fetching = isFetchingHint, pass = startedFirstPass, play = startedFirstPlay
        let firstDecision = (passing && !pass) || (myTurn && !play && !twoOfClubs)
        return coach && firstDecision && !showing && !fetching && autopilot == nil
    }

    /// The hint button pulses.
    var nudgesHint: Bool {
        let due = nudgeDue, waiting = awaitingFirstMove
        return due && waiting
    }

    /// Waits `hintNudgeDelay` seconds, then starts the nudge if you're still waiting on your first
    /// move. The table runs this whenever `awaitingFirstMove` turns on; a change cancels it.
    func waitToNudgeHint() async {
        nudgeDue = false
        guard awaitingFirstMove else { return }
        try? await Task.sleep(for: .seconds(hintNudgeDelay))
        guard !Task.isCancelled, awaitingFirstMove else { return }
        withAnimation(Theme.snappy) { nudgeDue = true }
    }

    /// Saves after every change; a finished game is removed so Home offers a fresh one.
    private func persist() {
        guard let store, autopilot == nil else { return } // debug runs don't overwrite your real game
        if state.phase == .gameOver {
            store.clear()
        } else {
            store.save(snapshot)
        }
    }

    /// Everything needed to resume this game.
    var snapshot: SavedGame {
        SavedGame(seed: seed, tiers: tiers, state: state, rng: rng, ranked: ranked, handStart: handStart,
                  beginnerMistakeRate: beginnerMistakeRate)
    }

    /// Sleeps for an animation pause, scaled by `timeScale`.
    #if DEBUG
    /// Every buzz this game asked for, for tests.
    private(set) var buzzes: [Haptics.Moment] = []
    #endif

    private func buzz(_ moment: Haptics.Moment) {
        #if DEBUG
        buzzes.append(moment)
        #endif
        Haptics.buzz(moment)
    }

    #if DEBUG
    /// Every pause the game asked for, unscaled and in order, so tests can check pacing.
    private(set) var pauseLog: [Double] = []
    #endif

    private func pause(_ seconds: Double) async {
        #if DEBUG
        pauseLog.append(seconds)
        #endif
        let scaled = seconds * timeScale
        guard scaled > 0 else { await Task.yield(); return }
        try? await Task.sleep(for: .seconds(scaled))
    }

    /// Runs game-driving work, remembered in `work` so it can be awaited.
    private func launch(_ body: @escaping @MainActor () async -> Void) {
        work = Task { await body() }
    }

    /// Waits until the game stops moving on its own: the CPUs have played and it's your move or the hand is over.
    func settle() async {
        while let current = work {
            await current.value
            if work == current { work = nil }
        }
        await hintTask?.value
    }

    #if DEBUG
    /// Test hook: put the game in an exact position.
    func setStateForTesting(_ newState: GameState) {
        state = newState
    }
    #endif

    func start() {
        submitBotPasses()
        persist()
        if state.phase == .handOver || state.phase == .gameOver {
            showHandSummary = true
            return
        }
        if let autopilot, isPassing {
            selectedPass = Set(autopilot.choosePass(state: state, seat: Self.you, rng: &rng))
            confirmPass()
            return
        }
        // Also when resuming a saved no-pass hand nobody has played in yet.
        awaitingHoldStart = isUnstartedHoldHand
        if awaitingHoldStart { return }
        launch { await self.runCPUs() }
    }

    /// Skip the rest of the pause on a finished trick.
    func skipTrickPause() {
        holdTask?.cancel()
    }

    func togglePass(_ card: Card) {
        guard isPassing else { return }
        startedFirstPass = true
        if selectedPass.contains(card) {
            selectedPass.remove(card)
        } else if selectedPass.count < GameState.passCount {
            selectedPass.insert(card)
        } else {
            return
        }
        if buzzEveryCard { buzz(.card) }
    }

    /// Settings "Buzz on every card": a light tap when you play or pick a card (off by default).
    var buzzEveryCard: Bool

    /// Re-reads the settings that can change mid-game (after Settings is closed at the table).
    /// Rules and opponents stay as they were: those apply from the next game.
    func applySettings() {
        let coach = defaults.object(forKey: "coach.enabled") as? Bool ?? true
        if coach != coachEnabled {
            coachEnabled = coach
            if !coach { hint = nil }
        }
        greyOutUnplayable = defaults.object(forKey: "play.greyOut") as? Bool ?? true
        buzzEveryCard = defaults.bool(forKey: Haptics.everyCardKey)
        autoPlayForcedMoves = defaults.bool(forKey: "play.autoForced.v2")
        let speed = defaults.object(forKey: "cpu.speed") as? Double ?? 1
        cpuDelay = 0.4 / speed
        trickPause = 1.1 / speed
        Haptics.enabled = defaults.object(forKey: Haptics.enabledKey) as? Bool ?? true
    }

    func confirmPass() {
        guard isPassing, selectedPass.count == GameState.passCount else { return }
        let cards = Array(selectedPass)
        hint = nil
        let direction = state.passDirection
        let target = direction.target(from: Self.you)
        // The seat whose pass lands with you.
        let giver = (0..<4).first { direction.target(from: $0) == Self.you }!
        let keep = state.hands[Self.you].filter { !cards.contains($0) }

        isBusy = true
        launch { await self.exchangePass(cards: cards, target: target, giver: giver, keep: keep) }
    }

    private func setPassStage(_ stage: PassFlight.Stage) {
        passFlight?.stage = stage
        #if DEBUG
        passFlightLog.append(stage)
        #endif
    }

    private func exchangePass(cards: [Card], target: Int, giver: Int, keep: [Card]) async {
        do {
            // 1. Your three cards stay raised where they were, as the rest of the hand closes up.
            passFlight = PassFlight(direction: state.passDirection, yours: cards.sorted())
            #if DEBUG
            passFlightLog = [.lifted]
            #endif
            withAnimation(.smooth(duration: 0.4)) {
                handOverride = keep
                selectedPass = []
            }
            await pause(0.25)

            // 2. Everyone's three cards gather face down in the middle of the table (PassFlightView
            //    animates each card, a beat apart).
            setPassStage(.gathered)
            await pause(Self.passGather + Self.passStagger * 11 + Self.passHold)

            // 3. The exchange: each pile goes to its receiver. Yours flies into your hand, turning face
            //    up, while the hand opens gaps where the new cards land.
            passBanner = "\(players[giver].name) passed you 3 cards"
            _ = try? state.apply(.pass(seat: Self.you, cards: cards))
            persist()
            let incoming = state.received[Self.you]
            passFlight?.incoming = incoming
            cardsInFlight = Set(incoming)
            handEntryOffset = .zero
            setPassStage(.dealt)
            withAnimation(.smooth(duration: Self.passDeal)) { handOverride = nil }
            await pause(Self.passDeal + Self.passStagger * 11 + 0.05)
            // Landed raised over their places: the hand takes them over right there (so they tuck under
            // their neighbours in the fan), then they settle down into place.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                passFlight = nil
                cardsInFlight = []
                cardsArriving = Set(incoming)
            }
            withAnimation(Theme.snappy) {
                cardsArriving = []
                recentlyReceived = Set(incoming)
            }

            // 4. A moment to look at them before play starts.
            await pause(1.3)
            handEntryOffset = CGSize(width: 0, height: 160)
            withAnimation(.easeOut(duration: 0.2)) {
                passBanner = nil
                isBusy = false
            }
            await runCPUs()
        }
    }

    // MARK: - Coach

    var canAskForHint: Bool { coachEnabled && (isMyTurn || isPassing) && !isFetchingHint }

    func toggleCoach() {
        withAnimation(Theme.snappy) {
            coachEnabled.toggle()
            if !coachEnabled { hint = nil }
        }
    }

    /// Ask the coach what to play (or pass). Runs the search off the main thread.
    func requestHint() {
        guard canAskForHint else { return }
        if isPassing { startedFirstPass = true } else { startedFirstPlay = true }
        if hint != nil { withAnimation(Theme.snappy) { hint = nil }; return } // tap again to dismiss
        #if DEBUG
        // UI tests: a fixed moon hint, since a real one needs a rare deal (`-demoMoonHint`).
        if AppEnvironment.arguments.contains("-demoMoonHint") {
            withAnimation(Theme.bouncy) {
                hint = Hint(cards: [], reason: "Your hand is strong enough to shoot the moon. Lead the 9♠ now, while everyone still has spades and can't throw points on it.",
                            details: ["If anyone else takes a point card, you can't shoot the moon anymore. Then switch back to avoiding points."])
            }
            return
        }
        #endif
        isFetchingHint = true
        let snapshot = state
        let names = players.map(\.name)
        let passing = isPassing
        let hintRNG = rng
        let me = Self.you
        hintTask = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Hint? in
                var r = hintRNG
                return passing
                    ? Coach.passHint(state: snapshot, seat: me, rng: &r)
                    : Coach.playHint(state: snapshot, seat: me, names: names, rng: &r)
            }.value
            // Ignore a stale answer if the game moved on meanwhile.
            let fresh = snapshot == state && coachEnabled
            // One update for both changes: withAnimation flushes pending updates first, and a separate
            // `isFetchingHint = false` just before it left some views drawing the hint as missing.
            withAnimation(Theme.bouncy) {
                isFetchingHint = false
                if fresh { hint = result }
            }
        }
    }

    private func reviewFinishedHand() {
        guard coachEnabled, let start = handStart else { handReview = .empty; return }
        handReview = Coach.reviewHand(handStart: start, tricks: state.completedTricks,
                                  seat: Self.you, names: players.map(\.name))
    }

    func play(_ card: Card) {
        guard isMyTurn, legalCards.contains(card) else {
            if isMyTurn { flashToast(illegalReason(card)) }
            return
        }
        startedFirstPlay = true
        launch {
            await self.perform(.play(seat: Self.you, card: card))
            await self.runCPUs()
        }
    }

    func nextHand() {
        guard state.phase == .handOver else { return }
        withAnimation(Theme.bouncy) {
            showHandSummary = false
            try? state.startNextHand()
            recentlyReceived = []
            awaitingHoldStart = isUnstartedHoldHand
        }
        submitBotPasses()
        persist()
        if awaitingHoldStart { return }
        launch { await self.runCPUs() }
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
        guard !isBusy, !awaitingHoldStart else { return }
        while state.phase == .playing, let turn = state.turn {
            if turn == Self.you, let autopilot, !autopilotPassOnly {
                await pause(cpuDelay)
                await perform(.play(seat: turn, card: autopilot.choosePlay(state: state, seat: turn, rng: &rng)))
                continue
            }
            if turn == Self.you {
                let legal = state.legalPlays(for: Self.you)
                // Never auto-play the opening 2♣: the player starts the game themselves.
                guard autoPlayForcedMoves, legal.count == 1, !mustLeadTwoOfClubs else { return }
                await pause(0.35)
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
            await pause(cpuDelay)
            let (card, nextRNG) = await thinking.value
            rng = nextRNG
            isBusy = false
            await perform(.play(seat: turn, card: card))
        }
        if state.phase == .handOver || state.phase == .gameOver {
            showHandSummary = true
            if autopilot != nil, !autopilotPassOnly, autopilotRecordsProgress, state.phase == .handOver {
                await pause(0.8)
                nextHand()
                if let autopilot, isPassing {
                    selectedPass = Set(autopilot.choosePass(state: state, seat: Self.you, rng: &rng))
                    confirmPass()
                }
            }
        }
    }

    private func perform(_ action: Action) async {
        defer {
            isBusy = false
            persist()
        }

        if state.phase == .playing, state.isFirstTrick, state.currentTrick?.plays.isEmpty == true {
            handStart = state
        }
        var events: [GameEvent] = []
        // Every change in one update: withAnimation flushes earlier pending changes first, which can
        // leave views that redraw in that flush missing the changes made inside it.
        withAnimation(Theme.snappy) {
            isBusy = true
            hint = nil
            events = (try? state.apply(action)) ?? []
            if case .play(Self.you, _) = action { recentlyReceived = [] }
            // Keep a just-finished trick on screen in the same update that completes it.
            for case let .trickWon(_, trick, _) in events { heldTrick = trick }
        }

        let breaksHearts = events.contains(.heartsBroken)
        for event in events {
            switch event {
            case .cardPlayed(let seat, .queenOfSpades):
                await show(.queen(playedBy: seat, breaksHearts: breaksHearts))
            case .cardPlayed(let seat, let card):
                if seat == Self.you && buzzEveryCard { buzz(.card) }
                // The first heart of the hand gets its moment, even when the Q♠ already broke hearts
                // (under that rule the queen often comes first, and the first heart would pass unseen).
                if card.suit == .hearts, state.playedCards.filter({ $0.suit == .hearts }).count == 1 {
                    await show(.heartsBroken(by: seat))
                }
            case let .trickWon(seat, _, _):
                // The hand's last trick stays up longer, then a beat, so the scorecard doesn't
                // arrive the instant the last card lands. (Tapping the table still skips it.)
                let lastTrick = state.phase != .playing
                let hold = Task { await pause(trickPause + (lastTrick ? Self.lastTrickExtra : 0)) }
                holdTask = hold
                await hold.value
                holdTask = nil
                sweepTarget = seat
                // Let the new transition target render before removing the cards.
                await pause(0.03)
                withAnimation(.smooth(duration: 0.3)) { heldTrick = nil }
                await pause(0.22)
                sweepTarget = nil
                if lastTrick { await pause(Self.beforeSummary) }
            case .handScored(let result):
                lastHandResult = result
                reviewFinishedHand()
                // The last trick has been swept away: the moon (or the near miss) plays before the scorecard.
                if let shooter = result.moonShooter {
                    await show(.moon(shooter: shooter))
                } else if Self.points(takenBy: Self.you, in: state.completedTricks) == 25 {
                    await show(.polishMoon)
                }
            case .gameOver:
                if autopilot == nil || autopilotRecordsProgress {
                    if ranked { finishedGame = onGameFinished?(state) }
                    onGameOver?()
                }
                // Everything holds a moment, then the game's end gets its own moment.
                await pause(Self.beforeGameOver)
                await show(.gameOver(winners: state.winners))
            default:
                break
            }
        }
    }

    /// Hearts (1 each) and the Q♠ (13) in the tricks `seat` won: how close they came to the moon.
    static func points(takenBy seat: Int, in tricks: [Trick]) -> Int {
        tricks.filter { $0.isComplete && $0.winner == seat }.flatMap(\.cards).reduce(0) { total, card in
            total + (card.suit == .hearts ? 1 : card == .queenOfSpades ? 13 : 0)
        }
    }

    /// Shows a big moment and holds the whole game while it plays (no CPU plays, no trick pickup),
    /// so it isn't lost under the next card and the trick is still there to read afterwards.
    private func show(_ kind: Moment.Kind) async {
        // The hand's end (the moon, the game) comes after the last trick is swept: no card to wait for.
        let afterTheHand = switch kind {
        case .gameOver, .moon, .polishMoon: true
        default: false
        }
        // Let the card land in the trick first, so you see what was played.
        if !afterTheHand { await pause(Self.momentLead) }
        let next = Moment(kind: kind)
        lastMoment = kind
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
            moment = next
            if case .queen = kind { shakes += 1 }
        }
        switch kind {
        case .queen: buzz(.queen)
        case .heartsBroken, .polishMoon: buzz(.heartsBroken)
        case .moon: buzz(.moon)
        case .gameOver: buzz(.gameOver)
        }
        let duration = switch kind {
        case .gameOver: Self.gameOverDuration
        case .moon: Self.moonDuration
        default: Self.momentDuration
        }
        await pause(duration)
        if moment?.id == next.id {
            withAnimation(.easeOut(duration: Self.momentFade)) { moment = nil }
        }
        await pause(Self.momentFade)
        await pause(Self.momentSettle)
    }

    private func flashToast(_ text: String) {
        withAnimation(Theme.snappy) { toast = text }
        Task {
            // Reading time, so not sped up by timeScale. Longer under UI tests, which can take a
            // moment to look on a busy machine.
            try? await Task.sleep(for: .seconds(AppEnvironment.isUITest ? 5 : 1.6))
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

/// The pass as it's drawn: all four players' cards gather face down in the middle, then each pile
/// goes to its receiver.
struct PassFlight: Equatable {
    enum Stage: Equatable {
        /// Your three cards still raised in your hand; the others' at their seats.
        case lifted
        /// Four face-down piles in the middle, each nudged toward the player who passed it.
        case gathered
        /// Each pile at its receiver; the one for you in your hand, face up.
        case dealt
    }

    var stage: Stage = .lifted
    let direction: PassDirection
    /// The cards you pass.
    let yours: [Card]
    /// The cards passed to you (known once the exchange is applied, before `dealt`).
    var incoming: [Card] = []
}

/// What a finished ranked game did to your progress: the update, and your progress before and after
/// (the results page fills the LP and XP bars from one to the other).
struct FinishedGame: Equatable {
    let update: ProgressUpdate
    let before: PlayerProgress
    let after: PlayerProgress
}
