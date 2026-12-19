import XCTest
import UIKit
import PDFKit
@testable import PureScan

final class PureScanTests: XCTestCase {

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
        let sealRedness = maxRedness(in: cleaned, normalizedRect: CGRect(x: 0.66, y: 0.72, width: 0.24, height: 0.18))
        let qrCoreLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.125, y: 0.805, width: 0.07, height: 0.045)).luminance

        print(String(format: "[BENCH] UltraHD v5 (1120x1560): %.2f ms | ShadowPaper: %.3f->%.3f | LitPaper: %.3f->%.3f | RedSeal: %.3f | QRCore: %.3f",
                     ultraMs, beforeShadowPaper, afterShadowPaper, beforeLitPaper, afterLitPaper, sealRedness, qrCoreLum))

        XCTAssertLessThan(beforeShadowPaper, 0.58, "Input must contain heavy hard shadow")
        XCTAssertGreaterThan(afterShadowPaper, 0.96, "Hard-shadowed paper must reach crisp archival white (>= 0.96)")
        XCTAssertGreaterThan(afterLitPaper, 0.97, "Lit paper must reach pure archival white")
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
        print(String(format: "[BENCH] 12MP (3024x4032) Full-Res UltraHD v5: %.2f ms | out=%.0fx%.0f", ms, cleaned.size.width, cleaned.size.height))

        XCTAssertEqual(cleaned.size.width, 3024, accuracy: 1)
        XCTAssertEqual(cleaned.size.height, 4032, accuracy: 1)
        let shadowLum = averageRGB(in: cleaned, normalizedRect: CGRect(x: 0.78, y: 0.90, width: 0.14, height: 0.05)).luminance
        XCTAssertGreaterThan(shadowLum, 0.96, "12MP hard shadow must still clean to pure white")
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
        XCTAssertTrue(result.fullText.contains("ZERO-ADS-100X-LOCAL") || result.fullText.contains("PureScan"))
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
        XCTAssertTrue(page1Text.contains("2026") || page1Text.contains("PureScan"), "Page 1 must be searchable: \(page1Text)")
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
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("PureScanTestVault_\(UUID().uuidString)")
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
                // Sample pure blank paper right inside the bottom hard finger shadow zone
                // (blank area below line 7 & above "第 3 页 / 共 15 页": x=0.58..0.74, y=0.89..0.93)
                let botPaper = averageRGB(in: out, normalizedRect: CGRect(x: 0.58, y: 0.89, width: 0.16, height: 0.04))
                let botRB = abs(botPaper.r - botPaper.b)
                print(String(format: "[BENCH] Real User Contract Photo UltraHD v9: %.2f ms | BotFingerPaper=%.4f | |R-B|=%.4f",
                             ms, botPaper.luminance, botRB))
                XCTAssertGreaterThan(botPaper.luminance, 0.985, "Real photo bottom finger shadow must be spotless white >=0.985")
                XCTAssertLessThan(botRB, 0.015, "Real photo bottom finger shadow must have zero orange/pink residue")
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
}
