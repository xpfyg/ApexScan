import SwiftUI

/// "暖纸墨韵" v2 — Complete Design System Tokens, Paper Physics, Optical Laser Sweep & Vermilion Seal.
public enum DeskTheme {
    // MARK: - Color Tokens (Adaptive Light / Dark)

    public static let paperCanvas = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.08, green: 0.078, blue: 0.072, alpha: 1)
            : UIColor(red: 0.968, green: 0.956, blue: 0.933, alpha: 1)
    })

    public static let canvasBehindPage = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.071, green: 0.067, blue: 0.063, alpha: 1) // #121110
            : UIColor(red: 0.925, green: 0.910, blue: 0.878, alpha: 1) // #ECE8E0
    })

    public static let cardSurface = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.135, green: 0.130, blue: 0.122, alpha: 1)
            : UIColor(red: 1.0, green: 0.994, blue: 0.984, alpha: 1)
    })

    public static let cardSurfaceStacked = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.115, green: 0.110, blue: 0.104, alpha: 1)
            : UIColor(red: 0.968, green: 0.960, blue: 0.946, alpha: 1)
    })

    public static let subtleSurface = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.18, green: 0.175, blue: 0.165, alpha: 1)
            : UIColor(red: 0.935, green: 0.918, blue: 0.888, alpha: 1)
    })

    public static let inkPrimary = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.96, green: 0.945, blue: 0.915, alpha: 1)
            : UIColor(red: 0.115, green: 0.105, blue: 0.095, alpha: 1)
    })

    public static let inkSecondary = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.68, green: 0.65, blue: 0.60, alpha: 1)
            : UIColor(red: 0.44, green: 0.41, blue: 0.37, alpha: 1)
    })

    public static let inkTertiary = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.467, green: 0.443, blue: 0.416, alpha: 1) // #77716A
            : UIColor(red: 0.604, green: 0.573, blue: 0.533, alpha: 1) // #9A9288
    })

    public static let hairline = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.11)
            : UIColor(red: 0.25, green: 0.20, blue: 0.14, alpha: 0.10)
    })

    public static let vermilion = Color(red: 0.85, green: 0.22, blue: 0.16)
    public static let vermilionDeep = Color(red: 0.788, green: 0.188, blue: 0.122) // #C9301F
    public static let vermilionTint = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.85, green: 0.22, blue: 0.16, alpha: 0.18)
            : UIColor(red: 0.85, green: 0.22, blue: 0.16, alpha: 0.10)
    })
    public static let selectionHighlight = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 0.85, green: 0.22, blue: 0.16, alpha: 0.28)
            : UIColor(red: 0.85, green: 0.22, blue: 0.16, alpha: 0.18)
    })

    public static let sage = Color(red: 0.18, green: 0.49, blue: 0.37)
    public static let brass = Color(red: 0.74, green: 0.54, blue: 0.22)
    /// Always-dark translucent obsidian badge for white labels sitting on bright scanned paper (high contrast in BOTH Light & Dark mode).
    public static let overlayPillDark = Color(red: 0.10, green: 0.095, blue: 0.09).opacity(0.78)
    public static let laserCore = Color.white
    public static let laserGlow = Color(UIColor { tc in
        tc.userInterfaceStyle == .dark
            ? UIColor(red: 1.0, green: 0.604, blue: 0.361, alpha: 1) // #FF9A5C
            : UIColor(red: 1.0, green: 0.698, blue: 0.478, alpha: 1) // #FFB27A
    })

    public static var vermilionGradient: LinearGradient {
        LinearGradient(colors: [vermilion, vermilionDeep], startPoint: .top, endPoint: .bottom)
    }

    // MARK: - 120Hz Motion Tokens

    public static let snappySpring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    public static let gentleSpring = Animation.spring(response: 0.48, dampingFraction: 0.84)
    public static let stampSpring = Animation.spring(response: 0.26, dampingFraction: 0.58)
    public static func sweepCurve(duration: Double) -> Animation {
        Animation.timingCurve(0.4, 0, 0.2, 1, duration: duration)
    }
}

// MARK: - Unified Paper & Dock Shadows

public struct PaperShadowModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    public func body(content: Content) -> some View {
        if colorScheme == .dark {
            content
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                .shadow(color: .black.opacity(0.50), radius: 18, y: 8)
        } else {
            content
                .shadow(color: Color(red: 0.115, green: 0.105, blue: 0.095).opacity(0.10), radius: 2, y: 1)
                .shadow(color: Color(red: 0.115, green: 0.105, blue: 0.095).opacity(0.12), radius: 16, y: 8)
        }
    }
}

