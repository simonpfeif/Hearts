import Foundation
import Testing
@testable import Hearts
@testable import HeartsEngine

/// A private, empty preferences store for one test.
func freshDefaults() -> UserDefaults {
    let name = "hearts.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

/// A game store in a fresh temporary folder.
func freshStore() -> GameStore {
    GameStore(directory: URL.temporaryDirectory.appending(path: "hearts-tests-\(UUID().uuidString)"))
}

/// The first seed at or after `start` whose deal satisfies `condition`.
func seed(from start: UInt64 = 1, where condition: (GameState) -> Bool) -> UInt64 {
    var seed = start
    while !condition(GameState(seed: seed)) { seed += 1 }
    return seed
}

/// A seed where you are dealt the 2♣.
let youHoldTwoOfClubs = seed { $0.hands[0].contains(.twoOfClubs) }
/// A seed where you are not dealt the 2♣.
let youLackTwoOfClubs = seed { !$0.hands[0].contains(.twoOfClubs) }

@MainActor
func makeGame(seed: UInt64 = 7, tiers: [BotTier] = [.rookie, .rookie, .rookie], ranked: Bool = false,
              rules: RuleSet = .standard, autoPlay: Bool = false, trickPause: Double = 0,
              store: GameStore? = nil, defaults: UserDefaults = freshDefaults(),
              timeScale: Double = 0) -> GameController {
    GameController(rules: rules, tiers: tiers, ranked: ranked, seed: seed, cpuDelay: 0, trickPause: trickPause,
                   autoPlayForcedMoves: autoPlay, store: store, defaults: defaults, timeScale: timeScale)
}

/// A playing position with these exact hands (seat 0 is you). Play starts with whoever holds the 2♣.
func position(_ hands: [[Card]], rules: RuleSet = .standard) -> GameState {
    var state = GameState(rules: rules, seed: 1)
    state.debugSetHands(hands)
    return state
}

/// Deals you `mine` and spreads the rest of the deck over the CPUs, the 2♣ to `twoOfClubsSeat` if you lack it.
func deal(you mine: [Card], twoOfClubsSeat: Int = 1) -> [[Card]] {
    precondition(mine.count == 13)
    var rest = Card.fullDeck.filter { !mine.contains($0) && $0 != .twoOfClubs }
    var hands: [[Card]] = [mine, [], [], []]
    if !mine.contains(.twoOfClubs) { hands[twoOfClubsSeat].append(.twoOfClubs) }
    for seat in 1...3 {
        while hands[seat].count < 13 { hands[seat].append(rest.removeFirst()) }
    }
    return hands
}

func cards(_ text: String) -> [Card] {
    text.split(separator: " ").map { token in
        let suitChar = token.last!
        let suit: Suit = switch suitChar {
        case "c": .clubs
        case "d": .diamonds
        case "s": .spades
        default: .hearts
        }
        let rank = Rank.allCases.first { $0.label == String(token.dropLast()) }!
        return Card(rank, suit)
    }
}

extension GameController {
    /// Picks three cards to pass (never the 2♣ unless forced) and waits for the exchange to finish.
    func passThree(keeping keep: Card = .twoOfClubs) async {
        let choice = myHand.filter { $0 != keep }.prefix(3)
        for card in choice { togglePass(card) }
        confirmPass()
        await settle()
    }

    /// Plays your lowest legal card each turn until the hand is over.
    func playOutHand() async {
        var guardrail = 0
        while state.phase == .playing, guardrail < 60 {
            guardrail += 1
            if isPassing { await passThree(); continue }
            if awaitingHoldStart { startRound(); await settle(); continue }
            guard isMyTurn, let card = legalCards.min() else { await settle(); continue }
            play(card)
            await settle()
        }
    }

    /// Plays hands (passing as needed) until the game ends.
    func playToGameOver() async {
        var hands = 0
        while state.phase != .gameOver, hands < 40 {
            if isPassing { await passThree() }
            await playOutHand()
            if state.phase == .handOver { hands += 1; nextHand(); await settle() }
        }
    }
}
