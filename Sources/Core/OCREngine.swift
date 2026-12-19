import UIKit
import Vision

/// Fast Apple Vision OCR engine with structured line coordinates and searchable PDF alignment.
/// Supports Simplified/Traditional Chinese, English, Japanese automatically.
public actor OCREngine {
    public static let shared = OCREngine()

    public struct OCRResult: Sendable {
        public let fullText: String
        public let blocks: [OCRTextBlock]
        public let durationMs: Double
    }

    public func recognizeText(in image: UIImage) async -> OCRResult {
        let start = CFAbsoluteTimeGetCurrent()
        let up = ScanImageEngine.shared.normalizedUp(image)
        guard let cgImage = up.cgImage else {
            return OCRResult(fullText: "", blocks: [], durationMs: 0)
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true
                request.recognitionLanguages = ["zh-Hans", "en-US", "zh-Hant", "ja-JP"]

                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
                var blocks: [OCRTextBlock] = []
                do {
                    try handler.perform([request])
                    let observations = request.results ?? []
                    for obs in observations {
                        guard let top = obs.topCandidates(1).first else { continue }
                        let box = obs.boundingBox
                        // Vision bottom-left -> top-left normalized box.
                        let block = OCRTextBlock(
                            text: top.string,
                            x: Double(box.origin.x),
                            y: Double(1.0 - box.origin.y - box.size.height),
                            width: Double(box.size.width),
                            height: Double(box.size.height),
                            confidence: top.confidence
                        )
                        blocks.append(block)
                    }
                } catch {
                    blocks = []
                }

                // Sort top-to-bottom, then left-to-right for natural reading order.
                blocks.sort { lhs, rhs in
                    if abs(lhs.y - rhs.y) < 0.015 {
                        return lhs.x < rhs.x
                    }
                    return lhs.y < rhs.y
                }

                let fullText = blocks.map(\.text).joined(separator: "\n")
                let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                continuation.resume(returning: OCRResult(fullText: fullText, blocks: blocks, durationMs: ms))
            }
        }
    }

    /// Parallel multi-page OCR using Swift Structured Concurrency (`TaskGroup`).
    public func recognizeBatch(_ images: [UIImage]) async -> [OCRResult] {
        guard !images.isEmpty else { return [] }
        return await withTaskGroup(of: (Int, OCRResult).self) { group in
            for (index, img) in images.enumerated() {
                group.addTask {
                    let result = await self.recognizeText(in: img)
                    return (index, result)
                }
            }
            var ordered = Array<OCRResult?>(repeating: nil, count: images.count)
            for await (idx, res) in group {
                ordered[idx] = res
            }
            return ordered.compactMap { $0 }
        }
    }
}
