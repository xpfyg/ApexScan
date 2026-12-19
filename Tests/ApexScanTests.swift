import XCTest
import UIKit
import PDFKit
@testable import ApexScan

final class ApexScanTests: XCTestCase {

    // MARK: - 1. Vision Dual-Engine Quad Detection

    func testVisionDocumentQuadDetectionAccuracy() {
        let engine = ScanImageEngine.shared
        let tiltedDoc = engine.generateRealisticSampleScan(includePerspectiveDesk: true)

        let start = CFAbsoluteTimeGetCurrent()
        let quad = engine.detectDocumentQuad(in: tiltedDoc)
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        print(String(format: "[BENCH] Vision Document Quad Detection: %.2f ms | quad=%@", elapsedMs, "\(quad)"))

        XCTAssertFalse(quad.isDefault, "Vision should detect the tilted paper boundary on the walnut desk")
        XCTAssertTrue(quad.isValidConvex, "Detected quad must be strictly convex")
        XCTAssertLessThan(quad.topLeft.x, 0.25)
        XCTAssertGreaterThan(quad.topRight.x, 0.75)
        XCTAssertGreaterThan(quad.bottomRight.y, 0.75)
        XCTAssertLessThan(quad.topLeft.y, 0.25)
    }

    // MARK: - 2. UltraHD v5: Hard Shadow + Bleed-Through + Red Seal + Anti-Hollowing QR + All 7 Filters

