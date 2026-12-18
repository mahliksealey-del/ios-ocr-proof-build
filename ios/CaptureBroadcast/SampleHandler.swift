import Foundation
import ReplayKit
import Vision
import CoreMedia
import ImageIO

// An explicit, time-limited cross-app marker experiment. No screen frames, audio,
// OCR strings or other content are saved or transmitted.
final class SampleHandler: RPBroadcastSampleHandler {
    private var began: TimeInterval = 0
    private var lastScan: TimeInterval = 0
    private var finished = false
    override func broadcastStarted(withSetupInfo setupInfo: [String : NSObject]?) {
        began = ProcessInfo.processInfo.systemUptime
        lastScan = 0
        finished = false
    }
    override func processSampleBuffer(_ buffer: CMSampleBuffer, with type: RPSampleBufferType) {
        guard !finished, type == .video else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if began == 0 { began = now }
        if now - began > 30 {
            stop("CAPTURE TEST ENDED: no marker detected in 30 seconds.")
            return
        }
        guard now - lastScan >= 0.5, let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastScan = now
        autoreleasepool {
            let orientationValue = (CMGetAttachment(buffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber)?.uint32Value ?? 1
            let orientation = CGImagePropertyOrientation(rawValue: orientationValue) ?? .up
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            do {
                try VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation, options: [:]).perform([request])
                let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
                let normalized = text.uppercased().filter { !$0.isWhitespace }
                if normalized.contains("QUARTZSCREENPROOF8246") {
                    let ms = Int((ProcessInfo.processInfo.systemUptime - now) * 1000)
                    stop("CAPTURE TEST PASS: external marker recognized in \(ms) ms. Broadcast ended automatically.")
                }
            } catch {
                // An individual transient frame error is not proof of capture failure.
            }
        }
    }
    private func stop(_ message: String) {
        guard !finished else { return }
        finished = true
        // Diagnostic-only: the system broadcast-error message is the visible
        // acknowledgement; this is not used as a production result channel.
        finishBroadcastWithError(NSError(domain: "CaptureLab.Diagnostic", code: 1, userInfo: [NSLocalizedDescriptionKey: message]))
    }
}
