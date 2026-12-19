import SwiftUI
import PhotosUI

/// National-standard 1:1 A4 ID Card Studio (85.6mm × 54mm on 210mm × 297mm A4):
/// - Supports both live camera capture AND photo library import for Front & Back
/// - Automatically runs Vision quad detection, perspective deskew & shadow clean before layout
/// - Empty A4 preview renders true 1:1 dashed card position guides (Designer Spec §5)
/// - Debug sample helper strictly hidden behind `#if DEBUG`
public struct IDCardStudioView: View {
    @Environment(DocumentStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var rawFrontImage: UIImage?
    @State private var rawBackImage: UIImage?
    @State private var frontImage: UIImage?
    @State private var backImage: UIImage?
    @State private var frontAutoDeskew: Bool = true
    @State private var backAutoDeskew: Bool = true
    @State private var frontPicker: PhotosPickerItem?
    @State private var backPicker: PhotosPickerItem?
    @State private var cameraTarget: CardSide? = nil

    @State private var colorStyle: ScanImageEngine.IDCardColorStyle = .hdColor
    @State private var saveToVault: Bool
    @State private var watermark = WatermarkConfig(isEnabled: true, text: L10n.tr("wm_default"), opacity: 0.18)
    @State private var previewSheet: UIImage?
    @State private var docTitle: String = L10n.tr("id_default_title")

    public let onCreated: (ScanDocument) -> Void

    private enum CardSide: Identifiable {
        case front, back
        var id: Int { self == .front ? 0 : 1 }
    }

    private var presets: [(label: String, full: String)] {
        [
            (L10n.tr("wm_short_hr"), L10n.tr("wm_preset_hr")),
            (L10n.tr("wm_short_rent"), L10n.tr("wm_preset_rent")),
            (L10n.tr("wm_short_bank"), L10n.tr("wm_preset_bank")),
            (L10n.tr("wm_short_broadband"), L10n.tr("wm_preset_broadband"))
        ]
    }

    public init(defaultLockToVault: Bool = false, onCreated: @escaping (ScanDocument) -> Void) {
        self._saveToVault = State(initialValue: defaultLockToVault)
        self.onCreated = onCreated
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Live A4 1:1 Preview Card with Authentic Dashed Card Position Guides
                    VStack(spacing: 12) {
                        HStack {
                            Label(L10n.tr("id_header_title"), systemImage: "rectangle.portrait.on.rectangle.portrait")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DeskTheme.inkPrimary)
                            Spacer()
                            Label(L10n.tr("id_local_badge"), systemImage: "lock.shield.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DeskTheme.sage)
                        }

                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white)
                                .frame(width: 196, height: 278)
                                .paperElevation()

                            if let previewSheet {
                                Image(uiImage: previewSheet)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .frame(width: 192, height: 274)
                            } else {
                                let cardW: CGFloat = 196 * PDFExportEngine.idCardWidthToA4Ratio
                                let cardH: CGFloat = cardW * PDFExportEngine.idCardHeightToWidthRatio
                                VStack(spacing: 28) {
                                    dashedCardGuide(title: L10n.tr("id_front_slot"), width: cardW, height: cardH)
                                    dashedCardGuide(title: L10n.tr("id_back_slot"), width: cardW, height: cardH)
                                }
                                .frame(width: 196, height: 278)
                            }
                        }
                        .frame(maxWidth: .infinity)

                        #if DEBUG
                        if frontImage == nil {
                            Button(L10n.tr("id_debug_demo")) {
                                HapticsEngine.shared.tick()
                                rawFrontImage = ScanImageEngine.shared.generateSampleIDCard(isFront: true)
                                rawBackImage = ScanImageEngine.shared.generateSampleIDCard(isFront: false)
                                frontAutoDeskew = false
                                backAutoDeskew = false
                                reprocessCardsAndPreview()
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DeskTheme.inkTertiary)
                        }
                        #endif
                    }
                    .padding(16)
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Color Mode (600-DPI True Color Portrait vs B&W Photocopy) + Privacy Vault Lock
                    VStack(spacing: 12) {
                        HStack {
                            Label(L10n.tr("id_color_mode"), systemImage: "paintpalette")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DeskTheme.inkPrimary)
                            Spacer()
                            Picker(L10n.tr("id_color_mode"), selection: $colorStyle) {
                                Text(L10n.tr("id_mode_color")).tag(ScanImageEngine.IDCardColorStyle.hdColor)
                                Text(L10n.tr("id_mode_bw")).tag(ScanImageEngine.IDCardColorStyle.bwPhotocopy)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 176)
                        }

