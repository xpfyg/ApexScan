import UIKit
import PDFKit

/// Generates crisp, zero-watermark, searchable PDFs (with single-line width-calibrated PDF `3 Tr`
/// invisible OCR text layers + optional password encryption), 1:1 national-standard A4 ID card sheets
/// (with automatic quad deskew & shadow clean), seamless long images, and editable Word `.rtf` / `.txt`.
public final class PDFExportEngine: @unchecked Sendable {
    public static let shared = PDFExportEngine()
    private init() {}

    /// Standard A4 dimensions at 72 DPI (points): 210mm x 297mm -> 595.28 x 841.89 pt.
    public static let a4PageSize = CGSize(width: 595.28, height: 841.89)

    /// National standard ID-1 card ratio relative to A4 (85.6mm / 210mm and 54.0mm / 85.6mm).
    public static let idCardWidthToA4Ratio: CGFloat = 85.6 / 210.0
    public static let idCardHeightToWidthRatio: CGFloat = 54.0 / 85.6

    public func createSearchablePDF(
        pages: [(image: UIImage, ocrBlocks: [OCRTextBlock])],
        title: String,
        quality: PDFCompressionQuality = .balanced,
        password: String? = nil,
        progress: ((Int, Int) -> Void)? = nil
    ) -> Data {
        var metadata: [CFString: Any] = [
            kCGPDFContextTitle: title,
            kCGPDFContextCreator: "ApexScan · 100% On-Device · Zero Watermark",
            kCGPDFContextAuthor: "ApexScan"
        ]
        if let pwd = password?.trimmingCharacters(in: .whitespacesAndNewlines), !pwd.isEmpty {
            metadata[kCGPDFContextUserPassword] = pwd
            metadata[kCGPDFContextOwnerPassword] = pwd
        }

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = metadata as [String: Any]

        let pageBounds = CGRect(origin: .zero, size: Self.a4PageSize)
        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds, format: format)

