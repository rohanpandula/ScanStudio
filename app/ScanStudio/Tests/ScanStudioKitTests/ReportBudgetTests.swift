import CryptoKit
import Foundation
import Testing

@testable import ScanStudioKit

@Suite("Report-wide preview budget", .serialized)
struct ReportBudgetTests {
    // Three separately encoded previews. Padding must be charged per receipt.
    private func fixture(_ directory: URL, lastBytes: Int) throws -> ScanProject {
        var frames: [ProjectFrame] = []
        var receipts: [ScanReceipt] = []
        for (i, count) in [8_388_608, 8_388_608, lastBytes].enumerated() {
            let file = "slide-\(i).jpg"
            let preview = Data(repeating: UInt8(i + 1), count: count)
            try preview.write(to: directory.appendingPathComponent(file))
            let hash = SHA256.hash(data: preview).map { String(format: "%02x", $0) }.joined()
            let binding = WrittenFileBinding(
                relativePath: file, sha256: hash, byteLength: UInt64(count), volumeId: nil, fileId: nil
            )
            let receipt = ScanReceipt(
                jobId: "job-\(i)", frameIndex: i == 0 ? 1 : 2, startedAt: "2026-09-08T00:00:00Z", durationMs: 100,
                passes: 1, resolutionDpi: 4_000, bitDepth: 16, channels: "rgb", engineVersion: "test",
                deviceId: "sim-ls5000-0", simulated: true, settingsFingerprint: "fingerprint",
                processing: nil, output: nil,
                outputs: WrittenOutputs(
                    archivePath: nil, positivePath: nil, previewPath: "/untrusted/path.jpg",
                    metadataBindings: MetadataOutputBindings(preview: binding)
                ),
                rgbPath: nil, irPath: nil, meterRgbiPath: nil, hardwareTelemetry: nil
            )
            receipts.append(receipt)
            if i == 0 || i == 2 {
                frames.append(ProjectFrame(index: frames.count + 1, excluded: false, receipts: receipts))
                receipts = []
            }
        }
        let project = ScanProject(
            schemaVersion: 4, id: "roll-1", name: "Roll <unsafe>", carrier: .strip6,
            frameCount: 2, filmProcess: .c41ColorNegative,
            recipes: OutputRecipe(
                archive: ArchiveRecipe(filenameTemplate: "Archive#", destination: directory.path),
                positive: PositiveRecipe(enabled: false, fileFormat: .tiff, colorProfile: .adobeRgb1998, filenameTemplate: "", destination: ""),
                preview: PreviewRecipe(enabled: true, fileFormat: .jpeg, maxLongEdgePx: 1024, filenameTemplate: "Preview#", destination: directory.path)
            ),
            rollMetadata: MetadataSet(), createdAt: "2026-09-08T00:00:00Z",
            frames: frames
        )
        try JSONEncoder().encode(project).write(to: directory.appendingPathComponent("manifest.json"))
        return project
    }

    private func directory() throws -> URL {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        return path
    }

    @Test("One base64 group below the cap and exactly at the cap both pass")
    func withinBudget() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        for size in [8_388_603, 8_388_606] {
            let project = try fixture(root, lastBytes: size)
            let body = try RollHTMLReport.render(project: project, projectDirectory: root)
            #expect(body.count > 32 * 1024 * 1024)
        }
    }

    @Test("A single extra byte needs another base64 group across frames and passes")
    func acrossFrames() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try fixture(root, lastBytes: 8_388_607)
        let destination = root.appendingPathComponent("report.html")
        do {
            _ = try RollHTMLReport.write(projectDirectory: root)
            Issue.record("A 32 MiB plus 4 byte payload was embedded")
        } catch let error as RollHTMLReportError {
            #expect(error.localizedDescription.contains("--metadata-only"))
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test("Metadata-only still checks every preview and refuses a duplicate export")
    func metadataAndTampering() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try fixture(root, lastBytes: 8_388_607)
        let result = try RollHTMLReport.write(projectDirectory: root, metadataOnly: true)
        let html = try String(contentsOfFile: result.path, encoding: .utf8)
        #expect(result.embeddedThumbnailCount == 0)
        #expect(result.receiptCount == 3)
        #expect(result.frameCount == 2)
        #expect(!html.contains("<img "))
        #expect(html.contains("slide-2.jpg"))
        #expect(throws: RollHTMLReportError.destinationExists(result.path)) {
            try RollHTMLReport.write(projectDirectory: root, metadataOnly: true)
        }
        let last = root.appendingPathComponent("slide-2.jpg")
        try Data(repeating: 0xFF, count: 8_388_607).write(to: last)
        #expect(throws: RollHTMLReportError.self) {
            try RollHTMLReport.render(project: project, projectDirectory: root, metadataOnly: true)
        }
        try FileManager.default.removeItem(at: last)
        #expect(throws: RollHTMLReportError.self) {
            try RollHTMLReport.render(project: project, projectDirectory: root, metadataOnly: true)
        }
        #expect(try String(contentsOfFile: result.path, encoding: .utf8) == html)
    }

    @Test("A maximal length cannot overflow the base64 calculation")
    func oversizedDeclaration() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let project = try fixture(root, lastBytes: 12345)
        let json = String(decoding: try JSONEncoder().encode(project), as: UTF8.self)
        let huge = json.replacingOccurrences(of: "12345", with: String(UInt64.max))
        let oversized = try JSONDecoder().decode(ScanProject.self, from: Data(huge.utf8))
        #expect(throws: RollHTMLReportError.thumbnailBudgetExceeded) {
            try RollHTMLReport.render(project: oversized, projectDirectory: root)
        }
    }
}
