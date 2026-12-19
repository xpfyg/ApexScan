import Foundation
import UIKit
import Observation

/// High-availability, zero-cloud, hardware-encrypted (`completeUntilFirstUserAuthentication`) local repository.
@Observable
@MainActor
public final class DocumentStore {
    public private(set) var documents: [ScanDocument] = []
    public private(set) var savedSignatures: [String] = []
    public var searchQuery: String = ""
    public var selectedCategory: DocumentCategory = .all
    public var isVaultUnlocked: Bool = false
    public var recentlyAddedDocumentID: UUID?

    public let rootDirectory: URL
    private let imagesDirectory: URL
    private let signaturesDirectory: URL
    private let indexURL: URL
    private let imageCache = NSCache<NSString, UIImage>()

    public init(rootDirectory: URL? = nil) {
        let base = rootDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ApexScanVault", isDirectory: true)
        self.rootDirectory = base
        self.imagesDirectory = base.appendingPathComponent("Pages", isDirectory: true)
        self.signaturesDirectory = base.appendingPathComponent("Signatures", isDirectory: true)
        self.indexURL = base.appendingPathComponent("index.json")

        imageCache.countLimit = 90
        imageCache.totalCostLimit = 128 * 1024 * 1024

        ensureDirectories()
        loadIndex()
        loadSignatures()
    }

