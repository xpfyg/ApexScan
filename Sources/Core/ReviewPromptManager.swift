import Foundation
import StoreKit
import UIKit

/// Respectful, non-leading, Apple App Store Guideline 5.6.1 compliant rating prompt strategy.
/// - Strictly invokes Apple's native `SKStoreReviewController` / `AppStore.requestReview(in:)` directly.
/// - ZERO pre-gating ("Do you like this app?"), ZERO leading copy, ZERO incentives.
/// - Triggers only after genuine user value moments (1st successful export OR 2nd completed scan/ID sheet),
///   at most once per app version with a 60-day minimum cooldown.
@MainActor
public final class ReviewPromptManager {
    public static let shared = ReviewPromptManager()

    private let defaults: UserDefaults
    private let scansKey = "apexscan.review.completedScans"
    private let exportsKey = "apexscan.review.completedExports"
    private let lastVersionKey = "apexscan.review.lastPromptVersion"
    private let lastDateKey = "apexscan.review.lastPromptTimestamp"
    private let minCooldownSeconds: TimeInterval = 60 * 24 * 3600 // 60 days

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var completedScans: Int {
        defaults.integer(forKey: scansKey)
    }

    public var completedExports: Int {
        defaults.integer(forKey: exportsKey)
    }

    /// Record a completed scan save or A4 ID card sheet generation. Returns `true` if a native review prompt should fire.
    @discardableResult
    public func recordCompletedScan(now: Date = Date(), appVersion: String? = nil) -> Bool {
        let next = completedScans + 1
        defaults.set(next, forKey: scansKey)
        return evaluateAndMarkIfEligible(now: now, appVersion: appVersion)
    }

    /// Record a completed document export (PDF / Long Image / Word). Returns `true` if a native review prompt should fire.
    @discardableResult
    public func recordCompletedExport(now: Date = Date(), appVersion: String? = nil) -> Bool {
        let next = completedExports + 1
        defaults.set(next, forKey: exportsKey)
        return evaluateAndMarkIfEligible(now: now, appVersion: appVersion)
    }

    /// Evaluates eligibility: at least 1 export OR 2 saved scans, not yet prompted on this version, and >= 60 days since last prompt.
    public func evaluateAndMarkIfEligible(
        now: Date = Date(),
        appVersion: String? = nil,
        allowInUnitTests: Bool = false
    ) -> Bool {
        if !allowInUnitTests && Self.isAutomatedTestOrVerifyRun { return false }
        guard completedExports >= 1 || completedScans >= 2 else { return false }

        let resolvedVersion = appVersion ?? Self.currentAppVersion
        if let lastVer = defaults.string(forKey: lastVersionKey), lastVer == resolvedVersion {
            return false
        }
        let lastTs = defaults.double(forKey: lastDateKey)
        if lastTs > 0 && now.timeIntervalSince1970 - lastTs < minCooldownSeconds {
            return false
        }

        defaults.set(resolvedVersion, forKey: lastVersionKey)
        defaults.set(now.timeIntervalSince1970, forKey: lastDateKey)
        return true
    }

    /// Triggers Apple's native StoreKit in-app review sheet on the active foreground window scene.
    public func requestNativeReviewIfEligible(afterDelay seconds: TimeInterval = 1.35) {
        guard !Self.isAutomatedTestOrVerifyRun else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            Self.presentNativeSystemReviewPrompt()
        }
    }

    /// Presents Apple's native system review prompt immediately (used for both scheduled delight moments and user-initiated "Rate App").
    public static func presentNativeSystemReviewPrompt() {
        guard !isAutomatedTestOrVerifyRun else { return }
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
        if #available(iOS 18.0, *) {
            AppStore.requestReview(in: scene)
        } else {
            SKStoreReviewController.requestReview(in: scene)
        }
    }

    public static var currentAppVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private static var isAutomatedTestOrVerifyRun: Bool {
        let args = ProcessInfo.processInfo.arguments
        if args.contains(where: { $0.hasPrefix("--verify-") }) { return true }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return true }
        return false
    }
}
