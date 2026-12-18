import SwiftUI
import UIKit
import PhotosUI
import ImageIO
import ReplayKit

@main
struct OCRProofApp: App {
    var body: some Scene { WindowGroup { ProofView() } }
}
struct ProofView: View {
    @State private var image: UIImage?
    @State private var result: ProofResult?
    @State private var working = false
    @State private var imported = false
    @State private var token = UUID()
    @State private var photo: PhotosPickerItem?
    @State private var runs = 0
    @State private var passed = 0
    @State private var batchRemaining = 0
    @State private var timings: [Double] = []
    private let samples = [
        ["SYNTHETIC SAMPLE", "Amount: 12.50", "Distance: 3.2", "Duration: 16", "Label: BLUE"],
        ["SYNTHETIC SAMPLE", "Amount: 7.25", "Distance: 1.1", "Duration: 9", "Label: GREEN"],
        ["SYNTHETIC SAMPLE", "Amount: 15.00", "Distance: 8.4", "Duration: 31", "Label: ORANGE"]
    ]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("OCR Proof").font(.largeTitle.bold())
                    Text("On-device recognition and timing").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Cross-app capture experiment").font(.headline)
                        Text("Start the system broadcast, then switch to the separate test note. No recording saved or transmitted.").font(.caption)
                        CapturePicker().frame(width: 64, height: 56)
                    }.padding().frame(maxWidth: .infinity, alignment: .leading)
                     .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    HStack {
                        Button("Run test") { runSample() }.buttonStyle(.borderedProminent)
                        Button("Run 12") {
                            runs = 0
                            passed = 0
                            timings = []
                            batchRemaining = 12
                            runSample()
                        }.buttonStyle(.bordered)
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Import", systemImage: "photo")
                        }.buttonStyle(.bordered)
                    }.disabled(working || batchRemaining > 0)
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 300).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        if working { ProgressView("Recognizing…") }
                        else if let result {
                            Text(imported ? "Recognition result" : result.matched ? "PASS" : result.elapsedMs >= 2000 ? "TIMEOUT" : "TEXT MISMATCH")
                                .font(.title2.bold()).foregroundStyle(imported ? Color.primary : result.matched ? .green : .orange)
                            Text(String(format: "%.0f ms", result.elapsedMs)).font(.title.monospacedDigit())
                            Text(result.recognized).font(.body.monospaced()).textSelection(.enabled)
                        } else { Text("Start with a synthetic sample.").foregroundStyle(.secondary) }
                    }.padding().frame(maxWidth: .infinity, alignment: .leading)
                     .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    Text("\(passed)/\(runs) synthetic tests passed").font(.headline.monospacedDigit())
                    if !timings.isEmpty {
                        Text(String(format: "Mean %.0f ms · Worst %.0f ms", timings.reduce(0,+)/Double(timings.count), timings.max() ?? 0)).font(.caption.monospacedDigit())
                    }
                    Text("Local test only. No cross-app capture or recommendations. Imported images stay in memory.").font(.caption).foregroundStyle(.secondary)
                }.padding()
            }.navigationTitle("Recognition lab").navigationBarTitleDisplayMode(.inline)
        }.onChange(of: photo) { value in
            guard let value else { return }
            Task {
                if let data = try? await value.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    analyze(image, expected: [], started: ProcessInfo.processInfo.systemUptime)
                }
            }
        }
    }
    @MainActor private func runSample() {
        let expected = samples[runs % samples.count]
        let started = ProcessInfo.processInfo.systemUptime
        analyze(OCRProof.image(expected), expected: expected, started: started)
    }
    @MainActor private func analyze(_ source: UIImage, expected: [String], started: TimeInterval) {
        guard let cg = source.cgImage else { return }
        let id = UUID()
        token = id
        image = source
        result = nil
        working = true
        imported = expected.isEmpty
        let orientation: CGImagePropertyOrientation
        switch source.imageOrientation {
        case .up: orientation = .up
        case .down: orientation = .down
        case .left: orientation = .left
        case .right: orientation = .right
        case .upMirrored: orientation = .upMirrored
        case .downMirrored: orientation = .downMirrored
        case .leftMirrored: orientation = .leftMirrored
        case .rightMirrored: orientation = .rightMirrored
        @unknown default: orientation = .up
        }
        Task { @MainActor in
            let remaining = max(0, 2 - (ProcessInfo.processInfo.systemUptime-started))
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            guard token == id, working else { return }
            finish(ProofResult(recognized: "Deadline exceeded", elapsedMs: (ProcessInfo.processInfo.systemUptime-started)*1000, matched: false), expected: expected)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let output = OCRProof.read(cg, orientation: orientation, expected: expected, started: started)
            DispatchQueue.main.async {
                guard token == id, working else { return }
                finish(output, expected: expected)
            }
        }
    }
    @MainActor private func finish(_ output: ProofResult, expected: [String]) {
        result = output
        working = false
        if !expected.isEmpty {
            runs += 1
            timings.append(output.elapsedMs)
            if output.matched { passed += 1 }
            if batchRemaining > 0 {
                batchRemaining -= 1
                if batchRemaining > 0 {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 120_000_000)
                        if batchRemaining > 0 && !working { runSample() }
                    }
                }
            }
        }
    }
}

struct CapturePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: .zero)
        picker.preferredExtension = "com.ocrproof.capturelab.broadcast"
        picker.showsMicrophoneButton = false
        return picker
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
