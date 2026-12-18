import Foundation
import UIKit
import Vision
import ImageIO

struct ProofResult {
    let recognized: String
    let elapsedMs: Double
    let matched: Bool
}

enum OCRProof {
    @MainActor static func image(_ lines: [String]) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 720, height: 560), format: format).image { context in
            UIColor(red: 0.08, green: 0.13, blue: 0.2, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 720, height: 560))
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: 38, weight: .medium), .foregroundColor: UIColor.white]
            for (i, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 42, y: 40 + i*80), withAttributes: style)
            }
        }
    }

    static func read(_ image: CGImage, orientation: CGImagePropertyOrientation = .up, expected: [String], started: TimeInterval) -> ProofResult {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        do {
            try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
            let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            let ms = (ProcessInfo.processInfo.systemUptime - started)*1000
            let normalize: (String) -> String = { $0.lowercased().filter { !$0.isWhitespace } }
            let actualLines = Set(text.components(separatedBy: .newlines).map(normalize))
            let matched = !expected.isEmpty && Set(expected.map(normalize)) == actualLines
            return ProofResult(recognized: text, elapsedMs: ms, matched: matched && ms < 2000)
        } catch {
            return ProofResult(recognized: "Recognition failed", elapsedMs: (ProcessInfo.processInfo.systemUptime-started)*1000, matched: false)
        }
    }
}