                        Divider()

                        Toggle(isOn: $saveToVault) {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.shield.fill")
                                    .foregroundStyle(DeskTheme.sage)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.tr("id_vault_toggle"))
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(DeskTheme.inkPrimary)
                                    Text(L10n.tr("id_vault_sub"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(DeskTheme.inkSecondary)
                                }
                            }
                        }
                        .tint(DeskTheme.sage)
                    }
                    .padding(16)
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Dual Entry (Camera Scan + Photo Library) for Front & Back
                    HStack(spacing: 12) {
                        cardCaptureTile(
                            title: L10n.tr("id_front_label"),
                            image: frontImage,
                            picker: $frontPicker,
                            onCamera: { cameraTarget = .front }
                        )
                        cardCaptureTile(
                            title: L10n.tr("id_back_label"),
                            image: backImage,
                            picker: $backPicker,
                            onCamera: { cameraTarget = .back }
                        )
                    }

                    // Anti-Theft Watermark Controls
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: $watermark.isEnabled) {
                            Label(L10n.tr("id_wm_toggle"), systemImage: "shield.lefthalf.filled")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DeskTheme.inkPrimary)
                        }
                        .tint(DeskTheme.vermilion)

                        if watermark.isEnabled {
                            TextField(L10n.tr("id_wm_placeholder"), text: $watermark.text)
                                .font(.system(size: 14))
                                .padding(10)
                                .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(presets, id: \.full) { preset in
                                        Button(preset.label) {
                                            HapticsEngine.shared.tick()
                                            watermark.text = preset.full
                                        }
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(watermark.text == preset.full ? .white : DeskTheme.inkPrimary)
                                        .padding(.horizontal, 10)
                                        .frame(minHeight: 34)
                                        .background(
                                            Capsule().fill(watermark.text == preset.full ? DeskTheme.vermilion : DeskTheme.subtleSurface)
                                        )
                                    }
                                }
                                .padding(.trailing, 20)
                            }
                            .mask(
                                HStack(spacing: 0) {
                                    Rectangle()
                                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                        .frame(width: 24)
                                }
                            )

                            HStack {
                                Text(L10n.tr("id_wm_opacity"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(DeskTheme.inkSecondary)
                                Slider(value: $watermark.opacity, in: 0.08...0.45)
                                    .tint(DeskTheme.vermilion)
                            }
                        }
                    }
                    .padding(16)
                    .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(20)
            }
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle(L10n.tr("id_studio_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.tr("home_close")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("id_generate_btn")) {
                        saveSheet()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(DeskTheme.vermilion)
                    .disabled(frontImage == nil)
                }
            }
            .fullScreenCover(item: $cameraTarget) { side in
                DocumentCameraScannerView(
                    onScanComplete: { images in
                        cameraTarget = nil
                        guard let captured = images.first else { return }
                        if side == .front {
                            rawFrontImage = captured
                            frontAutoDeskew = false
                        } else {
                            rawBackImage = captured
                            backAutoDeskew = false
                        }
                        reprocessCardsAndPreview()
                    },
                    onCancel: { cameraTarget = nil }
                )
                .ignoresSafeArea()
            }
            .onChange(of: frontPicker) { _, item in
                loadRawCard(from: item) { img in
                    rawFrontImage = img
                    frontAutoDeskew = true
                    reprocessCardsAndPreview()
                }
            }
            .onChange(of: backPicker) { _, item in
                loadRawCard(from: item) { img in
                    rawBackImage = img
                    backAutoDeskew = true
                    reprocessCardsAndPreview()
                }
            }
            .onChange(of: colorStyle) { _, _ in
                HapticsEngine.shared.tick()
                reprocessCardsAndPreview()
            }
            .onChange(of: watermark) { _, _ in rebuildPreview() }
        }
    }

    private func dashedCardGuide(title: String, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                .foregroundStyle(DeskTheme.inkTertiary.opacity(0.65))
                .frame(width: width, height: height)
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(DeskTheme.inkTertiary)
        }
    }

    private func cardCaptureTile(
        title: String,
        image: UIImage?,
        picker: Binding<PhotosPickerItem?>,
        onCamera: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(DeskTheme.subtleSurface)
                    .aspectRatio(85.6 / 54.0, contentMode: .fit)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .aspectRatio(85.6 / 54.0, contentMode: .fill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    Image(systemName: "person.text.rectangle")
                        .font(.system(size: 24))
                        .foregroundStyle(DeskTheme.inkTertiary)
                }
            }

            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DeskTheme.inkPrimary)

            HStack(spacing: 6) {
                if DocumentCameraScannerView.isHardwareSupported {
                    Button {
                        HapticsEngine.shared.tick()
                        onCamera()
                    } label: {
                        Label(L10n.tr("id_cam_btn"), systemImage: "camera")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(DeskTheme.vermilion, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
                PhotosPicker(selection: picker, matching: .images) {
                    Label(L10n.tr("id_photo_btn"), systemImage: "photo")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DeskTheme.inkPrimary)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(DeskTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(DeskTheme.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func loadRawCard(from item: PhotosPickerItem?, completion: @escaping (UIImage?) -> Void) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let img = UIImage(data: data) {
                await MainActor.run {
                    HapticsEngine.shared.softTap()
                    completion(img)
                }
            }
        }
    }

    private func reprocessCardsAndPreview() {
        let style = colorStyle
        let rf = rawFrontImage
        let rb = rawBackImage
        let fDeskew = frontAutoDeskew
        let bDeskew = backAutoDeskew
        Task.detached(priority: .userInitiated) {
            let fOut = rf.map { PDFExportEngine.shared.prepareIDCardImage($0, autoDeskew: fDeskew, style: style) }
            let bOut = rb.map { PDFExportEngine.shared.prepareIDCardImage($0, autoDeskew: bDeskew, style: style) }
            await MainActor.run {
                frontImage = fOut
                backImage = bOut
                rebuildPreview()
            }
        }
    }

    private func rebuildPreview() {
        guard let front = frontImage else { previewSheet = nil; return }
        previewSheet = PDFExportEngine.shared.composeA4IDCardSheet(
            front: front,
            back: backImage,
            watermark: watermark,
            canvasWidth: 960
        )
    }

    private func saveSheet() {
        guard let front = frontImage else { return }
        let hiRes = PDFExportEngine.shared.composeA4IDCardSheet(
            front: front,
            back: backImage,
            watermark: watermark,
            canvasWidth: 1654
        )
        if saveToVault {
            store.isVaultUnlocked = true
        }
        let doc = store.createDocument(
            from: [hiRes],
            title: docTitle,
            category: .identity,
            isLocked: saveToVault,
            autoDetectQuad: false,
            defaultFilter: .original
        )
        HapticsEngine.shared.success()
        if ReviewPromptManager.shared.recordCompletedScan() {
            ReviewPromptManager.shared.requestNativeReviewIfEligible(afterDelay: 1.5)
        }
        onCreated(doc)
        dismiss()
    }
}
