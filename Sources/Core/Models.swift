import Foundation
import CoreGraphics
import SwiftUI

/// Normalized 4-corner document quadrilateral in top-left origin coordinate space [0...1].
public struct DocumentQuad: Codable, Equatable, Hashable, Sendable {
    public var topLeft: CGPoint
    public var topRight: CGPoint
    public var bottomRight: CGPoint
    public var bottomLeft: CGPoint

    public static let fullFrame = DocumentQuad(
        topLeft: CGPoint(x: 0.0, y: 0.0),
        topRight: CGPoint(x: 1.0, y: 0.0),
        bottomRight: CGPoint(x: 1.0, y: 1.0),
        bottomLeft: CGPoint(x: 0.0, y: 1.0)
    )

    public init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    public var isDefault: Bool { self == .fullFrame }

    public func clamped() -> DocumentQuad {
        func clamp(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
        }
        return DocumentQuad(
            topLeft: clamp(topLeft),
            topRight: clamp(topRight),
            bottomRight: clamp(bottomRight),
            bottomLeft: clamp(bottomLeft)
        )
    }

    /// Slightly insets corners toward quad centroid to exclude 2-4px of desk background around scanned paper.
    public func inset(by ratio: CGFloat) -> DocumentQuad {
        guard !isDefault else { return self }
        let cx = (topLeft.x + topRight.x + bottomRight.x + bottomLeft.x) / 4.0
        let cy = (topLeft.y + topRight.y + bottomRight.y + bottomLeft.y) / 4.0
        func pull(_ p: CGPoint) -> CGPoint {
            CGPoint(x: p.x + (cx - p.x) * ratio, y: p.y + (cy - p.y) * ratio)
        }
        let candidate = DocumentQuad(
            topLeft: pull(topLeft),
            topRight: pull(topRight),
            bottomRight: pull(bottomRight),
            bottomLeft: pull(bottomLeft)
        ).clamped()
        return candidate.isValidConvex ? candidate : self
    }

    /// Ensures the quad is strictly convex and non-degenerate (no self-intersection during drag).
    public var isValidConvex: Bool {
        let pts = [topLeft, topRight, bottomRight, bottomLeft]
        var positive = 0
        var negative = 0
        var area = 0.0
        for i in 0..<4 {
            let a = pts[i]
            let b = pts[(i + 1) % 4]
            let c = pts[(i + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            if cross > 0.0001 { positive += 1 }
            else if cross < -0.0001 { negative += 1 }
            area += Double(a.x * b.y - b.x * a.y)
        }
        return (positive == 4 || negative == 4) && abs(area) * 0.5 >= 0.02
    }
}

public enum ScanFilterMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case original = "original"
    case ultraHD = "ultraHD"
    case retypeset = "retypeset"
    case magicClean = "magicClean"
    case examClean = "examClean"
    case brighten = "brighten"
    case crispBW = "crispBW"
    case inkSaver = "inkSaver"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: return L10n.tr("filter_original")
        case .ultraHD: return L10n.tr("filter_ultrahd")
        case .retypeset: return L10n.tr("filter_retypeset")
        case .magicClean: return L10n.tr("filter_shadow")
        case .examClean: return L10n.tr("filter_eraser")
        case .brighten: return L10n.tr("filter_brighten")
        case .crispBW: return L10n.tr("filter_bw")
        case .inkSaver: return L10n.tr("filter_inksaver")
        }
    }

    public var shortTitle: String { title }

    public var isRecommended: Bool { self == .ultraHD }

    public var iconName: String {
        switch self {
        case .original: return "photo"
        case .ultraHD: return "wand.and.stars"
        case .retypeset: return "doc.text.image"
        case .magicClean: return "sparkles"
        case .examClean: return "eraser.line.dashed"
        case .brighten: return "sun.max"
        case .crispBW: return "doc.plaintext"
        case .inkSaver: return "drop.halffull"
        }
    }
}

public struct WatermarkConfig: Codable, Equatable, Hashable, Sendable {
    public var isEnabled: Bool = false
    public var text: String = L10n.tr("wm_default")
    public var opacity: Double = 0.22
    public var angleDegrees: Double = -30
    public var density: Double = 1.0
    public var tintHex: String = "#C9301F"

