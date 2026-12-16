import Foundation
import Testing
@testable import VoiceForge

@Suite struct CaptureReceiptTests {
    @Test func recordsCaptureBoundariesInsteadOfLaterProcessingTime() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let stopped = start.addingTimeInterval(90)
        let receipt = try #require(CaptureReceipt(startedAt: start, endedAt: stopped))
        let encoded = receipt.markdown
        #expect(receipt.startedAt == start)
        #expect(receipt.endedAt.timeIntervalSince(receipt.startedAt) == 90)
        #expect(encoded.contains("2027-01-15T08:00:00.000Z"))
        #expect(encoded.contains("2027-01-15T08:01:30.000Z"))
        #expect(!encoded.contains("2027-01-15T08:20:00"))
    }

    @Test func rejectsClockReversalAndNonFiniteCaptureTimes() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(CaptureReceipt(startedAt: start, endedAt: start.addingTimeInterval(-1)) == nil)
        #expect(CaptureReceipt(startedAt: Date(timeIntervalSince1970: .nan), endedAt: start) == nil)
        #expect(CaptureReceipt(startedAt: start, endedAt: Date(timeIntervalSince1970: .infinity)) == nil)
        #expect(CaptureReceipt(startedAt: start, endedAt: start) != nil)
    }

    @MainActor @Test func receiptSurvivesRetryExportAndOriginalDeletion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LocalStore(root: root.appendingPathComponent("data"))
        let recovery = try files.prepareRecoveryDirectory()
        let audio = recovery.appendingPathComponent("dictation-fixture.wav")
        try Data([1, 2, 3]).write(to: audio)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let receipt = try #require(CaptureReceipt(startedAt: start, endedAt: start.addingTimeInterval(90)))
        let receipts = CaptureReceiptStore(root: files.root)
        #expect(try receipts.load(for: audio) == nil)
        try receipts.save(receipt, for: audio)
        let later = try #require(CaptureReceipt(startedAt: start.addingTimeInterval(600), endedAt: start.addingTimeInterval(700)))
        try receipts.save(later, for: audio)
        #expect(try CaptureReceiptStore(root: files.root).load(for: audio) == receipt)
        #expect(files.recoveryEntries().map(\.lastPathComponent) == ["dictation-fixture.wav"])
        let database = SQLiteStore(path: root.appendingPathComponent("fixture.db"))
        let export = try files.export(to: root, database: database)
        try files.deleteAll()
        let exportedAudio = export.appendingPathComponent("Recovery/dictation-fixture.wav")
        let exportedReceipts = CaptureReceiptStore(root: export)
        #expect(try exportedReceipts.load(for: exportedAudio) == receipt)
        try FileManager.default.removeItem(at: exportedAudio)
        try exportedReceipts.remove(for: exportedAudio)
        #expect(!FileManager.default.fileExists(atPath: export.appendingPathComponent("CaptureReceipts/dictation-fixture.wav.json").path))
        #expect(!FileManager.default.fileExists(atPath: files.root.appendingPathComponent("CaptureReceipts").path))
    }

    @Test func corruptOrRedirectedReceiptsFailWithoutChangingAudio() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = LocalStore(root: root)
        let audio = try files.prepareRecoveryDirectory().appendingPathComponent("dictation-fixture.wav")
        let data = Data([1, 2, 3])
        try data.write(to: audio)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let receipt = try #require(CaptureReceipt(startedAt: start, endedAt: start.addingTimeInterval(10)))
        let receipts = CaptureReceiptStore(root: root)
        try receipts.save(receipt, for: audio)
        let folder = root.appendingPathComponent("CaptureReceipts")
        let sidecar = folder.appendingPathComponent("dictation-fixture.wav.json")
        try Data("invalid".utf8).write(to: sidecar)
        #expect(throws: (any Error).self) { try receipts.load(for: audio) }
        #expect(throws: (any Error).self) { try receipts.save(receipt, for: audio) }
        try FileManager.default.removeItem(at: folder)
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: outside)
        #expect(throws: (any Error).self) { try receipts.save(receipt, for: audio) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path).isEmpty)
        #expect(try Data(contentsOf: audio) == data)
    }
}
