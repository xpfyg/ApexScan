import SwiftUI

/// Fluid ink signature drawing studio + Saved Signatures Library.
/// Allows reusing existing signatures with 1 tap or drawing fresh transparent ink strokes.
public struct SignatureCanvasView: View {
    @Environment(DocumentStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    public let onSelectSaved: (String) -> Void
    public let onCreateNew: (UIImage) -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var currentStroke: [CGPoint] = []
    @State private var inkColor: Color = Color(red: 0.08, green: 0.09, blue: 0.12)
    @State private var lineWidth: CGFloat = 4.2

    private var inkChoices: [(String, Color)] {
        [
            (L10n.tr("ink_black"), Color(red: 0.08, green: 0.09, blue: 0.12)),
            (L10n.tr("ink_blue"), Color(red: 0.10, green: 0.28, blue: 0.62)),
            (L10n.tr("ink_red"), DeskTheme.vermilion)
        ]
    }

    public init(onSelectSaved: @escaping (String) -> Void, onCreateNew: @escaping (UIImage) -> Void) {
        self.onSelectSaved = onSelectSaved
        self.onCreateNew = onCreateNew
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Saved Signature Library Strip (1-tap reuse or long-press delete)
                if !store.savedSignatures.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.tr("sig_saved_hint"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DeskTheme.inkSecondary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(store.savedSignatures, id: \.self) { filename in
                                    if let img = store.loadSignatureImage(filename: filename) {
                                        Button {
                                            HapticsEngine.shared.tick()
                                            onSelectSaved(filename)
                                            dismiss()
                                        } label: {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(width: 96, height: 48)
                                                .padding(8)
                                                .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .strokeBorder(DeskTheme.hairline, lineWidth: 1)
                                                )
                                        }
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                HapticsEngine.shared.warning()
                                                store.deleteSavedSignature(filename: filename)
                                            } label: {
                                                Label(L10n.tr("sig_delete"), systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Text(L10n.tr("sig_draw_hint"))
                    .font(.system(size: 13))
                    .foregroundStyle(DeskTheme.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Archival paper signature pad
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(DeskTheme.hairline, lineWidth: 1)
                            )
                            .paperElevation()

                        Path { p in
                            let y = geo.size.height * 0.76
                            p.move(to: CGPoint(x: 24, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width - 24, y: y))
                        }
                        .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                        .foregroundStyle(Color.gray.opacity(0.28))

                        if strokes.isEmpty && currentStroke.isEmpty {
                            Text(L10n.tr("sig_canvas_placeholder"))
                                .font(.system(size: 24, weight: .light, design: .serif))
                                .foregroundStyle(Color.gray.opacity(0.35))
                        }

                        Canvas { ctx, _ in
                            for stroke in strokes + [currentStroke] {
                                guard stroke.count > 1 else { continue }
                                var path = Path()
                                path.move(to: stroke[0])
                                for idx in 1..<stroke.count {
                                    let prev = stroke[idx - 1]
                                    let curr = stroke[idx]
                                    let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
                                    path.addQuadCurve(to: mid, control: prev)
                                }
                                if let last = stroke.last {
                                    path.addLine(to: last)
                                }
                                ctx.stroke(
                                    path,
                                    with: .color(inkColor),
                                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                                )
                            }
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                currentStroke.append(value.location)
                            }
                            .onEnded { _ in
                                if !currentStroke.isEmpty {
                                    strokes.append(currentStroke)
                                    currentStroke = []
                                    HapticsEngine.shared.tick()
                                }
                            }
                    )
                }
                .frame(height: 240)

                // Ink Color + Stroke Weight + Reset
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        ForEach(inkChoices, id: \.0) { name, color in
                            Button {
                                HapticsEngine.shared.tick()
                                inkColor = color
                            } label: {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(color)
                                        .frame(width: 14, height: 14)
                                    Text(name)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(DeskTheme.inkPrimary)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(
                                    Capsule().fill(inkColor == color ? DeskTheme.subtleSurface : Color.clear)
                                )
                            }
                        }
                    }

                    Spacer()

                    Button {
                        HapticsEngine.shared.softTap()
                        strokes.removeAll()
                        currentStroke.removeAll()
                    } label: {
                        Label(L10n.tr("sig_clear"), systemImage: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DeskTheme.inkSecondary)
                            .frame(minHeight: 44)
                    }
                }

                Spacer()
            }
            .padding(20)
            .background(DeskTheme.paperCanvas.ignoresSafeArea())
            .navigationTitle(L10n.tr("sig_nav"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.tr("home_cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.tr("sig_place")) {
                        if let rendered = renderTransparentSignature() {
                            HapticsEngine.shared.tick()
                            onCreateNew(rendered)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(DeskTheme.vermilion)
                    .disabled(strokes.isEmpty)
                }
            }
        }
    }

    private func renderTransparentSignature() -> UIImage? {
        let allPoints = strokes.flatMap { $0 }
        guard !allPoints.isEmpty else { return nil }
        let minX = (allPoints.map(\.x).min() ?? 0) - 14
        let maxX = (allPoints.map(\.x).max() ?? 100) + 14
        let minY = (allPoints.map(\.y).min() ?? 0) - 14
        let maxY = (allPoints.map(\.y).max() ?? 100) + 14
        let cropSize = CGSize(width: max(maxX - minX, 40), height: max(maxY - minY, 40))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3.0
        format.opaque = false

        let uiInk = UIColor(inkColor)
        return UIGraphicsImageRenderer(size: cropSize, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(uiInk.cgColor)
            cg.setLineWidth(lineWidth)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            for stroke in strokes where stroke.count > 1 {
                cg.beginPath()
                cg.move(to: CGPoint(x: stroke[0].x - minX, y: stroke[0].y - minY))
                for idx in 1..<stroke.count {
                    let prev = stroke[idx - 1]
                    let curr = stroke[idx]
                    let mid = CGPoint(x: (prev.x + curr.x) / 2, y: (prev.y + curr.y) / 2)
                    cg.addQuadCurve(to: mid, control: prev)
                }
                if let last = stroke.last {
                    cg.addLine(to: CGPoint(x: last.x - minX, y: last.y - minY))
                }
                cg.strokePath()
            }
        }
    }
}
