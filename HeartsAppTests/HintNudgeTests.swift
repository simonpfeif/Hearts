import Foundation
import Testing
@testable import Hearts
@testable import HeartsEngine

/// A new player who sits on their first pass or play of a game sees the hint button pulse.
@MainActor
struct HintNudgeTests {
    /// A started game, waiting on your first pass, with a short nudge wait.
    private func newGame(seed: UInt64 = 7, coach: Bool = true, store: GameStore? = nil) async -> GameController {
        let defaults = freshDefaults()
        defaults.set(coach, forKey: "coach.enabled")
        let game = makeGame(seed: seed, store: store, defaults: defaults)
        game.hintNudgeDelay = 0.01
        game.start()
        await game.settle()
        return game
    }

    /// A game just past the pass, where it's your turn but you don't lead the 2♣ (that pulses already).
    private func gameAtFirstPlay() async throws -> GameController {
        for seed in UInt64(1)...60 {
            let game = await newGame(seed: seed)
            await game.passThree()
            if game.isMyTurn && !game.mustLeadTwoOfClubs { return game }
        }
        throw CancellationError()
    }

    @Test func waitingOnYourFirstPassPulsesTheHintButton() async {
        let game = await newGame()
        #expect(game.isPassing)
        #expect(game.awaitingFirstMove)
        #expect(!game.nudgesHint) // not straight away
        await game.waitToNudgeHint()
        #expect(game.nudgesHint)
    }

    @Test func pickingACardStopsItForTheRestOfThePass() async {
        let game = await newGame()
        await game.waitToNudgeHint()
        game.togglePass(game.myHand[0])
        #expect(!game.nudgesHint)
        game.togglePass(game.myHand[0]) // unpicking doesn't bring it back
        #expect(!game.awaitingFirstMove)
        await game.waitToNudgeHint()
        #expect(!game.nudgesHint)
    }

    @Test func itWaitsTheFullTimeFirst() async {
        let game = await newGame()
        game.hintNudgeDelay = 10
        let wait = Task { await game.waitToNudgeHint() }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!game.nudgesHint)
        wait.cancel() // what the table does when you act
        await wait.value
        #expect(!game.nudgesHint)
    }

    @Test func askingForAHintStopsIt() async {
        let game = await newGame()
        await game.waitToNudgeHint()
        game.requestHint()
        #expect(!game.nudgesHint)
        await game.hintTask?.value
        game.requestHint() // hide it again: you've found the coach, no more nudging this pass
        #expect(game.hint == nil)
        #expect(!game.awaitingFirstMove)
    }

    @Test func noNudgeWithTheCoachOff() async {
        let game = await newGame(coach: false)
        #expect(game.isPassing)
        #expect(!game.awaitingFirstMove)
        await game.waitToNudgeHint()
        #expect(!game.nudgesHint)
    }

    @Test func yourFirstPlayNudgesToo() async throws {
        let game = try await gameAtFirstPlay()
        #expect(game.awaitingFirstMove)
        await game.waitToNudgeHint()
        #expect(game.nudgesHint)
        let card = try #require(game.legalCards.min())
        game.play(card)
        #expect(!game.nudgesHint)
        await game.settle()
        // Only the first one: later turns are yours to think about.
        await game.playOutHand()
        #expect(!game.awaitingFirstMove)
    }

    @Test func leadingTheTwoOfClubsDoesNotNudge() async throws {
        var checked = false
        for seed in UInt64(1)...60 {
            let game = await newGame(seed: seed)
            await game.passThree()
            guard game.mustLeadTwoOfClubs else { continue }
            #expect(!game.awaitingFirstMove) // the 2♣ already bobs to show what to do
            checked = true
            break
        }
        #expect(checked)
    }

    @Test func aResumedGameNudgesOnlyBeforeYourFirstMove() async throws {
        let store = freshStore()
        let game = await newGame(store: store)
        let fresh = GameController(saved: try #require(store.load()), cpuDelay: 0, trickPause: 0,
                                   autoPlayForcedMoves: false, store: nil, defaults: freshDefaults(), timeScale: 0)
        fresh.start()
        await fresh.settle()
        #expect(fresh.awaitingFirstMove)

        await game.passThree()
        await game.playOutHand()
        game.nextHand()
        await game.settle()
        let later = GameController(saved: try #require(store.load()), cpuDelay: 0, trickPause: 0,
                                   autoPlayForcedMoves: false, store: nil, defaults: freshDefaults(), timeScale: 0)
        later.start()
        await later.settle()
        #expect(later.isPassing || later.isMyTurn || later.awaitingHoldStart)
        #expect(!later.awaitingFirstMove)
    }
}
