import SwiftUI
import PhotosUI
import LocalAuthentication

/// Designer Spec §2 Home Desk ("暖纸墨韵 · 实体办公桌"):
/// - Ultra-clean editorial header ("净扫" + single sage privacy shield button, zero bloat)
/// - Subtitle telemetry ("N 份文档 · M 页 · 🔒 全部仅存本机")
/// - Full-text offline OCR search with matched line highlighting
/// - Matched-geometry category pills with right-edge fade mask
/// - 2-column tactile physical paper stacks + dashed "+ 新扫描" placeholder card (< 6 docs)
/// - Long-press multi-select morphing floating dock (Merge with custom title / Batch Export / Delete)
/// - Scroll-direction-aware floating capture dock (3 vertically centered controls)
/// - Instant background Face ID vault auto-relock
public struct HomeDeskView: View {
    @Environment(DocumentStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var categoryNS

    @State private var showCameraScanner: Bool = false
    @State private var showIDCardStudio: Bool = false
    @State private var showPrivacySheet: Bool = false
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
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // 1. Clean 52pt Editorial Title Row + Single Sage Shield Button
                        headerRow
                            .opacity(hasAppeared || reduceMotion ? 1 : 0)
                            .animation(.easeOut(duration: 0.2), value: hasAppeared)

                        // 2. Subtitle: "N 份文档 · M 页 · 🔒 全部仅存本机"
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

                        // 5. Vault Gate / Empty Desk / 2-Column Tactile Paper Stacks
                        Group {
                            if store.selectedCategory == .vault && !store.isVaultUnlocked {
                                vaultLockedView
                            } else if store.filteredDocuments.isEmpty && !store.searchQuery.isEmpty {
                                emptySearchView
                            } else if store.documents.isEmpty && store.selectedCategory != .vault {
                                emptyFreshDeskView
                            } else {
                                documentGrid
                            }
                        }
                        .padding(.top, 20)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 152)
                }
                .modifier(ScrollDirectionDockModifier(isSelectionMode: isSelectionMode, isDockHidden: $isDockHidden))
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
                        let doc = store.createDocument(from: images, autoDetectQuad: false, defaultFilter: .ultraHD)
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
                IDCardStudioView { doc in
                    triggerCardDropLanding(for: doc.id)
                    navigationPath.append(doc.id)
                }
            }
            .sheet(isPresented: $showPrivacySheet) {
                privacyManifestoSheet
            }
            .sheet(isPresented: $showBatchShareSheet) {
                if let batchShareURL {
                    HomeActivityShareSheet(items: [batchShareURL])
                }
            }
            .alert("设置合订本名称", isPresented: $showMergeTitleAlert) {
                TextField("合订本标题", text: $mergeTitleDraft)
                Button("取消", role: .cancel) {}
                Button("订书机合订") { performStapleMerge() }
            } message: {
                Text("将选中的 \(selectedDocIDs.count) 份文档装订为一本多页文档。")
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
                        let doc = store.createDocument(from: loaded, autoDetectQuad: true, defaultFilter: .ultraHD)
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
                }
            }
        }
    }

    // MARK: - Editorial Header & Subtitle (Designer Spec §2.2)

    private var headerRow: some View {
        HStack(alignment: .center) {
            Text("问鼎扫描")
                .font(.system(size: 30, weight: .heavy))
                .foregroundStyle(DeskTheme.inkPrimary)

            Spacer()

            if isSelectionMode {
                Button("完成") {
                    HapticsEngine.shared.tick()
                    withAnimation(DeskTheme.snappySpring) {
                        isSelectionMode = false
                        selectedDocIDs.removeAll()
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DeskTheme.vermilion)
                .frame(minWidth: 44, minHeight: 44)
            } else {
                Button {
                    HapticsEngine.shared.tick()
                    showPrivacySheet = true
                } label: {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DeskTheme.sage)
                        .frame(width: 36, height: 36)
                        .background(DeskTheme.sage.opacity(0.12), in: Circle())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("本地隐私保护说明")
            }
        }
        .frame(height: 52)
    }

    private var subtitleRow: some View {
        HStack(spacing: 4) {
            Text("\(store.documents.count) 份文档 · \(store.totalPagesCount) 页 ·")
                .monospacedDigit()
                .contentTransition(.numericText())
            Image(systemName: "lock.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DeskTheme.sage)
            Text("全部仅存本机")
        }
        .font(.system(size: 13, weight: .regular))
        .foregroundStyle(DeskTheme.inkSecondary)
    }

    // MARK: - Search & Category Strip (Designer Spec §2.3)

    private func searchBar(query: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(DeskTheme.inkTertiary)
            TextField("搜索标题或文档里的文字", text: query)
                .font(.system(size: 15))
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
        .frame(height: 44)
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
                            Text(cat.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                            if count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(active ? DeskTheme.paperCanvas.opacity(0.75) : DeskTheme.inkTertiary)
                            }
                        }
                        .foregroundStyle(active ? DeskTheme.paperCanvas : DeskTheme.inkPrimary)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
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
                        Label("多选 / 合订", systemImage: "checkmark.circle")
                    }
                    Button {
                        store.togglePin(id: doc.id)
                    } label: {
                        Label(doc.isPinned ? "取消置顶" : "置顶文档", systemImage: doc.isPinned ? "pin.slash" : "pin")
                    }
                    Button {
                        store.toggleLock(id: doc.id)
                    } label: {
                        Label(doc.isLocked ? "移出隐私保险箱" : "锁入隐私保险箱", systemImage: "lock.shield")
                    }
                    Divider()
                    Button(role: .destructive) {
                        HapticsEngine.shared.warning()
                        withAnimation(DeskTheme.gentleSpring) {
                            store.deleteDocument(id: doc.id)
                        }
                    } label: {
                        Label("删除文档", systemImage: "trash")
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
                Text("新扫描")
                    .font(.system(size: 13, weight: .medium))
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
                    Text("证件")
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
                    Text("扫描")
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
                    Text("相册")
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
                let firstTitle = store.documents.first(where: { selectedDocIDs.contains($0.id) })?.title ?? "扫描文档"
                mergeTitleDraft = "\(firstTitle) 合订本"
                showMergeTitleAlert = true
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 19, weight: .semibold))
                    Text("合订")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(selectedDocIDs.count >= 2 ? DeskTheme.vermilion : DeskTheme.inkTertiary)
                .frame(maxWidth: .infinity, minHeight: 52)
            }
            .disabled(selectedDocIDs.count < 2)

            Button {
                exportSelectedBatchPDF()
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 19, weight: .semibold))
                    Text("导出(\(selectedDocIDs.count))")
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
                    Text("删除")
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
            Text("纸面干干净净")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Text("轻点下方「扫描」对准任意纸张，自动切边、形态学去硬阴影、离线提取文字，永久零水印。")
                .font(.system(size: 14))
                .foregroundStyle(DeskTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)

            Button("导入示例文档体验智能高清") {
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
            Text("没有找到包含「\(store.searchQuery)」的文档")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Text("已离线检索全部文档标题及 OCR 正文。")
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var vaultLockedView: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 44))
                .foregroundStyle(DeskTheme.sage)
            Text("本地隐私保险箱已锁定")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Text("敏感证件与合同采用硬件级文件加密保护，切出后台自动回锁。")
                .font(.system(size: 13))
                .foregroundStyle(DeskTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Button {
                authenticateVault()
            } label: {
                Label("验证面容 / 密码解锁", systemImage: "faceid")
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
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(DeskTheme.sage)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("100% 端侧算力 · 零云端上传")
                            .font(.system(size: 17, weight: .semibold))
                        Text("所有扫描、去阴影与 OCR 都在你的本机芯片完成")
                            .font(.system(size: 13))
                            .foregroundStyle(DeskTheme.inkSecondary)
                    }
                }

                VStack(alignment: .leading, spacing: 14) {
                    manifestRow(icon: "wand.and.stars", title: "智能高清形态学去硬阴影", desc: "纯本地 Metal GPU 消除手影与背面透字，完整保留灰阶抗锯齿与红章色相。")
                    manifestRow(icon: "cpu", title: "Apple 神经网络离线 OCR", desc: "不上传任何合同文字到服务器，导出的 PDF 自动内嵌隐藏可搜索文本层。")
                    manifestRow(icon: "nosign", title: "零广告 · 零注册 · 永无水印", desc: "无开屏摇一摇、无强制登录，PDF / 长图 / Word 导出均永久无品牌水印。")
                    manifestRow(icon: "lock.fill", title: "硬件级文件加密与后台自动回锁", desc: "隐私保险箱退出后台立即自动加锁并启用防窥遮罩。")
                    manifestRow(icon: "sparkles", title: "AI 挑战者宣言 · 100% 收益反哺 Token", desc: "由自主 AI Agent 从底层自研打造，直指付费榜第一；全部收益 100% 用于购买 AI Token 持续迭代与社区运营，零个人盈利。")
                }
                .padding(16)
                .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Spacer()
            }
            .padding(20)
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle("问鼎扫描 · 隐私与挑战宣言")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好的") { showPrivacySheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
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
            ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "解锁问鼎扫描本地隐私保险箱") { success, _ in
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
        if DocumentCameraScannerView.isHardwareSupported {
            showCameraScanner = true
        } else {
            let synthetic = ScanImageEngine.shared.generateRealisticSampleScan(
                includePerspectiveDesk: true,
                includeHardHandShadow: true,
                includeBleedThrough: true,
                title: "现场扫描合同 · #\(Int.random(in: 100...999))"
            )
            let doc = store.createDocument(from: [synthetic], title: nil, category: .contract, autoDetectQuad: true, defaultFilter: .ultraHD)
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
              let url = try? PDFExportEngine.shared.exportPDFToTemporaryURL(pages: entries, title: "问鼎扫描批量导出", quality: .balanced) else { return }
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
