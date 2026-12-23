import Foundation
import SwiftUI
import Testing
@testable import Hearts

/// Full-screen ads after finished games (within limits), banners on menu screens, never during play.
@MainActor
@Suite("Ads")
struct AdsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000_000)

    // MARK: - The limits

    @Test func noFullScreenAdsInYourFirstGames() {
        var policy = AdPolicy()
        for _ in 0..<AdPolicy.freeGames {
            policy.gameFinished()
            #expect(!policy.isDue(now: start))
            policy.settle(shownAt: nil)
        }
        policy.gameFinished()
        #expect(policy.isDue(now: start), "the game after the free ones brings an ad")
    }

    @Test func onlyRightAfterAFinishedGame() {
        var policy = AdPolicy(gamesFinished: 10)
        #expect(!policy.isDue(now: start), "no game just finished")
        policy.gameFinished()
        #expect(policy.isDue(now: start))
        policy.settle(shownAt: start)
        #expect(!policy.isDue(now: start.addingTimeInterval(3600)), "the moment has passed")
    }

    @Test func neverTwoWithinAFewMinutes() {
        var policy = AdPolicy(gamesFinished: 10)
        policy.gameFinished()
        policy.settle(shownAt: start)
        policy.gameFinished()
        #expect(!policy.isDue(now: start.addingTimeInterval(AdPolicy.minimumGap - 1)))
        #expect(policy.isDue(now: start.addingTimeInterval(AdPolicy.minimumGap)))
    }

    // MARK: - The coordinator

    private func ads(defaults: UserDefaults = freshDefaults(), at time: Date? = nil, gamesFinished: Int = 5) -> Ads {
        let ads = Ads(mode: .fake, defaults: defaults, now: { time ?? Date(timeIntervalSinceReferenceDate: 1_000_000) })
        ads.start()
        ads.debugSetGamesFinished(gamesFinished)
        return ads
    }

    @Test func leavingAFinishedGameShowsTheAdThenCarriesOn() {
        let ads = ads()
        var carriedOn = false
        ads.gameFinished()
        ads.showIfDue { carriedOn = true }
        #expect(ads.showingFakeInterstitial)
        #expect(!carriedOn, "waits for the ad to close")
        ads.closeFakeInterstitial()
        #expect(!ads.showingFakeInterstitial)
        #expect(carriedOn)
    }

    @Test func leavingAGameThatIsntOverShowsNothing() {
        let ads = ads()
        var carriedOn = false
        ads.showIfDue { carriedOn = true }
        #expect(carriedOn && !ads.showingFakeInterstitial)
    }

    @Test func aSecondGameSoonAfterHasNoAd() {
        let ads = ads()
        ads.gameFinished()
        ads.showIfDue {}
        ads.closeFakeInterstitial()
        ads.gameFinished()
        var carriedOn = false
        ads.showIfDue { carriedOn = true }
        #expect(carriedOn && !ads.showingFakeInterstitial)
    }

    @Test func removeAdsStopsFullScreenAdsAndBanners() {
        let defaults = freshDefaults()
        defaults.set(true, forKey: Ads.removedKey)
        let ads = ads(defaults: defaults)
        #expect(!ads.showsBanners)
        var carriedOn = false
        ads.gameFinished()
        ads.showIfDue { carriedOn = true }
        #expect(carriedOn && !ads.showingFakeInterstitial)
    }

    @Test func offMeansNoAdsAtAll() {
        let ads = Ads(mode: .off, defaults: freshDefaults())
        ads.start()
        ads.gameFinished()
        var carriedOn = false
        ads.showIfDue { carriedOn = true }
        #expect(carriedOn && !ads.showingFakeInterstitial && !ads.showsBanners)
        #expect(ads.policy.gamesFinished == 0)
    }

    /// A new player sees no ad prompts or banners at launch; they start as the first finished game is left.
    @Test func aNewPlayerMeetsAdsOnlyAfterTheirFirstGame() {
        let ads = Ads(mode: .fake, defaults: freshDefaults())
        ads.start()
        #expect(!ads.isStarted && !ads.showsBanners, "nothing at first launch")
        ads.gameFinished()
        var carriedOn = false
        ads.showIfDue { carriedOn = true }
        #expect(carriedOn, "leaving the results never waits on the prompts")
        #expect(ads.isStarted && ads.showsBanners)
        #expect(!ads.showingFakeInterstitial, "no full-screen ad after the first game")
    }

    /// Someone who has played before gets ads ready at launch (banners on Home straight away).
    @Test func aReturningPlayerStartsAtLaunch() {
        let defaults = freshDefaults()
        let first = Ads(mode: .fake, defaults: defaults)
        first.gameFinished()
        let later = Ads(mode: .fake, defaults: defaults)
        later.start()
        #expect(later.isStarted && later.showsBanners)
    }

    @Test func leavingAGameMidwayStartsNothing() {
        let ads = Ads(mode: .fake, defaults: freshDefaults())
        ads.start()
        ads.showIfDue {}
        #expect(!ads.isStarted)
    }

    /// Apple rejects apps that ask to track without saying why.
    @Test func theTrackingPromptSaysWhy() {
        let reason = Bundle.main.object(forInfoDictionaryKey: "NSUserTrackingUsageDescription") as? String
        #expect(reason?.contains("free thanks to ads") == true)
    }

    /// Games finished are remembered; a game that ended just before the app closed brings no ad later.
    @Test func theCountIsRememberedButNotAPendingAd() {
        let defaults = freshDefaults()
        let first = ads(defaults: defaults, gamesFinished: 7)
        first.gameFinished()
        let again = Ads(mode: .fake, defaults: defaults)
        #expect(again.policy.gamesFinished == 8)
        #expect(!again.policy.pending)
    }

    /// Xcode and test runs never use the real ad units; the real ones belong to this app's AdMob account.
    @Test func onlyAppStoreBuildsUseTheRealAdUnits() {
        #expect(!AppEnvironment.isAppStoreBuild)
        #expect(AdUnits.interstitial == AdUnits.testInterstitial)
        #expect(AdUnits.banner == AdUnits.testBanner)
        let appID = Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String
        #expect(appID == "ca-app-pub-1764238533008121~9588877998")
        for unit in [AdUnits.realInterstitial, AdUnits.realBanner] {
            #expect(unit.hasPrefix("ca-app-pub-1764238533008121/"))
        }
    }

    @Test func theAdPiecesRender() {
        let ads = ads()
        for view in [AnyView(AdBanner(ads: ads)), AnyView(FakeInterstitialView(ads: ads))] {
            let renderer = ImageRenderer(content: view.frame(width: 393, height: 852))
            #expect(renderer.uiImage != nil)
        }
    }
}