public extension View {
    func paperElevation() -> some View { modifier(PaperShadowModifier()) }
}

// MARK: - Minimalist Origami Bird (Empty State & Refresh Emblem)

public struct OrigamiBirdShape: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        p.move(to: CGPoint(x: w * 0.06, y: h * 0.62))
        p.addLine(to: CGPoint(x: w * 0.48, y: h * 0.14))
        p.addLine(to: CGPoint(x: w * 0.66, y: h * 0.44))
        p.addLine(to: CGPoint(x: w * 0.95, y: h * 0.34))
        p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.64))
        p.addLine(to: CGPoint(x: w * 0.42, y: h * 0.86))
        p.closeSubpath()
        return p
    }
}

// MARK: - Inline Editable Document Title (Designer Spec §3.2)

public struct InlineEditableTitle: View {
    @Binding public var title: String
    public let onCommit: (String) -> Void

    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    public init(title: Binding<String>, onCommit: @escaping (String) -> Void) {
        self._title = title
        self.onCommit = onCommit
    }

    public var body: some View {
        Group {
            if isEditing {
                VStack(spacing: 2) {
                    TextField(L10n.tr("editor_title_placeholder"), text: $draft)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(DeskTheme.inkPrimary)
                        .multilineTextAlignment(.center)
                        .focused($focused)
                        .submitLabel(.done)
                        .onChange(of: draft) { _, newVal in
                            if newVal.count > 40 { draft = String(newVal.prefix(40)) }
                        }
                        .onSubmit { commit() }
                    Rectangle()
                        .fill(DeskTheme.vermilion)
                        .frame(height: 1.5)
                }
                .frame(maxWidth: 210)
            } else {
                Button {
                    HapticsEngine.shared.tick()
                    draft = title
                    isEditing = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        focused = true
                    }
                } label: {
                    HStack(spacing: 5) {
                        VStack(spacing: 2) {
                            Text(title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(DeskTheme.inkPrimary)
                                .lineLimit(1)
                            DashedLine()
                                .stroke(DeskTheme.inkSecondary.opacity(0.42), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                .frame(height: 1)
                        }
                        Image(systemName: "pencil")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(DeskTheme.inkSecondary)
                    }
                    .frame(maxWidth: 220, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused && isEditing {
                commit()
            }
        }
    }

    private func commit() {
        let trimmed = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if !trimmed.isEmpty {
            title = trimmed
            onCommit(trimmed)
        }
        isEditing = false
    }
}

public struct DashedLine: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.width, y: rect.midY))
        return p
    }
}

// MARK: - Optical Laser Sweep Transition (Designer Spec §3.6 — True 120Hz Animatable!)

/// Animatable layer so SwiftUI evaluates the laser beam, glow trail, sparks & clip mask at every 120Hz frame.
private struct LaserSweepAnimatableLayer: View, Animatable {
    let oldImage: UIImage?
    let newImage: UIImage
    let size: CGSize
    var progress: CGFloat
    let isSweeping: Bool
    let beamOpacity: Double
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private let sparkSeeds: [(x: CGFloat, drift: CGFloat)] = [
        (0.11, 13), (0.23, 16), (0.35, 11), (0.48, 15),
        (0.60, 12), (0.72, 16), (0.83, 10), (0.91, 14)
    ]

