import Foundation
import Testing
@testable import VoiceForge

@Suite struct RunTimingLogTests {
    @Test func appendsOneContentFreeJSONLinePerEntry() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("run-timings-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = RunTimingLog(root: root)
        log.append(.init(ts: "2026-12-16T10:00:00Z", kind: "dictation", outcome: "inserted",
                         transcribeMs: 420, cleanMs: 35, insertMs: 12, totalMs: 900, rejectedEdit: true,
                         prepareMs: 12, saveMs: 3, feedbackMs: 7))
        let text = try String(contentsOf: root.appendingPathComponent("runs.jsonl"), encoding: .utf8)
        let lines = text.split(separator: "\n")
        #expect(lines.count == 1)
        #expect(text.contains("\"outcome\":\"inserted\""))
        #expect(text.contains("\"transcribeMs\":420"))
        #expect(text.contains("\"rejectedEdit\":true"))
        #expect(text.contains("\"prepareMs\":12"))
        #expect(text.contains("\"feedbackMs\":7"))
        #expect(!text.contains("transcript"))
    }

    @Test func oldLinesWithoutNewFieldsStillDecode() throws {
        let json = "{\"ts\":\"2026-12-16T10:00:00Z\",\"kind\":\"dictation\",\"outcome\":\"inserted\",\"transcribeMs\":1,\"totalMs\":2}"
        let entry = try JSONDecoder().decode(RunTimingLog.Entry.self, from: Data(json.utf8))
        #expect(entry.prepareMs == nil)
        #expect(entry.feedbackMs == nil)
        #expect(entry.totalMs == 2)
    }
}
