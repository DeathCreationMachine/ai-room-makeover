import AppTrackingTransparency
import Foundation
import SwiftUI
import UIKit

#if canImport(Appodeal)
import Appodeal
#endif

/// Appodeal ads for free users only: a banner on Home and Explore
/// (never during generation, never over the result), plus an
/// optional rewarded ad worth one credit, capped server-side.
/// Premium turns everything off. With the placeholder app key
/// nothing initializes and no tracking prompt is shown.
@MainActor
final class AdsManager: NSObject, ObservableObject {
    @Published private(set) var isInitialized = false
    @Published private(set) var bannerReady = false
    @Published private(set) var rewardedReady = false
    @Published var isPremium = false {
        didSet { if isPremium { hideBanner() } }
    }

    private var isStarted = false
    private var bannerVisible = false
    private var readinessTimer: Timer?
    var onRewardEarned: (() -> Void)?

    var adsEnabled: Bool { AppConfig.adsConfigured && !isPremium }

    func start() {
        guard !isStarted, AppConfig.adsConfigured, !isPremium else { return }
        isStarted = true
        Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !isPremium else { return }
            _ = await ATTrackingManager.requestTrackingAuthorization()
            initializeSDK()
        }
    }

    private func initializeSDK() {
        #if canImport(Appodeal)
        Appodeal.setInitializationDelegate(self)
        Appodeal.setRewardedVideoDelegate(self)
        Appodeal.initialize(withApiKey: AppConfig.appodealAppKey,
                            types: [.banner, .rewardedVideo])
        #else
        isInitialized = true
        #endif
        startReadinessPolling()
    }

    private func startReadinessPolling() {
        readinessTimer?.invalidate()
        var elapsed = 0
        readinessTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                elapsed += 3
                if !self.isInitialized && elapsed >= 12 { self.isInitialized = true }
                #if canImport(Appodeal)
                if self.adsEnabled && self.isInitialized {
                    self.bannerReady = Appodeal.isReadyForShow(with: .bannerBottom)
                    self.rewardedReady = Appodeal.isReadyForShow(with: .rewardedVideo)
                }
                #endif
                if elapsed >= 180 {
                    self.readinessTimer?.invalidate()
                    self.readinessTimer = nil
                }
            }
        }
    }

    private var rootViewController: UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?.rootViewController
    }

    func showBannerIfNeeded() {
        if adsEnabled, isStarted, !bannerReady, readinessTimer == nil {
            startReadinessPolling()
        }
        guard adsEnabled, isInitialized, bannerReady, !bannerVisible,
              let root = rootViewController else { return }
        #if canImport(Appodeal)
        Appodeal.showAd(.bannerBottom, rootViewController: root)
        bannerVisible = true
        #endif
    }

    func hideBanner() {
        guard bannerVisible else { return }
        #if canImport(Appodeal)
        Appodeal.hideBanner()
        #endif
        bannerVisible = false
    }

    func showRewarded(onEarned: @escaping () -> Void) {
        guard adsEnabled, rewardedReady, let root = rootViewController else { return }
        onRewardEarned = onEarned
        #if canImport(Appodeal)
        Appodeal.showAd(.rewardedVideo, rootViewController: root)
        #endif
    }
}

#if canImport(Appodeal)
extension AdsManager: AppodealInitializationDelegate {
    nonisolated func appodealSDKDidInitialize() {
        Task { @MainActor in isInitialized = true }
    }
}

extension AdsManager: AppodealRewardedVideoDelegate {
    nonisolated func rewardedVideoDidFinish(_ rewardAmount: Float, name rewardName: String?) {
        Task { @MainActor in
            let callback = onRewardEarned
            onRewardEarned = nil
            callback?()
        }
    }
}
#endif

/// Banner slot pinned above the tab bar on Home / Explore.
struct AdBannerSlot: View {
    @EnvironmentObject var ads: AdsManager

    var body: some View {
        if ads.adsEnabled {
            Color.clear
                .frame(height: 50)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
                .onAppear { ads.showBannerIfNeeded() }
                .onChange(of: ads.bannerReady) { _, ready in
                    if ready { ads.showBannerIfNeeded() }
                }
                .onDisappear { ads.hideBanner() }
        }
    }
}