    var body: some View {
        let clamped = min(max(progress, 0.0), 1.0)
        ZStack {
            if let oldImage, isSweeping {
                Image(uiImage: oldImage)
                    .resizable()
                    .frame(width: size.width, height: size.height)
            }

            if reduceMotion {
                Image(uiImage: newImage)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .opacity(Double(clamped))
            } else {
                Image(uiImage: newImage)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .mask(
                        VStack(spacing: 0) {
                            Rectangle()
                                .frame(height: max(0, size.height * clamped))
                            Spacer(minLength: 0)
                        }
                    )

                if isSweeping && clamped < 0.995 {
                    let beamY = size.height * clamped
                    let edgeFade = min(1.0, max(0.0, Double(1.0 - clamped) / 0.08))
                    let startFade = min(1.0, max(0.0, Double(clamped) / 0.03))
                    let effOpacity = beamOpacity * edgeFade * startFade
                    ZStack {
                        // Upward 22pt warm coral-amber trail
                        LinearGradient(
                            colors: [.clear, DeskTheme.laserGlow.opacity(0.42)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(width: size.width, height: 22)
                        .position(x: size.width / 2, y: beamY - 11)

                        // Lower 1.5pt warm glow rim
                        Rectangle()
                            .fill(DeskTheme.laserGlow.opacity(0.70))
                            .frame(width: size.width, height: 1.5)
                            .position(x: size.width / 2, y: beamY + 1.5)

                        // Razor 2pt pure white laser core
                        Rectangle()
                            .fill(DeskTheme.laserCore)
                            .frame(width: size.width, height: 2.0)
                            .shadow(color: DeskTheme.laserGlow.opacity(0.95), radius: 6)
                            .position(x: size.width / 2, y: beamY)

                        // 8 rising white micro-sparks strictly inside paper bounds
                        ForEach(0..<sparkSeeds.count, id: \.self) { idx in
                            let seed = sparkSeeds[idx]
                            Circle()
                                .fill(Color.white.opacity(0.92))
                                .frame(width: 2.0, height: 2.0)
                                .position(
                                    x: size.width * seed.x,
                                    y: max(2, beamY - seed.drift * (0.45 + 0.55 * clamped))
                                )
                        }
                    }
                    .opacity(effOpacity)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// Sweeps a luminous 2pt white core + 22pt warm laserGlow trail + floating micro-sparks
/// down the paper, physically revealing the newly enhanced scan above the beam.
public struct OpticalLaserSweepView: View {
    public let oldImage: UIImage?
    public let newImage: UIImage
    public let sweepTrigger: Int
    public let size: CGSize
    public let frozenProgress: CGFloat?
    public let forceReduceMotion: Bool

    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @State private var progress: CGFloat = 1.0
    @State private var isSweeping: Bool = false
    @State private var beamOpacity: Double = 0.0
    @State private var finishPulse: CGFloat = 1.0
    @State private var activeTask: Task<Void, Never>?

    private var effectiveReduceMotion: Bool { envReduceMotion || forceReduceMotion }

    public init(
        oldImage: UIImage?,
        newImage: UIImage,
        sweepTrigger: Int,
        size: CGSize,
        frozenProgress: CGFloat? = nil,
        forceReduceMotion: Bool = false
    ) {
        self.oldImage = oldImage
        self.newImage = newImage
        self.sweepTrigger = sweepTrigger
        self.size = size
        self.frozenProgress = frozenProgress
        self.forceReduceMotion = forceReduceMotion
    }

    public var body: some View {
        let activeProgress = frozenProgress ?? progress
        let activeSweeping = frozenProgress != nil ? true : isSweeping
        let activeOpacity = frozenProgress != nil ? 1.0 : beamOpacity

        LaserSweepAnimatableLayer(
            oldImage: oldImage,
            newImage: newImage,
            size: size,
            progress: activeProgress,
            isSweeping: activeSweeping,
            beamOpacity: activeOpacity,
            reduceMotion: effectiveReduceMotion
        )
        .scaleEffect(finishPulse)
        .onAppear {
            if frozenProgress == nil && sweepTrigger > 0 {
                startSweep()
            }
        }
        .onChange(of: sweepTrigger) { _, newVal in
            if frozenProgress == nil && newVal > 0 {
                startSweep()
            }
        }
    }

    private func startSweep() {
        activeTask?.cancel()

        if effectiveReduceMotion {
            progress = 0.0
            isSweeping = true
            beamOpacity = 0.0
            HapticsEngine.shared.laserStart()
            withAnimation(.easeInOut(duration: 0.22)) {
                progress = 1.0
            }
            activeTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 240_000_000)
                guard !Task.isCancelled else { return }
                HapticsEngine.shared.laserFinish()
                isSweeping = false
            }
            return
        }

        let duration = min(max(Double(size.height) * 0.0009, 0.44), 0.65)
        progress = 0.0
        beamOpacity = 1.0
        isSweeping = true
        HapticsEngine.shared.laserStart()

        // Start animation cleanly on next runloop tick so SwiftUI commits progress=0.0 before interpolating -> 1.0!
        activeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(DeskTheme.sweepCurve(duration: duration)) {
                progress = 1.0
            }
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            HapticsEngine.shared.laserFinish()
            withAnimation(.easeOut(duration: 0.12)) {
                beamOpacity = 0.0
            }
            withAnimation(.easeOut(duration: 0.08)) {
                finishPulse = 1.006
            }
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.08)) {
                finishPulse = 1.0
            }
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            isSweeping = false
        }
    }
}

// MARK: - Museum-Grade Vermilion Seal Overlay (Designer Spec §4.4 — Strictly >= 24pt Inside Paper!)

/// Physical 88pt square seal ("APEX SCAN" serif heavy) mounted inside the paper container
/// with >= 28pt right & bottom clearance so it never overhangs the paper border even at 1.6x hover scale.
public struct VermilionStampOverlay: View {
    public let labelTop: String
    public let labelBottom: String
    @Binding public var isPresented: Bool
    public let freezeImpact: Bool
    public let alignment: Alignment
    public let onPaperImpact: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: StampPhase = .hidden
    @State private var splatterProgress: CGFloat = 0.0
    @State private var splatterOpacity: Double = 0.0

    private enum StampPhase {
        case hidden, hovering, slammed, settled, fading
    }

    private let droplets: [(angle: Double, dist: CGFloat, size: CGFloat)] = [
        (-155, 11, 3.0), (-115, 13, 2.2), (-40, 12, 2.8),
        (25, 14, 2.5), (85, 10, 2.0), (145, 13, 3.2)
    ]

    public init(
        labelTop: String = "APEX",
        labelBottom: String = "SCAN",
        isPresented: Binding<Bool>,
        freezeImpact: Bool = false,
        alignment: Alignment = .bottomTrailing,
        onPaperImpact: (() -> Void)? = nil
    ) {
        self.labelTop = labelTop
        self.labelBottom = labelBottom
        self._isPresented = isPresented
        self.freezeImpact = freezeImpact
        self.alignment = alignment
        self.onPaperImpact = onPaperImpact
    }

    public var body: some View {
        if isPresented {
            ZStack(alignment: alignment) {
                Color.clear

                ZStack {
                    // 6 vermilion ink splatter droplets flying 8-14pt outward at impact
                    if !reduceMotion {
                        ForEach(0..<droplets.count, id: \.self) { i in
                            let d = droplets[i]
                            let rad = d.angle * .pi / 180.0
                            let prog = freezeImpact ? 0.65 : splatterProgress
                            let op = freezeImpact ? 0.85 : splatterOpacity
                            let r = (44.0 + d.dist * prog)
                            Circle()
                                .fill(DeskTheme.vermilionDeep)
                                .frame(width: d.size, height: d.size)
                                .offset(x: cos(rad) * r, y: sin(rad) * r)
                                .opacity(op)
                        }
                    }

                    // 88pt Authentic Square Vermilion Seal ("APEX SCAN")
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(DeskTheme.cardSurface.opacity(0.14))
                            .frame(width: 88, height: 88)

                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(DeskTheme.vermilionDeep, lineWidth: 2.2)
                            .frame(width: 88, height: 88)

                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(DeskTheme.vermilionDeep.opacity(0.85), lineWidth: 1.0)
                            .frame(width: 80, height: 80)

                        VStack(spacing: 2) {
                            Text(labelTop)
                                .font(.system(size: 19, weight: .heavy, design: .serif))
                                .tracking(2.5)
                            Text(labelBottom)
                                .font(.system(size: 19, weight: .heavy, design: .serif))
                                .tracking(2.5)
                        }
                        .foregroundStyle(DeskTheme.vermilionDeep)

                        // Subtle organic paper-ink stipple texture mask
                        Canvas { ctx, sz in
                            var seed: UInt64 = 987654321
                            for _ in 0..<70 {
                                seed = seed &* 6364136223846793005 &+ 1
                                let x = CGFloat(seed % 88)
                                seed = seed &* 6364136223846793005 &+ 1
                                let y = CGFloat(seed % 88)
                                ctx.fill(
                                    Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)),
                                    with: .color(DeskTheme.cardSurface.opacity(0.28))
                                )
                            }
                        }
                        .frame(width: 88, height: 88)
                        .allowsHitTesting(false)
                    }
                    .scaleEffect(freezeImpact ? 0.98 : sealScale)
                    .rotationEffect(.degrees(freezeImpact ? -6 : sealRotation))
                    .opacity(freezeImpact ? 0.96 : sealOpacity)
                }
                // Strictly >= 28pt inside paper edges on whichever blank corner was selected (zero overlap & zero overhang!)
                .padding(.horizontal, 28)
                .padding(.vertical, 28)
            }
            .allowsHitTesting(false)
            .onAppear {
                if !freezeImpact { runTimeline() }
            }
        }
    }

    private var sealScale: CGFloat {
        switch phase {
        case .hidden, .hovering: return reduceMotion ? 1.0 : 1.6
        case .slammed: return 0.92
        case .settled, .fading: return 1.0
        }
    }

    private var sealRotation: Double {
        switch phase {
        case .hidden, .hovering: return reduceMotion ? -6 : -12
        case .slammed, .settled, .fading: return -6
        }
    }

    private var sealOpacity: Double {
        switch phase {
        case .hidden, .fading: return 0.0
        case .hovering, .slammed, .settled: return 0.95
        }
    }

    private func runTimeline() {
        if reduceMotion {
            phase = .hidden
            HapticsEngine.shared.success()
            withAnimation(.easeOut(duration: 0.20)) { phase = .settled }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
                withAnimation(.easeIn(duration: 0.22)) { phase = .fading }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { isPresented = false }
            }
            return
        }

        phase = .hovering
        splatterProgress = 0
        splatterOpacity = 0

        // 0-180ms: Slam down with accelerating gravity curve
        withAnimation(.timingCurve(0.55, 0, 1, 0.45, duration: 0.18)) {
            phase = .slammed
        }

        // 180ms impact frame: rigid haptic + paper dip + ink splatter + stampSpring rebound
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            HapticsEngine.shared.vermilionStamp()
            onPaperImpact?()
            splatterOpacity = 0.85
            withAnimation(.easeOut(duration: 0.26)) {
                splatterProgress = 1.0
                splatterOpacity = 0.0
            }
            withAnimation(DeskTheme.stampSpring) {
                phase = .settled
            }
        }

        // 900ms: gentle fade out
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.92) {
            withAnimation(.easeOut(duration: 0.24)) {
                phase = .fading
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
                isPresented = false
            }
        }
    }
}