    func testUltraHDHardShadowBleedThroughRedSealAndAntiHollowing() {
        let engine = ScanImageEngine.shared
        let hardShadowFlat = engine.generateRealisticSampleScan(
            includePerspectiveDesk: false,
            includeHardHandShadow: true,
            includeBleedThrough: true,
            includeQRBlock: true
        )

        let beforeShadowPaper = averageRGB(in: hardShadowFlat, normalizedRect: CGRect(x: 0.78, y: 0.90, width: 0.14, height: 0.05)).luminance
        let beforeLitPaper = averageRGB(in: hardShadowFlat, normalizedRect: CGRect(x: 0.06, y: 0.90, width: 0.14, height: 0.05)).luminance

        let t0 = CFAbsoluteTimeGetCurrent()
        let cleaned = engine.processPage(rawImage: hardShadowFlat, quad: .fullFrame, filterMode: .ultraHD, filterIntensity: 0.70)
        let ultraMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0

        let afterShadowPaper = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.78, y: 0.90, width: 0.14, height: 0.05)).luminance
        let afterLitPaper = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.06, y: 0.90, width: 0.14, height: 0.05)).luminance
        let bleedRowLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.12, y: 0.715, width: 0.43, height: 0.025)).luminance
        let sealRedness = maxRedness(in: cleaned, normalizedRect: CGRect(x: 0.66, y: 0.72, width: 0.24, height: 0.18))
        let qrCoreLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.125, y: 0.805, width: 0.07, height: 0.045)).luminance

        print(String(format: "[BENCH] UltraHD v10 GPU (1120x1560): %.2f ms | ShadowPaper: %.3f->%.3f | LitPaper: %.3f->%.3f | BleedRow: %.4f | RedSeal: %.3f | QRCore: %.3f",
                     ultraMs, beforeShadowPaper, afterShadowPaper, beforeLitPaper, afterLitPaper, bleedRowLum, sealRedness, qrCoreLum))

        XCTAssertLessThan(beforeShadowPaper, 0.58, "Input must contain heavy hard shadow")
        XCTAssertGreaterThan(afterShadowPaper, 0.96, "Hard-shadowed paper must reach crisp archival white (>= 0.96)")
        XCTAssertGreaterThan(afterLitPaper, 0.97, "Lit paper must reach pure archival white")
        XCTAssertGreaterThanOrEqual(bleedRowLum, 0.995, "Synthetic backside bleed-through row must erase completely (>= 0.995, zero ghost text)")
        XCTAssertLessThan(abs(afterLitPaper - afterShadowPaper), 0.025, "Lit vs shadowed paper luminance delta must be negligible")
        XCTAssertGreaterThan(sealRedness, 0.35, "Official red seal color must remain vivid after UltraHD restoration")
        XCTAssertLessThan(qrCoreLum, 0.18, "Solid black QR block must NOT hollow out under morphological closing")

        // Verify all 7 filter modes & live thumbnail strip batch generation
        for mode in ScanFilterMode.allCases {
            let s = CFAbsoluteTimeGetCurrent()
            let out = engine.processPage(rawImage: hardShadowFlat, filterMode: mode)
            let ms = (CFAbsoluteTimeGetCurrent() - s) * 1000.0
            print(String(format: "[BENCH] Filter %-10@ : %.2f ms | size=%.0fx%.0f", mode.rawValue, ms, out.size.width, out.size.height))
            XCTAssertGreaterThan(out.size.width, 500)
        }

        // Verify vivid blue ink signature + red official seal retention under hard shadow
        let colorTestImg = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600), format: {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1.0; f.opaque = true; return f
        }()).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.94, green: 0.92, blue: 0.88, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 900, height: 600))
            // Crisp black printed heading
            ("CONTRACT SIGNATURE & OFFICIAL SEAL" as NSString).draw(at: CGPoint(x: 70, y: 70), withAttributes: [
                .font: UIFont.systemFont(ofSize: 34, weight: .bold),
                .foregroundColor: UIColor(white: 0.10, alpha: 1.0)
            ])
            // Vivid blue fountain-pen handwritten signature stroke
            let blueSig = UIBezierPath()
            blueSig.move(to: CGPoint(x: 110, y: 310))
            blueSig.addCurve(to: CGPoint(x: 420, y: 290), controlPoint1: CGPoint(x: 190, y: 210), controlPoint2: CGPoint(x: 310, y: 390))
            blueSig.addQuadCurve(to: CGPoint(x: 520, y: 270), controlPoint: CGPoint(x: 470, y: 230))
            blueSig.lineWidth = 10
            blueSig.lineCapStyle = .round
            UIColor(red: 0.08, green: 0.28, blue: 0.78, alpha: 1.0).setStroke()
            blueSig.stroke()
            // Vivid red circular official seal
            let redColor = UIColor(red: 0.86, green: 0.14, blue: 0.12, alpha: 0.95)
            redColor.setStroke()
            cg.setLineWidth(9)
            cg.strokeEllipse(in: CGRect(x: 610, y: 210, width: 190, height: 190))
            ("SEAL" as NSString).draw(at: CGPoint(x: 668, y: 288), withAttributes: [
                .font: UIFont.systemFont(ofSize: 30, weight: .bold),
                .foregroundColor: redColor
            ])
            // Cast hard shadow over right 65% covering BOTH blue signature & red seal!
            UIColor(white: 0.0, alpha: 0.44).setFill()
            cg.fill(CGRect(x: 300, y: 0, width: 600, height: 600))
        }
        let colorCleaned = engine.processPage(rawImage: colorTestImg, filterMode: .ultraHD, filterIntensity: 0.70)
        let bluePeak = maxBlueness(in: colorCleaned, normalizedRect: CGRect(x: 0.10, y: 0.35, width: 0.50, height: 0.32))
        let redPeak = maxRedness(in: colorCleaned, normalizedRect: CGRect(x: 0.65, y: 0.32, width: 0.26, height: 0.38))
        let shadowBlank = averageRGB(in: colorCleaned, normalizedRect: CGRect(x: 0.40, y: 0.82, width: 0.25, height: 0.12)).luminance
        print(String(format: "[BENCH] UltraHD v11 Color Preservation: RedSeal=%.3f | BlueSig=%.3f | ShadowPaper=%.4f", redPeak, bluePeak, shadowBlank))
        XCTAssertGreaterThan(redPeak, 0.45, "Official red seal must stay vivid under hard shadow")
        XCTAssertGreaterThan(bluePeak, 0.35, "Blue pen signature must stay vivid blue under hard shadow")
        XCTAssertGreaterThan(shadowBlank, 0.985, "Shadowed blank paper around color marks must be pure white")
        if let outDir = ProcessInfo.processInfo.environment["PURESCAN_EXPORT_COMPARE_DIR"] {
            let dirURL = URL(fileURLWithPath: outDir)
            let pairFmt = UIGraphicsImageRendererFormat(); pairFmt.scale = 1.0; pairFmt.opaque = true
            let pairImg = UIGraphicsImageRenderer(size: CGSize(width: 1840, height: 660), format: pairFmt).image { ctx in
                UIColor(white: 0.93, alpha: 1.0).setFill()
                ctx.fill(CGRect(x: 0, y: 0, width: 1840, height: 660))
                let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 22, weight: .bold), .foregroundColor: UIColor(white: 0.12, alpha: 1.0)]
                ("1. Raw Shadowed Red Seal + Blue Pen Signature" as NSString).draw(at: CGPoint(x: 16, y: 12), withAttributes: attrs)
                ("2. ApexScan UltraHD v11 GPU (Red Seal + Blue Sig Preserved)" as NSString).draw(at: CGPoint(x: 928, y: 12), withAttributes: attrs)
                colorTestImg.draw(in: CGRect(x: 16, y: 48, width: 900, height: 600))
                colorCleaned.draw(in: CGRect(x: 928, y: 48, width: 900, height: 600))
            }
            try? pairImg.pngData()?.write(to: dirURL.appendingPathComponent("ultrahd_v11_color_seal_sig_proof.png"))
        }

        let thumbStart = CFAbsoluteTimeGetCurrent()
        let thumbs = engine.generateFilterThumbnails(rawImage: hardShadowFlat, quad: .fullFrame, rotationSteps: 0)
        let thumbMs = (CFAbsoluteTimeGetCurrent() - thumbStart) * 1000.0
        print(String(format: "[BENCH] 7 Live Filter Thumbnails Batch: %.2f ms | count=%d", thumbMs, thumbs.count))
        XCTAssertEqual(thumbs.count, ScanFilterMode.allCases.count)
    }

    // MARK: - 3. 12MP (3024×4032) Real iPhone 16 Resolution Performance & Anti-Hollowing Proof

    func testUltraHD12MPPerformanceAndStability() {
        let engine = ScanImageEngine.shared
        let smallSample = engine.generateRealisticSampleScan(
            includePerspectiveDesk: false,
            includeHardHandShadow: true,
            includeBleedThrough: true,
            includeQRBlock: true
        )
        let size12MP = CGSize(width: 3024, height: 4032)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let img12MP = UIGraphicsImageRenderer(size: size12MP, format: format).image { _ in
            smallSample.draw(in: CGRect(origin: .zero, size: size12MP))
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        let cleaned = engine.processPage(rawImage: img12MP, filterMode: .ultraHD, filterIntensity: 0.70)
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        print(String(format: "[BENCH] 12MP (3024x4032) Full-Res UltraHD v10 GPU: %.2f ms | out=%.0fx%.0f", ms, cleaned.size.width, cleaned.size.height))

        XCTAssertEqual(cleaned.size.width, 3024, accuracy: 1)
        XCTAssertEqual(cleaned.size.height, 4032, accuracy: 1)
        XCTAssertLessThan(ms, 650.0, "12MP full-res pure Metal GPU UltraHD v10 must complete in < 650ms")
        let shadowLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.78, y: 0.90, width: 0.14, height: 0.05)).luminance
        let bleedLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.12, y: 0.715, width: 0.43, height: 0.025)).luminance
        XCTAssertGreaterThan(shadowLum, 0.96, "12MP hard shadow must still clean to pure white")
        XCTAssertGreaterThanOrEqual(bleedLum, 0.995, "12MP bleed-through row must remain spotless white")
    }

    // MARK: - 4. Exam Handwriting Eraser (Blue & Red Ink 100% Erased, Black Print Crisp)

    func testExamHandwritingEraser() {
        let size = CGSize(width: 900, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let examSheet = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.95, green: 0.93, blue: 0.89, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            UIColor(white: 0.08, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 100, y: 100, width: 700, height: 80))

            UIColor(red: 0.08, green: 0.28, blue: 0.88, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 100, y: 260, width: 700, height: 80))

            UIColor(red: 0.88, green: 0.14, blue: 0.14, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 100, y: 420, width: 700, height: 80))
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        let cleaned = ScanImageEngine.shared.processPage(rawImage: examSheet, filterMode: .examClean, filterIntensity: 0.70)
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0

        let blackPrintLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.25, y: 0.19, width: 0.50, height: 0.08)).luminance
        let bluePenLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.25, y: 0.46, width: 0.50, height: 0.08)).luminance
        let redPenLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.25, y: 0.73, width: 0.50, height: 0.08)).luminance

        print(String(format: "[BENCH] GPU Exam Ink Eraser: %.2f ms | BlackPrint=%.3f | BluePen=%.3f | RedPen=%.3f",
                     ms, blackPrintLum, bluePenLum, redPenLum))

        XCTAssertLessThan(blackPrintLum, 0.15, "Printed black exam text must stay razor-dark")
        XCTAssertGreaterThan(bluePenLum, 0.94, "Blue handwritten pen marks must be erased to pure white")
        XCTAssertGreaterThan(redPenLum, 0.94, "Red grading pen marks must be erased to pure white")
    }

    // MARK: - 5. Offline Apple Neural Engine OCR Accuracy

    func testOnDeviceOfflineOCRAccuracyAndSpeed() async {
        let engine = ScanImageEngine.shared
        let raw = engine.generateRealisticSampleScan(includePerspectiveDesk: true, includeHardHandShadow: true, includeBleedThrough: true)
        let quad = engine.detectDocumentQuad(in: raw)
        let cleaned = engine.processPage(rawImage: raw, quad: quad, filterMode: .ultraHD)

        let result = await OCREngine.shared.recognizeText(in: cleaned)
        print(String(format: "[BENCH] Offline ANE OCR: %.2f ms | blocks=%d | chars=%d",
                     result.durationMs, result.blocks.count, result.fullText.count))

        XCTAssertFalse(result.blocks.isEmpty)
        XCTAssertTrue(result.fullText.contains("PS-2026-08819") || result.fullText.contains("2026"))
        XCTAssertTrue(result.fullText.contains("系统功能清单") || result.fullText.contains("租赁"))
        XCTAssertTrue(result.fullText.contains("APEXSCAN-OPEN-PRO-2026") || result.fullText.contains("ApexScan"))
    }

    // MARK: - 6. Searchable PDF (Width-Calibrated `3 Tr` Invisible OCR Layer + Password Encryption)

    func testSearchablePDFAndPasswordEncryption() async {
        let engine = ScanImageEngine.shared
        let p1 = engine.processPage(rawImage: engine.generateRealisticSampleScan(includePerspectiveDesk: false), filterMode: .ultraHD)
        let p2 = engine.processPage(
            rawImage: engine.generateRealisticSampleScan(
                includePerspectiveDesk: false,
                title: "第二页补充协议",
                bodyLines: ["检索密钥：SECOND-PAGE-VERIFIED-2026", "永久免费无水印导出"]
            ),
            filterMode: .crispBW
        )

        let ocr = await OCREngine.shared.recognizeBatch([p1, p2])
        XCTAssertEqual(ocr.count, 2)

        let t0 = CFAbsoluteTimeGetCurrent()
        let plainPDF = PDFExportEngine.shared.createSearchablePDF(
            pages: [(p1, ocr[0].blocks), (p2, ocr[1].blocks)],
            title: "测试双页可搜索合同",
            quality: .balanced
        )
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        print(String(format: "[BENCH] 2-Page Searchable PDF Export: %.2f ms | size=%.1f KB", ms, Double(plainPDF.count) / 1024.0))

        guard let doc = PDFDocument(data: plainPDF) else {
            XCTFail("Generated PDF must parse cleanly")
            return
        }
        XCTAssertEqual(doc.pageCount, 2)
        let page1Text = doc.page(at: 0)?.string ?? ""
        let page2Text = doc.page(at: 1)?.string ?? ""
        XCTAssertTrue(page1Text.contains("2026") || page1Text.contains("ApexScan"), "Page 1 must be searchable: \(page1Text)")
        XCTAssertTrue(page2Text.contains("SECOND-PAGE") || page2Text.contains("2026"), "Page 2 must be searchable: \(page2Text)")

        // Password-encrypted PDF check
        let encData = PDFExportEngine.shared.createSearchablePDF(
            pages: [(p1, ocr[0].blocks)],
            title: "加密合同",
            quality: .balanced,
            password: "8888"
        )
        guard let encDoc = PDFDocument(data: encData) else {
            XCTFail("Encrypted PDF must parse")
            return
        }
        XCTAssertTrue(encDoc.isLocked, "Encrypted PDF must require password")
        XCTAssertFalse(encDoc.unlock(withPassword: "0000"), "Wrong password must fail")
        XCTAssertTrue(encDoc.unlock(withPassword: "8888"), "Correct password must unlock")
        XCTAssertFalse((encDoc.string ?? "").isEmpty, "Unlocked encrypted PDF must preserve searchable OCR text")
    }

    // MARK: - 7. Editable Word RTF & Plain TXT Export

    func testEditableWordRTFAndPlainTextExport() throws {
        let rtfURL = try PDFExportEngine.shared.exportEditableWordRTF(
            title: "静安合同导出测试",
            pageTexts: ["第一条 测试正文内容 2026", "第二页 补充说明"]
        )
        let txtURL = try PDFExportEngine.shared.exportPlainText(
            title: "静安合同导出测试",
            pageTexts: ["第一条 测试正文内容 2026", "第二页 补充说明"]
        )
        defer {
            try? FileManager.default.removeItem(at: rtfURL)
            try? FileManager.default.removeItem(at: txtURL)
        }

        let rtfAttr = try NSAttributedString(url: rtfURL, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
        XCTAssertTrue(rtfAttr.string.contains("第一条 测试正文内容 2026"))
        XCTAssertTrue(rtfAttr.string.contains("第二页 补充说明"))

        let txtStr = try String(contentsOf: txtURL, encoding: .utf8)
        XCTAssertTrue(txtStr.contains("第一条 测试正文内容 2026"))
    }

    // MARK: - 8. National-Standard 1:1 A4 ID Card Sheet (85.6/210 Ratio < 0.5% Error) + Watermark

    func testNationalStandardA4IDCardAndWatermark() {
        let front = PDFExportEngine.shared.prepareIDCardImage(ScanImageEngine.shared.generateSampleIDCard(isFront: true), autoDeskew: false)
        let back = PDFExportEngine.shared.prepareIDCardImage(ScanImageEngine.shared.generateSampleIDCard(isFront: false), autoDeskew: false)

        let plainSheet = PDFExportEngine.shared.composeA4IDCardSheet(front: front, back: back, watermark: WatermarkConfig(isEnabled: false))
        let wmSheet = PDFExportEngine.shared.composeA4IDCardSheet(front: front, back: back, watermark: WatermarkConfig(isEnabled: true, text: "仅供入职使用", opacity: 0.30))

        let ratio = plainSheet.size.width / plainSheet.size.height
        let expectedA4 = 210.0 / 297.0
        XCTAssertEqual(ratio, expectedA4, accuracy: 0.003, "A4 sheet proportion error must be < 0.5%")
        XCTAssertEqual(PDFExportEngine.idCardWidthToA4Ratio, 85.6 / 210.0, accuracy: 0.0001)
        XCTAssertEqual(PDFExportEngine.idCardHeightToWidthRatio, 54.0 / 85.6, accuracy: 0.0001)

        let plainLum = averageRGB(in: plainSheet, normalizedRect: CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.10)).luminance
        let wmLum = averageRGB(in: wmSheet, normalizedRect: CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.10)).luminance
        XCTAssertGreaterThan(plainLum - wmLum, 0.004, "Anti-theft watermark must visibly render onto sheet")
    }

    // MARK: - 9. Long Image Stitcher & Rotated Signature Compositing

    func testLongImageStitcherAndRotatedSignatureOverlay() {
        let p1 = ScanImageEngine.shared.generateSampleIDCard(isFront: true)
        let p2 = ScanImageEngine.shared.generateSampleIDCard(isFront: false)
        let stitched = PDFExportEngine.shared.stitchLongImage([p1, p2], targetWidth: 1000, spacing: 20)
        XCTAssertNotNil(stitched)
        XCTAssertEqual(stitched!.size.width, 1040, accuracy: 1)

        let sigImg = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 90)).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 20, y: 20, width: 200, height: 50))
        }
        let blankPage = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1000)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 1000))
        }
        let signed = ScanImageEngine.shared.processPage(
            rawImage: blankPage,
            filterMode: .original,
            signatures: [SignaturePlacement(signatureImageFilename: "sig.png", centerX: 0.5, centerY: 0.5, widthRatio: 0.4, rotationDegrees: -12)],
            signatureLoader: { _ in sigImg }
        )
        let centerLum = averageRGB(in: signed, normalizedRect: CGRect(x: 0.44, y: 0.48, width: 0.12, height: 0.04)).luminance
        XCTAssertLessThan(centerLum, 0.30, "Rotated signature must visibly blend onto paper")
    }

    // MARK: - 10. Atomic Persistence, OCR Edit, Page Reorder, Custom Merge & Vault Auto-Relock

    @MainActor
    func testDocumentStoreSecurityPersistenceMergeReorderAndOCREdit() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("ApexScanTestVault_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = DocumentStore(rootDirectory: tempRoot)
        let raw1 = ScanImageEngine.shared.generateRealisticSampleScan(includePerspectiveDesk: false)
        let raw2 = ScanImageEngine.shared.generateRealisticSampleScan(
            includePerspectiveDesk: false,
            title: "发票报销单",
            bodyLines: ["报销密钥：INVOICE-ALPHA-998"]
        )

        let doc1 = store.createDocument(from: [raw1], title: "合同A", autoDetectQuad: false, autoOCR: false)
        let doc2 = store.createDocument(from: [raw2], title: "报销单B", autoDetectQuad: false, autoOCR: false)
        await store.runOCR(forDocumentID: doc1.id)
        await store.runOCR(forDocumentID: doc2.id)

        // Manual OCR text correction persistence
        store.updatePageOCRText(documentID: doc2.id, pageID: doc2.pages[0].id, newText: "手动校对关键词：CUSTOM-OCR-EDITED")
        store.searchQuery = "CUSTOM-OCR-EDITED"
        XCTAssertEqual(store.filteredDocuments.count, 1)
        XCTAssertEqual(store.filteredDocuments.first?.id, doc2.id)
        store.searchQuery = ""

        // Custom-titled staple merge + page reorder
        let merged = store.mergeDocuments(ids: [doc1.id, doc2.id], mergedTitle: "2026 归档总卷")
        XCTAssertNotNil(merged)
        let origFirstPageID = merged!.pages[0].id
        store.movePages(in: merged!.id, from: IndexSet(integer: 0), to: 2)
        XCTAssertEqual(store.documents.first?.pages[1].id, origFirstPageID, "Page reorder must update page array")

        // Vault lock + auto-relock on background
        store.isVaultUnlocked = true
        store.toggleLock(id: merged!.id)
        store.lockVaultImmediately()
        XCTAssertFalse(store.isVaultUnlocked, "Vault must relock immediately when entering background")

        // Reload fresh store from disk
        let reloaded = DocumentStore(rootDirectory: tempRoot)
        XCTAssertEqual(reloaded.documents.count, 1)
        XCTAssertEqual(reloaded.documents.first?.title, "2026 归档总卷")
        XCTAssertTrue(reloaded.documents.first?.isLocked == true)
    }

    // MARK: - 11. Narrow Warm Finger Shadow Regression (Zero Orange Blotch) + Real User Photo Regression

    func testNarrowWarmFingerShadowZeroOrangeResidueAndRealPhotoRegression() {
        let engine = ScanImageEngine.shared

        // 1. Deterministic narrow 140px warm indoor finger shadow (exact failure mode of wideBlur!)
        let size = CGSize(width: 1000, height: 1400)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1.0; fmt.opaque = true
        let narrowShadowDoc = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.93, green: 0.92, blue: 0.89, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            // Draw crisp body lines
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .regular),
                .foregroundColor: UIColor(white: 0.14, alpha: 1.0)
            ]
            for row in 0..<10 {
                ("1.\(row) 合同功能清单：确保窄手指硬阴影内零橘色残影且字重均匀" as NSString)
                    .draw(at: CGPoint(x: 90, y: CGFloat(140 + row * 95)), withAttributes: attrs)
            }

            // Cast narrow 150px warm-tinted finger shadow down the middle-bottom of page
            let fingerPath = UIBezierPath(roundedRect: CGRect(x: 425, y: 720, width: 150, height: 680), cornerRadius: 56)
            UIColor(red: 0.22, green: 0.14, blue: 0.08, alpha: 0.56).setFill()
            fingerPath.fill()
        }

        let cleaned = engine.processPage(rawImage: narrowShadowDoc, filterMode: .ultraHD, filterIntensity: 0.70)
        // Sample blank paper INSIDE the narrow warm finger shadow (y = 0.86..0.92, x = 0.44..0.56)
        let fingerPaper = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.44, y: 0.86, width: 0.12, height: 0.06))
        let rbDelta = abs(fingerPaper.r - fingerPaper.b)
        print(String(format: "[BENCH] Narrow Warm Finger Shadow Paper: Lum=%.4f | |R-B|=%.4f", fingerPaper.luminance, rbDelta))
        XCTAssertGreaterThan(fingerPaper.luminance, 0.985, "Narrow warm finger shadow must erase to spotless >=0.985 white")
        XCTAssertLessThan(rbDelta, 0.015, "Narrow warm finger shadow must leave ZERO orange/pink tint (|R-B| < 0.015)")

        // 2. Optional Real-World Hard-Shadowed Contract Photo Pixel Regression (supply via env PURESCAN_REAL_SAMPLE_PATH)
        if let realPhotoPath = ProcessInfo.processInfo.environment["PURESCAN_REAL_SAMPLE_PATH"],
           FileManager.default.fileExists(atPath: realPhotoPath),
           let fullImg = UIImage(contentsOfFile: realPhotoPath),
           let fullCG = fullImg.cgImage {
            // Pure contract document crop excluding CamScanner UI
            let cropRect = CGRect(
                x: Int(CGFloat(fullCG.width) * 0.165),
                y: Int(CGFloat(fullCG.height) * 0.204),
                width: Int(CGFloat(fullCG.width) * 0.725),
                height: Int(CGFloat(fullCG.height) * 0.474)
            )
            if let croppedCG = fullCG.cropping(to: cropRect) {
                let realDoc = UIImage(cgImage: croppedCG)
                let t0 = CFAbsoluteTimeGetCurrent()
                let out = engine.processPage(rawImage: realDoc, filterMode: .ultraHD, filterIntensity: 0.70)
                let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0

                // 1) Bottom hard finger shadow blank paper (below item 7 & above page footer)
                let botPaper = averageRGB(in: out, normalizedRect: CGRect(x: 0.58, y: 0.89, width: 0.16, height: 0.04))
                let botRB = abs(botPaper.r - botPaper.b)
                // 2) Center physical backside bleed-through blank band (pure blank gap between item 1.6 and Article 2)
                let centerBleed = averageRGB(in: out, normalizedRect: CGRect(x: 0.20, y: 0.43, width: 0.60, height: 0.06))
                // 3) Glare-hit 1.2 "《系统功能清单》" ("清单" box x:0.54..0.63, y:0.105..0.124) dark ink (<0.55) ratio
                let qingDanDark = darkPixelRatio(in: out, normalizedRect: CGRect(x: 0.54, y: 0.105, width: 0.09, height: 0.019), threshold: 0.55)
                // 4) Top-edge line "第一条" (x:0.16..0.38, y:0.00..0.025) must NOT be wiped to zero
                let topEdgeDark = darkPixelRatio(in: out, normalizedRect: CGRect(x: 0.16, y: 0.00, width: 0.22, height: 0.025), threshold: 0.55)

                print(String(format: "[BENCH] Real User Contract UltraHD v10 GPU: %.2f ms | BotFinger=%.4f (|R-B|=%.4f) | CenterBleed=%.4f | QingDanDark=%.2f%% | TopLineDark=%.2f%%",
                             ms, botPaper.luminance, botRB, centerBleed.luminance, qingDanDark * 100.0, topEdgeDark * 100.0))

                // Optional side-by-side comparison export for visual audit (path via env only, never committed)
                if let outDir = ProcessInfo.processInfo.environment["PURESCAN_EXPORT_COMPARE_DIR"] {
                    let dirURL = URL(fileURLWithPath: outDir)
                    try? out.pngData()?.write(to: dirURL.appendingPathComponent("ultrahd_v11_real_full.png"))
                    let retypesetFull = engine.renderHybridVectorRetypeset(from: out)
                    try? retypesetFull.pngData()?.write(to: dirURL.appendingPathComponent("retypeset_v2_real_full.png"))
                    if let refPath = ProcessInfo.processInfo.environment["PURESCAN_REF_CAMSCANNER_PATH"],
                       let refFull = UIImage(contentsOfFile: refPath),
                       let refFullCG = refFull.cgImage,
                       let refCrop = refFullCG.cropping(to: cropRect) {
                        let refDoc = UIImage(cgImage: refCrop)
                        let refQingDan = darkPixelRatio(in: refDoc, normalizedRect: CGRect(x: 0.54, y: 0.105, width: 0.09, height: 0.019), threshold: 0.55)
                        print(String(format: "[BENCH] CamScanner Reference QingDanDark=%.2f%%", refQingDan * 100.0))
                        exportComparisonImages(raw: realDoc, ref: refDoc, ours: out, to: dirURL)
                    }
                }

                XCTAssertGreaterThanOrEqual(botPaper.luminance, 0.990, "Real photo bottom finger shadow must be spotless white >=0.99")
                XCTAssertLessThan(botRB, 0.015, "Real photo bottom finger shadow must have zero orange/pink residue")
                XCTAssertGreaterThanOrEqual(centerBleed.luminance, 0.995, "Real photo center bleed-through area must be pure white >=0.995")
                XCTAssertGreaterThanOrEqual(qingDanDark, 0.085, "Glare-hit 1.2《系统功能清单》('清单') dark ink (<0.55) ratio must be >= 8.5%")
                XCTAssertGreaterThan(topEdgeDark, 0.020, "Top-edge text '第一条' must NOT be erased by perimeter hygiene")
            }
        }
    }

    // MARK: - 12. Hybrid On-Device Vector Re-Typesetting ("智能重版")

    func testHybridVectorRetypesetPreservesRedSealAndStraightensText() {
        let engine = ScanImageEngine.shared
        let raw = engine.generateRealisticSampleScan(includePerspectiveDesk: false, includeHardHandShadow: true, includeBleedThrough: true)
        let t0 = CFAbsoluteTimeGetCurrent()
        let retypeset = engine.processPage(rawImage: raw, filterMode: .retypeset)
        let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0

        let bgPaper = averageRGB(in: retypeset, normalizedRect: CGRect(x: 0.78, y: 0.90, width: 0.14, height: 0.05)).luminance
        let sealRed = maxRedness(in: retypeset, normalizedRect: CGRect(x: 0.66, y: 0.72, width: 0.24, height: 0.18))
        print(String(format: "[BENCH] Hybrid Vector Re-Typeset: %.2f ms | Paper=%.3f | RedSeal=%.3f | size=%.0fx%.0f",
                     ms, bgPaper, sealRed, retypeset.size.width, retypeset.size.height))

        XCTAssertGreaterThan(bgPaper, 0.98, "Vector re-typeset canvas must be spotless white")
        XCTAssertGreaterThan(sealRed, 0.35, "Hybrid vector re-typeset must preserve official red company seal")
    }

    // MARK: - Pixel Inspection Helpers

    private func averageRGB(in image: UIImage, normalizedRect: CGRect) -> (r: Double, g: Double, b: Double, luminance: Double) {
        guard let cg = image.cgImage else { return (0, 0, 0, 0) }
        let w = cg.width, h = cg.height
        let crop = CGRect(
            x: Int(normalizedRect.origin.x * CGFloat(w)),
            y: Int(normalizedRect.origin.y * CGFloat(h)),
            width: max(Int(normalizedRect.width * CGFloat(w)), 1),
            height: max(Int(normalizedRect.height * CGFloat(h)), 1)
        )
        guard let sub = cg.cropping(to: crop) else { return (0, 0, 0, 0) }
        let bytesPerRow = sub.width * 4
        var buffer = [UInt8](repeating: 0, count: sub.height * bytesPerRow)
        guard let ctx = CGContext(
            data: &buffer, width: sub.width, height: sub.height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (0, 0, 0, 0) }
        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: sub.width, height: sub.height))

        var rSum = 0.0, gSum = 0.0, bSum = 0.0
        let count = Double(sub.width * sub.height)
        for i in stride(from: 0, to: buffer.count, by: 4) {
            rSum += Double(buffer[i]) / 255.0
            gSum += Double(buffer[i + 1]) / 255.0
            bSum += Double(buffer[i + 2]) / 255.0
        }
        let r = rSum / count, g = gSum / count, b = bSum / count
        return (r, g, b, 0.2126 * r + 0.7152 * g + 0.0722 * b)
    }

    private func maxRedness(in image: UIImage, normalizedRect: CGRect) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let w = cg.width, h = cg.height
        let crop = CGRect(
            x: Int(normalizedRect.origin.x * CGFloat(w)),
            y: Int(normalizedRect.origin.y * CGFloat(h)),
            width: max(Int(normalizedRect.width * CGFloat(w)), 1),
            height: max(Int(normalizedRect.height * CGFloat(h)), 1)
        )
        guard let sub = cg.cropping(to: crop) else { return 0 }
        let bytesPerRow = sub.width * 4
        var buffer = [UInt8](repeating: 0, count: sub.height * bytesPerRow)
        guard let ctx = CGContext(
            data: &buffer, width: sub.width, height: sub.height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: sub.width, height: sub.height))

        var peak = 0.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            peak = max(peak, Double(buffer[i]) / 255.0 - Double(buffer[i + 2]) / 255.0)
        }
        return peak
    }

    private func maxBlueness(in image: UIImage, normalizedRect: CGRect) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let w = cg.width, h = cg.height
        let crop = CGRect(
            x: Int(normalizedRect.origin.x * CGFloat(w)),
            y: Int(normalizedRect.origin.y * CGFloat(h)),
            width: max(Int(normalizedRect.width * CGFloat(w)), 1),
            height: max(Int(normalizedRect.height * CGFloat(h)), 1)
        )
        guard let sub = cg.cropping(to: crop) else { return 0 }
        let bytesPerRow = sub.width * 4
        var buffer = [UInt8](repeating: 0, count: sub.height * bytesPerRow)
        guard let ctx = CGContext(
            data: &buffer, width: sub.width, height: sub.height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: sub.width, height: sub.height))

        var peak = 0.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            peak = max(peak, Double(buffer[i + 2]) / 255.0 - Double(buffer[i]) / 255.0)
        }
        return peak
    }

    private func darkPixelRatio(in image: UIImage, normalizedRect: CGRect, threshold: Double) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let w = cg.width, h = cg.height
        let crop = CGRect(
            x: Int(normalizedRect.origin.x * CGFloat(w)),
            y: Int(normalizedRect.origin.y * CGFloat(h)),
            width: max(Int(normalizedRect.width * CGFloat(w)), 1),
            height: max(Int(normalizedRect.height * CGFloat(h)), 1)
        )
        guard let sub = cg.cropping(to: crop) else { return 0 }
        let bytesPerRow = sub.width * 4
        var buffer = [UInt8](repeating: 0, count: sub.height * bytesPerRow)
        guard let ctx = CGContext(
            data: &buffer, width: sub.width, height: sub.height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0 }
        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: sub.width, height: sub.height))

        var darkCount = 0
        let total = sub.width * sub.height
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let lum = (0.2126 * Double(buffer[i]) + 0.7152 * Double(buffer[i + 1]) + 0.0722 * Double(buffer[i + 2])) / 255.0
            if lum < threshold { darkCount += 1 }
        }
        return total > 0 ? Double(darkCount) / Double(total) : 0
    }

    private func exportComparisonImages(raw: UIImage, ref: UIImage, ours: UIImage, to dirURL: URL) {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1.0; fmt.opaque = true
        let w = ours.size.width, h = ours.size.height
        let gap: CGFloat = 24, headerH: CGFloat = 46

        // 1. Full-page side-by-side: CamScanner Reference vs PureScan UltraHD v10 GPU
        let fullSize = CGSize(width: w * 2 + gap * 3, height: h + headerH + gap * 2)
        let fullImg = UIGraphicsImageRenderer(size: fullSize, format: fmt).image { ctx in
            UIColor(white: 0.92, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: fullSize))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor(white: 0.12, alpha: 1.0)
            ]
            ("CamScanner 智能高清 (Reference)" as NSString).draw(at: CGPoint(x: gap, y: 12), withAttributes: attrs)
            ("ApexScan UltraHD v11 (Pure Metal GPU)" as NSString).draw(at: CGPoint(x: w + gap * 2, y: 12), withAttributes: attrs)
            ref.draw(in: CGRect(x: gap, y: headerH, width: w, height: h))
            ours.draw(in: CGRect(x: w + gap * 2, y: headerH, width: w, height: h))
        }
        try? fullImg.pngData()?.write(to: dirURL.appendingPathComponent("ultrahd_v11_full_vs_camscanner.png"))

        // 2. 200% 3-panel zoomed comparison (top 1.1..1.6 glare + bottom 2.2 finger shadow)
        func crop2x(_ img: UIImage, normRect: CGRect) -> UIImage {
            guard let cg = img.cgImage else { return img }
            let r = CGRect(
                x: Int(normRect.origin.x * CGFloat(cg.width)),
                y: Int(normRect.origin.y * CGFloat(cg.height)),
                width: Int(normRect.width * CGFloat(cg.width)),
                height: Int(normRect.height * CGFloat(cg.height))
            )
            guard let sub = cg.cropping(to: r) else { return img }
            return UIImage(cgImage: sub)
        }

        let topROI = CGRect(x: 0.12, y: 0.00, width: 0.78, height: 0.34)
        let botROI = CGRect(x: 0.12, y: 0.56, width: 0.78, height: 0.38)
        let pw = round(w * topROI.width * 2.0)
        let topH = round(h * topROI.height * 2.0)
        let botH = round(h * botROI.height * 2.0)
        let triSize = CGSize(width: pw * 3 + gap * 4, height: topH + botH + headerH * 2 + gap * 3)
        let triImg = UIGraphicsImageRenderer(size: triSize, format: fmt).image { ctx in
            UIColor(white: 0.92, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: triSize))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor(white: 0.10, alpha: 1.0)
            ]
            let labels = ["1. Raw Shadowed Photo (200%)", "2. CamScanner UltraHD (200%)", "3. ApexScan UltraHD v11 Metal GPU (200%)"]
            let imgs = [raw, ref, ours]
            for (idx, img) in imgs.enumerated() {
                let x = gap + CGFloat(idx) * (pw + gap)
                (labels[idx] as NSString).draw(at: CGPoint(x: x, y: 10), withAttributes: attrs)
                crop2x(img, normRect: topROI).draw(in: CGRect(x: x, y: headerH, width: pw, height: topH))
                crop2x(img, normRect: botROI).draw(in: CGRect(x: x, y: headerH * 2 + topH, width: pw, height: botH))
            }
        }
        try? triImg.pngData()?.write(to: dirURL.appendingPathComponent("ultrahd_v11_3panel_200pct.png"))

        // 3. Full-Page + 4-Edge 200% Macro Close-Up Proof Sheet (Real Contract + Perspective Auto-Cropped UI Sample)
        let synthPerspective = ScanImageEngine.shared.generateRealisticSampleScan(
            includePerspectiveDesk: true,
            includeHardHandShadow: true,
            includeBleedThrough: true,
            title: "ApexScan Studio Lease & NDA"
        )
        let detectedQuad = ScanImageEngine.shared.detectDocumentQuad(in: synthPerspective)
        let synthCleaned = ScanImageEngine.shared.processPage(
            rawImage: synthPerspective,
            quad: detectedQuad,
            filterMode: .ultraHD,
            filterIntensity: 0.70
        )

        // Verify smart archival seal avoids the existing bottom-right red contract seal!
        XCTAssertEqual(
            ScanImageEngine.shared.preferredArchivalSealCorner(for: synthCleaned),
            .bottomLeading,
            "Archival seal must automatically avoid existing bottom-right red contract seal"
        )

        let edgeSize = CGSize(width: 1960, height: 1520)
        let edgeSheet = UIGraphicsImageRenderer(size: edgeSize, format: fmt).image { ctx in
            UIColor(white: 0.90, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: edgeSize))
            let titleAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 22, weight: .bold), .foregroundColor: UIColor(white: 0.1, alpha: 1)]
            let subAttrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 16, weight: .semibold), .foregroundColor: UIColor(white: 0.25, alpha: 1)]

            // Left column: Real Contract Full Page + 4 Edge 200% Macro Crops
            ("A. Real Contract Full Page (All 4 Borders Clean)" as NSString).draw(at: CGPoint(x: 24, y: 14), withAttributes: titleAttrs)
            ours.draw(in: CGRect(x: 24, y: 50, width: 520, height: 700))
            UIColor(white: 0.7, alpha: 1).setStroke()
            ctx.stroke(CGRect(x: 24, y: 50, width: 520, height: 700))

            ("Real Top Edge 200%" as NSString).draw(at: CGPoint(x: 564, y: 50), withAttributes: subAttrs)
            crop2x(ours, normRect: CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.09)).draw(in: CGRect(x: 564, y: 74, width: 380, height: 110))
            ("Real Bottom Edge 200%" as NSString).draw(at: CGPoint(x: 564, y: 204), withAttributes: subAttrs)
            crop2x(ours, normRect: CGRect(x: 0.0, y: 0.91, width: 1.0, height: 0.09)).draw(in: CGRect(x: 564, y: 228, width: 380, height: 110))
            ("Real Left Edge 200%" as NSString).draw(at: CGPoint(x: 564, y: 358), withAttributes: subAttrs)
            crop2x(ours, normRect: CGRect(x: 0.0, y: 0.0, width: 0.12, height: 0.60)).draw(in: CGRect(x: 564, y: 382, width: 175, height: 368))
            ("Real Right Edge 200%" as NSString).draw(at: CGPoint(x: 764, y: 358), withAttributes: subAttrs)
            crop2x(ours, normRect: CGRect(x: 0.88, y: 0.0, width: 0.12, height: 0.60)).draw(in: CGRect(x: 764, y: 382, width: 175, height: 368))

            // Right column: Perspective Desk Auto-Cropped UI Sample + 200% Seam & Edge Macro Crops
            ("B. UI Auto-Cropped Perspective Sample (Zero Orange Edge / Zero Diagonal Seam)" as NSString).draw(at: CGPoint(x: 990, y: 14), withAttributes: titleAttrs)
            synthCleaned.draw(in: CGRect(x: 990, y: 50, width: 520, height: 700))
            ctx.stroke(CGRect(x: 990, y: 50, width: 520, height: 700))

            ("UI Diagonal Shadow Zone 200%" as NSString).draw(at: CGPoint(x: 1530, y: 50), withAttributes: subAttrs)
            crop2x(synthCleaned, normRect: CGRect(x: 0.18, y: 0.45, width: 0.35, height: 0.48)).draw(in: CGRect(x: 1530, y: 74, width: 390, height: 310))
            ("UI Right Border 200%" as NSString).draw(at: CGPoint(x: 1530, y: 400), withAttributes: subAttrs)
            crop2x(synthCleaned, normRect: CGRect(x: 0.88, y: 0.15, width: 0.12, height: 0.70)).draw(in: CGRect(x: 1530, y: 424, width: 180, height: 326))
            ("UI Bottom-Right Corner 200%" as NSString).draw(at: CGPoint(x: 1730, y: 400), withAttributes: subAttrs)
            crop2x(synthCleaned, normRect: CGRect(x: 0.75, y: 0.85, width: 0.25, height: 0.15)).draw(in: CGRect(x: 1730, y: 424, width: 190, height: 150))

            // Bottom strip: Full bottom border of UI sample at 200%
            ("UI Full Bottom Edge 200% (Zero Wood Bleed / Zero Glow Rim)" as NSString).draw(at: CGPoint(x: 24, y: 785), withAttributes: titleAttrs)
            crop2x(synthCleaned, normRect: CGRect(x: 0.0, y: 0.90, width: 1.0, height: 0.10)).draw(in: CGRect(x: 24, y: 822, width: 1900, height: 220))
            ctx.stroke(CGRect(x: 24, y: 822, width: 1900, height: 220))

            ("Real Right Edge 200%" as NSString).draw(at: CGPoint(x: 24, y: 1074), withAttributes: subAttrs)
            crop2x(ours, normRect: CGRect(x: 0.88, y: 0.0, width: 0.12, height: 1.0)).draw(in: CGRect(x: 24, y: 1110, width: 220, height: 380))
            ("Real Contract Full Bottom Edge 200% (Left to Right)" as NSString).draw(at: CGPoint(x: 280, y: 1074), withAttributes: titleAttrs)
            crop2x(ours, normRect: CGRect(x: 0.0, y: 0.88, width: 1.0, height: 0.12)).draw(in: CGRect(x: 280, y: 1110, width: 1644, height: 240))
        }
        try? edgeSheet.pngData()?.write(to: dirURL.appendingPathComponent("ultrahd_v12_edge_closeup_proof.png"))
    }

    // MARK: - 13. True-Color 600-DPI Flatbed ID Card Photo Restoration (Zero Portrait Hollowing!)

    func testIDCardFlatbedColorRestorationPreservesPortraitAndEmblem() {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        // Synthetic ID card with warm skin-tone face, pitch-black hair, vivid crimson emblem & crisp digits on dark mat
        let cardW: CGFloat = 1200, cardH: CGFloat = 1600
        let shot = UIGraphicsImageRenderer(size: CGSize(width: cardW, height: cardH), format: fmt).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.18, green: 0.22, blue: 0.14, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: cardW, height: cardH))

            // Horizontal 85.6x54mm card centered on dark green desk
            let cardRect = CGRect(x: 110, y: 490, width: 980, height: 618)
            let path = UIBezierPath(roundedRect: cardRect, cornerRadius: 34)
            UIColor(red: 0.90, green: 0.91, blue: 0.93, alpha: 1.0).setFill()
            path.fill()

            // Pitch-black hair block + warm natural skin face oval (right third of card)
            let hairRect = CGRect(x: cardRect.minX + 660, y: cardRect.minY + 110, width: 220, height: 110)
            UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0).setFill()
            cg.fill(hairRect)

            let faceRect = CGRect(x: cardRect.minX + 680, y: cardRect.minY + 210, width: 180, height: 190)
            UIColor(red: 0.85, green: 0.64, blue: 0.54, alpha: 1.0).setFill()
            cg.fillEllipse(in: faceRect)

            // Vivid crimson emblem (left corner)
            let emblemRect = CGRect(x: cardRect.minX + 65, y: cardRect.minY + 65, width: 130, height: 130)
            UIColor(red: 0.86, green: 0.14, blue: 0.14, alpha: 1.0).setFill()
            cg.fillEllipse(in: emblemRect)

            ("123456199508130000" as NSString).draw(
                at: CGPoint(x: cardRect.minX + 180, y: cardRect.maxY - 95),
                withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 38, weight: .bold), .foregroundColor: UIColor.black]
            )
        }

        let restored = PDFExportEngine.shared.prepareIDCardImage(shot, autoDeskew: true, style: .hdColor)
        XCTAssertGreaterThan(restored.size.width, restored.size.height, "ID card must be auto-oriented landscape")

        let hairSample = averageRGB(in: restored, normalizedRect: CGRect(x: 0.72, y: 0.22, width: 0.12, height: 0.08))
        let faceSample = averageRGB(in: restored, normalizedRect: CGRect(x: 0.74, y: 0.44, width: 0.08, height: 0.12))
        let emblemSample = averageRGB(in: restored, normalizedRect: CGRect(x: 0.10, y: 0.16, width: 0.06, height: 0.08))
        let cardBg = averageRGB(in: restored, normalizedRect: CGRect(x: 0.35, y: 0.35, width: 0.15, height: 0.15))

        print(String(format: "[BENCH] ID Card Flatbed Color: HairLum=%.3f | FaceRGB=(%.2f,%.2f,%.2f) | EmblemR-G=%.2f | CardBg=%.3f",
                     hairSample.luminance, faceSample.r, faceSample.g, faceSample.b, emblemSample.r - emblemSample.g, cardBg.luminance))

        XCTAssertLessThan(hairSample.luminance, 0.30, "Human hair must stay rich dark, never hollowed out to white")
        XCTAssertGreaterThan(faceSample.r - faceSample.b, 0.12, "Human face skin tone must retain natural warm color")
        XCTAssertGreaterThan(emblemSample.r - emblemSample.g, 0.45, "National emblem must retain vivid crimson fidelity")
        XCTAssertGreaterThan(cardBg.luminance, 0.88, "ID card surface must be clean bright flatbed white")

        // Optional local-only verification on user-supplied ID photo paths (strictly via env, NEVER committed!)
        let env = ProcessInfo.processInfo.environment
        if let fPath = env["PURESCAN_LOCAL_ID_FRONT"], let bPath = env["PURESCAN_LOCAL_ID_BACK"], let outPath = env["PURESCAN_LOCAL_ID_OUT"],
           let fRaw = UIImage(contentsOfFile: fPath), let bRaw = UIImage(contentsOfFile: bPath) {
            let fClean = PDFExportEngine.shared.prepareIDCardImage(fRaw, autoDeskew: true, style: .hdColor)
            let bClean = PDFExportEngine.shared.prepareIDCardImage(bRaw, autoDeskew: true, style: .hdColor)
            let sheet = PDFExportEngine.shared.composeA4IDCardSheet(
                front: fClean,
                back: bClean,
                watermark: WatermarkConfig(isEnabled: true, text: "仅供办理本次业务使用，他用无效", opacity: 0.18),
                canvasWidth: 1654
            )
            try? sheet.jpegData(compressionQuality: 0.90)?.write(to: URL(fileURLWithPath: outPath))
        }
    }

    // MARK: - 14. Privacy Vault Batch Move-In, Direct-to-Vault Scan & Category Preservation

    @MainActor
    func testPrivacyVaultBatchMoveAndCategoryPreservation() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ApexScanVaultTest_\(UUID().uuidString)", isDirectory: true)
        let store = DocumentStore(rootDirectory: dir)
        let img = ScanImageEngine.shared.generateSampleIDCard(isFront: true)

        let idDoc = store.createDocument(from: [img], title: "My ID Card", category: .identity, autoDetectQuad: false, defaultFilter: .original, autoOCR: false)
        let directVaultDoc = store.createDocument(from: [img], title: "Secret NDA", category: .contract, isLocked: true, autoDetectQuad: false, defaultFilter: .original, autoOCR: false)

        XCTAssertEqual(store.count(for: .vault), 1)
        XCTAssertEqual(store.unlockedDocuments.count, 1)
        XCTAssertEqual(store.count(for: .identity), 1)

        // Move existing ID card into Privacy Vault
        store.setLocked(ids: [idDoc.id], locked: true)
        XCTAssertEqual(store.count(for: .vault), 2)
        XCTAssertEqual(store.count(for: .all), 0)
        XCTAssertEqual(store.count(for: .identity), 0)
        XCTAssertTrue(store.unlockedDocuments.isEmpty)

        // Move ID card back out -> restores semantic category .identity!
        store.setLocked(ids: [idDoc.id], locked: false)
        XCTAssertEqual(store.count(for: .vault), 1)
        XCTAssertEqual(store.count(for: .identity), 1)
        XCTAssertEqual(store.documents.first(where: { $0.id == idDoc.id })?.category, .identity)
        XCTAssertTrue(store.documents.first(where: { $0.id == directVaultDoc.id })?.isLocked == true)

        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: - 15. Native StoreKit Review Strategy (Milestones, Per-Version Guard & 60-Day Cooldown)

    @MainActor
    func testReviewPromptStrategyRespectsCooldownAndMilestones() {
        let suiteName = "ApexScanReviewTest_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let mgr = ReviewPromptManager(defaults: defaults)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        // 1st scan alone does NOT nag the user immediately
        _ = mgr.recordCompletedScan(now: t0, appVersion: "1.0.5")
        XCTAssertFalse(mgr.evaluateAndMarkIfEligible(now: t0, appVersion: "1.0.5", allowInUnitTests: true))

        // 2nd completed scan triggers once for v1.0.5
        _ = mgr.recordCompletedScan(now: t0, appVersion: "1.0.5")
        XCTAssertTrue(mgr.evaluateAndMarkIfEligible(now: t0, appVersion: "1.0.5", allowInUnitTests: true))

        // Same version must NOT re-prompt
        XCTAssertFalse(mgr.evaluateAndMarkIfEligible(now: t0.addingTimeInterval(100 * 86400), appVersion: "1.0.5", allowInUnitTests: true))

        // Newer version within 60-day cooldown must NOT re-prompt
        XCTAssertFalse(mgr.evaluateAndMarkIfEligible(now: t0.addingTimeInterval(30 * 86400), appVersion: "1.1.0", allowInUnitTests: true))

        // Newer version after 60-day cooldown is eligible once
        XCTAssertTrue(mgr.evaluateAndMarkIfEligible(now: t0.addingTimeInterval(65 * 86400), appVersion: "1.1.0", allowInUnitTests: true))

        defaults.removePersistentDomain(forName: suiteName)
    }
}
