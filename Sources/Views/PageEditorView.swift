import SwiftUI
import PhotosUI

/// Crown-Jewel 120Hz Studio Document Editor (Designer Spec §3 + Supervisor Red Lines):
/// - Real GPU live thumbnail filter filmstrip (7 filters + tap-again Intensity Slider)
/// - Optical Laser Sweep transition wiping shadows away in real time
/// - Hold-to-Compare (true raw original) + White-Line Split-Curtain Compare
/// - 1x–4x Pinch-to-Zoom & Double-Tap Zoom
/// - Full-screen Quad Crop (4 corners + 4 edge midpoints + Smart Auto-Dodging 96pt 2.5x Loupe)
/// - Interactive Draggable / Scalable / Rotatable Signature Stickers + Saved Library
/// - Retake Page, Counter-Clockwise Rotate, Editable OCR + TXT/RTF Export, Full Watermark Sheet
public struct PageEditorView: View {
    @Environment(DocumentStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let documentID: UUID
    public let isFreshCapture: Bool
    public let onSaved: (() -> Void)?

    @State private var page: ScanPage
    @State private var originalSnapshot: ScanPage
    @State private var docTitle: String = ""
    @State private var showUnsavedDialog: Bool = false

    @State private var rawImage: UIImage?
    @State private var deskewedOriginalPreview: UIImage?
    @State private var previousEnhancedPreview: UIImage?
    @State private var enhancedPreview: UIImage?
    @State private var filterThumbnails: [ScanFilterMode: UIImage] = [:]
    @State private var renderPreviewTask: Task<Void, Never>? = nil

    // Optical Laser Sweep state
    @State private var sweepTrigger: Int = 0
    @State private var hasRunInitialSweep: Bool = false
    @State private var laserFrozenProgress: CGFloat? = nil
    @State private var forceReduceMotion: Bool = false

    // Modes & Comparison
    @State private var isCropMode: Bool = false
    @State private var isSplitCompare: Bool = false
    @State private var splitRatio: CGFloat = 0.50
    @State private var hitBoundaryLeft: Bool = false
    @State private var hitBoundaryRight: Bool = false

    @State private var isHoldingCompare: Bool = false
    @State private var showHoldHint: Bool = true
    @State private var showIntensityBar: Bool = false

    // Pinch-to-Zoom & Pan
    @State private var zoomScale: CGFloat = 1.0
    @State private var baseZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var basePanOffset: CGSize = .zero

    // Interactive Signature Sticker Editing
    @State private var activeSignatureID: UUID? = nil

    // Crop Dragging + Auto-Dodging Loupe
    @State private var draggingHandle: CropHandle? = nil
    @State private var dragStartQuad: DocumentQuad? = nil
    @State private var dragPointInView: CGPoint = .zero

    // Sheets & Pickers
    @State private var showSignatureSheet: Bool = false
    @State private var showWatermarkSheet: Bool = false
    @State private var showOCRSheet: Bool = false
    @State private var showRetakeCamera: Bool = false
    @State private var retakePhotoItem: PhotosPickerItem? = nil
    @State private var showRetakeSourceDialog: Bool = false
    @State private var showRetakePhotosPicker: Bool = false
    @State private var showSuggestedTitlePill: Bool = true

    @State private var ocrDraftText: String = ""
    @State private var isRunningOCR: Bool = false
    @State private var shareFileURL: URL? = nil
    @State private var showShareSheet: Bool = false
    @State private var toastText: String? = nil

    #if DEBUG
    @State private var lastRenderMs: Double = 0
    #endif

    private enum CropHandle: Equatable {
        case topLeft, topRight, bottomRight, bottomLeft
        case topEdge, rightEdge, bottomEdge, leftEdge
    }

    public init(documentID: UUID, page: ScanPage, isFreshCapture: Bool = false, onSaved: (() -> Void)? = nil) {
        self.documentID = documentID
        self.isFreshCapture = isFreshCapture
        self.onSaved = onSaved
        self._page = State(initialValue: page)
        self._originalSnapshot = State(initialValue: page)
    }

    private var hasUnsavedChanges: Bool {
        page != originalSnapshot
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !isCropMode {
                topStudioHeader
            }

            // Smart OCR Headline Rename Suggestion (beats CamScanner's generic timestamp name!)
            if !isCropMode, showSuggestedTitlePill,
               let suggested = page.suggestedHeadline,
               suggested != docTitle,
               docTitle.hasPrefix(L10n.tr("default_doc_prefix_scan")) || docTitle.hasPrefix("Scan") || docTitle.hasPrefix("扫描") {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.vermilion)
                    Text(L10n.fmt("editor_suggest_fmt", suggested))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DeskTheme.inkPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button(L10n.tr("editor_apply")) {
                        HapticsEngine.shared.tick()
                        docTitle = suggested
                        store.renameDocument(id: documentID, newTitle: suggested)
                        withAnimation(DeskTheme.snappySpring) { showSuggestedTitlePill = false }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DeskTheme.vermilion)

                    Button {
                        withAnimation(DeskTheme.snappySpring) { showSuggestedTitlePill = false }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(DeskTheme.inkTertiary)
                            .frame(width: 24, height: 24)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(DeskTheme.vermilionTint, in: Capsule())
                .padding(.horizontal, 20)
                .padding(.bottom, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Main Paper Stage
            GeometryReader { geo in
                ZStack {
                    DeskTheme.canvasBehindPage

                    if isCropMode, let rawImage {
                        cropCanvas(rawImage: rawImage, containerSize: geo.size)
                    } else if let enhancedPreview {
                        paperStageCanvas(enhanced: enhancedPreview, containerSize: geo.size)
                    } else {
                        ProgressView()
                            .tint(DeskTheme.vermilion)
                    }

                    // Top-right floating 36pt Split-Curtain Compare Button (Designer Spec §3.4)
                    if !isCropMode && page.filterMode != .original {
                        VStack {
                            HStack {
                                #if DEBUG
                                if lastRenderMs > 0 {
                                    Text(String(format: "GPU %.0fms", lastRenderMs))
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(DeskTheme.inkTertiary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(DeskTheme.cardSurface.opacity(0.8), in: Capsule())
                                }
                                #endif
                                Spacer()
                                Button {
                                    HapticsEngine.shared.tick()
                                    withAnimation(DeskTheme.snappySpring) {
                                        isSplitCompare.toggle()
                                        if isSplitCompare {
                                            zoomScale = 1.0
                                            panOffset = .zero
                                            splitRatio = 0.50
                                        }
                                    }
                                } label: {
                                    Image(systemName: "square.split.2x1")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(isSplitCompare ? .white : DeskTheme.inkPrimary)
                                        .frame(width: 44, height: 44)
                                        .background(
                                            Circle()
                                                .fill(isSplitCompare ? DeskTheme.vermilion : DeskTheme.cardSurface)
                                                .frame(width: 36, height: 36)
                                                .paperElevation()
                                        )
                                }
                                .accessibilityLabel(L10n.tr("editor_compare_a11y"))
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 10)
                            Spacer()
                        }
                    }

                    // Hold-to-Compare "Original" floating pill
                    if isHoldingCompare && !isCropMode && !isSplitCompare {
                        VStack {
                            Text(L10n.tr("filter_original"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(DeskTheme.overlayPillDark, in: Capsule())
                                .padding(.top, 14)
                            Spacer()
                        }
                        .transition(.opacity)
                        .allowsHitTesting(false)
                    }

                    // One-time subtle hold-to-compare hint (fades out after 3s)
                    if showHoldHint && !isCropMode && !isSplitCompare && page.filterMode != .original {
                        VStack {
                            Spacer()
                            Text(L10n.tr("editor_hold_hint"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(DeskTheme.overlayPillDark, in: Capsule())
                                .padding(.bottom, 12)
                        }
                        .transition(.opacity)
                        .allowsHitTesting(false)
                    }

                    // Ephemeral toast
                    if let toastText {
                        VStack {
                            Spacer()
                            Text(toastText)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(DeskTheme.overlayPillDark, in: Capsule())
                                .padding(.bottom, 16)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                    }
                }
            }

            // Bottom Controls
            if isCropMode {
                cropBottomBar
            } else {
                VStack(spacing: 0) {
                    // Tap-selected-filter-again 44pt Intensity Slider (Designer Spec §3.5)
                    if showIntensityBar && page.filterMode != .original {
                        HStack(spacing: 12) {
                            Text(L10n.tr("editor_intensity"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DeskTheme.inkSecondary)
                            Slider(value: $page.filterIntensity, in: 0.0...1.0) { editing in
                                if !editing { HapticsEngine.shared.tick() }
                            }
                            .tint(DeskTheme.vermilion)
                            .onChange(of: page.filterIntensity) { _, _ in
                                refreshEnhancedOnly(triggerLaser: false)
                            }
                            Text("\(Int(round(page.filterIntensity * 100)))%")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(DeskTheme.inkPrimary)
                                .frame(width: 38, alignment: .trailing)
                        }
                        .padding(.horizontal, 20)
                        .frame(height: 44)
                        .background(DeskTheme.cardSurface)
                        .overlay(alignment: .top) { Divider() }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // 104pt Real Live Thumbnail Filter Filmstrip
                    liveFilterFilmstrip

                    // 64pt Primary Action Bar (重拍 / 左转 / 裁剪 / 提取文字 / 签名 / 水印 + ✓)
                    primaryBottomActionBar
                }
                .background(DeskTheme.cardSurface.ignoresSafeArea(edges: .bottom))
            }
        }
        .background(DeskTheme.paperCanvas.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .confirmationDialog(L10n.tr("editor_unsaved_title"), isPresented: $showUnsavedDialog, titleVisibility: .visible) {
            Button(L10n.tr("editor_save_exit")) { saveAndExit() }
            Button(L10n.tr("editor_discard"), role: .destructive) { dismiss() }
            Button(L10n.tr("editor_keep_editing"), role: .cancel) {}
        }
        .confirmationDialog(L10n.tr("editor_retake_title"), isPresented: $showRetakeSourceDialog, titleVisibility: .visible) {
            if DocumentCameraScannerView.isHardwareSupported {
                Button(L10n.tr("editor_retake_cam")) { showRetakeCamera = true }
            }
            Button(L10n.tr("editor_retake_photo")) { showRetakePhotosPicker = true }
            Button(L10n.tr("home_cancel"), role: .cancel) {}
        }
        .photosPicker(isPresented: $showRetakePhotosPicker, selection: $retakePhotoItem, matching: .images)
        .fullScreenCover(isPresented: $showRetakeCamera) {
            DocumentCameraScannerView(
                onScanComplete: { images in
                    showRetakeCamera = false
                    if let first = images.first {
                        applyRetake(first, autoDetectQuad: false)
                    }
                },
                onCancel: { showRetakeCamera = false }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showSignatureSheet) {
            SignatureCanvasView(
                onSelectSaved: { filename in
                    let placement = SignaturePlacement(signatureImageFilename: filename)
                    page.signatures.append(placement)
                    activeSignatureID = placement.id
                },
                onCreateNew: { sigImg in
                    if let filename = store.saveSignatureImage(sigImg) {
                        let placement = SignaturePlacement(signatureImageFilename: filename)
                        page.signatures.append(placement)
                        activeSignatureID = placement.id
                    }
                }
            )
        }
        .sheet(isPresented: $showWatermarkSheet) {
            watermarkConfigSheet
        }
        .sheet(isPresented: $showOCRSheet) {
            editableOCRSheet
        }
        .sheet(isPresented: $showShareSheet) {
            if let shareFileURL {
                EditorActivityShareSheet(items: [shareFileURL])
            }
        }
        .onChange(of: retakePhotoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        retakePhotoItem = nil
                        applyRetake(img, autoDetectQuad: true)
                    }
                }
            }
        }
        .onAppear {
            if let doc = store.documents.first(where: { $0.id == documentID }) {
                docTitle = doc.title
            }
            ocrDraftText = page.ocrText
            rawImage = store.loadImage(filename: page.rawImageFilename)
            rebuildDeskewedOriginalAndThumbnails()
            refreshEnhancedOnly(triggerLaser: !hasRunInitialSweep && page.filterMode != .original)
            hasRunInitialSweep = true

            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                withAnimation(.easeOut(duration: 0.3)) { showHoldHint = false }
            }

            let args = ProcessInfo.processInfo.arguments
            if args.contains("--verify-reduce-motion") {
                forceReduceMotion = true
                showHoldHint = false
            }
            if args.contains("--verify-split") {
                isSplitCompare = true
                splitRatio = 0.50
                showHoldHint = false
            } else if args.contains("--verify-hold-original") {
                isHoldingCompare = true
                showHoldHint = false
            } else if args.contains("--verify-laser-mid") {
                laserFrozenProgress = 0.50
                showHoldHint = false
            } else if args.contains("--verify-laser-live") {
                showHoldHint = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                    previousEnhancedPreview = deskewedOriginalPreview
                    sweepTrigger += 1
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.35) {
                    previousEnhancedPreview = deskewedOriginalPreview
                    sweepTrigger += 1
                }
            } else if args.contains("--verify-crop-loupe") {
                isCropMode = true
                showHoldHint = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    draggingHandle = .topLeft
                    dragPointInView = CGPoint(x: page.quad.topLeft.x * 340, y: page.quad.topLeft.y * 450)
                }
            } else if args.contains("--verify-crop") {
                isCropMode = true
                showHoldHint = false
            } else if args.contains("--verify-intensity") {
                showIntensityBar = true
                showHoldHint = false
            } else if args.contains("--verify-signature") || args.contains("--verify-signature-transformed") {
                showHoldHint = false
                let transformed = args.contains("--verify-signature-transformed")
                let demoSig = UIGraphicsImageRenderer(size: CGSize(width: 260, height: 96)).image { ctx in
                    let cg = ctx.cgContext
                    cg.setStrokeColor(UIColor(red: 0.08, green: 0.14, blue: 0.36, alpha: 1).cgColor)
                    cg.setLineWidth(5)
                    cg.setLineCap(.round)
                    cg.setLineJoin(.round)
                    cg.move(to: CGPoint(x: 24, y: 66))
                    cg.addCurve(to: CGPoint(x: 112, y: 32), control1: CGPoint(x: 56, y: 12), control2: CGPoint(x: 84, y: 78))
                    cg.addCurve(to: CGPoint(x: 236, y: 54), control1: CGPoint(x: 152, y: 16), control2: CGPoint(x: 196, y: 80))
                    cg.strokePath()
                }
                if let fn = store.saveSignatureImage(demoSig) {
                    let sp = SignaturePlacement(
                        signatureImageFilename: fn,
                        centerX: transformed ? 0.44 : 0.64,
                        centerY: transformed ? 0.56 : 0.72,
                        widthRatio: transformed ? 0.46 : 0.34,
                        rotationDegrees: transformed ? -18 : -4
                    )
                    page.signatures = [sp]
                    activeSignatureID = sp.id
                }
            }
        }
    }

    // MARK: - 52pt Studio Header (Designer Spec §3.1 & §3.2)

    private var topStudioHeader: some View {
        HStack(spacing: 8) {
            Button {
                HapticsEngine.shared.tick()
                if hasUnsavedChanges {
                    showUnsavedDialog = true
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DeskTheme.inkPrimary)
                    .frame(width: 44, height: 44)
            }

            Spacer(minLength: 4)

            InlineEditableTitle(title: $docTitle) { committed in
                store.renameDocument(id: documentID, newTitle: committed)
            }

            Spacer(minLength: 4)

            Button(L10n.tr("home_done")) {
                saveAndExit()
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(DeskTheme.vermilion)
            .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background(DeskTheme.paperCanvas)
    }

    // MARK: - Paper Stage (Zoom + Laser Sweep + Hold Compare + White-Line Curtain + Interactive Signatures)

    private func paperStageCanvas(enhanced: UIImage, containerSize: CGSize) -> some View {
        let fitted = aspectFitSize(
            imageSize: enhanced.size,
            in: CGSize(width: containerSize.width - 32, height: containerSize.height - 28)
        )

        return ZStack {
            if isSplitCompare, let orig = deskewedOriginalPreview {
                splitCurtainView(original: orig, enhanced: enhanced, fitted: fitted)
            } else {
                ZStack {
                    if isHoldingCompare, let orig = deskewedOriginalPreview {
                        Image(uiImage: orig)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                    } else {
                        OpticalLaserSweepView(
                            oldImage: previousEnhancedPreview ?? deskewedOriginalPreview,
                            newImage: enhanced,
                            sweepTrigger: sweepTrigger,
                            size: fitted,
                            frozenProgress: laserFrozenProgress,
                            forceReduceMotion: forceReduceMotion
                        )
                    }

                    // Live Interactive Signature Stickers Layer
                    ForEach($page.signatures) { $sig in
                        if let sigImg = store.loadSignatureImage(filename: sig.signatureImageFilename) {
                            InteractiveSignatureSticker(
                                image: sigImg,
                                placement: $sig,
                                paperSize: fitted,
                                isSelected: activeSignatureID == sig.id,
                                onSelect: { activeSignatureID = sig.id },
                                onDelete: {
                                    HapticsEngine.shared.warning()
                                    page.signatures.removeAll { $0.id == sig.id }
                                    if activeSignatureID == sig.id { activeSignatureID = nil }
                                }
                            )
                        }
                    }
                }
                .frame(width: fitted.width, height: fitted.height)
                .coordinateSpace(name: "PaperStageSpace")
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .paperElevation()
                .scaleEffect(zoomScale)
                .offset(panOffset)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    HapticsEngine.shared.tick()
                    withAnimation(DeskTheme.snappySpring) {
                        if zoomScale > 1.1 {
                            zoomScale = 1.0
                            baseZoomScale = 1.0
                            panOffset = .zero
                            basePanOffset = .zero
                        } else {
                            zoomScale = 2.0
                            baseZoomScale = 2.0
                        }
                    }
                }
                .onTapGesture(count: 1) {
                    activeSignatureID = nil
                }
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { val in
                            let next = min(max(baseZoomScale * val.magnification, 1.0), 4.0)
                            zoomScale = next
                            if next <= 1.01 { panOffset = .zero; basePanOffset = .zero }
                        }
                        .onEnded { _ in
                            baseZoomScale = zoomScale
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { val in
                            guard zoomScale > 1.05 else { return }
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
                .onLongPressGesture(minimumDuration: 0.20, maximumDistance: 16, pressing: { pressing in
                    guard zoomScale <= 1.05, activeSignatureID == nil, page.filterMode != .original else { return }
                    if pressing != isHoldingCompare {
                        HapticsEngine.shared.comparePeek()
                        withAnimation(.easeInOut(duration: 0.12)) {
                            isHoldingCompare = pressing
                        }
                    }
                }, perform: {})
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - White-Line Split-Curtain Comparator (Designer Spec §3.4: Left Original, Right Filter)

    private func splitCurtainView(original: UIImage, enhanced: UIImage, fitted: CGSize) -> some View {
        ZStack {
            // Right layer: Enhanced Filter
            Image(uiImage: enhanced)
                .resizable()
                .frame(width: fitted.width, height: fitted.height)

            // Left layer (clipped to splitRatio): True Raw Original
            Image(uiImage: original)
                .resizable()
                .frame(width: fitted.width, height: fitted.height)
                .mask(
                    HStack(spacing: 0) {
                        Rectangle().frame(width: fitted.width * splitRatio)
                        Spacer(minLength: 0)
                    }
                )

            // Top Corner Pills: Left "原图" (ink @ 0.72), Right Filter Name (vermilion)
            VStack {
                HStack {
                    Text(L10n.tr("filter_original"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(DeskTheme.overlayPillDark, in: Capsule())
                    Spacer()
                    Text(page.filterMode.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(DeskTheme.vermilion, in: Capsule())
                        .padding(.trailing, 44)
                }
                .padding(10)
                Spacer()
            }
            .frame(width: fitted.width, height: fitted.height)

            // 2pt Pure White Divider with subtle dual ink shadows + 36pt White Circle Handle
            let dividerX = fitted.width * splitRatio
            ZStack {
                Rectangle()
                    .fill(DeskTheme.inkPrimary.opacity(0.18))
                    .frame(width: 4, height: fitted.height)
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: fitted.height)

                Circle()
                    .fill(Color.white)
                    .frame(width: 36, height: 36)
                    .paperElevation()
                    .overlay(
                        Image(systemName: "arrow.left.and.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DeskTheme.inkPrimary)
                    )
                    .onTapGesture(count: 2) {
                        HapticsEngine.shared.tick()
                        withAnimation(DeskTheme.snappySpring) { splitRatio = 0.50 }
                    }
            }
            .position(x: dividerX, y: fitted.height / 2)
        }
        .frame(width: fitted.width, height: fitted.height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .paperElevation()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let next = min(max(value.location.x / max(fitted.width, 1), 0.0), 1.0)
                    if next <= 0.01 && !hitBoundaryLeft {
                        hitBoundaryLeft = true
                        HapticsEngine.shared.boundaryBump()
                    } else if next > 0.04 {
                        hitBoundaryLeft = false
                    }
                    if next >= 0.99 && !hitBoundaryRight {
                        hitBoundaryRight = true
                        HapticsEngine.shared.boundaryBump()
                    } else if next < 0.96 {
                        hitBoundaryRight = false
                    }
                    splitRatio = next
                }
        )
    }

    // MARK: - 104pt Live GPU Thumbnail Filter Filmstrip (Designer Spec §3.5)

    private var liveFilterFilmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ScanFilterMode.allCases) { mode in
                        let selected = page.filterMode == mode
                        Button {
                            HapticsEngine.shared.tick()
                            if selected {
                                if mode != .original {
                                    withAnimation(DeskTheme.snappySpring) {
                                        showIntensityBar.toggle()
                                    }
                                }
                            } else {
                                withAnimation(DeskTheme.snappySpring) {
                                    page.filterMode = mode
                                    if mode == .original { showIntensityBar = false }
                                }
                                refreshEnhancedOnly(triggerLaser: mode != .original)
                            }
                        } label: {
                            VStack(spacing: 5) {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if let thumb = filterThumbnails[mode] {
                                            Image(uiImage: thumb)
                                                .resizable()
                                                .scaledToFill()
                                                .transition(.opacity.animation(.easeIn(duration: 0.2)))
                                        } else {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(DeskTheme.subtleSurface)
                                                .overlay(
                                                    Image(systemName: mode.iconName)
                                                        .font(.system(size: 16))
                                                        .foregroundStyle(DeskTheme.inkTertiary)
                                                )
                                        }
                                    }
                                    .frame(width: 60, height: 74)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(selected ? DeskTheme.vermilion : DeskTheme.hairline, lineWidth: selected ? 2.2 : 1)
                                    )

                                    if mode.isRecommended {
                                        Text(L10n.tr("editor_badge_rec"))
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(DeskTheme.vermilion, in: Capsule())
                                            .padding(3)
                                    }
                                }

                                Text(mode.shortTitle)
                                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? DeskTheme.vermilion : DeskTheme.inkSecondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 64)
                        }
                        .id(mode)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .frame(height: 106)
            .onAppear {
                proxy.scrollTo(page.filterMode, anchor: .center)
            }
        }
    }

    // MARK: - 64pt Bottom Primary Action Bar (Designer Spec §3.8)

    private var primaryBottomActionBar: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                toolButton(icon: "camera.rotate", title: L10n.tr("editor_tool_retake")) {
                    HapticsEngine.shared.tick()
                    showRetakeSourceDialog = true
                }
                toolButton(icon: "rotate.left", title: L10n.tr("editor_tool_rotate")) {
                    HapticsEngine.shared.comparePeek()
                    withAnimation(DeskTheme.snappySpring) {
                        page.rotationSteps = (page.rotationSteps + 3) % 4
                    }
                    rebuildDeskewedOriginalAndThumbnails()
                    refreshEnhancedOnly(triggerLaser: false)
                }
                toolButton(icon: "crop", title: L10n.tr("editor_tool_crop")) {
                    HapticsEngine.shared.tick()
                    withAnimation(DeskTheme.snappySpring) {
                        isSplitCompare = false
                        isCropMode = true
                    }
                }
                toolButton(icon: "text.viewfinder", title: L10n.tr("editor_tool_ocr"), badgeCount: page.ocrParagraphCount) {
                    HapticsEngine.shared.tick()
                    openEditableOCR()
                }
                toolButton(icon: "signature", title: L10n.tr("editor_tool_sign")) {
                    HapticsEngine.shared.tick()
                    showSignatureSheet = true
                }
                toolButton(icon: "drop.halffull", title: L10n.tr("editor_tool_wm")) {
                    HapticsEngine.shared.tick()
                    showWatermarkSheet = true
                }
            }

            // Primary Confirm Capsule (64 × 44, vermilion gradient, symmetric 16pt horizontal margin)
            Button {
                saveAndExit()
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 44)
                    .background(DeskTheme.vermilionGradient, in: Capsule())
                    .shadow(color: DeskTheme.vermilion.opacity(0.32), radius: 8, y: 3)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
        .overlay(alignment: .top) { Divider() }
    }

    private func toolButton(icon: String, title: String, badgeCount: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .regular))
                        .frame(width: 26, height: 22)
                    if badgeCount > 0 {
                        Text("\(min(badgeCount, 99))")
                            .font(.system(size: 9, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 15, minHeight: 15)
                            .background(DeskTheme.vermilion, in: Capsule())
                            .offset(x: 8, y: -4)
                    }
                }
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(DeskTheme.inkPrimary)
            .frame(maxWidth: .infinity, minHeight: 54)
        }
    }

    // MARK: - Precision Quad Crop Canvas (4 Corners + 4 Edge Midpoints + Auto-Dodging 96pt 2.5x Loupe)

    private func cropCanvas(rawImage: UIImage, containerSize: CGSize) -> some View {
        let fitted = aspectFitSize(
            imageSize: rawImage.size,
            in: CGSize(width: containerSize.width - 36, height: containerSize.height - 32)
        )

        func pt(_ norm: CGPoint) -> CGPoint {
            CGPoint(x: norm.x * fitted.width, y: norm.y * fitted.height)
        }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }

        let tl = pt(page.quad.topLeft)
        let tr = pt(page.quad.topRight)
        let br = pt(page.quad.bottomRight)
        let bl = pt(page.quad.bottomLeft)

        let topMid = mid(tl, tr)
        let rightMid = mid(tr, br)
        let bottomMid = mid(br, bl)
        let leftMid = mid(bl, tl)

        return ZStack {
            Image(uiImage: rawImage)
                .resizable()
                .frame(width: fitted.width, height: fitted.height)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            Path { p in
                p.move(to: tl); p.addLine(to: tr); p.addLine(to: br); p.addLine(to: bl); p.closeSubpath()
            }
            .fill(DeskTheme.vermilion.opacity(0.10))

            Path { p in
                p.move(to: tl); p.addLine(to: tr); p.addLine(to: br); p.addLine(to: bl); p.closeSubpath()
            }
            .stroke(DeskTheme.vermilion, style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))

            // 4 Edge Midpoint Handles (24 × 8 white capsules)
            edgeHandle(center: topMid, angle: angleBetween(tl, tr), handle: .topEdge, fitted: fitted)
            edgeHandle(center: rightMid, angle: angleBetween(tr, br), handle: .rightEdge, fitted: fitted)
            edgeHandle(center: bottomMid, angle: angleBetween(br, bl), handle: .bottomEdge, fitted: fitted)
            edgeHandle(center: leftMid, angle: angleBetween(bl, tl), handle: .leftEdge, fitted: fitted)

            // 4 Corner Handles (28pt white circle + 2pt vermilion ring)
            cornerHandle(center: tl, handle: .topLeft, fitted: fitted)
            cornerHandle(center: tr, handle: .topRight, fitted: fitted)
            cornerHandle(center: br, handle: .bottomRight, fitted: fitted)
            cornerHandle(center: bl, handle: .bottomLeft, fitted: fitted)

            // Smart Auto-Dodging 96pt 2.5x Magnifying Loupe (NEVER occluded by finger at top edge!)
            if draggingHandle != nil {
                let isNearTop = dragPointInView.y < 126
                let loupeY = isNearTop ? min(dragPointInView.y + 88, fitted.height - 54) : max(dragPointInView.y - 88, 54)
                let loupeX = min(max(dragPointInView.x, 54), fitted.width - 54)
                loupeView(rawImage: rawImage, fitted: fitted, focus: dragPointInView)
                    .position(x: loupeX, y: loupeY)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: fitted.width, height: fitted.height)
    }

    private func cornerHandle(center: CGPoint, handle: CropHandle, fitted: CGSize) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 28, height: 28)
            .overlay(Circle().strokeBorder(DeskTheme.vermilion, lineWidth: 2.5))
            .paperElevation()
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(center)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if draggingHandle != handle {
                            draggingHandle = handle
                            dragStartQuad = page.quad
                            HapticsEngine.shared.softTap()
                        }
                        let nx = min(max(val.location.x / max(fitted.width, 1), 0), 1)
                        let ny = min(max(val.location.y / max(fitted.height, 1), 0), 1)
                        var candidate = page.quad
                        switch handle {
                        case .topLeft: candidate.topLeft = CGPoint(x: nx, y: ny)
                        case .topRight: candidate.topRight = CGPoint(x: nx, y: ny)
                        case .bottomRight: candidate.bottomRight = CGPoint(x: nx, y: ny)
                        case .bottomLeft: candidate.bottomLeft = CGPoint(x: nx, y: ny)
                        default: break
                        }
                        if candidate.isValidConvex {
                            page.quad = candidate
                            dragPointInView = CGPoint(x: nx * fitted.width, y: ny * fitted.height)
                        }
                    }
                    .onEnded { _ in
                        draggingHandle = nil
                        dragStartQuad = nil
                        HapticsEngine.shared.tick()
                    }
            )
    }

    private func edgeHandle(center: CGPoint, angle: Angle, handle: CropHandle, fitted: CGSize) -> some View {
        Capsule()
            .fill(Color.white)
            .frame(width: 26, height: 9)
            .overlay(Capsule().strokeBorder(DeskTheme.vermilion, lineWidth: 1.8))
            .rotationEffect(angle)
            .paperElevation()
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(center)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if draggingHandle != handle {
                            draggingHandle = handle
                            dragStartQuad = page.quad
                            HapticsEngine.shared.softTap()
                        }
                        guard let start = dragStartQuad else { return }
                        let dx = val.translation.width / max(fitted.width, 1)
                        let dy = val.translation.height / max(fitted.height, 1)
                        var cand = start
                        switch handle {
                        case .topEdge:
                            cand.topLeft.y += dy; cand.topRight.y += dy
                        case .bottomEdge:
                            cand.bottomLeft.y += dy; cand.bottomRight.y += dy
                        case .leftEdge:
                            cand.topLeft.x += dx; cand.bottomLeft.x += dx
                        case .rightEdge:
                            cand.topRight.x += dx; cand.bottomRight.x += dx
                        default: break
                        }
                        cand = cand.clamped()
                        if cand.isValidConvex {
                            page.quad = cand
                            dragPointInView = CGPoint(
                                x: min(max(val.location.x, 0), fitted.width),
                                y: min(max(val.location.y, 0), fitted.height)
                            )
                        }
                    }
                    .onEnded { _ in
                        draggingHandle = nil
                        dragStartQuad = nil
                        HapticsEngine.shared.tick()
                    }
            )
    }

    private func loupeView(rawImage: UIImage, fitted: CGSize, focus: CGPoint) -> some View {
        let zoom: CGFloat = 2.5
        return Image(uiImage: rawImage)
            .resizable()
            .frame(width: fitted.width * zoom, height: fitted.height * zoom)
            .offset(
                x: (fitted.width / 2 - focus.x) * zoom,
                y: (fitted.height / 2 - focus.y) * zoom
            )
            .frame(width: 96, height: 96)
            .clipShape(Circle())
            .overlay {
                Path { p in
                    p.move(to: CGPoint(x: 48, y: 26)); p.addLine(to: CGPoint(x: 48, y: 70))
                    p.move(to: CGPoint(x: 26, y: 48)); p.addLine(to: CGPoint(x: 70, y: 48))
                }
                .stroke(DeskTheme.vermilion, lineWidth: 1.6)
            }
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
            .overlay(Circle().strokeBorder(DeskTheme.vermilion, lineWidth: 1.5))
            .paperElevation()
    }

    private var cropBottomBar: some View {
        HStack(spacing: 12) {
            Button {
                guard let rawImage else { return }
                HapticsEngine.shared.shutterSnap()
                let detected = ScanImageEngine.shared.detectDocumentQuad(in: rawImage)
                withAnimation(DeskTheme.snappySpring) { page.quad = detected }
            } label: {
                Label(L10n.tr("crop_auto"), systemImage: "viewfinder")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DeskTheme.inkPrimary)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                HapticsEngine.shared.tick()
                withAnimation(DeskTheme.snappySpring) { page.quad = .fullFrame }
            } label: {
                Text(L10n.tr("crop_full"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DeskTheme.inkPrimary)
                    .frame(width: 72, height: 46)
                    .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                HapticsEngine.shared.tick()
                withAnimation(DeskTheme.snappySpring) { isCropMode = false }
                rebuildDeskewedOriginalAndThumbnails()
                refreshEnhancedOnly(triggerLaser: page.filterMode != .original)
            } label: {
                Text(L10n.tr("crop_done"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(DeskTheme.vermilionGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(DeskTheme.cardSurface.ignoresSafeArea(edges: .bottom))
    }

    // MARK: - Full Watermark Half-Sheet (Presets, Opacity, Density, Angle, Ink Color)

    private var watermarkConfigSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle(L10n.tr("wm_enable"), isOn: $page.watermark.isEnabled)
                        .font(.system(size: 15, weight: .semibold))
                        .tint(DeskTheme.vermilion)
                        .onChange(of: page.watermark.isEnabled) { _, _ in refreshEnhancedOnly(triggerLaser: false) }

                    if page.watermark.isEnabled {
                        TextField(L10n.tr("wm_input_placeholder"), text: $page.watermark.text)
                            .font(.system(size: 14))
                            .padding(12)
                            .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onChange(of: page.watermark.text) { _, _ in refreshEnhancedOnly(triggerLaser: false) }

                        let presets: [(label: String, full: String)] = [
                            (L10n.tr("wm_short_hr"), L10n.tr("wm_preset_hr")),
                            (L10n.tr("wm_short_rent"), L10n.tr("wm_preset_rent")),
                            (L10n.tr("wm_short_bank"), L10n.tr("wm_preset_bank")),
                            (L10n.tr("wm_short_conf"), L10n.tr("wm_preset_conf"))
                        ]
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(presets, id: \.full) { p in
                                    Button(p.label) {
                                        HapticsEngine.shared.tick()
                                        page.watermark.text = p.full
                                        refreshEnhancedOnly(triggerLaser: false)
                                    }
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(page.watermark.text == p.full ? .white : DeskTheme.inkPrimary)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 34)
                                    .background(Capsule().fill(page.watermark.text == p.full ? DeskTheme.vermilion : DeskTheme.subtleSurface))
                                }
                            }
                        }

                        VStack(spacing: 12) {
                            HStack {
                                Text(L10n.tr("wm_opacity")).font(.system(size: 13)).frame(width: 58, alignment: .leading)
                                Slider(value: $page.watermark.opacity, in: 0.08...0.45)
                                    .tint(DeskTheme.vermilion)
                                    .onChange(of: page.watermark.opacity) { _, _ in refreshEnhancedOnly(triggerLaser: false) }
                            }
                            HStack {
                                Text(L10n.tr("wm_density")).font(.system(size: 13)).frame(width: 58, alignment: .leading)
                                Slider(value: $page.watermark.density, in: 0.65...1.6)
                                    .tint(DeskTheme.vermilion)
                                    .onChange(of: page.watermark.density) { _, _ in refreshEnhancedOnly(triggerLaser: false) }
                            }
                            HStack {
                                Text(L10n.tr("wm_angle")).font(.system(size: 13)).frame(width: 58, alignment: .leading)
                                Picker(L10n.tr("wm_angle"), selection: $page.watermark.angleDegrees) {
                                    Text("0°").tag(0.0)
                                    Text("30°").tag(-30.0)
                                    Text("45°").tag(-45.0)
                                }
                                .pickerStyle(.segmented)
                                .onChange(of: page.watermark.angleDegrees) { _, _ in refreshEnhancedOnly(triggerLaser: false) }
                            }
                            HStack(spacing: 10) {
                                Text(L10n.tr("wm_color")).font(.system(size: 13)).frame(width: 58, alignment: .leading)
                                ForEach([(L10n.tr("ink_red"), "#C9301F"), (L10n.tr("ink_gray"), "#4A4640"), (L10n.tr("ink_blue"), "#1D4D9F")], id: \.1) { label, hex in
                                    Button(label) {
                                        HapticsEngine.shared.tick()
                                        page.watermark.tintHex = hex
                                        refreshEnhancedOnly(triggerLaser: false)
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(page.watermark.tintHex == hex ? .white : DeskTheme.inkPrimary)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 34)
                                    .background(Capsule().fill(page.watermark.tintHex == hex ? DeskTheme.inkPrimary : DeskTheme.subtleSurface))
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle(L10n.tr("wm_sheet_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("home_done")) { showWatermarkSheet = false }
                        .foregroundStyle(DeskTheme.vermilion)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Editable OCR Half-Sheet + TXT / RTF Export (Red Line 2.7)

    private var editableOCRSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    Label(L10n.tr("ocr_offline_badge"), systemImage: "cpu")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DeskTheme.sage)
                    Spacer()
                    Button {
                        runPageOCR()
                    } label: {
                        Label(isRunningOCR ? L10n.tr("ocr_running") : L10n.tr("ocr_rerun"), systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DeskTheme.vermilion)
                    }
                    .disabled(isRunningOCR)
                }

                TextEditor(text: $ocrDraftText)
                    .font(.system(size: 15))
                    .foregroundStyle(DeskTheme.inkPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 1))

                HStack(spacing: 10) {
                    Button {
                        commitOCREdit()
                        UIPasteboard.general.string = ocrDraftText
                        HapticsEngine.shared.success()
                        showOCRSheet = false
                        showToast(L10n.fmt("ocr_copied_fmt", ocrDraftText.count))
                    } label: {
                        Label(L10n.tr("ocr_copy_all"), systemImage: "doc.on.doc.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(DeskTheme.vermilionGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Menu {
                        Button(L10n.tr("ocr_export_word")) {
                            commitOCREdit()
                            if let url = try? PDFExportEngine.shared.exportEditableWordRTF(title: docTitle, pageTexts: [ocrDraftText]) {
                                shareFileURL = url
                                showOCRSheet = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showShareSheet = true }
                            }
                        }
                        Button(L10n.tr("ocr_export_txt")) {
                            commitOCREdit()
                            if let url = try? PDFExportEngine.shared.exportPlainText(title: docTitle, pageTexts: [ocrDraftText]) {
                                shareFileURL = url
                                showOCRSheet = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showShareSheet = true }
                            }
                        }
                    } label: {
                        Label(L10n.tr("ocr_export_btn"), systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(DeskTheme.inkPrimary)
                            .padding(.horizontal, 16)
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
                    Button(L10n.tr("home_close")) {
                        commitOCREdit()
                        showOCRSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Processing & Actions

    private func rebuildDeskewedOriginalAndThumbnails() {
        guard let rawImage else { return }
        let quad = page.quad
        let rot = page.rotationSteps

        deskewedOriginalPreview = ScanImageEngine.shared.processPage(
            rawImage: rawImage,
            quad: quad,
            filterMode: .original,
            rotationSteps: rot,
            maxLongEdge: 1280
        )

        Task.detached(priority: .userInitiated) {
            let thumbs = ScanImageEngine.shared.generateFilterThumbnails(
                rawImage: rawImage,
                quad: quad,
                rotationSteps: rot,
                thumbLongEdge: 256
            )
            await MainActor.run {
                withAnimation(.easeIn(duration: 0.2)) {
                    self.filterThumbnails = thumbs
                }
            }
        }
    }

    private func refreshEnhancedOnly(triggerLaser: Bool) {
        guard let rawImage else { return }
        let snapshotPage = page
        let previous = enhancedPreview ?? deskewedOriginalPreview
        renderPreviewTask?.cancel()
        renderPreviewTask = Task.detached(priority: .userInitiated) {
            let start = CFAbsoluteTimeGetCurrent()
            // Render paper + watermark off main thread so 120Hz slider drags never hitch!
            let rendered = ScanImageEngine.shared.processPage(
                rawImage: rawImage,
                quad: snapshotPage.quad,
                filterMode: snapshotPage.filterMode,
                filterIntensity: snapshotPage.filterIntensity,
                rotationSteps: snapshotPage.rotationSteps,
                brightness: snapshotPage.brightness,
                contrast: snapshotPage.contrast,
                watermark: snapshotPage.watermark,
                signatures: [],
                maxLongEdge: 1280
            )
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
            if Task.isCancelled { return }
            await MainActor.run {
                #if DEBUG
                lastRenderMs = elapsedMs
                #endif
                _ = elapsedMs
                previousEnhancedPreview = previous
                enhancedPreview = rendered
                if triggerLaser {
                    sweepTrigger += 1
                }
            }
        }
    }

    private func applyRetake(_ newRaw: UIImage, autoDetectQuad: Bool) {
        if let updated = store.retakePage(documentID: documentID, pageID: page.id, newRawImage: newRaw, autoDetectQuad: autoDetectQuad) {
            page = updated
            originalSnapshot = updated
            rawImage = store.loadImage(filename: updated.rawImageFilename)
            rebuildDeskewedOriginalAndThumbnails()
            refreshEnhancedOnly(triggerLaser: true)
            showToast(L10n.tr("editor_retake_toast"))
        }
    }

    private func openEditableOCR() {
        ocrDraftText = page.ocrText
        showOCRSheet = true
        if page.ocrText.isEmpty {
            runPageOCR()
        }
    }

    private func runPageOCR() {
        guard let img = enhancedPreview else { return }
        isRunningOCR = true
        Task {
            let res = await OCREngine.shared.recognizeText(in: img)
            await MainActor.run {
                page.ocrText = res.fullText
                page.ocrBlocks = res.blocks
                ocrDraftText = res.fullText
                isRunningOCR = false
            }
        }
    }

    private func commitOCREdit() {
        if ocrDraftText != page.ocrText {
            page.ocrText = ocrDraftText
            store.updatePageOCRText(documentID: documentID, pageID: page.id, newText: ocrDraftText)
        }
    }

    private func saveAndExit() {
        activeSignatureID = nil
        HapticsEngine.shared.success()
        store.updatePage(documentID: documentID, page: page, reprocessImage: true)
        Task { await store.runOCR(forDocumentID: documentID) }
        if isFreshCapture && ReviewPromptManager.shared.recordCompletedScan() {
            ReviewPromptManager.shared.requestNativeReviewIfEligible(afterDelay: 1.5)
        }
        onSaved?()
        dismiss()
    }

    private func showToast(_ text: String) {
        withAnimation(DeskTheme.snappySpring) { toastText = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation(.easeOut(duration: 0.25)) { toastText = nil }
        }
    }

    private func angleBetween(_ a: CGPoint, _ b: CGPoint) -> Angle {
        Angle(radians: atan2(b.y - a.y, b.x - a.x))
    }

    private func aspectFitSize(imageSize: CGSize, in bounds: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        return CGSize(width: max(imageSize.width * scale, 40), height: max(imageSize.height * scale, 40))
    }
}

// MARK: - Interactive Draggable / Scalable / Rotatable Signature Sticker (4-Corner Handles!)

private struct InteractiveSignatureSticker: View {
    let image: UIImage
    @Binding var placement: SignaturePlacement
    let paperSize: CGSize
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var dragStartCenter: CGPoint? = nil
    @State private var baseWidthRatio: Double? = nil
    @State private var baseRotation: Double? = nil
    @State private var handleStartDist: CGFloat? = nil
    @State private var handleStartAngle: Double? = nil
    @State private var handleStartRatio: Double? = nil
    @State private var handleStartRot: Double? = nil

    var body: some View {
        let sigW = paperSize.width * CGFloat(placement.widthRatio)
        let aspect = image.size.height / max(image.size.width, 1)
        let sigH = sigW * aspect
        let boxW = sigW + 20
        let boxH = sigH + 20

        ZStack {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .blendMode(.multiply)
                .frame(width: sigW, height: sigH)
                .padding(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isSelected ? DeskTheme.vermilion : Color.clear,
                            style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                        )
                )

            if isSelected {
                // Top-Left: Delete Handle
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(DeskTheme.vermilion, .white)
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                }
                .position(x: 0, y: 0)

                // Top-Right: Corner Scale Indicator Handle
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(DeskTheme.vermilion, lineWidth: 2))
                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                    .position(x: boxW, y: 0)

                // Bottom-Left: Corner Scale Indicator Handle
                Circle()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(DeskTheme.vermilion, lineWidth: 2))
                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                    .position(x: 0, y: boxH)

                // Bottom-Right: Active 1-Finger Drag-to-Scale & Rotate Handle!
                ZStack {
                    Circle()
                        .fill(DeskTheme.vermilion)
                        .frame(width: 24, height: 24)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .position(x: boxW, y: boxH)
                .gesture(
                    DragGesture(coordinateSpace: .named("PaperStageSpace"))
                        .onChanged { val in
                            let cx = paperSize.width * CGFloat(placement.centerX)
                            let cy = paperSize.height * CGFloat(placement.centerY)
                            let dx = val.location.x - cx
                            let dy = val.location.y - cy
                            let dist = max(hypot(dx, dy), 16)
                            let ang = atan2(Double(dy), Double(dx)) * 180.0 / .pi
                            if handleStartDist == nil {
                                handleStartDist = dist
                                handleStartAngle = ang
                                handleStartRatio = placement.widthRatio
                                handleStartRot = placement.rotationDegrees
                            }
                            if let sDist = handleStartDist, let sAng = handleStartAngle,
                               let sRatio = handleStartRatio, let sRot = handleStartRot {
                                placement.widthRatio = min(max(sRatio * Double(dist / sDist), 0.14), 0.72)
                                placement.rotationDegrees = sRot + (ang - sAng)
                            }
                        }
                        .onEnded { _ in
                            handleStartDist = nil
                            handleStartAngle = nil
                            handleStartRatio = nil
                            handleStartRot = nil
                            HapticsEngine.shared.tick()
                        }
                )
            }
        }
        .frame(width: boxW, height: boxH)
        .rotationEffect(.degrees(placement.rotationDegrees))
        .position(
            x: paperSize.width * CGFloat(placement.centerX),
            y: paperSize.height * CGFloat(placement.centerY)
        )
        .onTapGesture {
            HapticsEngine.shared.tick()
            onSelect()
        }
        .gesture(
            DragGesture()
                .onChanged { val in
                    if dragStartCenter == nil {
                        onSelect()
                        dragStartCenter = CGPoint(x: placement.centerX, y: placement.centerY)
                    }
                    guard let start = dragStartCenter else { return }
                    placement.centerX = min(max(start.x + Double(val.translation.width / max(paperSize.width, 1)), 0.08), 0.92)
                    placement.centerY = min(max(start.y + Double(val.translation.height / max(paperSize.height, 1)), 0.06), 0.94)
                }
                .onEnded { _ in dragStartCenter = nil }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { val in
                    if baseWidthRatio == nil { baseWidthRatio = placement.widthRatio }
                    guard let base = baseWidthRatio else { return }
                    placement.widthRatio = min(max(base * Double(val.magnification), 0.12), 0.72)
                }
                .onEnded { _ in baseWidthRatio = nil }
        )
        .simultaneousGesture(
            RotateGesture()
                .onChanged { val in
                    if baseRotation == nil { baseRotation = placement.rotationDegrees }
                    guard let base = baseRotation else { return }
                    placement.rotationDegrees = base + val.rotation.degrees
                }
                .onEnded { _ in baseRotation = nil }
        )
    }
}

private struct EditorActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