    private func ensureDirectories() {
        let fm = FileManager.default
        let attrs: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        try? fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true, attributes: attrs)
        try? fm.createDirectory(at: imagesDirectory, withIntermediateDirectories: true, attributes: attrs)
        try? fm.createDirectory(at: signaturesDirectory, withIntermediateDirectories: true, attributes: attrs)
    }

    public func lockVaultImmediately() {
        isVaultUnlocked = false
    }

    // MARK: - Persistence (Atomic Hardware-Protected Write)

    public func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL) else {
            documents = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([ScanDocument].self, from: data) {
            documents = sortDocuments(decoded)
        }
    }

    public func saveIndex() {
        documents = sortDocuments(documents)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(documents) {
            try? data.write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    private func sortDocuments(_ docs: [ScanDocument]) -> [ScanDocument] {
        docs.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    // MARK: - Counts & Full-Text OCR Search

    public func count(for category: DocumentCategory) -> Int {
        switch category {
        case .all:
            return documents.filter { !$0.isLocked }.count
        case .vault:
            return documents.filter { $0.isLocked }.count
        default:
            return documents.filter { $0.category == category && !$0.isLocked }.count
        }
    }

    public var filteredDocuments: [ScanDocument] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return documents.filter { doc in
            let matchesCategory: Bool
            switch selectedCategory {
            case .all:
                matchesCategory = !doc.isLocked
            case .vault:
                matchesCategory = doc.isLocked
            default:
                matchesCategory = doc.category == selectedCategory && !doc.isLocked
            }
            guard matchesCategory else { return false }
            guard !query.isEmpty else { return true }
            return doc.title.lowercased().contains(query) ||
                doc.fullOCRText.lowercased().contains(query)
        }
    }

    public var unlockedDocuments: [ScanDocument] {
        documents.filter { !$0.isLocked }
    }

    public var totalPagesCount: Int {
        documents.reduce(0) { $0 + $1.pages.count }
    }

    // MARK: - Asset Storage & Caching

    public func saveImage(_ image: UIImage, filename: String, quality: CGFloat = 0.90) {
        let url = imagesDirectory.appendingPathComponent(filename)
        if let data = image.jpegData(compressionQuality: quality) {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            imageCache.setObject(image, forKey: filename as NSString)
        }
    }

    public func loadImage(filename: String) -> UIImage? {
        if let cached = imageCache.object(forKey: filename as NSString) {
            return cached
        }
        let url = imagesDirectory.appendingPathComponent(filename)
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        imageCache.setObject(img, forKey: filename as NSString)
        return img
    }

    public func saveSignatureImage(_ image: UIImage) -> String? {
        let filename = "sig_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(4)).png"
        let url = signaturesDirectory.appendingPathComponent(filename)
        guard let data = image.pngData() else { return nil }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            imageCache.setObject(image, forKey: filename as NSString)
            loadSignatures()
            return filename
        } catch {
            return nil
        }
    }

    public func deleteSavedSignature(filename: String) {
        let url = signaturesDirectory.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
        imageCache.removeObject(forKey: filename as NSString)
        loadSignatures()
    }

    public func loadSignatureImage(filename: String) -> UIImage? {
        if let cached = imageCache.object(forKey: filename as NSString) {
            return cached
        }
        let url = signaturesDirectory.appendingPathComponent(filename)
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        imageCache.setObject(img, forKey: filename as NSString)
        return img
    }

    private func loadSignatures() {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: signaturesDirectory.path)) ?? []
        savedSignatures = files.filter { $0.hasSuffix(".png") }.sorted(by: >)
    }

    // MARK: - Document Creation & Scanning Ingestion

    @discardableResult
    public func createDocument(
        from rawImages: [UIImage],
        title: String? = nil,
        category: DocumentCategory = .contract,
        isLocked: Bool? = nil,
        autoDetectQuad: Bool = true,
        defaultFilter: ScanFilterMode = .ultraHD,
        autoOCR: Bool = true
    ) -> ScanDocument {
        let docID = UUID()
        var pages: [ScanPage] = []

        for raw in rawImages {
            let pageID = UUID()
            let rawName = "\(pageID.uuidString)_raw.jpg"
            let procName = "\(pageID.uuidString)_proc.jpg"
            let normalized = ScanImageEngine.shared.normalizedUp(raw)
            saveImage(normalized, filename: rawName, quality: 0.92)

            let quad = autoDetectQuad ? ScanImageEngine.shared.detectDocumentQuad(in: normalized) : .fullFrame
            let processed = ScanImageEngine.shared.processPage(
                rawImage: normalized,
                quad: quad,
                filterMode: defaultFilter,
                filterIntensity: 0.70
            )
            saveImage(processed, filename: procName, quality: 0.90)

            pages.append(ScanPage(
                id: pageID,
                rawImageFilename: rawName,
                processedImageFilename: procName,
                quad: quad,
                filterMode: defaultFilter,
                filterIntensity: 0.70
            ))
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let prefix = category == .identity
            ? L10n.tr("default_doc_prefix_id")
            : (category == .study ? L10n.tr("default_doc_prefix_note") : L10n.tr("default_doc_prefix_scan"))
        let docTitle = title ?? "\(prefix) \(formatter.string(from: Date()))"

        let lockedFlag = isLocked ?? (category == .vault)
        let semanticCategory: DocumentCategory = category == .vault ? .contract : category
        let doc = ScanDocument(
            id: docID,
            title: docTitle,
            category: semanticCategory,
            pages: pages,
            isLocked: lockedFlag
        )
        documents.insert(doc, at: 0)
        recentlyAddedDocumentID = docID
        saveIndex()

        if autoOCR {
            Task {
                await runOCR(forDocumentID: docID)
            }
        }
        return doc
    }

    public func appendPages(to documentID: UUID, rawImages: [UIImage], autoDetectQuad: Bool = true) {
        guard let idx = documents.firstIndex(where: { $0.id == documentID }) else { return }
        for raw in rawImages {
            let pageID = UUID()
            let rawName = "\(pageID.uuidString)_raw.jpg"
            let procName = "\(pageID.uuidString)_proc.jpg"
            let normalized = ScanImageEngine.shared.normalizedUp(raw)
            saveImage(normalized, filename: rawName, quality: 0.92)

            let quad = autoDetectQuad ? ScanImageEngine.shared.detectDocumentQuad(in: normalized) : .fullFrame
            let processed = ScanImageEngine.shared.processPage(
                rawImage: normalized,
                quad: quad,
                filterMode: .ultraHD,
                filterIntensity: 0.70
            )
            saveImage(processed, filename: procName, quality: 0.90)

            documents[idx].pages.append(ScanPage(
                id: pageID,
                rawImageFilename: rawName,
                processedImageFilename: procName,
                quad: quad,
                filterMode: .ultraHD,
                filterIntensity: 0.70
            ))
        }
        documents[idx].updatedAt = Date()
        saveIndex()
        Task { await runOCR(forDocumentID: documentID) }
    }

    /// Replaces an existing page's raw image ("重拍这张"), preserving page order and filter preferences.
    @discardableResult
    public func retakePage(documentID: UUID, pageID: UUID, newRawImage: UIImage, autoDetectQuad: Bool = true) -> ScanPage? {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentID }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageID }) else { return nil }
        var page = documents[dIdx].pages[pIdx]
        let normalized = ScanImageEngine.shared.normalizedUp(newRawImage)
        saveImage(normalized, filename: page.rawImageFilename, quality: 0.92)
        let quad = autoDetectQuad ? ScanImageEngine.shared.detectDocumentQuad(in: normalized) : .fullFrame
        page.quad = quad
        page.rotationSteps = 0
        let processed = ScanImageEngine.shared.processPage(
            rawImage: normalized,
            quad: quad,
            filterMode: page.filterMode,
            filterIntensity: page.filterIntensity,
            brightness: page.brightness,
            contrast: page.contrast,
            watermark: page.watermark,
            signatures: page.signatures,
            signatureLoader: { [weak self] name in self?.loadSignatureImage(filename: name) }
        )
        saveImage(processed, filename: page.processedImageFilename, quality: 0.90)
        documents[dIdx].pages[pIdx] = page
        documents[dIdx].updatedAt = Date()
        saveIndex()
        Task { await runOCR(forDocumentID: documentID) }
        return page
    }

    public func updatePage(documentID: UUID, page: ScanPage, reprocessImage: Bool = true) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentID }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == page.id }) else { return }

        let updated = page
        if reprocessImage, let raw = loadImage(filename: page.rawImageFilename) {
            let processed = ScanImageEngine.shared.processPage(
                rawImage: raw,
                quad: updated.quad,
                filterMode: updated.filterMode,
                filterIntensity: updated.filterIntensity,
                rotationSteps: updated.rotationSteps,
                brightness: updated.brightness,
                contrast: updated.contrast,
                watermark: updated.watermark,
                signatures: updated.signatures,
                signatureLoader: { [weak self] name in self?.loadSignatureImage(filename: name) }
            )
            saveImage(processed, filename: updated.processedImageFilename, quality: 0.90)
        }

        documents[dIdx].pages[pIdx] = updated
        documents[dIdx].updatedAt = Date()
        saveIndex()
    }

    public func updatePageOCRText(documentID: UUID, pageID: UUID, newText: String) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentID }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageID }) else { return }
        documents[dIdx].pages[pIdx].ocrText = newText
        documents[dIdx].updatedAt = Date()
        saveIndex()
    }

    public func runOCR(forDocumentID documentID: UUID) async {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentID }) else { return }
        let pagesSnapshot = documents[dIdx].pages
        let images: [(UUID, UIImage)] = pagesSnapshot.compactMap { page in
            guard let img = loadImage(filename: page.processedImageFilename) else { return nil }
            return (page.id, img)
        }
        guard !images.isEmpty else { return }

        let results = await OCREngine.shared.recognizeBatch(images.map(\.1))
        guard let freshIdx = documents.firstIndex(where: { $0.id == documentID }) else { return }

        for (offset, (pageID, _)) in images.enumerated() where offset < results.count {
            if let pIdx = documents[freshIdx].pages.firstIndex(where: { $0.id == pageID }) {
                documents[freshIdx].pages[pIdx].ocrText = results[offset].fullText
                documents[freshIdx].pages[pIdx].ocrBlocks = results[offset].blocks
            }
        }
        documents[freshIdx].updatedAt = Date()
        saveIndex()
    }

    // MARK: - Document Organization

    public func renameDocument(id: UUID, newTitle: String) {
        let trimmed = String(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !trimmed.isEmpty, let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].title = trimmed
        documents[idx].updatedAt = Date()
        saveIndex()
    }

    public func updateCategory(id: UUID, category: DocumentCategory) {
        guard category != .all, let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].category = category
        documents[idx].isLocked = (category == .vault)
        documents[idx].updatedAt = Date()
        saveIndex()
    }

    public func togglePin(id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].isPinned.toggle()
        saveIndex()
    }

    public func toggleLock(id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        documents[idx].isLocked.toggle()
        if !documents[idx].isLocked && documents[idx].category == .vault {
            documents[idx].category = .contract
        }
        documents[idx].updatedAt = Date()
        saveIndex()
    }

    public func setLocked(ids: [UUID], locked: Bool) {
        let idSet = Set(ids)
        var changed = false
        for i in documents.indices where idSet.contains(documents[i].id) {
            if documents[i].isLocked != locked {
                documents[i].isLocked = locked
                if !locked && documents[i].category == .vault {
                    documents[i].category = .contract
                }
                documents[i].updatedAt = Date()
                changed = true
            }
        }
        if changed { saveIndex() }
    }

    public func movePages(in documentID: UUID, from source: IndexSet, to destination: Int) {
        guard let idx = documents.firstIndex(where: { $0.id == documentID }) else { return }
        documents[idx].pages.move(fromOffsets: source, toOffset: destination)
        documents[idx].updatedAt = Date()
        saveIndex()
    }

    public func deletePage(in documentID: UUID, pageID: UUID) {
        guard let dIdx = documents.firstIndex(where: { $0.id == documentID }),
              let pIdx = documents[dIdx].pages.firstIndex(where: { $0.id == pageID }) else { return }
        let removed = documents[dIdx].pages.remove(at: pIdx)
        cleanupPageFiles(removed)
        if documents[dIdx].pages.isEmpty {
            documents.remove(at: dIdx)
        } else {
            documents[dIdx].updatedAt = Date()
        }
        saveIndex()
    }

    @discardableResult
    public func mergeDocuments(ids: [UUID], mergedTitle: String? = nil) -> ScanDocument? {
        let targets = ids.compactMap { id in documents.first(where: { $0.id == id }) }
        guard targets.count >= 2 else { return nil }

        let combinedPages = targets.flatMap(\.pages)
        let title: String
        if let custom = mergedTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            title = String(custom.prefix(40))
        } else {
            title = L10n.fmt("default_merged_fmt", targets[0].title, targets.count)
        }
        let merged = ScanDocument(
            title: title,
            category: targets[0].category,
            pages: combinedPages,
            isLocked: targets.contains(where: \.isLocked)
        )
        documents.removeAll { ids.contains($0.id) }
        documents.insert(merged, at: 0)
        recentlyAddedDocumentID = merged.id
        saveIndex()
        return merged
    }

    public func deleteDocument(id: UUID) {
        guard let idx = documents.firstIndex(where: { $0.id == id }) else { return }
        let doc = documents.remove(at: idx)
        for page in doc.pages {
            cleanupPageFiles(page)
        }
        saveIndex()
    }

    private func cleanupPageFiles(_ page: ScanPage) {
        let fm = FileManager.default
        try? fm.removeItem(at: imagesDirectory.appendingPathComponent(page.rawImageFilename))
        try? fm.removeItem(at: imagesDirectory.appendingPathComponent(page.processedImageFilename))
        imageCache.removeObject(forKey: page.rawImageFilename as NSString)
        imageCache.removeObject(forKey: page.processedImageFilename as NSString)
    }

    /// Optional sample seeding (ONLY invoked explicitly by user tap or `--seed-demo` QA flag — never pollutes cold launch).
    public func seedRealisticDemoIfEmpty() {
        guard documents.isEmpty else { return }
        let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") == true
        let demoTitle = L10n.tr("demo_doc_title")
        let contractRaw = ScanImageEngine.shared.generateRealisticSampleScan(
            includePerspectiveDesk: true,
            includeHardHandShadow: true,
            includeBleedThrough: true,
            title: isChinese ? "静安工作室租赁与保密协议" : "ApexScan Studio Lease & NDA",
            bodyLines: isChinese ? nil : [
                "Agreement No.: AS-2026-08819",
                "Lessor: ClearInk Architecture Studio",
                "Lessee: Alex Chen",
                "",
                "Article 1. Definitions & Scope",
                "1.1 Deliverable: Custom native Metal GPU document restoration engine.",
                "1.2 Spec Sheet: Full offline UltraHD v10 shadow removal with razor-sharp ink.",
                "",
                "Article 2. Privacy & Zero-Cloud Guarantee",
                "Monthly Retainer: USD 2,800 — zero hidden fees or recurring bloat.",
                "All scanned archives stay 100% encrypted on-device with zero cloud uploads.",
                "",
                "ApexScan Verification Reference: ZERO-ADS-100X-LOCAL",
                "Date Signed: December 19, 2026"
            ]
        )
        let receiptRaw = ScanImageEngine.shared.generateRealisticSampleScan(
            includePerspectiveDesk: true,
            includeHardHandShadow: true,
            includeBleedThrough: false,
            title: isChinese ? "2026 年度研发设备报销清单" : "2026 Hardware Expense Summary",
            bodyLines: isChinese ? [
                "报销单号：EXP-2026-1219",
                "提交人：林清墨",
                "项目：ApexScan Metal 扫描引擎",
                "",
                "1. Mac Studio M4 Max 测试主机        ¥ 18,999.00",
                "2. iPhone 16 真机光学测试机          ¥  6,999.00",
                "3. 专业校色色卡与摄影柔光灯组        ¥  1,280.00",
                "",
                "合计金额：人民币 27,278.00 元整",
                "审批状态：财务已复核 · 本地零云端留存"
            ] : [
                "Voucher ID: EXP-2026-1219",
                "Submitted By: Alex Chen",
                "Project: ApexScan Metal GPU Engine",
                "",
                "1. Mac Studio M4 Max Dev Station       $ 2,699.00",
                "2. iPhone 16 Optical Benchmark Unit    $   899.00",
                "3. Color Calibration Chart & Softbox   $   189.00",
                "",
                "Total Approved: USD 3,787.00",
                "Status: Verified · 100% Local Archive"
            ]
        )
        createDocument(from: [contractRaw, receiptRaw], title: demoTitle, category: .contract, autoDetectQuad: true)

        let idFront = ScanImageEngine.shared.generateSampleIDCard(isFront: true)
        let idBack = ScanImageEngine.shared.generateSampleIDCard(isFront: false)
        let wm = WatermarkConfig(isEnabled: true, text: L10n.tr("wm_preset_broadband"), opacity: 0.22)
        let a4ID = PDFExportEngine.shared.composeA4IDCardSheet(front: idFront, back: idBack, watermark: wm)
        createDocument(from: [a4ID], title: L10n.tr("demo_id_title"), category: .identity, autoDetectQuad: false, defaultFilter: .original)
    }
}
