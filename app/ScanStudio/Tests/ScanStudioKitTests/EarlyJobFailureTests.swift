import Foundation
import Testing

@testable import ScanStudioKit

@Suite("Early failures")
struct EarlyJobFailureTests {
    @Test("Queued jobs admit failure without admitting an unsupported success")
    func queuedTransition() {
        for state in [JobState.queued, .scanning, .failed, .stopped] {
            #expect(SessionEventPolicy.allowsJobTransition(from: .queued, to: state))
        }
        for state in [JobState.completed, .stoppingImmediately, .stoppingAfterCurrentFrame] {
            #expect(!SessionEventPolicy.allowsJobTransition(from: .queued, to: state))
        }
    }

    @Test("The current failure survives late progress, a contradictory summary and duplicate delivery")
    @MainActor
    func failureHistory() async throws {
        let client = try EngineClient(engineURL: URL(fileURLWithPath: "/bin/cat"))
        let model = SessionModel(engineClient: client)
        func state(_ job: String, _ status: String) {
            let raw = #"{"event":"scan.jobState","payload":{"jobId":"\#(job)","state":"\#(status)"}}"#
            model.handle(event: EngineEvent(name: "scan.jobState", rawLine: Data(raw.utf8)))
        }
        model.jobId = "current"
        state("current", "queued")
        state("old", "failed")
        #expect(model.jobState == .queued)
        #expect(model.isJobActive)
        state("current", "failed")
        #expect(model.jobState == .failed)
        #expect(!model.isJobActive)
        state("current", "scanning")
        state("current", "completed")
        #expect(model.jobState == .failed)
        let raw = #"{"event":"scan.completed","payload":{"jobId":"current","summary":{"completed":[1],"failed":[],"skipped":[],"stopped":false}}}"#
        for _ in 0..<2 {
            model.handle(event: EngineEvent(name: "scan.completed", rawLine: Data(raw.utf8)))
        }
        #expect(model.jobId == nil)
        #expect(model.jobState == .failed)
        #expect(model.trackedJobIds == ["current"])
        #expect(model.terminalJob(id: "current")?.jobState == .failed)
        #expect(model.terminalJob(id: "old") == nil)
        await client.terminate()
    }
}
