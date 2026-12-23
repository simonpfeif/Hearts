import Foundation
import SwiftUI

/// Something that can show ads: Google's SDK in the app, a stand-in in UI tests.
@MainActor protocol AdProvider: AnyObject {
    /// Ads may be requested (consent gathered and the SDK started).
    var isReady: Bool { get }
    /// Ask for consent where the law needs it (then, in the app, Apple's tracking prompt), start the
    /// SDK, and get the first ad ready.
    func start(onReady: @escaping @MainActor () -> Void)
    /// Shows a full-screen ad if one is loaded; calls `done` once it's closed (or right away if none).
    func presentInterstitial(done: @escaping @MainActor () -> Void)
    /// Players in the EU/UK must be able to change their ad consent later (a Settings row).
    var needsPrivacyOptions: Bool { get }
    func presentPrivacyOptions()
}

/// The app's ads: a full-screen ad after each completed game (within `AdPolicy`'s limits), and a
/// banner at the bottom of the menu screens. Never during a game.
@MainActor @Observable
final class Ads {
    enum Mode: Equatable {
        /// No ads: unit tests, and UI tests that don't ask for them.
        case off
        /// A stand-in that shows a plain "Test ad" screen (UI tests launched with `-ads`).
        case fake
        /// Google's SDK (with Google's test IDs until real ones are set in `AdUnits`).
        case google
    }

    static let policyKey = "ads.policy"
    /// Set by the Remove Ads purchase (still to come): no full-screen ads or banners.
    static let removedKey = "ads.removed"

    static let shared = Ads(mode: defaultMode, defaults: AppEnvironment.defaults)

    static var defaultMode: Mode {
        if AppEnvironment.isUnitTest { return .off }
        if AppEnvironment.isUITest { return AppEnvironment.arguments.contains("-ads") ? .fake : .off }
        return .google
    }

    let mode: Mode
    private let defaults: UserDefaults
    private let provider: AdProvider?
    private(set) var policy: AdPolicy {
        didSet { defaults.set(try? JSONEncoder().encode(policy), forKey: Self.policyKey) }
    }
    /// True once ads can be requested; banners wait for it.
    private(set) var isReady = false
    /// Consent and the SDK have been started this launch.
    private(set) var isStarted = false
    /// The stand-in full-screen ad is up (fake mode).
    var showingFakeInterstitial = false
    private var fakeDone: (@MainActor () -> Void)?
    private let now: () -> Date

    init(mode: Mode, defaults: UserDefaults, provider: AdProvider? = nil, now: @escaping () -> Date = Date.init) {
        self.mode = mode
        self.defaults = defaults
        self.now = now
        var saved = defaults.data(forKey: Self.policyKey).flatMap { try? JSONDecoder().decode(AdPolicy.self, from: $0) } ?? AdPolicy()
        // A game that ended before the app closed doesn't bring an ad on the next launch.
        saved.pending = false
        policy = saved
        switch mode {
        case .off: self.provider = nil
        case .fake: self.provider = provider ?? FakeAdProvider()
        case .google: self.provider = provider ?? GoogleAdProvider()
        }
        (self.provider as? FakeAdProvider)?.owner = self
    }

    var isRemoved: Bool { defaults.bool(forKey: Self.removedKey) }

    /// Banners show on the menu screens once ads are ready.
    var showsBanners: Bool { provider != nil && isReady && !isRemoved }

    /// At launch: only for players who have finished a game before. A new player sees no ad prompts
    /// (consent, tracking) and no banners until they leave their first finished game.
    func start() {
        guard policy.gamesFinished >= 1 else { return }
        begin()
    }

    private func begin() {
        guard let provider, !isStarted else { return }
        isStarted = true
        provider.start { [weak self] in self?.isReady = true }
    }

    /// A game just ended (finished, or forfeited). Its ad, if due, shows when you leave the results.
    func gameFinished() {
        guard provider != nil else { return }
        policy.gameFinished()
    }

    /// Leaving a finished game: shows the full-screen ad first if one is due, then carries on.
    func showIfDue(then next: @escaping @MainActor () -> Void) {
        guard let provider, policy.pending else { return next() }
        // Leaving the first finished game: the ad prompts appear now, over wherever you go next.
        // Nothing waits for them, so a slow network can't hold you on the results page.
        if !isStarted { begin() }
        guard !isRemoved, provider.isReady, policy.isDue(now: now()) else {
            policy.settle(shownAt: nil)
            return next()
        }
        policy.settle(shownAt: now())
        provider.presentInterstitial(done: next)
    }

    #if DEBUG
    /// UI tests: pretend this many games are already finished (past the ad-free first games).
    func debugSetGamesFinished(_ count: Int) {
        policy.gamesFinished = count
        start()
    }
    #endif

    var needsPrivacyOptions: Bool { provider?.needsPrivacyOptions ?? false }
    func presentPrivacyOptions() { provider?.presentPrivacyOptions() }

    // MARK: Stand-in (fake mode)

    fileprivate func presentFake(done: @escaping @MainActor () -> Void) {
        fakeDone = done
        showingFakeInterstitial = true
    }

    /// Closes the stand-in full-screen ad.
    func closeFakeInterstitial() {
        showingFakeInterstitial = false
        let done = fakeDone
        fakeDone = nil
        done?()
    }
}

/// UI tests: ads are always "ready", and the full-screen ad is a plain screen with a close button.
@MainActor final class FakeAdProvider: AdProvider {
    weak var owner: Ads?
    var isReady = false
    func start(onReady: @escaping @MainActor () -> Void) {
        isReady = true
        onReady()
    }
    func presentInterstitial(done: @escaping @MainActor () -> Void) {
        guard let owner else { return done() }
        owner.presentFake(done: done)
    }
    var needsPrivacyOptions: Bool { false }
    func presentPrivacyOptions() {}
}

/// The stand-in full-screen ad (fake mode).
struct FakeInterstitialView: View {
    let ads: Ads

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                Text("Test ad")
                    .font(.rounded(28, .heavy))
                    .foregroundStyle(.white)
                Button("Close") { ads.closeFakeInterstitial() }
                    .buttonStyle(PillButtonStyle(color: .white, foreground: .black))
                    .padding(.horizontal, 80)
                    .accessibilityIdentifier("ad.close")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ad.interstitial")
    }
}
