import Foundation
import SwiftUI
import Testing
@testable import Hearts
@testable import HeartsEngine

/// The end of a game: the "Game over!" moment, then the results page and the LP/XP guide.
@MainActor
@Suite("Game results", .serialized, .timeLimit(.minutes(3)))
struct GameResultsTests {

    private func rankedGame() -> (GameController, () -> PlayerProgress) {
        let defaults = freshDefaults()
        defaults.set(false, forKey: "coach.enabled")
        var rules = RuleSet.standard
        rules.endScore = 50
        let game = makeGame(ranked: true, rules: rules, defaults: defaults)
        var progress = PlayerProgress()
        game.onGameFinished = { state in
            let before = progress
            let update = progress.record(game: state)
            return FinishedGame(update: update, before: before, after: progress)
        }
        return (game, { progress })
    }

    /// Reported: the game just stopped on a pop-up. Now everything holds a beat, "Game over!" plays
    /// like the Q♠ and hearts moments (longer), and only then does the results page come up.
    @Test func theGameEndsWithItsOwnMomentBeforeTheResults() async {
        let (game, _) = rankedGame()
        game.start()
        await game.settle()
        await game.playToGameOver()
        #expect(game.state.phase == .gameOver)
        #expect(game.lastMoment == .gameOver(winners: game.state.winners))
        #expect(game.buzzes.last == .gameOver)
        let log = game.pauseLog
        let still = log.lastIndex(of: GameController.beforeGameOver)
        let moment = log.lastIndex(of: GameController.gameOverDuration)
        #expect(still != nil && moment != nil && still! < moment!, "a still beat, then the moment")
        #expect(GameController.gameOverDuration > GameController.momentDuration, "the end lingers longer than a hand's moments")
        #expect(game.moment == nil, "the moment has faded before the results")
        #expect(game.showHandSummary)
    }

    /// The results page fills the LP and XP bars from where you were to where you are now.
    @Test func aFinishedRankedGameKeepsYourProgressBeforeAndAfter() async throws {
        let (game, current) = rankedGame()
        game.start()
        await game.settle()
        await game.playToGameOver()
        let finished = try #require(game.finishedGame)
        #expect(finished.before == PlayerProgress())
        #expect(finished.after == current())
        #expect(finished.after.gamesPlayed == finished.before.gamesPlayed + 1)
        #expect(game.progressUpdate == finished.update)
    }

    @Test func gameStatsCountYourHands() {
        let history = [
            HandResult(rawPoints: [0, 13, 5, 8], moonShooter: nil, scoreDeltas: [0, 13, 5, 8]),
            HandResult(rawPoints: [26, 0, 0, 0], moonShooter: 0, scoreDeltas: [0, 26, 26, 26]),
            HandResult(rawPoints: [4, 9, 0, 13], moonShooter: nil, scoreDeltas: [4, 9, 0, 13]),
        ]
        let stats = GameStats(history: history, seat: 0)
        #expect(stats == GameStats(history: history, seat: 0))
        #expect(stats.hands == 3 && stats.cleanHands == 1 && stats.moons == 1 && stats.bestHand == 0)
        let none = GameStats(history: [], seat: 0)
        #expect(none.hands == 0 && none.bestHand == nil)
    }

    /// The LP bar starts where you were, unless the game moved you to a new rank (then it starts empty).
    @Test func theLeagueBarStartsFromBeforeTheGame() {
        var before = PlayerProgress()
        before.debugSet(rank: .start, lp: 40)
        var after = before
        after.debugSet(rank: .start, lp: 75)
        #expect(LeagueProgressRow.startFraction(before: before, after: after) == 0.4)
        #expect(LeagueProgressRow.fraction(after) == 0.75)
        var promoted = before
        promoted.debugSet(rank: LeagueRank(.bronze, 2), lp: 10)
        #expect(LeagueProgressRow.startFraction(before: before, after: promoted) == 0)
        var champion = before
        champion.debugSet(rank: LeagueRank(.champion, 1), lp: 500)
        #expect(LeagueProgressRow.fraction(champion) == 1)
    }

    @Test func whoWonReadsNaturally() {
        let players = makeGame().players
        #expect(MomentView.winnerText([0], players: players) == "You win!")
        #expect(MomentView.winnerText([2], players: players) == "\(players[2].name) wins")
        #expect(MomentView.winnerText([2, 0], players: players) == "You and \(players[2].name) share the win")
        #expect(MomentView.winnerText([1, 3], players: players) == "\(players[1].name) and \(players[3].name) share the win")
        #expect(GameResultsView.ordinal(2) == "2nd" && GameResultsView.medal(1) == "🥇")
    }

    /// Every number on the guide comes from the real rules, so the page can't drift from them.
    @Test func theGuideUsesTheRealRules() {
        let config = ProgressionConfig.standard
        #expect(config.lpForPlace[.bronze] == [35, 15, -5, -10])
        #expect(LeagueRank(.platinum, 1).needsSeriesToAdvance && LeagueRank(.diamond, 1).needsSeriesToAdvance)
        #expect(!LeagueRank(.gold, 1).needsSeriesToAdvance && !LeagueRank(.champion, 1).needsSeriesToAdvance)
    }
}
