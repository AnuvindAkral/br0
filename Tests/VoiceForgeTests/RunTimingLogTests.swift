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
                         transcribeMs: 420, cleanMs: 35, insertMs: 12, totalMs: 900, rejectedEdit: true))
        let text = try String(contentsOf: root.appendingPathComponent("runs.jsonl"), encoding: .utf8)
        let lines = text.split(separator: "\n")
        #expect(lines.count == 1)
        #expect(text.contains("\"outcome\":\"inserted\""))
        #expect(text.contains("\"transcribeMs\":420"))
        #expect(text.contains("\"rejectedEdit\":true"))
        #expect(!text.contains("transcript"))
    }
}
