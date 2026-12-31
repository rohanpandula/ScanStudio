import Foundation
import Testing
@testable import ScanStudioKit

@Suite("Retained output rules")
struct OutputRetentionTests {
    @Test("Job validation, presets and preflight agree with the engine on every combination")
    func retentionMatrix() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let status = ControlStatusResult(
            device: DeviceInfo(
                deviceId: "sim-ls5000-0", model: "LS-5000", kind: "simulated",
                firmware: "test", connection: "simulator", supported: true
            ),
            scanner: ScannerStatus(
                connected: true, adapter: "sim", mediaLoaded: true, carrier: "mounted",
                frameCount: 1, lamp: "ready", transport: "idle", activeJobId: nil,
                filmPresent: nil, motionArmed: true
            ),
            projectDirectory: root.path,
            previewComplete: true,
            refeedRequired: false,
            hardwareMotionReadiness: "notApplicable",
            motionAllowed: true,
            selectedFrames: [1],
            scanReadiness: "ready"
        )
        let capture = CaptureRecipe(
            resolutionDpi: 4000, bitDepth: 16, multisamplePasses: 1, channels: "rgbi"
        )
        let processing = ProcessingRecipe(
            filmProcess: .positive, autofocusEachFrame: true,
            autoExposureEachFrame: true, digitalIceEnabled: false, digitalIceMode: .legacy
        )
        let store = ScanRecipePresetStore(directory: root.appendingPathComponent("presets"))
        for mask in 0..<32 {
            let archive = mask & 1 != 0
            let full = mask & 16 != 0
            let accepted = (mask & 15 != 0) && (!full || archive)
            let output = OutputRecipe(
                archive: ArchiveRecipe(enabled: archive, filenameTemplate: "M#", destination: root.path, fullCapturePackage: full),
                rawExport: RawExportRecipe(enabled: mask & 2 != 0, fileFormat: .linearTiff, tiffInfrared: .sidecar, filenameTemplate: "R#", destination: root.path),
                positive: PositiveRecipe(enabled: mask & 4 != 0, fileFormat: .tiff, colorProfile: .adobeRgb1998, filenameTemplate: "P#", destination: root.path),
                preview: PreviewRecipe(enabled: mask & 8 != 0, fileFormat: .jpeg, maxLongEdgePx: 1024, filenameTemplate: "J#", destination: root.path)
            )
            let job = ScanJobDocument(
                schemaVersion: 1, deviceId: "sim-ls5000-0",
                roll: .init(name: "New roll", carrier: .strip6, frameCount: 1, filmProcess: .positive),
                frames: [1], capture: capture, processing: processing, outputs: output,
                confirmations: .init(filmLoaded: true, motion: true), autoApprove: false, wait: false
            )
            let data = try job.normalizedJSON()
            let preset = ScanRecipePresetDocument(name: "case-\(mask)", capture: capture, processing: processing, output: output)
            let report = ScanPreflightReport.evaluate(
                status: status, frames: [1], readiness: .ready, capture: capture, outputs: output
            )
            #expect(report.ready == accepted, "preflight mask \(mask)")
            let ready = ScanReadinessPolicy.evaluate(.init(
                isConnected: true, hasPreviewedMedia: true, hasOpenProject: true,
                hasValidTarget: true, hasTargetPreviews: true, transportIsIdle: true,
                isAcquiringPreviews: false, hasActiveJob: false
            ), outputs: output)
            #expect(ready.isReady == accepted, "scan control mask \(mask)")
            #expect(ready == (accepted ? .ready : mask & 15 == 0 ? .outputRequired : .masterRequired))
            #expect(report.checks.contains { $0.code == "OUTPUT_RETENTION" && $0.passed == accepted })
            if accepted {
                #expect(try ScanJobDocument.decode(data) == job)
                try store.save(preset)
                #expect(try store.load(named: preset.name) == preset)
            } else {
                #expect(throws: ScanRecipePresetStoreError.self) { try ScanJobDocument.decode(data) }
                #expect(throws: ScanRecipePresetStoreError.self) { try store.save(preset) }
                #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("presets/\(preset.name).json").path))
            }
        }
    }
}
