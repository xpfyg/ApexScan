import SwiftUI

@main
struct ApexScanApp: App {
    @State private var store = DocumentStore()
    @Environment(\.scenePhase) private var scenePhase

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
