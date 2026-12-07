import AppTrackingTransparency
import GoogleMobileAds
import UserMessagingPlatform
import SwiftUI
import UIKit

/// Shows a full-screen (interstitial) ad about once every `interval` of active use.
///
/// AdMob policy forbids ads that pop up while the user is watching or interacting
/// with content, so once the interval has passed the ad waits for the next natural
/// break: switching tabs or closing the player. Pro users never see ads.
@MainActor
final class AdManager: NSObject, ObservableObject, FullScreenContentDelegate {
    /// How often an ad may be shown (minutes of active use).
    static let intervalMinutes: Double = 10

    /// AdMob interstitial ad unit ID, from Info.plist (set per build configuration in project.yml:
    /// Google's test ID in Debug, your own in Release). Empty = ads disabled.
    static let interstitialUnitID =
        (Bundle.main.object(forInfoDictionaryKey: "AdMobInterstitialID") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)

    var isPro = false
    /// True when the user must be offered a way to change their ad privacy choices (EEA/UK).
    @Published private(set) var privacyOptionsRequired = false
    private var canRequestAds = false
    private var interstitial: InterstitialAd?
    private var loading = false
    private var started = false
    private var usage: TimeInterval = UserDefaults.standard.double(forKey: "adUsageSeconds")
    private var activeSince: Date?

    private var elapsed: TimeInterval {
        usage + (activeSince.map { Date().timeIntervalSince($0) } ?? 0)
    }

    /// Asks for ad consent (Google UMP, shown only where required by law, e.g. EEA/UK),
    /// then for App Tracking Transparency, then starts the SDK and preloads an ad.
    func start() async {
        guard !started, !isPro, !Self.interstitialUnitID.isEmpty else { return }
        started = true

        try? await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
        try? await ConsentForm.loadAndPresentIfRequired(from: Self.topViewController())
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required

        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }

        canRequestAds = ConsentInformation.shared.canRequestAds
        guard canRequestAds else { return }
        _ = await MobileAds.shared.start()
        preload()
    }

    /// Lets the user change their consent choices (Settings screen).
    func showPrivacyOptions() async {
        try? await ConsentForm.presentPrivacyOptionsForm(from: Self.topViewController())
        canRequestAds = ConsentInformation.shared.canRequestAds
    }

    /// Call when the app becomes active / inactive to count only time in use.
    func setActive(_ active: Bool) {
        if active {
            if activeSince == nil { activeSince = Date() }
        } else if let since = activeSince {
            usage += Date().timeIntervalSince(since)
            activeSince = nil
            UserDefaults.standard.set(usage, forKey: "adUsageSeconds")
        }
    }

    /// A natural break in the app (tab switch, player closed). Shows an ad if one is due.
    func adBreak() {
        guard !isPro, elapsed >= Self.intervalMinutes * 60 else { return }
        guard let ad = interstitial, let vc = Self.topViewController() else {
            preload()
            return
        }
        interstitial = nil
        ad.present(from: vc)
    }

    private func preload() {
        guard !isPro, canRequestAds, interstitial == nil, !loading else { return }
        loading = true
        InterstitialAd.load(with: Self.interstitialUnitID, request: Request()) { [weak self] ad, error in
            Task { @MainActor in
                guard let self else { return }
                self.loading = false
                if let error { print("Ad load failed: \(error.localizedDescription)") }
                ad?.fullScreenContentDelegate = self
                self.interstitial = ad
            }
        }
    }

    // MARK: FullScreenContentDelegate

    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Task { @MainActor in self.resetAndPreload() }
    }

    nonisolated func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Task { @MainActor in self.preload() }
    }

    private func resetAndPreload() {
        usage = 0
        activeSince = activeSince == nil ? nil : Date()
        UserDefaults.standard.set(usage, forKey: "adUsageSeconds")
        preload()
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var vc = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }
}
