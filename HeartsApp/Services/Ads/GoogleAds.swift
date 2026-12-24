import AppTrackingTransparency
import GoogleMobileAds
import SwiftUI
import UIKit
import UserMessagingPlatform

/// Ad unit IDs. App Store builds use the app's real AdMob units; Xcode and TestFlight builds use
/// Google's test units (sample ads that never pay out), so nobody involved in making the app ever
/// clicks its real ads, which AdMob can suspend an account for. The App ID is in Config/Hearts-Info.plist.
enum AdUnits {
    /// "Game end": the full-screen ad after a finished game.
    static let realInterstitial = "ca-app-pub-1764238533008121/4917492473"
    /// "Menu": the banner on the menu screens.
    static let realBanner = "ca-app-pub-1764238533008121/7352084129"
    static let testInterstitial = "ca-app-pub-3940256099942544/4411468910"
    static let testBanner = "ca-app-pub-3940256099942544/2934735716"

    static var interstitial: String { AppEnvironment.isAppStoreBuild ? realInterstitial : testInterstitial }
    static var banner: String { AppEnvironment.isAppStoreBuild ? realBanner : testBanner }
}

/// Google's SDK: consent first (Google's UMP form, shown only where the law requires it), then
/// Apple's tracking prompt, then the SDK, then a full-screen ad kept loaded for the next finished game.
@MainActor final class GoogleAdProvider: NSObject, AdProvider, FullScreenContentDelegate {
    private var interstitial: InterstitialAd?
    private var loading = false
    private var afterDismiss: (@MainActor () -> Void)?
    private var started = false

    var isReady: Bool { ConsentInformation.shared.canRequestAds && started }

    func start(onReady: @escaping @MainActor () -> Void) {
        ConsentInformation.shared.requestConsentInfoUpdate(with: Self.consentParameters()) { [weak self] updateError in
            Task { @MainActor in
                #if DEBUG
                let info = ConsentInformation.shared
                print("[Ads] consent update: error=\(String(describing: updateError)) status=\(info.consentStatus.rawValue) form=\(info.formStatus.rawValue)")
                #endif
                ConsentForm.loadAndPresentIfRequired(from: UIApplication.shared.topViewController) { formError in
                    #if DEBUG
                    print("[Ads] consent form done: error=\(String(describing: formError)) status=\(ConsentInformation.shared.consentStatus.rawValue)")
                    #endif
                    Task { @MainActor in
                        await Self.askToTrackIfNotAsked()
                        self?.startSDKIfAllowed(onReady: onReady)
                    }
                }
            }
        }
        // Consent from an earlier launch: no need to wait for the update.
        startSDKIfAllowed(onReady: onReady)
    }

    /// Apple's "Allow tracking?" prompt, after the consent form (Google's order). If AdMob's own
    /// explainer message (Privacy & messaging) ran, it has already asked and this does nothing.
    private static func askToTrackIfNotAsked() async {
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
        _ = await ATTrackingManager.requestTrackingAuthorization()
    }

    /// DEBUG builds launched with `-consentEEA` act as if they're in Europe and forget earlier answers,
    /// so the consent form shows every launch (the simulator counts as a test device).
    private static func consentParameters() -> RequestParameters {
        let parameters = RequestParameters()
        #if DEBUG
        if AppEnvironment.arguments.contains("-consentEEA") {
            ConsentInformation.shared.reset()
            let debug = DebugSettings()
            debug.geography = .EEA
            parameters.debugSettings = debug
        }
        #endif
        return parameters
    }

    private func startSDKIfAllowed(onReady: @escaping @MainActor () -> Void) {
        guard ConsentInformation.shared.canRequestAds, !started else { return }
        started = true
        MobileAds.shared.start { _ in
            Task { @MainActor [weak self] in
                self?.loadInterstitial()
                onReady()
            }
        }
    }

    private func loadInterstitial() {
        guard isReady, interstitial == nil, !loading else { return }
        loading = true
        Task {
            let ad = try? await InterstitialAd.load(with: AdUnits.interstitial, request: Request())
            loading = false
            interstitial = ad
            ad?.fullScreenContentDelegate = self
        }
    }

    func presentInterstitial(done: @escaping @MainActor () -> Void) {
        guard let ad = interstitial, let root = UIApplication.shared.topViewController else {
            loadInterstitial()
            return done()
        }
        afterDismiss = done
        interstitial = nil
        ad.present(from: root)
    }

    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        MainActor.assumeIsolated { finishPresenting() }
    }

    nonisolated func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        MainActor.assumeIsolated { finishPresenting() }
    }

    private func finishPresenting() {
        let done = afterDismiss
        afterDismiss = nil
        loadInterstitial()
        done?()
    }

    var needsPrivacyOptions: Bool {
        ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    func presentPrivacyOptions() {
        guard let root = UIApplication.shared.topViewController else { return }
        ConsentForm.presentPrivacyOptionsForm(from: root) { _ in }
    }
}

extension UIApplication {
    /// The view controller on top, to present ads and forms from.
    var topViewController: UIViewController? {
        let scene = connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// A standard 320×50 banner, for the bottom of the menu screens (never the table). Takes no space
/// when ads are off, not ready yet, or removed.
struct AdBanner: View {
    var ads: Ads = .shared

    var body: some View {
        if ads.showsBanners {
            Group {
                switch ads.mode {
                case .fake:
                    Text("Test banner")
                        .font(.rounded(13, .bold))
                        .foregroundStyle(.white)
                        .frame(width: 320, height: 50)
                        .background(.black.opacity(0.5))
                case .google:
                    GoogleBanner()
                case .off:
                    EmptyView()
                }
            }
            .frame(width: 320, height: 50)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .accessibilityIdentifier("ad.banner")
        }
    }
}

private struct GoogleBanner: UIViewRepresentable {
    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: AdSizeBanner)
        banner.adUnitID = AdUnits.banner
        banner.rootViewController = UIApplication.shared.topViewController
        banner.load(Request())
        return banner
    }

    func updateUIView(_ banner: BannerView, context: Context) {}
}