        return renderer.pdfData { ctx in
            let total = pages.count
            for (idx, entry) in pages.enumerated() {
                progress?(idx + 1, total)
                let prepared = downscaleAndCompress(entry.image, quality: quality)
                let margin: CGFloat = 12
                let available = pageBounds.insetBy(dx: margin, dy: margin)
                let drawRect = aspectFitRect(imageSize: prepared.size, in: available)

                ctx.beginPage(withBounds: pageBounds, pageInfo: [:])
                let cg = ctx.cgContext
                UIColor.white.setFill()
                cg.fill(pageBounds)

                // 1. Draw crisp scanned image.
                prepared.draw(in: drawRect)

                // 2. Embed single-line width-calibrated invisible OCR text layer (`3 Tr`).
                if !entry.ocrBlocks.isEmpty {
                    for block in entry.ocrBlocks where !block.text.isEmpty {
                        let blockRect = CGRect(
                            x: drawRect.minX + CGFloat(block.x) * drawRect.width,
                            y: drawRect.minY + CGFloat(block.y) * drawRect.height,
                            width: max(CGFloat(block.width) * drawRect.width, 16),
                            height: max(CGFloat(block.height) * drawRect.height, 8)
                        )
                        let fontSize = max(6, min(blockRect.height * 0.86, 44))
                        let font = UIFont.systemFont(ofSize: fontSize)
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: font,
                            .foregroundColor: UIColor.black
                        ]
                        let nsText = block.text as NSString
                        let measured = nsText.size(withAttributes: attrs)
                        guard measured.width > 0.5 else { continue }

                        // Scale horizontally via CTM so single-line text maps pixel-accurately onto blockRect without wrapping!
                        let xScale = blockRect.width / measured.width
                        cg.saveGState()
                        cg.setTextDrawingMode(.invisible)
                        cg.translateBy(x: blockRect.minX, y: blockRect.minY)
                        cg.scaleBy(x: xScale, y: 1.0)
                        nsText.draw(at: .zero, withAttributes: attrs)
                        cg.restoreGState()
                    }
                }
            }
        }
    }

    public func exportPDFToTemporaryURL(
        pages: [(image: UIImage, ocrBlocks: [OCRTextBlock])],
        title: String,
        quality: PDFCompressionQuality = .balanced,
        password: String? = nil,
        progress: ((Int, Int) -> Void)? = nil
    ) throws -> URL {
        let data = createSearchablePDF(pages: pages, title: title, quality: quality, password: password, progress: progress)
        let safeName = sanitizedFilename(title)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Exports OCR text as Word/WPS/Pages-compatible editable `.rtf` document.
    public func exportEditableWordRTF(title: String, pageTexts: [String]) throws -> URL {
        let attributed = NSMutableAttributedString()
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.paragraphSpacing = 14
        attributed.append(NSAttributedString(string: "\(title)\n", attributes: [
            .font: UIFont.systemFont(ofSize: 20, weight: .bold),
            .paragraphStyle: titleStyle
        ]))

        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.lineSpacing = 6
        bodyStyle.paragraphSpacing = 10
        for (idx, text) in pageTexts.enumerated() {
            if pageTexts.count > 1 {
                attributed.append(NSAttributedString(string: L10n.fmt("pdf_page_banner_fmt", idx + 1), attributes: [
                    .font: UIFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: UIColor.darkGray,
                    .paragraphStyle: bodyStyle
                ]))
            }
            let content = text.isEmpty ? L10n.tr("pdf_no_ocr_page") : text
            attributed.append(NSAttributedString(string: "\(content)\n", attributes: [
                .font: UIFont.systemFont(ofSize: 13, weight: .regular),
                .paragraphStyle: bodyStyle
            ]))
        }

        let rtfData = try attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        let safeName = sanitizedFilename(title)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).rtf")
        try rtfData.write(to: url, options: .atomic)
        return url
    }

    /// Exports OCR text as UTF-8 plain `.txt` file.
    public func exportPlainText(title: String, pageTexts: [String]) throws -> URL {
        var lines: [String] = [title, String(repeating: "=", count: min(title.count * 2, 40)), ""]
        for (idx, text) in pageTexts.enumerated() {
            if pageTexts.count > 1 {
                lines.append(L10n.fmt("pdf_page_txt_fmt", idx + 1))
            }
            lines.append(text.isEmpty ? L10n.tr("pdf_no_ocr_page") : text)
            lines.append("")
        }
        let content = lines.joined(separator: "\n")
        let safeName = sanitizedFilename(title)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).txt")
        try content.data(using: .utf8)?.write(to: url, options: .atomic)
        return url
    }

    /// Auto-deskews & cleans an ID card photo before composing onto exact 1:1 national-standard A4 sheet.
    public func prepareIDCardImage(_ raw: UIImage, autoDeskew: Bool = true) -> UIImage {
        let up = ScanImageEngine.shared.normalizedUp(raw)
        let quad = autoDeskew ? ScanImageEngine.shared.detectDocumentQuad(in: up) : .fullFrame
        return ScanImageEngine.shared.processPage(
            rawImage: up,
            quad: quad,
            filterMode: .magicClean,
            filterIntensity: 0.65
        )
    }

    /// Composes front + back ID card photos at exact 1:1 national standard size (85.6mm x 54mm)
    /// centered vertically on an A4 canvas (210mm x 297mm), with optional anti-theft watermark.
    public func composeA4IDCardSheet(
        front: UIImage,
        back: UIImage?,
        watermark: WatermarkConfig = WatermarkConfig(),
        canvasWidth: CGFloat = 1654
    ) -> UIImage {
        let canvasHeight = round(canvasWidth * (297.0 / 210.0))
        let canvasSize = CGSize(width: canvasWidth, height: canvasHeight)

        let cardWidth = canvasWidth * Self.idCardWidthToA4Ratio
        let cardHeight = cardWidth * Self.idCardHeightToWidthRatio

        let centerX = (canvasWidth - cardWidth) / 2.0
        let frontRect = CGRect(x: centerX, y: canvasHeight * 0.19, width: cardWidth, height: cardHeight)
        let backRect = CGRect(x: centerX, y: canvasHeight * 0.54, width: cardWidth, height: cardHeight)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        let baseSheet = UIGraphicsImageRenderer(size: canvasSize, format: format).image { ctx in
            let cg = ctx.cgContext
            UIColor.white.setFill()
            cg.fill(CGRect(origin: .zero, size: canvasSize))

            func drawCard(_ img: UIImage, in rect: CGRect) {
                cg.saveGState()
                let cornerRadius = cardWidth * 0.036
                let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
                path.addClip()
                img.draw(in: rect)
                cg.restoreGState()

                UIColor(white: 0.80, alpha: 1.0).setStroke()
                path.lineWidth = 1.5
                path.stroke()
            }

            drawCard(front, in: frontRect)
            if let back {
                drawCard(back, in: backRect)
            }
        }

        if watermark.isEnabled && !watermark.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return ScanImageEngine.shared.processPage(
                rawImage: baseSheet,
                quad: .fullFrame,
                filterMode: .original,
                watermark: watermark
            )
        }
        return baseSheet
    }

    public func stitchLongImage(_ images: [UIImage], targetWidth: CGFloat = 1240, spacing: CGFloat = 18) -> UIImage? {
        guard !images.isEmpty else { return nil }
        let scaledHeights = images.map { img -> CGFloat in
            let ratio = img.size.height / max(img.size.width, 1)
            return round(targetWidth * ratio)
        }
        let totalHeight = scaledHeights.reduce(0, +) + CGFloat(max(images.count - 1, 0)) * spacing + spacing * 2
        let canvasSize = CGSize(width: targetWidth + spacing * 2, height: totalHeight)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: canvasSize, format: format).image { ctx in
            UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: canvasSize))

            var y = spacing
            for (idx, img) in images.enumerated() {
                let h = scaledHeights[idx]
                img.draw(in: CGRect(x: spacing, y: y, width: targetWidth, height: h))
                y += h + spacing
            }
        }
    }

    /// Estimates output file size string for live Export Sheet UI updates.
    public func estimateExportSizeString(pageCount: Int, format: ExportFormat, quality: PDFCompressionQuality) -> String {
        let count = max(pageCount, 1)
        let bytesPerPage: Double
        switch format {
        case .pdf:
            bytesPerPage = quality == .crisp ? 340_000 : 165_000
        case .longImage:
            bytesPerPage = quality == .crisp ? 420_000 : 210_000
        case .word:
            bytesPerPage = 12_000
        }
        let totalBytes = bytesPerPage * Double(count)
        if totalBytes >= 1_000_000 {
            return L10n.fmt("size_mb_fmt", totalBytes / 1_000_000.0)
        } else {
            return L10n.fmt("size_kb_fmt", max(totalBytes / 1024.0, 4))
        }
    }

    // MARK: - Helpers

    private func downscaleAndCompress(_ image: UIImage, quality: PDFCompressionQuality) -> UIImage {
        let maxDim = quality.maxDimension
        let longest = max(image.size.width, image.size.height)
        var target = image
        if longest > maxDim {
            let scale = maxDim / longest
            let newSize = CGSize(width: round(image.size.width * scale), height: round(image.size.height * scale))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            target = UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
        }
        if let jpeg = target.jpegData(compressionQuality: quality.jpegQuality),
           let compressed = UIImage(data: jpeg) {
            return compressed
        }
        return target
    }

    private func aspectFitRect(imageSize: CGSize, in container: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return container }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: container.midX - w / 2, y: container.midY - h / 2, width: w, height: h)
    }

    private func sanitizedFilename(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "ApexScan_Document" : cleaned
    }
}
