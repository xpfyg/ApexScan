import UIKit
import CoreHaptics

/// Tactile stationery haptics adhering to PureScan's Designer Motion & Haptic Spec.
@MainActor
public final class HapticsEngine {
    public static let shared = HapticsEngine()

    private var engine: CHHapticEngine?
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionGen = UISelectionFeedbackGenerator()
    private let notifyGen = UINotificationFeedbackGenerator()

    private init() {
        prepareEngine()
    }

    private func prepareEngine() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let eng = try CHHapticEngine()
            eng.playsHapticsOnly = true
            eng.resetHandler = { [weak self] in
                Task { @MainActor in self?.prepareEngine() }
            }
            try eng.start()
            self.engine = eng
        } catch {
            self.engine = nil
        }
    }

    /// Filter switch, main button tap, thumbnail page scrub.
    public func tick() {
        selectionGen.selectionChanged()
    }

    /// Gentle paper settle / card land.
    public func softTap() {
        softImpact.impactOccurred(intensity: 0.8)
    }

    /// Hold-to-compare press & release (light 0.6).
    public func comparePeek() {
        lightImpact.impactOccurred(intensity: 0.6)
    }

    /// Split curtain 0% / 100% boundary bump (light 0.4).
    public func boundaryBump() {
        lightImpact.impactOccurred(intensity: 0.4)
    }

    /// Laser sweep start (`soft`).
    public func laserStart() {
        softImpact.impactOccurred(intensity: 0.75)
    }

    /// Laser sweep finish (`light` 0.5).
    public func laserFinish() {
        lightImpact.impactOccurred(intensity: 0.5)
    }

    /// Camera shutter snap.
    public func shutterSnap() {
        playCustomPattern([
            (time: 0.0, intensity: 0.9, sharpness: 0.95),
            (time: 0.045, intensity: 0.45, sharpness: 0.7)
        ], fallback: { self.rigidImpact.impactOccurred() })
    }

    /// Signature Vermilion Seal impact: rigid 1.0 at landing + soft follow-through 80ms later.
    public func vermilionStamp() {
        rigidImpact.impactOccurred(intensity: 1.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.softImpact.impactOccurred(intensity: 0.75)
        }
    }

    /// Staple merge & export completion success.
    public func success() {
        notifyGen.notificationOccurred(.success)
    }

    public func stapleBind() {
        playCustomPattern([
            (time: 0.0, intensity: 0.75, sharpness: 0.85),
            (time: 0.06, intensity: 1.0, sharpness: 1.0)
        ], fallback: { self.notifyGen.notificationOccurred(.success) })
    }

    public func warning() {
        notifyGen.notificationOccurred(.warning)
    }

    private func playCustomPattern(_ taps: [(time: TimeInterval, intensity: Float, sharpness: Float)], fallback: () -> Void) {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, let engine else {
            fallback()
            return
        }
        do {
            let events = taps.map { tap in
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: tap.intensity),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: tap.sharpness)
                    ],
                    relativeTime: tap.time
                )
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: 0)
        } catch {
            fallback()
        }
    }
}
