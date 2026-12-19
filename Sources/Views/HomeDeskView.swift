import SwiftUI
import PhotosUI
import LocalAuthentication

/// Designer Spec §2 Home Desk ("暖纸墨韵 · 实体办公桌"):
/// - Ultra-clean editorial header ("ApexScan" + single sage privacy shield button, zero bloat)
/// - Subtitle telemetry ("N 份文档 · M 页 · 🔒 全部仅存本机")
/// - Full-text OCR search with matched line highlighting
/// - Matched-geometry category pills with right-edge fade mask
/// - 2-column tactile physical paper stacks + dashed "+ 新扫描" placeholder card (< 6 docs)
/// - Long-press multi-select morphing floating dock (Merge with custom title / Batch Export / Delete)
/// - Scroll-direction-aware floating capture dock (3 vertically centered controls)
/// - Instant background Face ID vault auto-relock
public struct HomeDeskView: View {
    @Environment(DocumentStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var rawTypeScale: CGFloat = 1.0

    private var typeScale: CGFloat { min(max(rawTypeScale, 0.95), 1.32) }

    @Namespace private var categoryNS

    @State private var showCameraScanner: Bool = false
    @State private var showIDCardStudio: Bool = false
    @State private var showPrivacySheet: Bool = false
    @State private var showVaultImportSheet: Bool = false
    @State private var vaultImportSelection: Set<UUID> = []
    @State private var photoPickerItems: [PhotosPickerItem] = []

    @State private var isSelectionMode: Bool = false
    @State private var selectedDocIDs: Set<UUID> = []
    @State private var showMergeTitleAlert: Bool = false
    @State private var mergeTitleDraft: String = ""
    @State private var batchShareURL: URL? = nil
    @State private var showBatchShareSheet: Bool = false

    @State private var navigationPath: [UUID] = []
    @State private var freshCapturedEditorTarget: FreshEditTarget? = nil

    // Entrance, card press & scroll-hide dock animation states
    @State private var hasAppeared: Bool = false
    @State private var pressedCardID: UUID? = nil
    @State private var isDockHidden: Bool = false
    @State private var lastScrollOffsetY: CGFloat = 0
    @State private var dropAnimatingDocID: UUID? = nil

    private struct FreshEditTarget: Identifiable {
        let id = UUID()
        let documentID: UUID
        let page: ScanPage
    }

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    public init() {}

    public var body: some View {
        @Bindable var bindableStore = store

        NavigationStack(path: $navigationPath) {
            ZStack(alignment: .bottom) {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            // 1. Clean 52pt Editorial Title Row + Single Sage Shield Button
                            headerRow
                                .opacity(hasAppeared || reduceMotion ? 1 : 0)
                                .animation(.easeOut(duration: 0.2), value: hasAppeared)

                            // 2. Subtitle: "N docs · M pages · 🔒 Privacy Protected"
                            subtitleRow
                                .padding(.top, 2)
                                .opacity(hasAppeared || reduceMotion ? 1 : 0)
                                .animation(.easeOut(duration: 0.22), value: hasAppeared)

                            // 3. 44pt Borderless subtleSurface Search Bar
                            searchBar(query: $bindableStore.searchQuery)
                                .padding(.top, 16)
                                .opacity(hasAppeared || reduceMotion ? 1 : 0)
                                .animation(.easeOut(duration: 0.22).delay(reduceMotion ? 0 : 0.08), value: hasAppeared)

                            // 4. 34pt Category Pills with Matched-Geometry Indicator & Right-Edge Fade
                            categoryStrip
                                .padding(.top, 14)
                                .opacity(hasAppeared || reduceMotion ? 1 : 0)
                                .animation(.easeOut(duration: 0.22).delay(reduceMotion ? 0 : 0.08), value: hasAppeared)

                            // 5. Vault Gate / Unlocked Vault Controls / Empty Desk / 2-Column Tactile Paper Stacks
                            Group {
                                if store.selectedCategory == .vault && !store.isVaultUnlocked {
                                    vaultLockedView
                                } else if store.selectedCategory == .vault && store.isVaultUnlocked {
                                    VStack(spacing: 14) {
                                        vaultUnlockedActionBar
                                        if store.filteredDocuments.isEmpty {
                                            if !store.searchQuery.isEmpty {
                                                emptySearchView
                                            } else {
                                                vaultEmptyUnlockedView
                                            }
                                        } else {
                                            documentGrid
                                        }
                                    }
                                } else if store.filteredDocuments.isEmpty && !store.searchQuery.isEmpty {
                                    emptySearchView
                                } else if store.documents.isEmpty {
                                    emptyFreshDeskView
                                } else {
                                    documentGrid
                                }
                            }
                            .padding(.top, 20)

                            // Generous bottom clearance >= 72 dock + 12 dock padding + 34 safe area + 40 daylight
                            Color.clear
                                .frame(height: 156)
                            Color.clear
                                .frame(height: 1)
                                .id("HOME_BOTTOM_ANCHOR")
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                    }
                    .clipped()
                    .modifier(ScrollDirectionDockModifier(
                        isSelectionMode: isSelectionMode || ProcessInfo.processInfo.arguments.contains("--verify-scroll-bottom"),
                        isDockHidden: $isDockHidden
                    ))
                    .onAppear {
                        let args = ProcessInfo.processInfo.arguments
                        if args.contains("--verify-scroll-bottom") {
                            isDockHidden = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                                withAnimation(.easeOut(duration: 0.28)) {
                                    scrollProxy.scrollTo("HOME_BOTTOM_ANCHOR", anchor: .bottom)
                                }
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                scrollProxy.scrollTo("HOME_BOTTOM_ANCHOR", anchor: .bottom)
                            }
                        } else if args.contains("--verify-drop-demo") {
                            // 1. Drop a brand-new scanned document onto the desk (t=1.5s)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                let freshImg = ScanImageEngine.shared.generateRealisticSampleScan(
                                    includePerspectiveDesk: false,
                                    includeHardHandShadow: false,
                                    includeBleedThrough: false,
                                    title: "Q4 Architecture Brief"
                                )
                                let freshDoc = store.createDocument(
                                    from: [freshImg],
                                    title: "Q4 Architecture Brief",
                                    category: .study,
                                    autoDetectQuad: false,
                                    defaultFilter: .ultraHD
                                )
                                triggerCardDropLanding(for: freshDoc.id)
                            }
                            // 2. Enter multi-select (t=3.0s)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                                withAnimation(DeskTheme.snappySpring) {
                                    isSelectionMode = true
                                    selectedDocIDs = Set(store.documents.prefix(2).map(\.id))
                                }
                            }
                            // 3. Staple-merge selected documents into a multi-page stack (t=4.2s)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) {
                                performStapleMerge()
                            }
                        }
                    }
                }
                .background(DeskTheme.paperCanvas.ignoresSafeArea())

                // Floating Capture Dock OR Multi-Select Action Bar
                if isSelectionMode {
                    multiSelectActionDock
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    floatingCaptureDock
                        .offset(y: isDockHidden ? 116 : (hasAppeared || reduceMotion ? 0 : 30))
                        .opacity(isDockHidden ? 0 : (hasAppeared || reduceMotion ? 1 : 0))
                        .animation(DeskTheme.gentleSpring.delay(hasAppeared ? 0 : (reduceMotion ? 0 : 0.28)), value: hasAppeared)
                        .animation(.easeOut(duration: 0.22), value: isDockHidden)
                }
            }
            .navigationDestination(for: UUID.self) { docID in
                DocumentDetailView(documentID: docID)
            }
            .fullScreenCover(isPresented: $showCameraScanner) {
                DocumentCameraScannerView(
                    onScanComplete: { images in
                        showCameraScanner = false
                        guard !images.isEmpty else { return }
                        let inUnlockedVault = (store.selectedCategory == .vault && store.isVaultUnlocked)
                        let doc = store.createDocument(
                            from: images,
                            category: .contract,
                            isLocked: inUnlockedVault,
                            autoDetectQuad: false,
                            defaultFilter: .ultraHD
                        )
                        if let first = doc.pages.first {
                            freshCapturedEditorTarget = FreshEditTarget(documentID: doc.id, page: first)
                        }
                    },
                    onCancel: { showCameraScanner = false }
                )
                .ignoresSafeArea()
            }
            .fullScreenCover(item: $freshCapturedEditorTarget) { target in
                PageEditorView(documentID: target.documentID, page: target.page, isFreshCapture: true) {
                    triggerCardDropLanding(for: target.documentID)
                }
            }
            .sheet(isPresented: $showIDCardStudio) {
                IDCardStudioView(defaultLockToVault: store.selectedCategory == .vault && store.isVaultUnlocked) { doc in
                    triggerCardDropLanding(for: doc.id)
                    navigationPath.append(doc.id)
                }
            }
            .sheet(isPresented: $showVaultImportSheet) {
                vaultImportSheet
            }
            .sheet(isPresented: $showPrivacySheet) {
                privacyManifestoSheet
            }
            .sheet(isPresented: $showBatchShareSheet) {
                if let batchShareURL {
                    HomeActivityShareSheet(items: [batchShareURL])
                }
            }
            .alert(L10n.tr("home_merge_title"), isPresented: $showMergeTitleAlert) {
                TextField(L10n.tr("home_merge_placeholder"), text: $mergeTitleDraft)
                Button(L10n.tr("home_cancel"), role: .cancel) {}
                Button(L10n.tr("home_merge_confirm")) { performStapleMerge() }
            } message: {
                Text(L10n.fmt("home_merge_msg_fmt", selectedDocIDs.count))
            }
            .onChange(of: photoPickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    var loaded: [UIImage] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            loaded.append(img)
                        }
                    }
                    await MainActor.run {
                        photoPickerItems = []
                        guard !loaded.isEmpty else { return }
                        let inUnlockedVault = (store.selectedCategory == .vault && store.isVaultUnlocked)
                        let doc = store.createDocument(
                            from: loaded,
                            category: .contract,
                            isLocked: inUnlockedVault,
                            autoDetectQuad: true,
                            defaultFilter: .ultraHD
                        )
                        if let first = doc.pages.first {
                            freshCapturedEditorTarget = FreshEditTarget(documentID: doc.id, page: first)
                        }
                    }
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    store.lockVaultImmediately()
                }
            }
            .onAppear {
                if !hasAppeared {
                    hasAppeared = true
                }
                if ProcessInfo.processInfo.arguments.contains("--verify-multiselect") {
                    isSelectionMode = true
                    selectedDocIDs = Set(store.documents.prefix(2).map(\.id))
                } else if ProcessInfo.processInfo.arguments.contains("--verify-vault-unlocked") {
                    store.selectedCategory = .vault
                    store.isVaultUnlocked = true
                } else if ProcessInfo.processInfo.arguments.contains("--verify-vault-picker") {
                    store.selectedCategory = .vault
                    store.isVaultUnlocked = true
                    showVaultImportSheet = true
                } else if ProcessInfo.processInfo.arguments.contains("--verify-about") {
                    showPrivacySheet = true
                }
            }
        }
    }

    // MARK: - Editorial Header & Subtitle (Designer Spec §2.2)

    private var headerRow: some View {
        HStack(alignment: .center) {
            Text("ApexScan")
                .font(.system(size: 30 * typeScale, weight: .heavy))
                .foregroundStyle(DeskTheme.inkPrimary)
                .minimumScaleFactor(0.85)
                .lineLimit(1)

            Spacer()

            if isSelectionMode {
                Button(L10n.tr("home_done")) {
                    HapticsEngine.shared.tick()
                    withAnimation(DeskTheme.snappySpring) {
                        isSelectionMode = false
                        selectedDocIDs.removeAll()
                    }
                }
                .font(.system(size: 15 * typeScale, weight: .semibold))
                .foregroundStyle(DeskTheme.vermilion)
                .frame(minWidth: 44, minHeight: 44)
            } else {
                HStack(spacing: 6) {
                    Button {
                        HapticsEngine.shared.tick()
                        showPrivacySheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left.forwardslash.chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(DeskTheme.vermilion)
                            Text(L10n.tr("home_about_oss_pill"))
                                .font(.system(size: 12 * min(typeScale, 1.15), weight: .semibold))
                                .foregroundStyle(DeskTheme.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(DeskTheme.subtleSurface, in: Capsule())
                        .overlay(Capsule().strokeBorder(DeskTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                    .accessibilityLabel(L10n.tr("opensource_card_title"))

                    Button {
                        HapticsEngine.shared.tick()
                        showPrivacySheet = true
                    } label: {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DeskTheme.sage)
                            .frame(width: 36, height: 36)
                            .background(DeskTheme.sage.opacity(0.12), in: Circle())
                            .frame(width: 40, height: 44)
                    }
                    .accessibilityLabel(L10n.tr("home_privacy_a11y"))
                }
            }
        }
        .frame(minHeight: 52)
    }

    private var subtitleRow: some View {
        HStack(spacing: 4) {
            Text(L10n.fmt("home_stats_fmt", store.documents.count, store.totalPagesCount))
                .monospacedDigit()
                .contentTransition(.numericText())
            Image(systemName: "lock.fill")
                .font(.system(size: 10 * typeScale, weight: .semibold))
                .foregroundStyle(DeskTheme.sage)
            Text(L10n.tr("home_local_only"))
        }
        .font(.system(size: 13 * typeScale, weight: .regular))
        .foregroundStyle(DeskTheme.inkSecondary)
        .lineLimit(2)
        .minimumScaleFactor(0.9)
    }

    // MARK: - Search & Category Strip (Designer Spec §2.3)

    private func searchBar(query: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(DeskTheme.inkTertiary)
            TextField(L10n.tr("home_search_placeholder"), text: query)
                .font(.system(size: 15 * typeScale))
                .foregroundStyle(DeskTheme.inkPrimary)
            if !query.wrappedValue.isEmpty {
                Button {
                    query.wrappedValue = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DeskTheme.inkTertiary)
                        .frame(width: 32, height: 32)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: max(44, 42 * typeScale))
        .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(DocumentCategory.allCases) { cat in
                    let active = store.selectedCategory == cat
                    let count = store.count(for: cat)
                    Button {
                        HapticsEngine.shared.tick()
                        selectCategory(cat)
                    } label: {
                        HStack(spacing: 5) {
                            Text(cat.localizedTitle)
                                .font(.system(size: 13 * typeScale, weight: .semibold))
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 12 * typeScale, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(active ? DeskTheme.paperCanvas.opacity(0.75) : DeskTheme.inkTertiary)
                            }
                        }
                        .foregroundStyle(active ? DeskTheme.paperCanvas : DeskTheme.inkPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: max(34, 32 * typeScale))
                        .background {
                            if active {
                                Capsule()
                                    .fill(DeskTheme.inkPrimary)
                                    .matchedGeometryEffect(id: "ActiveCategoryPill", in: categoryNS)
                            } else {
                                Capsule()
                                    .fill(DeskTheme.cardSurface)
                                    .overlay(Capsule().strokeBorder(DeskTheme.hairline, lineWidth: 1))
                            }
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            .padding(.trailing, 18)
        }
        .padding(.horizontal, -20)
        .mask(
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 24)
            }
        )
    }

    // MARK: - 2-Column Tactile Paper Stack Grid + Dashed "+ 新扫描" Card

    private var documentGrid: some View {
        let docs = store.filteredDocuments
        return LazyVGrid(columns: columns, spacing: 14) {
            ForEach(Array(docs.enumerated()), id: \.element.id) { idx, doc in
                let cover = doc.pages.first.flatMap { store.loadImage(filename: $0.processedImageFilename) }
                let isDropping = dropAnimatingDocID == doc.id

                PaperStackCard(
                    document: doc,
                    coverImage: cover,
                    searchHighlightLine: doc.matchingOCRLine(for: store.searchQuery),
                    searchQuery: store.searchQuery,
                    isSelected: selectedDocIDs.contains(doc.id),
                    isSelectionMode: isSelectionMode,
                    isPressed: pressedCardID == doc.id
                )
                .scaleEffect(isDropping && !reduceMotion ? 1.06 : (hasAppeared || reduceMotion ? 1.0 : 0.98))
                .offset(y: isDropping && !reduceMotion ? -34 : (hasAppeared || reduceMotion ? 0 : 16))
                .rotationEffect(.degrees(isDropping && !reduceMotion ? -3.0 : 0))
                .opacity(hasAppeared || reduceMotion ? 1 : 0)
                .animation(
                    isDropping ? DeskTheme.stampSpring : DeskTheme.gentleSpring.delay(reduceMotion ? 0 : Double(min(idx, 7)) * 0.04),
                    value: hasAppeared
                )
                .animation(DeskTheme.stampSpring, value: isDropping)
                .onTapGesture {
                    if isSelectionMode {
                        HapticsEngine.shared.tick()
                        toggleSelection(doc.id)
                    } else {
                        HapticsEngine.shared.tick()
                        navigationPath.append(doc.id)
                    }
                }
                .onLongPressGesture(minimumDuration: 0.35, pressing: { pressing in
                    pressedCardID = pressing ? doc.id : nil
                }, perform: {
                    HapticsEngine.shared.softTap()
                    withAnimation(DeskTheme.snappySpring) {
                        isSelectionMode = true
                        isDockHidden = false
                        selectedDocIDs.insert(doc.id)
                    }
                })
                .contextMenu {
                    Button {
                        HapticsEngine.shared.tick()
                        withAnimation(DeskTheme.snappySpring) {
                            isSelectionMode = true
                            selectedDocIDs.insert(doc.id)
                        }
                    } label: {
                        Label(L10n.tr("home_ctx_select"), systemImage: "checkmark.circle")
                    }
                    Button {
                        store.togglePin(id: doc.id)
                    } label: {
                        Label(doc.isPinned ? L10n.tr("home_ctx_unpin") : L10n.tr("home_ctx_pin"), systemImage: doc.isPinned ? "pin.slash" : "pin")
                    }
                    Button {
                        store.toggleLock(id: doc.id)
                    } label: {
                        Label(doc.isLocked ? L10n.tr("home_ctx_unlock") : L10n.tr("home_ctx_lock"), systemImage: "lock.shield")
                    }
                    Divider()
                    Button(role: .destructive) {
                        HapticsEngine.shared.warning()
                        withAnimation(DeskTheme.gentleSpring) {
                            store.deleteDocument(id: doc.id)
                        }
                    } label: {
                        Label(L10n.tr("home_ctx_delete"), systemImage: "trash")
                    }
                }
            }

            // Dashed "+ 新扫描" Placeholder Card when < 6 docs (Designer Spec §2.4)
            if docs.count < 6 && store.searchQuery.isEmpty && !isSelectionMode && store.selectedCategory != .vault {
                newScanPlaceholderCard
            }
        }
        .animation(DeskTheme.gentleSpring, value: store.selectedCategory)
    }

    private var newScanPlaceholderCard: some View {
        Button {
            triggerScanAction()
        } label: {
            VStack(spacing: 10) {
                Spacer()
                Image(systemName: "doc.viewfinder")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(DeskTheme.inkTertiary)
                Text(L10n.tr("home_new_scan"))
                    .font(.system(size: 13 * typeScale, weight: .medium))
                    .foregroundStyle(DeskTheme.inkSecondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(3.0 / 4.85, contentMode: .fit)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(DeskTheme.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 72pt Floating Capture Dock (Designer Spec §2.5: Vertically Centered!)

    private var floatingCaptureDock: some View {
        HStack(spacing: 0) {
            Button {
                HapticsEngine.shared.tick()
                showIDCardStudio = true
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "person.text.rectangle")
                        .font(.system(size: 21, weight: .regular))
                    Text(L10n.tr("home_dock_id"))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(DeskTheme.inkPrimary)
                .frame(width: 64, height: 56)
            }

            Spacer(minLength: 8)

            // Center 180 × 56 Vermilion Gradient Primary Scan Button
            Button {
                triggerScanAction()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 21, weight: .semibold))
                    Text(L10n.tr("home_dock_scan"))
                        .font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(width: 180, height: 56)
                .background(
                    Capsule()
                        .fill(DeskTheme.vermilionGradient)
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: DeskTheme.vermilion.opacity(0.35), radius: 10, y: 4)
                )
            }
            .buttonStyle(DockScaleButtonStyle())

            Spacer(minLength: 8)

            PhotosPicker(selection: $photoPickerItems, maxSelectionCount: 20, matching: .images) {
                VStack(spacing: 3) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 21, weight: .regular))
                    Text(L10n.tr("home_dock_album"))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(DeskTheme.inkPrimary)
                .frame(width: 64, height: 56)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 72)
        .background(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(.regularMaterial)
                .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))
                .shadow(color: Color(red: 0.115, green: 0.105, blue: 0.095).opacity(0.14), radius: 22, y: 10)
        )
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    // MARK: - Multi-Select Morphed Action Dock (Merge / Batch Export / Delete)

    private var multiSelectActionDock: some View {
        HStack(spacing: 12) {
            Button {
                let firstTitle = store.documents.first(where: { selectedDocIDs.contains($0.id) })?.title ?? L10n.tr("default_doc_prefix_scan")
                mergeTitleDraft = L10n.fmt("default_merged_short_fmt", firstTitle)
                showMergeTitleAlert = true
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 19, weight: .semibold))
                    Text(L10n.tr("home_merge_btn"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(selectedDocIDs.count >= 2 ? DeskTheme.vermilion : DeskTheme.inkTertiary)
                .frame(maxWidth: .infinity, minHeight: 52)
            }
            .disabled(selectedDocIDs.count < 2)

            Button {
                let targetLock = store.selectedCategory != .vault
                HapticsEngine.shared.success()
                withAnimation(DeskTheme.snappySpring) {
                    store.setLocked(ids: Array(selectedDocIDs), locked: targetLock)
                    selectedDocIDs.removeAll()
                    isSelectionMode = false
                }
            } label: {
                let inVault = store.selectedCategory == .vault
                VStack(spacing: 3) {
                    Image(systemName: inVault ? "lock.open" : "lock.shield")
                        .font(.system(size: 19, weight: .semibold))
                    Text(L10n.tr(inVault ? "vault_batch_remove" : "vault_batch_move"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(selectedDocIDs.isEmpty ? DeskTheme.inkTertiary : DeskTheme.sage)
                .frame(maxWidth: .infinity, minHeight: 52)
            }
            .disabled(selectedDocIDs.isEmpty)

            Button {
                exportSelectedBatchPDF()
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 19, weight: .semibold))
                    Text(L10n.fmt("home_export_count_fmt", selectedDocIDs.count))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(selectedDocIDs.isEmpty ? DeskTheme.inkTertiary : DeskTheme.inkPrimary)
                .frame(maxWidth: .infinity, minHeight: 52)
            }
            .disabled(selectedDocIDs.isEmpty)

            Button {
                HapticsEngine.shared.warning()
                withAnimation(DeskTheme.gentleSpring) {
                    for id in selectedDocIDs { store.deleteDocument(id: id) }
                    selectedDocIDs.removeAll()
                    isSelectionMode = false
                }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "trash")
                        .font(.system(size: 19, weight: .semibold))
                    Text(L10n.tr("home_delete"))
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(selectedDocIDs.isEmpty ? DeskTheme.inkTertiary : DeskTheme.vermilion)
                .frame(maxWidth: .infinity, minHeight: 52)
            }
            .disabled(selectedDocIDs.isEmpty)
        }
        .padding(.horizontal, 16)
        .frame(height: 72)
        .background(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(DeskTheme.cardSurface)
                .overlay(RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))
                .paperElevation()
        )
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    // MARK: - Empty States & Privacy Sheet

    private var emptyFreshDeskView: some View {
        VStack(spacing: 14) {
            OrigamiBirdShape()
                .fill(DeskTheme.vermilion.opacity(0.28))
                .frame(width: 52, height: 46)
            Text(L10n.tr("home_empty_title"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Text(L10n.tr("home_empty_desc"))
                .font(.system(size: 14))
                .foregroundStyle(DeskTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            Button(L10n.tr("home_try_sample")) {
                HapticsEngine.shared.tick()
                store.seedRealisticDemoIfEmpty()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DeskTheme.vermilion)
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .padding(.horizontal, 20)
        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))
    }

    private var emptySearchView: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 36))
                .foregroundStyle(DeskTheme.inkTertiary)
            Text(L10n.fmt("home_search_empty_fmt", store.searchQuery))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Text(L10n.tr("home_search_empty_sub"))
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var vaultUnlockedActionBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.open.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(DeskTheme.sage)
            Text(L10n.fmt("vault_unlocked_count_fmt", store.count(for: .vault)))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DeskTheme.inkPrimary)
            Spacer()
            Button {
                HapticsEngine.shared.tick()
                vaultImportSelection.removeAll()
                showVaultImportSheet = true
            } label: {
                Label(L10n.tr("vault_add_btn"), systemImage: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(DeskTheme.sage, in: Capsule())
            }
            Button {
                HapticsEngine.shared.tick()
                withAnimation(DeskTheme.snappySpring) {
                    store.lockVaultImmediately()
                }
            } label: {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DeskTheme.inkSecondary)
                    .frame(width: 32, height: 32)
                    .background(DeskTheme.subtleSurface, in: Circle())
            }
            .accessibilityLabel(L10n.tr("vault_lock_now"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DeskTheme.sage.opacity(0.28), lineWidth: 1))
    }

    private var vaultEmptyUnlockedView: some View {
        let unlockedCount = store.unlockedDocuments.count
        return VStack(spacing: 14) {
            Image(systemName: "lock.open.fill")
                .font(.system(size: 40))
                .foregroundStyle(DeskTheme.sage)
            Text(L10n.tr("vault_empty_title"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Text(L10n.tr("vault_empty_desc"))
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            VStack(spacing: 10) {
                Button {
                    HapticsEngine.shared.tick()
                    vaultImportSelection.removeAll()
                    showVaultImportSheet = true
                } label: {
                    Label(
                        unlockedCount > 0
                            ? L10n.fmt("vault_import_existing_fmt", unlockedCount)
                            : L10n.tr("vault_import_existing"),
                        systemImage: "folder.badge.plus"
                    )
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(DeskTheme.sage, in: Capsule())
                }

                Button {
                    triggerScanAction()
                } label: {
                    Label(L10n.tr("vault_scan_direct"), systemImage: "camera.viewfinder")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DeskTheme.vermilion)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(DeskTheme.vermilionTint, in: Capsule())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 12)
        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))
    }

    private var vaultImportSheet: some View {
        let candidates = store.unlockedDocuments
        return NavigationStack {
            Group {
                if candidates.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 40))
                            .foregroundStyle(DeskTheme.inkTertiary)
                        Text(L10n.tr("vault_picker_empty_title"))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DeskTheme.inkPrimary)
                        Text(L10n.tr("vault_picker_empty_desc"))
                            .font(.system(size: 13))
                            .foregroundStyle(DeskTheme.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                        Button {
                            showVaultImportSheet = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                triggerScanAction()
                            }
                        } label: {
                            Label(L10n.tr("vault_scan_direct"), systemImage: "camera.viewfinder")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 22)
                                .frame(height: 44)
                                .background(DeskTheme.vermilionGradient, in: Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 0) {
                        List {
                            ForEach(candidates) { doc in
                                let picked = vaultImportSelection.contains(doc.id)
                                Button {
                                    HapticsEngine.shared.tick()
                                    if picked { vaultImportSelection.remove(doc.id) } else { vaultImportSelection.insert(doc.id) }
                                } label: {
                                    HStack(spacing: 12) {
                                        if let cover = doc.pages.first.flatMap({ store.loadImage(filename: $0.processedImageFilename) }) {
                                            Image(uiImage: cover)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 44, height: 58)
                                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 0.6))
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(doc.title)
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(DeskTheme.inkPrimary)
                                                .lineLimit(1)
                                            Text("\(doc.category.localizedTitle) · \(L10n.fmt("page_count_fmt", doc.pageCount))")
                                                .font(.system(size: 12))
                                                .foregroundStyle(DeskTheme.inkSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 22))
                                            .foregroundStyle(picked ? DeskTheme.sage : DeskTheme.inkTertiary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .listStyle(.insetGrouped)

                        Button {
                            HapticsEngine.shared.success()
                            store.setLocked(ids: Array(vaultImportSelection), locked: true)
                            vaultImportSelection.removeAll()
                            showVaultImportSheet = false
                        } label: {
                            Text(L10n.fmt("vault_picker_confirm_fmt", vaultImportSelection.count))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    vaultImportSelection.isEmpty ? AnyShapeStyle(DeskTheme.inkTertiary.opacity(0.4)) : AnyShapeStyle(DeskTheme.sage),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                        }
                        .disabled(vaultImportSelection.isEmpty)
                        .padding(16)
                        .background(DeskTheme.paperCanvas)
                    }
                }
            }
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle(L10n.tr("vault_picker_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.tr("home_cancel")) { showVaultImportSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(24)
    }

    private var vaultLockedView: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 44))
                .foregroundStyle(DeskTheme.sage)
            Text(L10n.tr("vault_locked_title"))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Text(L10n.tr("vault_locked_desc"))
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Button {
                authenticateVault()
            } label: {
                Label(L10n.tr("vault_unlock_btn"), systemImage: "faceid")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 22)
                    .frame(height: 46)
                    .background(DeskTheme.sage, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var privacyManifestoSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Dedicated About Open-Source Project Card (Front & Center)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.left.forwardslash.chevron.right")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(DeskTheme.vermilion)
                            Text(L10n.tr("opensource_card_title"))
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(DeskTheme.inkPrimary)
                            Spacer()
                            Text("MIT")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(DeskTheme.sage)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(DeskTheme.sage.opacity(0.14), in: Capsule())
                        }

                        Text(L10n.tr("opensource_card_desc"))
                            .font(.system(size: 13))
                            .foregroundStyle(DeskTheme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let repoURL = URL(string: "https://github.com/xpfyg/ApexScan") {
                            Link(destination: repoURL) {
                                HStack(spacing: 8) {
                                    Image(systemName: "globe")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DeskTheme.vermilion)
                                    Text("github.com/xpfyg/ApexScan")
                                        .font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(DeskTheme.inkTertiary)
                                }
                                .foregroundStyle(DeskTheme.inkPrimary)
                                .padding(.horizontal, 12)
                                .frame(height: 44)
                                .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        if let issuesURL = URL(string: "https://github.com/xpfyg/ApexScan/issues") {
                            Link(destination: issuesURL) {
                                HStack(spacing: 8) {
                                    Image(systemName: "bubble.left.and.exclamationmark.bubble.right")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DeskTheme.sage)
                                    Text(L10n.tr("opensource_issues_btn"))
                                        .font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(DeskTheme.inkTertiary)
                                }
                                .foregroundStyle(DeskTheme.inkPrimary)
                                .padding(.horizontal, 12)
                                .frame(height: 44)
                                .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        if let privacyURL = URL(string: "https://github.com/xpfyg/ApexScan/blob/main/PRIVACY.md") {
                            Link(destination: privacyURL) {
                                HStack(spacing: 8) {
                                    Image(systemName: "hand.raised.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DeskTheme.inkSecondary)
                                    Text(L10n.tr("opensource_privacy_btn"))
                                        .font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(DeskTheme.inkTertiary)
                                }
                                .foregroundStyle(DeskTheme.inkPrimary)
                                .padding(.horizontal, 12)
                                .frame(height: 44)
                                .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }

                        Button {
                            HapticsEngine.shared.tick()
                            ReviewPromptManager.presentNativeSystemReviewPrompt()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "star.bubble")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(DeskTheme.vermilion)
                                Text(L10n.tr("opensource_rate_btn"))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(DeskTheme.inkPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(DeskTheme.inkTertiary)
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // 2. Product Principles & Privacy Highlights
                    HStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(DeskTheme.sage)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.tr("manifest_hero_title"))
                                .font(.system(size: 16, weight: .semibold))
                            Text(L10n.tr("manifest_hero_sub"))
                                .font(.system(size: 12))
                                .foregroundStyle(DeskTheme.inkSecondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        manifestRow(icon: "wand.and.stars", title: L10n.tr("manifest_r1_t"), desc: L10n.tr("manifest_r1_d"))
                        manifestRow(icon: "cpu", title: L10n.tr("manifest_r2_t"), desc: L10n.tr("manifest_r2_d"))
                        manifestRow(icon: "nosign", title: L10n.tr("manifest_r3_t"), desc: L10n.tr("manifest_r3_d"))
                        manifestRow(icon: "lock.fill", title: L10n.tr("manifest_r4_t"), desc: L10n.tr("manifest_r4_d"))
                        manifestRow(icon: "sparkles", title: L10n.tr("manifest_r5_t"), desc: L10n.tr("manifest_r5_d"))
                    }
                    .padding(16)
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.5"
                    Text("ApexScan v\(ver) · MIT License")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(DeskTheme.inkTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)
                }
                .padding(20)
            }
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle(L10n.tr("manifest_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("home_ok")) { showPrivacySheet = false }
                }
            }
        }
        .presentationDetents([.large, .medium])
        .presentationCornerRadius(24)
    }

    private func manifestRow(icon: String, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DeskTheme.vermilion)
                .frame(width: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DeskTheme.inkPrimary)
                Text(desc)
                    .font(.system(size: 12))
                    .foregroundStyle(DeskTheme.inkSecondary)
            }
        }
    }

    // MARK: - Actions

    private func selectCategory(_ category: DocumentCategory) {
        withAnimation(DeskTheme.snappySpring) {
            store.selectedCategory = category
        }
        if category == .vault && !store.isVaultUnlocked {
            authenticateVault()
        }
    }

    private func authenticateVault() {
        let ctx = LAContext()
        var err: NSError?
        if ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) {
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: L10n.tr("vault_reason")) { success, _ in
                DispatchQueue.main.async {
                    if success {
                        withAnimation(DeskTheme.snappySpring) { store.isVaultUnlocked = true }
                        HapticsEngine.shared.success()
                    }
                }
            }
        } else {
            withAnimation(DeskTheme.snappySpring) { store.isVaultUnlocked = true }
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedDocIDs.contains(id) {
            selectedDocIDs.remove(id)
        } else {
            selectedDocIDs.insert(id)
        }
    }

    private func triggerScanAction() {
        HapticsEngine.shared.tick()
        let inUnlockedVault = (store.selectedCategory == .vault && store.isVaultUnlocked)
        if DocumentCameraScannerView.isHardwareSupported {
            showCameraScanner = true
        } else {
            let synthetic = ScanImageEngine.shared.generateRealisticSampleScan(
                includePerspectiveDesk: true,
                includeHardHandShadow: true,
                includeBleedThrough: true,
                title: L10n.fmt("default_live_scan_fmt", Int.random(in: 100...999))
            )
            let doc = store.createDocument(
                from: [synthetic],
                title: nil,
                category: .contract,
                isLocked: inUnlockedVault,
                autoDetectQuad: true,
                defaultFilter: .ultraHD
            )
            if let first = doc.pages.first {
                freshCapturedEditorTarget = FreshEditTarget(documentID: doc.id, page: first)
            }
        }
    }

    private func triggerCardDropLanding(for id: UUID) {
        dropAnimatingDocID = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            HapticsEngine.shared.softTap()
            withAnimation(DeskTheme.stampSpring) {
                dropAnimatingDocID = nil
            }
        }
    }

    private func performStapleMerge() {
        let ids = Array(selectedDocIDs)
        if let merged = store.mergeDocuments(ids: ids, mergedTitle: mergeTitleDraft) {
            HapticsEngine.shared.stapleBind()
            withAnimation(DeskTheme.snappySpring) {
                isSelectionMode = false
                selectedDocIDs.removeAll()
            }
            triggerCardDropLanding(for: merged.id)
        }
    }

    private func exportSelectedBatchPDF() {
        let docs = store.documents.filter { selectedDocIDs.contains($0.id) }
        let entries: [(UIImage, [OCRTextBlock])] = docs.flatMap { doc in
            doc.pages.compactMap { p in
                guard let img = store.loadImage(filename: p.processedImageFilename) else { return nil }
                return (img, p.ocrBlocks)
            }
        }
        guard !entries.isEmpty,
              let url = try? PDFExportEngine.shared.exportPDFToTemporaryURL(pages: entries, title: L10n.tr("default_batch_export_title"), quality: .balanced) else { return }
        HapticsEngine.shared.success()
        batchShareURL = url
        showBatchShareSheet = true
    }
}

private struct ScrollDirectionDockModifier: ViewModifier {
    let isSelectionMode: Bool
    @Binding var isDockHidden: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y
            } action: { oldY, newY in
                guard !isSelectionMode else { return }
                let delta = newY - oldY
                if newY > 36 && delta > 8 && !isDockHidden {
                    withAnimation(.easeOut(duration: 0.22)) { isDockHidden = true }
                } else if (delta < -6 || newY <= 12) && isDockHidden {
                    withAnimation(DeskTheme.snappySpring) { isDockHidden = false }
                }
            }
        } else {
            content
        }
    }
}

private struct DockScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(DeskTheme.snappySpring, value: configuration.isPressed)
    }
}

private struct HomeActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
