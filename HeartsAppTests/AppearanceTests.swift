import Testing
import SwiftUI
import HeartsEngine
@testable import Hearts

/// Looks unlocked by levels: choosing them, remembering them, and the progress page that shows them.
@MainActor
@Suite("Looks and progress page")
struct AppearanceTests {
    private func render(_ view: some View, size: CGSize = CGSize(width: 393, height: 852)) {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 1
        #expect(renderer.uiImage != nil)
    }

    @Test func youStartWithTheClassicLooks() {
        let look = Appearance(defaults: freshDefaults())
        #expect(look.cardBack == "back.classic")
        #expect(look.table == "table.green")
        #expect(look.isSelected(Rewards.starter(.cardBack)))
    }

    @Test func onlyUnlockedLooksCanBeChosen() {
        let look = Appearance(defaults: freshDefaults())
        let midnight = Rewards.reward(id: "table.midnight")!
        #expect(!look.select(midnight, level: 2), "Midnight is level 3")
        #expect(look.table == "table.green")
        #expect(look.select(midnight, level: 3))
        #expect(look.table == "table.midnight")
        // Choosing a card back leaves the table alone.
        #expect(look.select(Rewards.reward(id: "back.ocean")!, level: 3))
        #expect(look.cardBack == "back.ocean" && look.table == "table.midnight")
    }

    @Test func chosenLooksAreRemembered() {
        let defaults = freshDefaults()
        Appearance(defaults: defaults).select(Rewards.reward(id: "back.sunset")!, level: 4)
        #expect(Appearance(defaults: defaults).cardBack == "back.sunset")
    }

    /// A saved id that's gone (or of the wrong kind) falls back to the starter, never a blank table.
    @Test func unknownSavedLooksFallBack() {
        let defaults = freshDefaults()
        defaults.set("back.retired", forKey: Appearance.cardBackKey)
        defaults.set("back.ocean", forKey: Appearance.tableKey)
        let look = Appearance(defaults: defaults)
        #expect(look.cardBack == "back.classic")
        #expect(look.table == "table.green")
    }

    /// Every look has its own colors: none silently falls through to the default style.
    @Test func everyLookIsDrawnDifferently() {
        let felts = Rewards.of(.table).map { FeltStyle.of($0.id).top.description }
        #expect(Set(felts).count == felts.count)
        let backs = Rewards.of(.cardBack).map { CardBackStyle.of($0.id).symbol }
        #expect(Set(backs).count == backs.count)
    }

    @Test func theLeaguePathMarksWhereYouAre() {
        let rank = LeagueRank(.gold, 2)
        #expect(LeaguePath.stage(of: .bronze, for: rank) == .done)
        #expect(LeaguePath.stage(of: .gold, for: rank) == .current)
        #expect(LeaguePath.stage(of: .champion, for: rank) == .locked)
    }

    /// The CPU meter climbs league by league, from beginners to masters.
    @Test func cpuSkillRisesEveryLeague() {
        let skills = League.allCases.map { LeaguePath.cpuSkill($0) }
        #expect(skills.first == 1)
        #expect(skills.last == 6)
        #expect(zip(skills, skills.dropFirst()).allSatisfy { $0 < $1 }, "\(skills)")
        // The meter is honest: each league's CPUs really are stronger on average.
        let tiers = League.allCases.map { LeaguePath.averageTier($0) }
        #expect(zip(tiers, tiers.dropFirst()).allSatisfy { $0 < $1 }, "\(tiers)")
    }

    @Test func nextRewardCountsTheXPStillToGo() {
        var progress = PlayerProgress()
        // Level 1, 0 XP: Ocean (level 2) needs one level's worth.
        let ocean = Rewards.next(after: progress.level)!
        #expect(NextReward(reward: ocean, progress: progress).xpToGo == 150)
        // Two levels away: both levels' XP.
        let midnight = Rewards.reward(id: "table.midnight")!
        #expect(NextReward(reward: midnight, progress: progress).xpToGo == 150 + 200)
        _ = progress.record(place: 4, hands: [])  // +25 XP
        #expect(NextReward(reward: ocean, progress: progress).xpToGo == 125)
    }

    @Test func theProgressPageAndPickersRender() {
        var progress = PlayerProgress()
        for (rank, lp) in [(LeagueRank.start, 40), (LeagueRank(.diamond, 1), 200), (LeagueRank(.champion, 1), 320)] {
            progress.debugSet(rank: rank, lp: lp)
            for topic in [ProgressTopic.league, .xp] {
                render(ProgressGuideView(progress: progress, topic: topic, onClose: {}), size: CGSize(width: 375, height: 667))
            }
        }
        render(SettingsView(level: 5))
        render(RewardTrack(level: 30, appearance: Appearance(defaults: freshDefaults())))
        for reward in Rewards.all {
            render(RewardPreview(reward: reward))
            render(UnlockedRow(reward: reward, level: 30))
        }
        render(TableFelt(id: "table.plum"))
    }
}
