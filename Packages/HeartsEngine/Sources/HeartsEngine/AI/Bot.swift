/// A CPU player. Bots get the full GameState but must only use information
/// their seat could know (own hand, played cards, cards they passed).
public protocol Bot: Sendable {
    func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card]
    func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card
}

extension Bot {
    /// The action this bot takes when it's waiting on `seat`, or nil if nothing is needed.
    public func action(state: GameState, seat: Int, rng: inout SeededRNG) -> Action? {
        switch state.phase {
        case .passing where state.passes[seat] == nil:
            .pass(seat: seat, cards: choosePass(state: state, seat: seat, rng: &rng))
        case .playing where state.turn == seat:
            .play(seat: seat, card: choosePlay(state: state, seat: seat, rng: &rng))
        default:
            nil
        }
    }
}

/// Random legal cards and random passes. A test and autopilot helper (the Rookie tier is `BeginnerBot`).
public struct RookieBot: Bot {
    public init() {}

    public func choosePass(state: GameState, seat: Int, rng: inout SeededRNG) -> [Card] {
        Array(state.hands[seat].shuffled(using: &rng).prefix(GameState.passCount))
    }

    public func choosePlay(state: GameState, seat: Int, rng: inout SeededRNG) -> Card {
        state.legalPlays(for: seat).randomElement(using: &rng)!
    }
}

/// Runs a whole game with bots in every seat. Used by tests and benchmarks.
public enum Simulator {
    public static func playGame(
        bots: [any Bot],
        rules: RuleSet = .standard,
        seed: UInt64
    ) -> GameState {
        precondition(bots.count == 4)
        var state = GameState(rules: rules, seed: seed)
        var rng = SeededRNG(seed: seed ^ 0xA5A5_A5A5)
        while state.phase != .gameOver {
            if state.phase == .handOver {
                try! state.startNextHand()
                continue
            }
            for seat in 0..<4 {
                if let action = bots[seat].action(state: state, seat: seat, rng: &rng) {
                    try! state.apply(action)
                }
            }
        }
        return state
    }
}
