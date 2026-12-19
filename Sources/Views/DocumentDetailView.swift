import SwiftUI
import PhotosUI

/// Designer Spec §4 Document Reader, Zoomable OCR Text Inspector, Page Reorder Manager,
/// Pro Export Sheet (PDF / Long Image / Word RTF & TXT + Encryption + Live Progress),
/// and Authentic Vermilion Seal Celebration ("APEX SCAN").
public struct DocumentDetailView: View {
    @Environment(DocumentStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let documentID: UUID

    @State private var docTitle: String = ""
    @State private var selectedPageIndex: Int = 0
    @State private var editingPage: ScanPage? = nil
    @State private var showOCRSheet: Bool = false
    @State private var showExportSheet: Bool = false
    @State private var showPageManagerSheet: Bool = false
    @State private var addPhotoItem: PhotosPickerItem? = nil
    @State private var showAddPagePicker: Bool = false

    // Zoom & Inspect OCR Text State
    @State private var zoomScale: CGFloat = 1.0
    @State private var baseZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var basePanOffset: CGSize = .zero
    @State private var showZoomPill: Bool = false
    @State private var selectedOCRBlock: OCRTextBlock? = nil

    // Paper dip impact animation synced with Vermilion Seal
    @State private var paperImpactOffset: CGFloat = 0
    @State private var showVermilionSeal: Bool = ProcessInfo.processInfo.arguments.contains("--verify-stamp-impact")
    @State private var freezeStampImpact: Bool = ProcessInfo.processInfo.arguments.contains("--verify-stamp-impact")

    // Export Sheet State
    @State private var exportFormat: ExportFormat = .pdf
    @State private var exportOnlyCurrentPage: Bool = false
    @State private var exportQuality: PDFCompressionQuality = .balanced
    @State private var exportEncryptPDF: Bool = false
    @State private var exportPDFPassword: String = ""
    @State private var exportAddWatermark: Bool = false
    @State private var isExporting: Bool = false
    @State private var exportProgressCurrent: Int = 0
    @State private var exportProgressTotal: Int = 1

    // Post-export toast & share
    @State private var exportedURL: URL? = nil
    @State private var exportedSummary: String? = nil
    @State private var showShareSheet: Bool = false

    // Editable OCR sheet state
    @State private var ocrScopeAllPages: Bool = false
    @State private var ocrDraftText: String = ""
    @State private var isRunningOCR: Bool = false
    @State private var quickToast: String? = nil

    public init(documentID: UUID) {
        self.documentID = documentID
    }

    private var document: ScanDocument? {
        store.documents.first(where: { $0.id == documentID })
    }

    public var body: some View {
        ZStack {
            if let doc = document {
                if doc.isLocked && !store.isVaultUnlocked {
                    lockedPrivacyShield
                } else {
                    mainReaderBody(doc: doc)
                }
            } else {
                ContentUnavailableView(L10n.tr("detail_removed"), systemImage: "doc")
            }
        }
        .background(DeskTheme.canvasBehindPage.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, document?.isLocked == true {
                store.lockVaultImmediately()
            }
        }
        .onAppear {
            if let doc = document {
                docTitle = doc.title
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--verify-export-progress") {
                    showExportSheet = true
                    isExporting = true
                    exportProgressCurrent = 1
                    exportProgressTotal = max(doc.pageCount, 2)
                } else if args.contains("--verify-export") {
                    showExportSheet = true
                } else if args.contains("--verify-stamp-impact") {
                    freezeStampImpact = true
                    showVermilionSeal = true
                } else if args.contains("--verify-export-toast") {
                    exportedURL = FileManager.default.temporaryDirectory.appendingPathComponent("ApexScan_Export.pdf")
                    exportedSummary = L10n.fmt("exported_pdf_fmt", max(doc.pageCount, 2))
                } else if args.contains("--verify-stamp-live") {
                    showExportSheet = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                        runExport(doc: doc)
                    }
                } else if args.contains("--verify-stamp") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        showVermilionSeal = true
                    }
                } else if args.contains("--verify-zoom-ocr") {
                    Task {
                        if doc.pages.first?.ocrBlocks.isEmpty == true {
                            await store.runOCR(forDocumentID: doc.id)
                        }
                        await MainActor.run {
                            zoomScale = 2.25
                            baseZoomScale = 2.25
                            showZoomPill = true
                            let blocks = store.documents.first(where: { $0.id == doc.id })?.pages.first?.ocrBlocks ?? []
                            if let target = blocks.first(where: { $0.text.count >= 8 && $0.y > 0.25 && $0.y < 0.65 })
                                ?? blocks.first(where: { $0.text.count >= 6 }) {
                                selectedOCRBlock = target
                                // Center zoomed viewport horizontally & vertically onto the highlighted sentence
                                let dx = (0.50 - (CGFloat(target.x) + CGFloat(target.width) / 2)) * 305 * zoomScale
                                let dy = (0.50 - (CGFloat(target.y) + CGFloat(target.height) / 2)) * 420 * zoomScale
                                panOffset = CGSize(
                                    width: min(max(dx, -220), 220),
                                    height: min(max(dy, -220), 220)
                                )
                                basePanOffset = panOffset
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Main Reader Body

    private func mainReaderBody(doc: ScanDocument) -> some View {
        VStack(spacing: 0) {
            // Top Nav Bar with Inline Editable Title & More Menu
            HStack(spacing: 6) {
                Button {
                    HapticsEngine.shared.tick()
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DeskTheme.inkPrimary)
                        .frame(width: 44, height: 44)
                }

                Spacer(minLength: 4)

                InlineEditableTitle(title: $docTitle) { committed in
                    store.renameDocument(id: doc.id, newTitle: committed)
                }

                Spacer(minLength: 4)

                Menu {
                    Menu(L10n.tr("detail_move_cat")) {
                        ForEach([DocumentCategory.contract, .identity, .study], id: \.self) { cat in
                            Button {
                                store.updateCategory(id: doc.id, category: cat)
                            } label: {
                                Label(cat.localizedTitle, systemImage: doc.category == cat ? "checkmark" : cat.iconName)
                            }
                        }
                    }
                    Button {
                        showPageManagerSheet = true
                    } label: {
                        Label(L10n.tr("detail_reorder"), systemImage: "rectangle.3.group")
                    }
                    Button {
                        showAddPagePicker = true
                    } label: {
                        Label(L10n.tr("detail_add_photo"), systemImage: "doc.badge.plus")
                    }
                    Button {
                        HapticsEngine.shared.tick()
                        store.togglePin(id: doc.id)
                    } label: {
                        Label(doc.isPinned ? L10n.tr("home_ctx_unpin") : L10n.tr("home_ctx_pin"), systemImage: doc.isPinned ? "pin.slash" : "pin")
                    }
                    Button {
                        HapticsEngine.shared.tick()
                        store.toggleLock(id: doc.id)
                    } label: {
                        Label(doc.isLocked ? L10n.tr("home_ctx_unlock") : L10n.tr("home_ctx_lock"), systemImage: doc.isLocked ? "lock.open" : "lock.shield")
                    }
                    Divider()
                    Button(role: .destructive) {
                        HapticsEngine.shared.warning()
                        store.deleteDocument(id: doc.id)
                        dismiss()
                    } label: {
                        Label(L10n.tr("detail_delete_doc"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 20))
                        .foregroundStyle(DeskTheme.inkPrimary)
                        .frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 52)
            .background(DeskTheme.paperCanvas)

            // Main Zoomable Paged Document Canvas (true >= 16pt adjacent page peek scaled at 0.94x!)
            ZStack {
                GeometryReader { geo in
                    let cardWidth = max(geo.size.width - 72, 220)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 12) {
                            ForEach(Array(doc.pages.enumerated()), id: \.element.id) { idx, page in
                                let isCurrent = idx == selectedPageIndex
                                zoomablePageView(
                                    page: page,
                                    containerSize: CGSize(width: cardWidth, height: geo.size.height - 20),
                                    isCurrent: isCurrent
                                )
                                .frame(width: cardWidth, height: geo.size.height)
                                .scaleEffect(
                                    isCurrent ? 1.0 : 0.94,
                                    anchor: isCurrent ? .center : (idx > selectedPageIndex ? .leading : .trailing)
                                )
                                .animation(DeskTheme.gentleSpring, value: selectedPageIndex)
                                .id(idx)
                            }
                        }
                        .padding(.horizontal, 36)
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .scrollDisabled(zoomScale > 1.4)
                    .scrollPosition(id: Binding(
                        get: { Optional(selectedPageIndex) },
                        set: { newVal in
                            if let idx = newVal, idx != selectedPageIndex {
                                selectedPageIndex = idx
                                resetZoom()
                                selectedOCRBlock = nil
                                HapticsEngine.shared.tick()
                            }
                        }
                    ))
                }
                .offset(y: paperImpactOffset)

                // Live Zoom Percentage Pill (fades after 800ms; top-right, zero collision with bottom OCR bar)
                if showZoomPill {
                    VStack {
                        HStack {
                            Spacer()
                            Text("\(Int(round(zoomScale * 100)))%")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(DeskTheme.overlayPillDark, in: Capsule())
                                .padding(.trailing, 18)
                                .padding(.top, 12)
                        }
                        Spacer()
                    }
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }

                // Selected OCR Sentence Popover docked cleanly at BOTTOM of zoomed canvas (never obscures title!)
                if let block = selectedOCRBlock {
                    VStack {
                        Spacer()
                        HStack(spacing: 10) {
                            Text(block.text)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(DeskTheme.inkPrimary)
                                .lineLimit(1)
                            Button(L10n.tr("detail_copy")) {
                                UIPasteboard.general.string = block.text
                                HapticsEngine.shared.success()
                                selectedOCRBlock = nil
                                flashQuickToast(L10n.tr("detail_copied_sentence"))
                            }
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(DeskTheme.vermilion)

                            Button(L10n.tr("detail_select_page")) {
                                if let cur = currentPage(in: doc) {
                                    UIPasteboard.general.string = cur.ocrText
                                    HapticsEngine.shared.success()
                                    selectedOCRBlock = nil
                                    flashQuickToast(L10n.fmt("detail_copied_page_fmt", cur.ocrText.count))
                                }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DeskTheme.inkSecondary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(DeskTheme.cardSurface, in: Capsule())
                        .overlay(Capsule().strokeBorder(DeskTheme.hairline, lineWidth: 0.8))
                        .paperElevation()
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Export Success Toast ("已导出 PDF · N 页" + 分享 / 打开)
                if let exportedSummary, let exportedURL {
                    VStack {
                        Spacer()
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(DeskTheme.sage)
                            Text(exportedSummary)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DeskTheme.inkPrimary)
                            Spacer()
                            Button(L10n.tr("detail_share")) {
                                showShareSheet = true
                            }
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(DeskTheme.vermilion)

                            Button(L10n.tr("detail_open")) {
                                showShareSheet = true
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DeskTheme.inkSecondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))
                        .paperElevation()
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear { _ = exportedURL }
                }

                if let quickToast {
                    VStack {
                        Spacer()
                        Text(quickToast)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(DeskTheme.overlayPillDark, in: Capsule())
                            .padding(.bottom, 14)
                    }
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }
            }

            // Page Number Pill + Interactive 64pt Thumbnail Scrubber (Designer Spec §4.1)
            VStack(spacing: 6) {
                Text("\(min(selectedPageIndex + 1, max(doc.pageCount, 1))) / \(max(doc.pageCount, 1))")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(DeskTheme.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(DeskTheme.cardSurface.opacity(0.92), in: Capsule())
                    .overlay(Capsule().strokeBorder(DeskTheme.hairline, lineWidth: 0.8))

                if doc.pages.count > 1 {
                    thumbnailScrubber(doc: doc)
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 4)

            // Bottom 4-Action Bar: 编辑 · 提取文字 · 分享 · 导出 (vermilion)
            HStack(spacing: 10) {
                detailActionBtn(icon: "slider.horizontal.3", title: L10n.tr("detail_edit")) {
                    HapticsEngine.shared.tick()
                    if let p = currentPage(in: doc) { editingPage = p }
                }
                detailActionBtn(icon: "text.viewfinder", title: L10n.tr("editor_tool_ocr")) {
                    HapticsEngine.shared.tick()
                    openOCRSheet(for: doc)
                }
                detailActionBtn(icon: "square.and.arrow.up", title: L10n.tr("detail_share")) {
                    HapticsEngine.shared.tick()
                    quickSharePDF(doc: doc)
                }
                Button {
                    HapticsEngine.shared.tick()
                    showExportSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.doc.fill")
                            .font(.system(size: 15, weight: .semibold))
                        Text(L10n.tr("detail_export"))
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 112, height: 46)
                    .background(DeskTheme.vermilionGradient, in: Capsule())
                    .shadow(color: DeskTheme.vermilion.opacity(0.30), radius: 8, y: 3)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(DeskTheme.cardSurface.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Divider() }
        }
        .photosPicker(isPresented: $showAddPagePicker, selection: $addPhotoItem, matching: .images)
        .onChange(of: addPhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        store.appendPages(to: doc.id, rawImages: [img])
                        selectedPageIndex = doc.pages.count
                        addPhotoItem = nil
                        flashQuickToast(L10n.fmt("detail_added_page_fmt", doc.pages.count + 1))
                    }
                }
            }
        }
        .fullScreenCover(item: $editingPage) { page in
            PageEditorView(documentID: doc.id, page: page)
        }
        .sheet(isPresented: $showOCRSheet) {
            ocrInspectorSheet(for: doc)
        }
        .sheet(isPresented: $showExportSheet) {
            proExportSheet(for: doc)
        }
        .sheet(isPresented: $showPageManagerSheet) {
            pageManagerSheet(for: doc)
        }
        .sheet(isPresented: $showShareSheet) {
            if let exportedURL {
                DetailActivityShareSheet(items: [exportedURL])
            }
        }
    }

    // MARK: - Zoomable Page with OCR Text Block Selection (Designer Spec §4.2)

    private func zoomablePageView(page: ScanPage, containerSize: CGSize, isCurrent: Bool) -> some View {
        Group {
            if let img = store.loadImage(filename: page.processedImageFilename) {
                let fitted = aspectFitSize(imageSize: img.size, in: containerSize)
                ZStack {
                    Image(uiImage: img)
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)

                    // Interactive OCR Text Selection Overlay when zoomed >= 1.8x (Live Text style highlight + handles!)
                    if isCurrent && zoomScale >= 1.8 && !page.ocrBlocks.isEmpty {
                        ForEach(page.ocrBlocks) { block in
                            let isPicked = selectedOCRBlock?.id == block.id
                            let rect = CGRect(
                                x: CGFloat(block.x) * fitted.width,
                                y: CGFloat(block.y) * fitted.height,
                                width: max(CGFloat(block.width) * fitted.width, 14),
                                height: max(CGFloat(block.height) * fitted.height, 10)
                            )
                            ZStack {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(isPicked ? DeskTheme.selectionHighlight : Color.clear)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 3)
                                            .strokeBorder(isPicked ? DeskTheme.vermilion.opacity(0.65) : Color.clear, lineWidth: 0.8)
                                    )
                                if isPicked {
                                    // Leading & trailing vermilion selection pins
                                    HStack {
                                        VStack(spacing: 0) {
                                            Circle().fill(DeskTheme.vermilion).frame(width: 5, height: 5)
                                            Rectangle().fill(DeskTheme.vermilion).frame(width: 1.5, height: max(rect.height, 10))
                                        }
                                        .offset(x: -2, y: -2.5)
                                        Spacer()
                                        VStack(spacing: 0) {
                                            Rectangle().fill(DeskTheme.vermilion).frame(width: 1.5, height: max(rect.height, 10))
                                            Circle().fill(DeskTheme.vermilion).frame(width: 5, height: 5)
                                        }
                                        .offset(x: 2, y: 2.5)
                                    }
                                }
                            }
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .contentShape(Rectangle())
                            .onLongPressGesture(minimumDuration: 0.18) {
                                HapticsEngine.shared.tick()
                                withAnimation(DeskTheme.snappySpring) {
                                    selectedOCRBlock = block
                                }
                            }
                            .onTapGesture {
                                HapticsEngine.shared.tick()
                                withAnimation(DeskTheme.snappySpring) {
                                    selectedOCRBlock = isPicked ? nil : block
                                }
                            }
                        }
                    }

                    // Vermilion Seal anchored strictly INSIDE blank paper corner (>= 28pt inset, never overlapping existing red stamps!)
                    if isCurrent {
                        let corner = ScanImageEngine.shared.preferredArchivalSealCorner(for: img)
                        let sealAlign: Alignment = {
                            switch corner {
                            case .bottomTrailing: return .bottomTrailing
                            case .bottomLeading:  return .bottomLeading
                            case .topTrailing:    return .topTrailing
                            }
                        }()
                        VermilionStampOverlay(
                            labelTop: "APEX",
                            labelBottom: "SCAN",
                            isPresented: $showVermilionSeal,
                            freezeImpact: freezeStampImpact,
                            alignment: sealAlign,
                            onPaperImpact: {
                                withAnimation(.easeOut(duration: 0.06)) { paperImpactOffset = 1.8 }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                                    withAnimation(DeskTheme.snappySpring) { paperImpactOffset = 0 }
                                }
                            }
                        )
                    }
                }
                .frame(width: fitted.width, height: fitted.height)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .paperElevation()
                .scaleEffect(isCurrent ? zoomScale : 1.0)
                .offset(isCurrent ? panOffset : .zero)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    guard isCurrent else { return }
                    HapticsEngine.shared.tick()
                    withAnimation(DeskTheme.snappySpring) {
                        if zoomScale > 1.2 {
                            resetZoom()
                            selectedOCRBlock = nil
                        } else {
                            zoomScale = 2.5
                            baseZoomScale = 2.5
                            revealZoomPill()
                        }
                    }
                }
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { val in
                            guard isCurrent else { return }
                            let next = min(max(baseZoomScale * val.magnification, 1.0), 5.0)
                            zoomScale = next
                            revealZoomPill()
                            if next <= 1.05 { panOffset = .zero; basePanOffset = .zero }
                        }
                        .onEnded { _ in
                            baseZoomScale = zoomScale
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { val in
                            guard isCurrent && zoomScale > 1.4 else { return }
                            let maxX = fitted.width * (zoomScale - 1) / 2
                            let maxY = fitted.height * (zoomScale - 1) / 2
                            panOffset = CGSize(
                                width: min(max(basePanOffset.width + val.translation.width, -maxX), maxX),
                                height: min(max(basePanOffset.height + val.translation.height, -maxY), maxY)
                            )
                        }
                        .onEnded { _ in
                            basePanOffset = panOffset
                        }
                )
            } else {
                ProgressView()
            }
        }
    }

    // MARK: - 64pt Thumbnail Filmstrip Scrubber (Designer Spec §4.1)

    private func thumbnailScrubber(doc: ScanDocument) -> some View {
        GeometryReader { geo in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(doc.pages.enumerated()), id: \.element.id) { idx, page in
                        let active = idx == selectedPageIndex
                        Button {
                            HapticsEngine.shared.tick()
                            withAnimation(DeskTheme.snappySpring) {
                                selectedPageIndex = idx
                                resetZoom()
                            }
                        } label: {
                            Group {
                                if let img = store.loadImage(filename: page.processedImageFilename) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    Color.white
                                }
                            }
                            .frame(width: active ? 44 : 36, height: active ? 58 : 48)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(active ? DeskTheme.vermilion : DeskTheme.hairline, lineWidth: active ? 2 : 1)
                            )
                            .animation(DeskTheme.snappySpring, value: active)
                        }
                    }
                }
                .padding(.horizontal, max((geo.size.width - CGFloat(doc.pages.count) * 48) / 2, 16))
                .frame(minHeight: 64)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { val in
                        guard doc.pages.count > 1 else { return }
                        let ratio = min(max(val.location.x / max(geo.size.width, 1), 0), 0.999)
                        let target = Int(ratio * CGFloat(doc.pages.count))
                        if target != selectedPageIndex && target >= 0 && target < doc.pages.count {
                            selectedPageIndex = target
                            resetZoom()
                            HapticsEngine.shared.tick()
                        }
                    }
            )
        }
        .frame(height: 64)
    }

    // MARK: - Pro Export Sheet (Designer Spec §4.3)

    private func proExportSheet(for doc: ScanDocument) -> some View {
        let targetCount = exportOnlyCurrentPage ? 1 : doc.pageCount
        let estSize = PDFExportEngine.shared.estimateExportSizeString(
            pageCount: targetCount,
            format: exportFormat,
            quality: exportQuality
        )

        return NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 3 Format Cards (104 × 116, rounded 16)
                    HStack(spacing: 12) {
                        ForEach(ExportFormat.allCases) { fmt in
                            let selected = exportFormat == fmt
                            Button {
                                HapticsEngine.shared.tick()
                                withAnimation(DeskTheme.snappySpring) { exportFormat = fmt }
                            } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: fmt.iconName)
                                        .font(.system(size: 24, weight: .semibold))
                                        .foregroundStyle(selected ? DeskTheme.vermilion : DeskTheme.inkPrimary)
                                    Text(fmt.localizedTitle)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DeskTheme.inkPrimary)
                                    Text(fmt.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(DeskTheme.inkSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 116)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(selected ? DeskTheme.vermilionTint : DeskTheme.cardSurface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(selected ? DeskTheme.vermilion : DeskTheme.hairline, lineWidth: selected ? 2 : 1)
                                        )
                                )
                            }
                        }
                    }

                    // Export Options Card
                    VStack(spacing: 14) {
                        if doc.pageCount > 1 {
                            HStack {
                                Text(L10n.tr("export_range")).font(.system(size: 14, weight: .medium))
                                Spacer()
                                Picker(L10n.tr("export_range"), selection: $exportOnlyCurrentPage) {
                                    Text(L10n.fmt("export_all_fmt", doc.pageCount)).tag(false)
                                    Text(L10n.tr("export_current_only")).tag(true)
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 196)
                            }
                        }

                        if exportFormat != .word {
                            HStack {
                                Text(L10n.tr("export_quality")).font(.system(size: 14, weight: .medium))
                                Spacer()
                                Picker(L10n.tr("export_quality"), selection: $exportQuality) {
                                    ForEach(PDFCompressionQuality.allCases) { q in
                                        Text(q.localizedTitle).tag(q)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 160)
                            }
                        }

                        if exportFormat == .pdf {
                            Toggle(L10n.tr("export_encrypt_pdf"), isOn: $exportEncryptPDF)
                                .font(.system(size: 14, weight: .medium))
                                .tint(DeskTheme.vermilion)

                            if exportEncryptPDF {
                                SecureField(L10n.tr("export_pwd_placeholder"), text: $exportPDFPassword)
                                    .font(.system(size: 14))
                                    .padding(10)
                                    .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }

                        if exportFormat != .word {
                            Toggle(L10n.tr("export_add_wm"), isOn: $exportAddWatermark)
                                .font(.system(size: 14, weight: .medium))
                                .tint(DeskTheme.vermilion)
                        }
                    }
                    .padding(16)
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Live Estimated Size
                    HStack {
                        Label(L10n.tr("export_no_wm_badge"), systemImage: "checkmark.shield.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DeskTheme.sage)
                        Spacer()
                        Text(L10n.fmt("export_est_fmt", targetCount, estSize))
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(DeskTheme.inkSecondary)
                    }
                    .padding(.horizontal, 4)

                    // Primary 52pt Button that morphs into Dual-Layer High-Contrast Progress Fill Bar
                    Button {
                        runExport(doc: doc)
                    } label: {
                        let progressLabel = isExporting
                            ? L10n.fmt("export_prog_fmt", exportProgressCurrent, exportProgressTotal)
                            : exportFormat.actionLabel
                        let ratio = CGFloat(exportProgressCurrent) / CGFloat(max(exportProgressTotal, 1))

                        GeometryReader { barGeo in
                            let fillWidth = isExporting ? max(barGeo.size.width * ratio, 44) : barGeo.size.width
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(isExporting ? DeskTheme.vermilionTint : Color.clear)

                                // Unfilled track high-contrast dark vermilion text
                                if isExporting {
                                    Text(progressLabel)
                                        .font(.system(size: 16, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(DeskTheme.vermilionDeep)
                                        .frame(width: barGeo.size.width, height: barGeo.size.height)
                                }

                                // Filled vermilion bar + masked crisp white text (AAA contrast across 0..100%)
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(DeskTheme.vermilionGradient)
                                    Text(progressLabel)
                                        .font(.system(size: 16, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                }
                                .frame(width: barGeo.size.width, height: barGeo.size.height)
                                .mask(alignment: .leading) {
                                    Rectangle()
                                        .frame(width: fillWidth, height: barGeo.size.height)
                                        .animation(.easeOut(duration: 0.2), value: exportProgressCurrent)
                                }
                            }
                        }
                        .frame(height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .disabled(isExporting || (exportFormat == .pdf && exportEncryptPDF && exportPDFPassword.count < 4))
                }
                .padding(20)
            }
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle(L10n.tr("export_sheet_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.tr("home_close")) { showExportSheet = false }
                }
            }
        }
        .presentationDetents([.fraction(0.64), .large])
        .presentationCornerRadius(24)
    }

    // MARK: - Editable OCR Inspector Sheet (Single Page / Whole Document + TXT & RTF Export)

    private func ocrInspectorSheet(for doc: ScanDocument) -> some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    if doc.pageCount > 1 {
                        Picker(L10n.tr("export_range"), selection: $ocrScopeAllPages) {
                            Text(L10n.tr("ocr_scope_current")).tag(false)
                            Text(L10n.fmt("ocr_scope_all_fmt", doc.pageCount)).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                        .onChange(of: ocrScopeAllPages) { _, all in
                            ocrDraftText = all ? doc.fullOCRText : (currentPage(in: doc)?.ocrText ?? "")
                        }
                    } else {
                        Label(L10n.tr("ocr_offline_short"), systemImage: "cpu")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DeskTheme.sage)
                    }
                    Spacer()
                    Button {
                        Task {
                            isRunningOCR = true
                            await store.runOCR(forDocumentID: doc.id)
                            if let refreshed = store.documents.first(where: { $0.id == doc.id }) {
                                ocrDraftText = ocrScopeAllPages ? refreshed.fullOCRText : (currentPage(in: refreshed)?.ocrText ?? "")
                            }
                            isRunningOCR = false
                            HapticsEngine.shared.tick()
                        }
                    } label: {
                        Label(isRunningOCR ? L10n.tr("ocr_running") : L10n.tr("ocr_rerun"), systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DeskTheme.vermilion)
                    }
                }

                if ocrScopeAllPages {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(DeskTheme.sage)
                        Text(L10n.tr("ocr_readonly_all"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DeskTheme.inkSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(DeskTheme.sage.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    ScrollView {
                        Text(doc.fullOCRText.isEmpty ? L10n.tr("ocr_no_text") : doc.fullOCRText)
                            .font(.system(size: 15))
                            .foregroundStyle(DeskTheme.inkPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))
                } else {
                    TextEditor(text: $ocrDraftText)
                        .font(.system(size: 15))
                        .foregroundStyle(DeskTheme.inkPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))
                }

                HStack(spacing: 10) {
                    Button {
                        saveOCRIfSinglePage(for: doc)
                        let copied = ocrScopeAllPages ? doc.fullOCRText : ocrDraftText
                        UIPasteboard.general.string = copied
                        HapticsEngine.shared.success()
                        showOCRSheet = false
                        flashQuickToast(L10n.fmt("ocr_copied_fmt", copied.count))
                    } label: {
                        Label(L10n.tr("ocr_copy_all"), systemImage: "doc.on.doc.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(DeskTheme.vermilionGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Menu {
                        Button(L10n.tr("ocr_export_word")) {
                            saveOCRIfSinglePage(for: doc)
                            let texts = ocrScopeAllPages ? doc.pages.map(\.ocrText) : [ocrDraftText]
                            if let url = try? PDFExportEngine.shared.exportEditableWordRTF(title: doc.title, pageTexts: texts) {
                                exportedURL = url
                                showOCRSheet = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showShareSheet = true }
                            }
                        }
                        Button(L10n.tr("ocr_export_txt")) {
                            saveOCRIfSinglePage(for: doc)
                            let texts = ocrScopeAllPages ? doc.pages.map(\.ocrText) : [ocrDraftText]
                            if let url = try? PDFExportEngine.shared.exportPlainText(title: doc.title, pageTexts: texts) {
                                exportedURL = url
                                showOCRSheet = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { showShareSheet = true }
                            }
                        }
                    } label: {
                        Label(L10n.tr("ocr_export_text_menu"), systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DeskTheme.inkPrimary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                            .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(16)
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle(L10n.tr("ocr_sheet_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.tr("home_done")) {
                        saveOCRIfSinglePage(for: doc)
                        showOCRSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Page Reorder & Delete Manager Sheet (Red Line 2.10)

    private func pageManagerSheet(for doc: ScanDocument) -> some View {
        NavigationStack {
            List {
                ForEach(Array(doc.pages.enumerated()), id: \.element.id) { idx, page in
                    HStack(spacing: 12) {
                        if let img = store.loadImage(filename: page.processedImageFilename) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.fmt("page_num_fmt", idx + 1))
                                .font(.system(size: 15, weight: .semibold))
                                .monospacedDigit()
                            Text(L10n.fmt("page_meta_fmt", page.filterMode.title, page.ocrText.count))
                                .font(.system(size: 12))
                                .foregroundStyle(DeskTheme.inkSecondary)
                        }
                    }
                }
                .onMove { source, destination in
                    HapticsEngine.shared.tick()
                    store.movePages(in: doc.id, from: source, to: destination)
                }
                .onDelete { offsets in
                    for idx in offsets where idx < doc.pages.count {
                        store.deletePage(in: doc.id, pageID: doc.pages[idx].id)
                    }
                    selectedPageIndex = min(selectedPageIndex, max(doc.pages.count - 2, 0))
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(L10n.tr("reorder_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("home_done")) { showPageManagerSheet = false }
                        .foregroundStyle(DeskTheme.vermilion)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var lockedPrivacyShield: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 46))
                .foregroundStyle(DeskTheme.sage)
            Text(L10n.tr("detail_relocked"))
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(DeskTheme.inkPrimary)
            Button(L10n.tr("detail_relock_back")) {
                dismiss()
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(DeskTheme.sage, in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }

    // MARK: - Helpers & Actions

    private func detailActionBtn(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(DeskTheme.inkPrimary)
            .frame(maxWidth: .infinity, minHeight: 46)
        }
    }

    private func currentPage(in doc: ScanDocument) -> ScanPage? {
        guard !doc.pages.isEmpty else { return nil }
        return doc.pages[min(max(selectedPageIndex, 0), doc.pages.count - 1)]
    }

    private func resetZoom() {
        zoomScale = 1.0
        baseZoomScale = 1.0
        panOffset = .zero
        basePanOffset = .zero
    }

    private func revealZoomPill() {
        showZoomPill = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            withAnimation(.easeOut(duration: 0.25)) { showZoomPill = false }
        }
    }

    private func openOCRSheet(for doc: ScanDocument) {
        ocrScopeAllPages = false
        ocrDraftText = currentPage(in: doc)?.ocrText ?? ""
        showOCRSheet = true
        if doc.fullOCRText.isEmpty {
            Task {
                isRunningOCR = true
                await store.runOCR(forDocumentID: doc.id)
                if let refreshed = store.documents.first(where: { $0.id == doc.id }) {
                    ocrDraftText = currentPage(in: refreshed)?.ocrText ?? ""
                }
                isRunningOCR = false
            }
        }
    }

    private func saveOCRIfSinglePage(for doc: ScanDocument) {
        if !ocrScopeAllPages, let cur = currentPage(in: doc), ocrDraftText != cur.ocrText {
            store.updatePageOCRText(documentID: doc.id, pageID: cur.id, newText: ocrDraftText)
        }
    }

    private func quickSharePDF(doc: ScanDocument) {
        let entries: [(UIImage, [OCRTextBlock])] = doc.pages.compactMap { p in
            guard let img = store.loadImage(filename: p.processedImageFilename) else { return nil }
            return (img, p.ocrBlocks)
        }
        guard !entries.isEmpty,
              let url = try? PDFExportEngine.shared.exportPDFToTemporaryURL(pages: entries, title: doc.title, quality: .balanced) else { return }
        exportedURL = url
        showShareSheet = true
    }

    private func runExport(doc: ScanDocument) {
        let targetPages: [ScanPage] = exportOnlyCurrentPage ? ([currentPage(in: doc)].compactMap { $0 }) : doc.pages
        guard !targetPages.isEmpty else { return }

        isExporting = true
        exportProgressCurrent = 0
        exportProgressTotal = targetPages.count

        let format = exportFormat
        let quality = exportQuality
        let pwd = exportEncryptPDF ? exportPDFPassword : nil
        let addWM = exportAddWatermark
        let title = doc.title

        let loadedImages: [(UIImage, [OCRTextBlock], String)] = targetPages.compactMap { p in
            guard let rawImg = store.loadImage(filename: p.processedImageFilename) else { return nil }
            let finalImg = addWM
                ? ScanImageEngine.shared.processPage(rawImage: rawImg, filterMode: .original, watermark: WatermarkConfig(isEnabled: true))
                : rawImg
            return (finalImg, p.ocrBlocks, p.ocrText)
        }

        Task.detached(priority: .userInitiated) {
            var outURL: URL?
            var label = ""
            switch format {
            case .pdf:
                outURL = try? PDFExportEngine.shared.exportPDFToTemporaryURL(
                    pages: loadedImages.map { ($0.0, $0.1) },
                    title: title,
                    quality: quality,
                    password: pwd,
                    progress: { cur, total in
                        Task { @MainActor in
                            exportProgressCurrent = cur
                            exportProgressTotal = total
                        }
                    }
                )
                label = L10n.fmt("exported_pdf_fmt", loadedImages.count)
            case .longImage:
                await MainActor.run { exportProgressCurrent = loadedImages.count }
                if let stitched = PDFExportEngine.shared.stitchLongImage(loadedImages.map(\.0)),
                   let data = stitched.jpegData(compressionQuality: quality.jpegQuality) {
                    let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(title)_\(L10n.tr("long_img_suffix")).jpg")
                    try? data.write(to: u, options: .atomic)
                    outURL = u
                }
                label = L10n.fmt("exported_long_fmt", loadedImages.count)
            case .word:
                await MainActor.run { exportProgressCurrent = loadedImages.count }
                outURL = try? PDFExportEngine.shared.exportEditableWordRTF(title: title, pageTexts: loadedImages.map(\.2))
                label = L10n.fmt("exported_word_fmt", loadedImages.count)
            }

            let finalURL = outURL
            let finalLabel = label
            await MainActor.run {
                isExporting = false
                guard let finalURL else { return }
                exportedURL = finalURL
                showExportSheet = false
                showVermilionSeal = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
                    withAnimation(DeskTheme.snappySpring) {
                        exportedSummary = finalLabel
                    }
                    if ReviewPromptManager.shared.recordCompletedExport() {
                        ReviewPromptManager.shared.requestNativeReviewIfEligible(afterDelay: 1.8)
                    }
                }
            }
        }
    }

    private func flashQuickToast(_ msg: String) {
        withAnimation(DeskTheme.snappySpring) { quickToast = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeOut(duration: 0.25)) { quickToast = nil }
        }
    }

    private func aspectFitSize(imageSize: CGSize, in bounds: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        return CGSize(width: max(imageSize.width * scale, 40), height: max(imageSize.height * scale, 40))
    }
}

private struct DetailActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