    public init(
        isEnabled: Bool = false,
        text: String = L10n.tr("wm_default"),
        opacity: Double = 0.22,
        angleDegrees: Double = -30,
        density: Double = 1.0,
        tintHex: String = "#C9301F"
    ) {
        self.isEnabled = isEnabled
        self.text = text
        self.opacity = opacity
        self.angleDegrees = angleDegrees
        self.density = density
        self.tintHex = tintHex
    }
}

public struct SignaturePlacement: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var signatureImageFilename: String
    /// Normalized center position in [0, 1] top-left coordinates.
    public var centerX: Double
    public var centerY: Double
    /// Normalized width relative to page width.
    public var widthRatio: Double
    /// Rotation angle in degrees.
    public var rotationDegrees: Double

    public init(
        id: UUID = UUID(),
        signatureImageFilename: String,
        centerX: Double = 0.70,
        centerY: Double = 0.80,
        widthRatio: Double = 0.30,
        rotationDegrees: Double = 0.0
    ) {
        self.id = id
        self.signatureImageFilename = signatureImageFilename
        self.centerX = centerX
        self.centerY = centerY
        self.widthRatio = widthRatio
        self.rotationDegrees = rotationDegrees
    }

    enum CodingKeys: String, CodingKey {
        case id, signatureImageFilename, centerX, centerY, widthRatio, rotationDegrees
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        signatureImageFilename = try c.decode(String.self, forKey: .signatureImageFilename)
        centerX = try c.decodeIfPresent(Double.self, forKey: .centerX) ?? 0.70
        centerY = try c.decodeIfPresent(Double.self, forKey: .centerY) ?? 0.80
        widthRatio = try c.decodeIfPresent(Double.self, forKey: .widthRatio) ?? 0.30
        rotationDegrees = try c.decodeIfPresent(Double.self, forKey: .rotationDegrees) ?? 0.0
    }
}

public struct OCRTextBlock: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID = UUID()
    public var text: String
    /// Normalized bounding box in top-left origin [0...1].
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var confidence: Float

    public init(id: UUID = UUID(), text: String, x: Double, y: Double, width: Double, height: Double, confidence: Float) {
        self.id = id
        self.text = text
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.confidence = confidence
    }

    public var rect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

public enum DocumentCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case all = "全部"
    case contract = "合同票据"
    case identity = "证件卡包"
    case study = "笔记试卷"
    case vault = "隐私保险箱"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .all: return L10n.tr("cat_all")
        case .contract: return L10n.tr("cat_contract")
        case .identity: return L10n.tr("cat_idcard")
        case .study: return L10n.tr("cat_notes")
        case .vault: return L10n.tr("cat_vault")
        }
    }

    public var iconName: String {
        switch self {
        case .all: return "tray.full"
        case .contract: return "doc.text.magnifyingglass"
        case .identity: return "person.text.rectangle"
        case .study: return "book.pages"
        case .vault: return "lock.shield"
        }
    }

    public var dotColor: Color {
        switch self {
        case .all: return Color(red: 0.44, green: 0.41, blue: 0.37)
        case .contract: return Color(red: 0.85, green: 0.22, blue: 0.16)
        case .identity: return Color(red: 0.18, green: 0.49, blue: 0.37)
        case .study: return Color(red: 0.74, green: 0.54, blue: 0.22)
        case .vault: return Color(red: 0.28, green: 0.40, blue: 0.58)
        }
    }
}

