import Testing
@testable import HeartsEngine

/// Levels unlock looks: the catalog must be well formed and reachable.
@Suite struct RewardsTests {
    @Test func everyLookHasAUniqueIdAndComesInUnlockOrder() {
        let ids = Rewards.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        let levels = Rewards.all.map(\.level)
        #expect(levels == levels.sorted())
        #expect(Rewards.all.allSatisfy { $0.level >= 1 })
    }

    @Test func youStartWithOneOfEachKind() {
        for kind in RewardKind.allCases {
            let starters = Rewards.of(kind).filter { $0.level == 1 }
            #expect(starters.count == 1, "\(kind) has exactly one starter look")
            #expect(Rewards.starter(kind).isUnlocked(atLevel: 1))
            #expect(Rewards.of(kind).count >= 4, "\(kind) has looks to earn")
        }
    }

    /// No two looks share a level, so every level-up that unlocks something unlocks one clear thing.
    @Test func oneLookPerLevel() {
        let levels = Rewards.all.filter { $0.level > 1 }.map(\.level)
        #expect(Set(levels).count == levels.count)
    }

    /// Lots to earn: something new at every level from 2 to 40, then every other level up to 50.
    @Test func thereIsSomethingToUnlockAlmostEveryLevel() {
        let levels = Set(Rewards.all.map(\.level))
        #expect(levels.isSuperset(of: 2...40))
        #expect(levels.isSuperset(of: stride(from: 42, through: 50, by: 2)))
        #expect(Rewards.all.last!.level == 50)
        for kind in RewardKind.allCases {
            #expect(Rewards.of(kind).count >= 12, "\(kind) has plenty of looks")
        }
    }

    @Test func levelingUpUnlocksExactlyTheLooksInBetween() {
        #expect(Rewards.unlocked(from: 1, to: 1).isEmpty)
        #expect(Rewards.unlocked(from: 1, to: 2).map(\.id) == ["back.ocean"])
        // Jumping several levels at once unlocks everything passed.
        #expect(Rewards.unlocked(from: 2, to: 6).map(\.id) == ["table.midnight", "back.sunset", "avatar.cowboy", "table.burgundy"])
        #expect(Rewards.unlocked(from: 40, to: 41).isEmpty)
    }

    @Test func theNextLookToEarn() {
        #expect(Rewards.next(after: 1)?.id == "back.ocean")
        #expect(Rewards.next(after: 4)?.id == "avatar.cowboy")
        #expect(Rewards.next(after: 40)?.id == "table.sapphire")
        #expect(Rewards.next(after: Rewards.all.last!.level) == nil)
        #expect(Rewards.reward(id: "table.plum")?.kind == .table)
        #expect(Rewards.reward(id: "nope") == nil)
    }

    /// The last look is a long-term goal but reachable: a player averaging 3rd place gets there
    /// in a couple of hundred games, and real level-ups through `record` unlock looks along the way.
    @Test func theLastLookIsReachableByPlaying() {
        var progress = PlayerProgress()
        let hands = Simulator.playGame(bots: Array(repeating: RookieBot(), count: 4), seed: 7).handHistory
        var games = 0
        var unlocked: [Reward] = []
        while progress.level < Rewards.all.last!.level {
            let before = progress.level
            _ = progress.record(place: 3, hands: hands)
            unlocked += Rewards.unlocked(from: before, to: progress.level)
            games += 1
        }
        print("Games of 3rd place to unlock every look: \(games)")
        #expect((100...250).contains(games), "took \(games) games")
        #expect(unlocked.map(\.id) == Rewards.all.filter { $0.level > 1 }.map(\.id))
    }
}