// MARK: - Physical Paper Stack Card (Designer Spec §2.4 & §2.6)

public struct PaperStackCard: View {
    public let document: ScanDocument
    public let coverImage: UIImage?
    public let searchHighlightLine: String?
    public let searchQuery: String
    public let isSelected: Bool
    public let isSelectionMode: Bool
    public let isPressed: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var rawCardTypeScale: CGFloat = 1.0
    private var cardTypeScale: CGFloat { min(max(rawCardTypeScale, 0.95), 1.24) }

    public init(
        document: ScanDocument,
        coverImage: UIImage?,
        searchHighlightLine: String? = nil,
        searchQuery: String = "",
        isSelected: Bool = false,
        isSelectionMode: Bool = false,
        isPressed: Bool = false
    ) {
        self.document = document
        self.coverImage = coverImage
        self.searchHighlightLine = searchHighlightLine
        self.searchQuery = searchQuery
        self.isSelected = isSelected
        self.isSelectionMode = isSelectionMode
        self.isPressed = isPressed
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 3:4 Archival Paper Stage on canvasBehindPage
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(DeskTheme.canvasBehindPage)

                ZStack {
                    // 3+ pages: 2nd back sheet (-3, 5), -2.4 deg
                    if document.pageCount >= 3 {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(DeskTheme.cardSurfaceStacked)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 0.6))
                            .paperElevation()
                            .rotationEffect(.degrees(isPressed ? -3.4 : -2.4))
                            .offset(x: isPressed ? -5 : -3, y: isPressed ? 7 : 5)
                    }
                    // 2+ pages: 1st back sheet (4, 3), +1.8 deg
                    if document.pageCount >= 2 {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(DeskTheme.cardSurfaceStacked)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(DeskTheme.hairline, lineWidth: 0.6))
                            .paperElevation()
                            .rotationEffect(.degrees(isPressed ? 2.8 : 1.8))
                            .offset(x: isPressed ? 6 : 4, y: isPressed ? 5 : 3)
                    }

                    // Top crisp paper sheet preserving real aspect ratio
                    Group {
                        if let coverImage {
                            Image(uiImage: coverImage)
                                .resizable()
                                .scaledToFit()
                        } else {
                            ZStack {
                                Color.white
                                Image(systemName: "doc.text")
                                    .font(.title2)
                                    .foregroundStyle(DeskTheme.inkTertiary)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(DeskTheme.hairline, lineWidth: 0.6)
                    )
                    .paperElevation()
                }
                .padding(10)

                // Top-left minimal 22pt circle badge (OCR / Lock / Multi-Select) — never obscures text!
                VStack {
                    HStack {
                        if isSelectionMode {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(isSelected ? DeskTheme.vermilion : DeskTheme.cardSurface)
                                .background(
                                    Circle().fill(isSelected ? Color.white : Color.black.opacity(0.28)).frame(width: 20, height: 20)
                                )
                        } else if !document.fullOCRText.isEmpty {
                            ZStack {
                                Circle()
                                    .fill(DeskTheme.cardSurface.opacity(0.95))
                                    .frame(width: 22, height: 22)
                                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                                Image(systemName: "text.viewfinder")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(DeskTheme.sage)
                            }
                        }
                        if document.isPinned && !isSelectionMode {
                            ZStack {
                                Circle()
                                    .fill(DeskTheme.vermilion)
                                    .frame(width: 20, height: 20)
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        if document.isLocked && !isSelectionMode {
                            ZStack {
                                Circle()
                                    .fill(DeskTheme.sage)
                                    .frame(width: 20, height: 20)
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        Spacer()
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        Text(L10n.fmt("page_count_fmt", document.pageCount))
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(DeskTheme.overlayPillDark, in: Capsule())
                    }
                }
                .padding(8)
            }
            .aspectRatio(3.0 / 4.0, contentMode: .fit)

            // Title (up to 2 crisp lines) + Category Dot & Relative Time
            VStack(alignment: .leading, spacing: 5) {
                Text(document.title)
                    .font(.system(size: 15 * cardTypeScale, weight: .semibold))
                    .foregroundStyle(DeskTheme.inkPrimary)
                    .lineLimit(2)
                    .lineSpacing(2)
                    .minimumScaleFactor(0.88)
                    .fixedSize(horizontal: false, vertical: true)

                if let snippet = searchHighlightLine, !searchQuery.isEmpty {
                    highlightedSnippet(snippet, query: searchQuery)
                        .font(.system(size: 11 * cardTypeScale))
                        .lineLimit(2)
                }

                if dynamicTypeSize >= .xLarge {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(document.category.dotColor)
                                .frame(width: 6, height: 6)
                            Text(document.category.localizedTitle)
                                .font(.system(size: 12 * cardTypeScale, weight: .medium))
                                .foregroundStyle(DeskTheme.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        Text(Self.relativeTimeString(for: document.updatedAt))
                            .font(.system(size: 11 * cardTypeScale))
                            .monospacedDigit()
                            .foregroundStyle(DeskTheme.inkTertiary)
                            .lineLimit(1)
                    }
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(document.category.dotColor)
                            .frame(width: 6, height: 6)
                        Text(document.category.localizedTitle)
                            .font(.system(size: 12 * cardTypeScale, weight: .medium))
                            .foregroundStyle(DeskTheme.inkSecondary)
                            .layoutPriority(1)
                        Text("·")
                            .foregroundStyle(DeskTheme.inkTertiary)
                        Text(Self.relativeTimeString(for: document.updatedAt))
                            .font(.system(size: 12 * cardTypeScale))
                            .monospacedDigit()
                            .foregroundStyle(DeskTheme.inkSecondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(DeskTheme.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(isSelected ? DeskTheme.vermilion : DeskTheme.hairline, lineWidth: isSelected ? 2 : 1)
                )
        )
        .scaleEffect(isPressed || isSelected ? 0.97 : 1.0)
        .animation(DeskTheme.snappySpring, value: isPressed)
        .animation(DeskTheme.snappySpring, value: isSelected)
    }

    private func highlightedSnippet(_ text: String, query: String) -> Text {
        var attr = AttributedString(text)
        attr.foregroundColor = DeskTheme.inkSecondary
        if let range = attr.range(of: query, options: .caseInsensitive) {
            attr[range].backgroundColor = DeskTheme.selectionHighlight
            attr[range].foregroundColor = DeskTheme.inkPrimary
        }
        return Text(attr)
    }

    private static func relativeTimeString(for date: Date) -> String {
        let delta = max(0, Int(Date().timeIntervalSince(date)))
        if delta < 60 { return L10n.tr("time_just_now") }
        if delta < 3600 { return L10n.fmt("time_mins_ago_fmt", delta / 60) }
        if Calendar.current.isDateInToday(date) {
            let f = DateFormatter()
            f.locale = Locale.current
            f.dateFormat = L10n.tr("time_today_fmt")
            return f.string(from: date)
        }
        let f = DateFormatter()
        f.locale = Locale.current
        f.dateFormat = L10n.tr("time_date_fmt")
        return f.string(from: date)
    }
}
