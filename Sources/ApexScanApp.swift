import SwiftUI
import UIKit

@main
struct ApexScanApp: App {
    @State private var store = DocumentStore()
    @Environment(\.scenePhase) private var scenePhase
    private let fpsMonitor = FramePacingProbe()

    var body: some Scene {
        WindowGroup {
            ZStack {
                rootView
                    .environment(store)
                    .tint(DeskTheme.vermilion)

                // App Switcher Privacy Blur Shield (Red Line 3.1: never leak private scans in task switcher!)
                if scenePhase != .active {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .ignoresSafeArea()
                        .overlay(
                            VStack(spacing: 10) {
                                Image(systemName: "lock.shield.fill")
                                    .font(.system(size: 36))
                                    .foregroundStyle(DeskTheme.sage)
                                Text(L10n.tr("privacy_shield_active"))
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DeskTheme.inkSecondary)
                            }
                        )
                        .transition(.opacity)
                }
            }
            .preferredColorScheme(forcedColorScheme)
            .environment(\.dynamicTypeSize, forcedDynamicTypeSize)
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    store.lockVaultImmediately()
                }
            }
            .onAppear {
                // Only seed sample docs when explicitly launched with `--seed-demo` QA flag;
                // real users get a spotless, unpolluted desk on first launch (Red Line 3.3).
                if ProcessInfo.processInfo.arguments.contains("--seed-demo") {
                    store.seedRealisticDemoIfEmpty()
                }
                if ProcessInfo.processInfo.arguments.contains("--verify-fps-log") {
                    fpsMonitor.start(durationSeconds: 3.5)
                }
            }
        }
    }

    private var forcedColorScheme: ColorScheme? {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--verify-dark") { return .dark }
        if args.contains("--verify-light") { return .light }
        return nil
    }

    private var forcedDynamicTypeSize: DynamicTypeSize {
        ProcessInfo.processInfo.arguments.contains("--verify-large-type") ? .xxLarge : .large
    }

    @ViewBuilder
    private var rootView: some View {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--verify-editor"),
           let contract = store.documents.first(where: { $0.category == .contract }),
           let firstPage = contract.pages.first {
            PageEditorView(documentID: contract.id, page: firstPage, isFreshCapture: true)
        } else if args.contains("--verify-detail"),
                  let contract = store.documents.first(where: { $0.category == .contract }) {
            NavigationStack {
                DocumentDetailView(documentID: contract.id)
            }
        } else if args.contains("--verify-idstudio") {
            IDCardStudioView(onCreated: { _ in })
        } else {
            HomeDeskView()
        }
    }
}

/// Zero-overhead CADisplayLink frame pacing probe (activates only with `--verify-fps-log`).
/// Measures real hardware display refresh rate & delivered frame timing (60Hz on standard iPhone 16; up to 120Hz on ProMotion Pro models).
final class FramePacingProbe: NSObject {
    private var link: CADisplayLink?
    private var timestamps: [CFTimeInterval] = []
    private var startTime: CFTimeInterval = 0
    private var targetDuration: CFTimeInterval = 3.5

    func start(durationSeconds: CFTimeInterval) {
        stop()
        targetDuration = durationSeconds
        timestamps.removeAll(keepingCapacity: true)
        startTime = CACurrentMediaTime()
        let dl = CADisplayLink(target: self, selector: #selector(tick(_:)))
        dl.add(to: .main, forMode: .common)
        link = dl
    }

    @objc private func tick(_ dl: CADisplayLink) {
        timestamps.append(dl.timestamp)
        if CACurrentMediaTime() - startTime >= targetDuration {
            finishAndReport()
        }
    }

    private func finishAndReport() {
        stop()
        guard timestamps.count >= 5 else { return }
        let deltas = zip(timestamps.dropFirst(), timestamps).map { ($0 - $1) * 1000.0 }.sorted()
        let elapsed = timestamps.last! - timestamps.first!
        let avgFPS = Double(timestamps.count - 1) / max(elapsed, 0.001)
        let medMs = deltas[deltas.count / 2]
        let p95Ms = deltas[min(Int(Double(deltas.count) * 0.95), deltas.count - 1)]
        let maxHz = UIScreen.main.maximumFramesPerSecond
        let budgetMs = (1000.0 / Double(max(maxHz, 60))) * 1.25
        let dropped = deltas.filter { $0 > budgetMs }.count

        // Warmed steady-state window (excluding initial 0.50s cold-start launch frames)
        let warmStart = timestamps.first! + 0.50
        let warmTs = timestamps.filter { $0 >= warmStart }
        var warmSummary = ""
        if warmTs.count >= 5 {
            let warmDeltas = zip(warmTs.dropFirst(), warmTs).map { ($0 - $1) * 1000.0 }.sorted()
            let warmElapsed = warmTs.last! - warmTs.first!
            let warmFPS = Double(warmTs.count - 1) / max(warmElapsed, 0.001)
            let warmMed = warmDeltas[warmDeltas.count / 2]
            let warmP95 = warmDeltas[min(Int(Double(warmDeltas.count) * 0.95), warmDeltas.count - 1)]
            let warmDropped = warmDeltas.filter { $0 > budgetMs }.count
            warmSummary = String(
                format: "\n[FPS_PROBE_WARM] frames=%d | elapsed=%.2fs | avgFPS=%.2f | medianFrame=%.2fms | p95Frame=%.2fms | overBudgetFrames=%d",
                warmTs.count, warmElapsed, warmFPS, warmMed, warmP95, warmDropped
            )
        }

        let report = String(
            format: "[FPS_PROBE] maxDisplayHz=%dHz | frames=%d | elapsed=%.2fs | avgFPS=%.2f | medianFrame=%.2fms | p95Frame=%.2fms | overBudgetFrames=%d%@",
            maxHz, timestamps.count, elapsed, avgFPS, medMs, p95Ms, dropped, warmSummary
        )
        print(report)
        let outURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("fps_probe_report.txt")
        try? report.write(to: outURL, atomically: true, encoding: .utf8)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }
}