public struct ScanPage: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var rawImageFilename: String
    public var processedImageFilename: String
    public var quad: DocumentQuad
    public var filterMode: ScanFilterMode
    public var filterIntensity: Double // 0.0...1.0 (default 0.70)
    public var rotationSteps: Int // 0, 1, 2, 3 (each * 90 deg clockwise)
    public var brightness: Double // -0.25...0.25
    public var contrast: Double // 0.75...1.45
    public var watermark: WatermarkConfig
    public var signatures: [SignaturePlacement]
    public var ocrText: String
    public var ocrBlocks: [OCRTextBlock]
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        rawImageFilename: String,
        processedImageFilename: String,
        quad: DocumentQuad = .fullFrame,
        filterMode: ScanFilterMode = .ultraHD,
        filterIntensity: Double = 0.70,
        rotationSteps: Int = 0,
        brightness: Double = 0,
        contrast: Double = 1.0,
        watermark: WatermarkConfig = WatermarkConfig(),
        signatures: [SignaturePlacement] = [],
        ocrText: String = "",
        ocrBlocks: [OCRTextBlock] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.rawImageFilename = rawImageFilename
        self.processedImageFilename = processedImageFilename
        self.quad = quad
        self.filterMode = filterMode
        self.filterIntensity = filterIntensity
        self.rotationSteps = rotationSteps
        self.brightness = brightness
        self.contrast = contrast
        self.watermark = watermark
        self.signatures = signatures
        self.ocrText = ocrText
        self.ocrBlocks = ocrBlocks
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, rawImageFilename, processedImageFilename, quad, filterMode, filterIntensity
        case rotationSteps, brightness, contrast, watermark, signatures, ocrText, ocrBlocks, createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        rawImageFilename = try c.decode(String.self, forKey: .rawImageFilename)
        processedImageFilename = try c.decode(String.self, forKey: .processedImageFilename)
        quad = try c.decodeIfPresent(DocumentQuad.self, forKey: .quad) ?? .fullFrame
        filterMode = (try? c.decode(ScanFilterMode.self, forKey: .filterMode)) ?? .ultraHD
        filterIntensity = try c.decodeIfPresent(Double.self, forKey: .filterIntensity) ?? 0.70
        rotationSteps = try c.decodeIfPresent(Int.self, forKey: .rotationSteps) ?? 0
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1.0
        watermark = try c.decodeIfPresent(WatermarkConfig.self, forKey: .watermark) ?? WatermarkConfig()
        signatures = try c.decodeIfPresent([SignaturePlacement].self, forKey: .signatures) ?? []
        ocrText = try c.decodeIfPresent(String.self, forKey: .ocrText) ?? ""
        ocrBlocks = try c.decodeIfPresent([OCRTextBlock].self, forKey: .ocrBlocks) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    public var ocrParagraphCount: Int {
        ocrText.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
    }

    /// Suggests a concise document title from the first meaningful OCR headline.
    public var suggestedHeadline: String? {
        let lines = ocrText.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 4 && $0.count <= 26 }
        return lines.first
    }
}

public struct ScanDocument: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var category: DocumentCategory
    public var pages: [ScanPage]
    public var isLocked: Bool
    public var isPinned: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        category: DocumentCategory = .contract,
        pages: [ScanPage] = [],
        isLocked: Bool = false,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.pages = pages
        self.isLocked = isLocked
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var fullOCRText: String {
        pages.map(\.ocrText).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    public var pageCount: Int { pages.count }

    /// Returns the first OCR line matching a query string for rich search result previews.
    public func matchingOCRLine(for query: String) -> String? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return nil }
        for page in pages {
            for line in page.ocrText.split(whereSeparator: \.isNewline) {
                if line.lowercased().contains(q) {
                    return String(line).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return nil
    }
}

public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf = "PDF"
    case longImage = "长图"
    case word = "Word / 文本"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .pdf: return L10n.tr("export_pdf")
        case .longImage: return L10n.tr("export_long_image")
        case .word: return L10n.tr("export_word")
        }
    }

    public var subtitle: String {
        switch self {
        case .pdf: return L10n.tr("export_pdf_sub")
        case .longImage: return L10n.tr("export_long_sub")
        case .word: return L10n.tr("export_word_sub")
        }
    }

    public var iconName: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .longImage: return "rectangle.stack"
        case .word: return "doc.text"
        }
    }

    public var actionLabel: String {
        switch self {
        case .pdf: return L10n.tr("export_btn_pdf")
        case .longImage: return L10n.tr("export_btn_long")
        case .word: return L10n.tr("export_btn_word")
        }
    }
}

public enum PDFCompressionQuality: String, CaseIterable, Identifiable, Sendable {
    case balanced = "标准"
    case crisp = "高清"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .balanced: return L10n.tr("quality_standard")
        case .crisp: return L10n.tr("quality_hd")
        }
    }

    public var jpegQuality: CGFloat {
        switch self {
        case .crisp: return 0.92
        case .balanced: return 0.78
        }
    }

    public var maxDimension: CGFloat {
        switch self {
        case .crisp: return 2480
        case .balanced: return 1754
        }
    }
}
