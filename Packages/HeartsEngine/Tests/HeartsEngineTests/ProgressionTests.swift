import Testing
@testable import HeartsEngine

@Suite struct ProgressionTests {
    private func play(_ p: inout PlayerProgress, place: Int, times: Int = 1) -> [ProgressUpdate] {
        (0..<times).map { _ in p.record(place: place, hands: []) }
    }

    @Test func rankOrdering() {
        #expect(LeagueRank(.bronze, 3) < LeagueRank(.bronze, 1))
        #expect(LeagueRank(.bronze, 1) < LeagueRank(.silver, 3))
        #expect(LeagueRank(.diamond, 1) < LeagueRank(.champion, 1))
        #expect(LeagueRank(.gold, 2).description == "Gold II")
    }

    @Test func tiesShareTheBetterPlace() {
        var state = Simulator.playGame(bots: Array(repeating: RookieBot(), count: 4), seed: 3)
        let best = state.standings[0]
        #expect(PlayerProgress.place(of: best, in: state) == 1)
        _ = state // places for others are 1 + number of strictly lower scores
        for seat in 0..<4 {
            #expect(PlayerProgress.place(of: seat, in: state) == 1 + state.scores.filter { $0 < state.scores[seat] }.count)
        }
    }

    @Test func bronzeIsProtected() {
        var p = PlayerProgress()
        _ = play(&p, place: 4, times: 5)
        #expect(p.rank == .start)
        #expect(p.lp == 0)
    }

    @Test func winningClimbsDivisions() {
        var p = PlayerProgress()
        let updates = play(&p, place: 1, times: 3) // 3 × 35 = 105 ≥ 100
        #expect(p.rank == LeagueRank(.bronze, 2))
        #expect(p.lp == 5)
        #expect(updates.last?.events.contains(.promoted(to: LeagueRank(.bronze, 2))) == true)
    }

    @Test func goldCanDemote() {
        var p = PlayerProgress()
        p.debugSet(rank: LeagueRank(.gold, 3), lp: 5)
        let update = p.record(place: 4, hands: [])
        #expect(p.rank == LeagueRank(.silver, 1))
        #expect(p.lp == ProgressionConfig.standard.lpAfterSetback)
        #expect(update.events == [.demoted(to: LeagueRank(.silver, 1))])
    }

    @Test func noDivisionDropWithinALeague() {
        var p = PlayerProgress()
        p.debugSet(rank: LeagueRank(.gold, 2), lp: 5)
        _ = p.record(place: 4, hands: [])
        #expect(p.rank == LeagueRank(.gold, 2))
        #expect(p.lp == 0)
    }

    @Test func newLeagueShield() {
        var p = PlayerProgress()
        p.debugSet(rank: LeagueRank(.silver, 1), lp: 119)
        _ = p.record(place: 1, hands: [])
        #expect(p.rank == LeagueRank(.gold, 3))
        let shield = ProgressionConfig.standard.newLeagueShieldGames
        _ = play(&p, place: 4, times: shield)
        #expect(p.rank == LeagueRank(.gold, 3)) // shielded
        _ = play(&p, place: 4)
        #expect(p.rank == LeagueRank(.silver, 1)) // shield spent
    }

    @Test func platinumNeedsASeries() {
        var p = PlayerProgress()
        p.debugSet(rank: LeagueRank(.platinum, 1), lp: 170)
        #expect(play(&p, place: 1).last?.events == [.seriesStarted])
        #expect(p.series != nil)
        #expect(p.rank == LeagueRank(.platinum, 1))
        _ = play(&p, place: 2)
        let last = play(&p, place: 1).last!
        #expect(last.events == [.seriesWon(to: LeagueRank(.diamond, 3))])
        #expect(p.rank == LeagueRank(.diamond, 3))
        #expect(p.series == nil)
    }

    @Test func failedSeriesFallsBack() {
        var p = PlayerProgress()
        p.debugSet(rank: LeagueRank(.diamond, 1), lp: 199)
        _ = play(&p, place: 1)
        #expect(p.series != nil)
        _ = play(&p, place: 3)
        let last = play(&p, place: 4).last!
        #expect(last.events.contains(.seriesFailed))
        #expect(p.rank == LeagueRank(.diamond, 1))
        #expect(p.lp == ProgressionConfig.standard.lpAfterSetback)
    }

    /// Each level asks for 50 more XP than the last, until it levels off so late levels stay in reach.
    @Test func xpPerLevelGrowsThenLevelsOff() {
        let config = ProgressionConfig.standard
        #expect(config.xpToNextLevel(from: 1) == 150)
        #expect(config.xpToNextLevel(from: 2) == 200)
        #expect(config.xpToNextLevel(from: 8) == 500)
        #expect(config.xpToNextLevel(from: 9) == 500)
        #expect(config.xpToNextLevel(from: 49) == 500)
    }

    @Test func levelsUpFromXP() {
        var p = PlayerProgress()
        let update = p.record(place: 1, hands: Array(repeating: HandResult(rawPoints: [0, 13, 13, 0], moonShooter: nil, scoreDeltas: [0, 13, 13, 0]), count: 5))
        // 100 (1st) + 5×10 (hands) + 5×10 (clean hands) = 200 ≥ 150.
        #expect(update.xpGained == 200)
        #expect(p.level == 2)
        #expect(update.events.contains(.leveledUp(to: 2)))
    }

    @Test func opponentsGetStrongerWithRank() {
        let config = ProgressionConfig.standard
        let ranks = League.allCases.flatMap { league in
            league == .champion ? [LeagueRank(league, 1)] : [3, 2, 1].map { LeagueRank(league, $0) }
        }
        let strength = ranks.map { config.opponents(for: $0).map(\.rawValue).reduce(0, +) }
        #expect(strength == strength.sorted())
        #expect(strength.first! < strength.last!)
    }

    /// A player with a fixed skill should need more games per division the higher they go.
    @Test func climbingGetsHarder() {
        var rng = SeededRNG(seed: 9)
        var p = PlayerProgress()
        var gamesPerLeague: [League: Int] = [:]
        // Finishes 1st 35%, 2nd 30%, 3rd 20%, 4th 15%.
        for _ in 0..<20_000 where p.rank.league < .champion {
            let roll = Double.random(in: 0..<1, using: &rng)
            let place = roll < 0.35 ? 1 : roll < 0.65 ? 2 : roll < 0.85 ? 3 : 4
            gamesPerLeague[p.rank.league, default: 0] += 1
            _ = p.record(place: place, hands: [])
        }
        let counts = [League.bronze, .silver, .gold, .platinum].map { gamesPerLeague[$0] ?? 0 }
        print("Games spent per league:", counts)
        #expect(counts == counts.sorted())
    }

    @Test func forfeitCountsAsLastPlace() {
        var forfeited = PlayerProgress()
        var fourth = PlayerProgress()
        forfeited.debugSet(rank: LeagueRank(.gold, 2), lp: 50)
        fourth.debugSet(rank: LeagueRank(.gold, 2), lp: 50)
        let a = forfeited.recordForfeit()
        let b = fourth.record(place: 4, hands: [])
        #expect(a == b)
        #expect(forfeited == fourth)
        #expect(a.place == 4 && a.lpChange < 0)
        #expect(forfeited.gamesPlayed == 1 && forfeited.gamesWon == 0)
    }
}
