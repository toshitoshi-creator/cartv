import GoogleMobileAds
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

    /// AdMob interstitial ad unit ID. This is Google's TEST ID:
    /// replace it with your own before release (and GADApplicationIdentifier in project.yml).
    static let interstitialUnitID = "ca-app-pub-3940256099942544/4411468910"

    var isPro = false
    private var interstitial: InterstitialAd?
    private var loading = false
    private var started = false
    private var usage: TimeInterval = UserDefaults.standard.double(forKey: "adUsageSeconds")
    private var activeSince: Date?

    private var elapsed: TimeInterval {
        usage + (activeSince.map { Date().timeIntervalSince($0) } ?? 0)
    }

    func start() {
        guard !started else { return }
        started = true
        MobileAds.shared.start()
        preload()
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
        guard !isPro, interstitial == nil, !loading else { return }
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
