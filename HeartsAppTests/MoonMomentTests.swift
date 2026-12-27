import SwiftUI
import Testing
@testable import Hearts
@testable import HeartsEngine

/// Shooting the moon (and missing it by one heart) gets its own moment before the scorecard.
@MainActor
struct MoonMomentTests {
    /// A hand down to its last trick, which you lead with the 2♣. You won the first 12 tricks, which hold
    /// every card but the last four (each led by you with the highest card of its group, so you win them).
    /// `last` is what the other three hold for the final trick.
    private func lastTrick(_ last: [Card]) -> GameState {
        let final = [Card.twoOfClubs] + last
        let rest = Card.fullDeck.filter { !final.contains($0) }
            .sorted { $0.rank != $1.rank ? $0.rank > $1.rank : $0.suit < $1.suit }
        var tricks: [Trick] = []
        for start in stride(from: 0, to: rest.count, by: 4) {
            var trick = Trick(leader: 0)
            for (offset, card) in rest[start..<start + 4].enumerated() {
                trick.add(Play(seat: offset, card: card))
            }
            tricks.append(trick)
        }
        var state = GameState(rules: .standard, seed: 1)
        state.debugSetHands([[final[0]], [final[1]], [final[2]], [final[3]]])
        state.debugSetCompletedTricks(tricks)
        return state
    }

    private func play(_ state: GameState) async -> GameController {
        let game = makeGame()
        game.setStateForTesting(state)
        game.play(.twoOfClubs)
        await game.settle()
        return game
    }

    @Test func theTestHandsAreWhatTheySay() {
        let moon = lastTrick([Card(.three, .diamonds), Card(.four, .diamonds), Card(.five, .diamonds)])
        #expect(moon.completedTricks.count == 12)
        #expect(moon.completedTricks.allSatisfy { $0.winner == 0 })
        #expect(GameController.points(takenBy: 0, in: moon.completedTricks) == 26)
        let polish = lastTrick([Card(.three, .clubs), Card(.two, .hearts), Card(.four, .diamonds)])
        #expect(GameController.points(takenBy: 0, in: polish.completedTricks) == 25)
    }

    @Test func shootingTheMoonGetsTheGrandMoment() async {
        let game = await play(lastTrick([Card(.three, .diamonds), Card(.four, .diamonds), Card(.five, .diamonds)]))
        #expect(game.lastHandResult?.moonShooter == 0)
        #expect(game.lastMoment == .moon(shooter: 0))
        #expect(game.buzzes.contains(.moon))
        // It holds longer than the other moments, and the scorecard comes after it.
        #expect(game.pauseLog.contains(GameController.moonDuration))
        #expect(GameController.moonDuration > GameController.momentDuration)
        #expect(game.showHandSummary)
        #expect(game.moment == nil)
    }

    @Test func missingByOneHeartIsAPolishMoon() async {
        // Leo's 3♣ wins the last trick, and the 2♥ thrown on it: you end with 25.
        let game = await play(lastTrick([Card(.three, .clubs), Card(.two, .hearts), Card(.four, .diamonds)]))
        #expect(game.lastHandResult?.moonShooter == nil)
        #expect(game.lastHandResult?.rawPoints[0] == 25)
        #expect(game.lastMoment == .polishMoon)
        // The size of the hearts-broken moment, not the moon's.
        #expect(!game.pauseLog.contains(GameController.moonDuration))
        #expect(game.showHandSummary)
    }

    @Test func anOrdinaryHandHasNoMoonMoment() async {
        let game = makeGame(seed: 3)
        game.start()
        await game.settle()
        await game.passThree()
        await game.playOutHand()
        let result = try! #require(game.lastHandResult)
        let mine = GameController.points(takenBy: 0, in: game.state.completedTricks)
        if result.moonShooter == nil && mine != 25 {
            #expect(game.lastMoment != .polishMoon)
            if case .moon = game.lastMoment { Issue.record("no moon was shot") }
        }
    }

    @Test func theMoonSaysWhatItDoesToTheScores() {
        let players = makeGame().players
        #expect(MomentView.moonTitle(0, players: players) == "You shot the moon!")
        #expect(MomentView.moonTitle(2, players: players) == "\(players[2].name) shot the moon!")
        #expect(MomentView.moonSubtitle(0, players: players, rules: .standard) == "+26 points to everyone else")
        #expect(MomentView.moonSubtitle(1, players: players, rules: .standard) == "+26 points to everyone else, you included")
        var subtract = RuleSet.standard
        subtract.moonStyle = .subtractFromSelf
        #expect(MomentView.moonSubtitle(0, players: players, rules: subtract) == "26 points off your score")
    }

    @Test func bothMomentsRender() {
        for kind in [GameController.Moment.Kind.moon(shooter: 0), .moon(shooter: 1), .polishMoon] {
            let renderer = ImageRenderer(content: MomentView(moment: .init(kind: kind), players: makeGame().players)
                .frame(width: 393, height: 852))
            renderer.scale = 1
            #expect(renderer.uiImage != nil, "\(kind)")
        }
    }
}
