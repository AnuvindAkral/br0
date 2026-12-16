import Foundation
import Testing
@testable import VoiceForge

@Suite struct TextTests {
    @Test func rejectsChangedNumbersAndNegation() {
        #expect(!IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "Meet at 3."))
        #expect(IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "Meet at 5."))
        #expect(IntegrityGuard.changedEntities(original: "I won’t send it", rewritten: "I will send it."))
        #expect(!IntegrityGuard.changedEntities(original: "I won't send it", rewritten: "I will not send it."))
    }

    @Test func preservesVoiceInVerbatim() async {
        let source = "lowkey Nisha, can we chat after chai?"
        #expect(await VoiceDNAEngine.process(raw: source, mode: .verbatim) == source)
        #expect(VoiceDNAEngine.clean("um let's go") == "Let's go.")
        #expect(VoiceDNAEngine.clean("Like I said, it works") == "Like I said, it works.")
    }

    @Test func extractsReviewableCommitments() {
        let items = ActionIntelligenceEngine.detect(in: "Can you send the proposal by Friday? I won’t send the quote.")
        #expect(items.count == 1)
        #expect(items.first?.deadline == "Friday")
        #expect(items.first?.evidence == "Can you send the proposal by Friday")
        #expect(ActionIntelligenceEngine.detect(in: "They are a shareholder.").isEmpty)
    }
}

@Suite struct StorageTests {
    @Test func preservesRetryPathAndDeletesFiles() throws {
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent("speakez-test-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temporary) }
        let store = LocalStore(root: temporary.appendingPathComponent("store"))
        let audio = temporary.appendingPathComponent("fixture.wav")
        try Data([0x52, 0x49, 0x46, 0x46]).write(to: audio)
        let recovery = try store.keepRecording(audio, prefix: "dictation")
        #expect(!fm.fileExists(atPath: audio.path))
        #expect(try store.keepRecording(recovery, prefix: "dictation") == recovery)
        let found = try #require(store.recoveryEntries().first)
        #expect(found.lastPathComponent == recovery.lastPathComponent)
        #expect(try store.keepRecording(found, prefix: "dictation") == found)
        #expect(store.recoveryEntries().count == 1)
        try store.save(name: "sample.md", content: "hello")
        #expect(store.entries().map(\.lastPathComponent) == ["sample.md"])
        try store.deleteAll()
        #expect(store.entries().isEmpty)
        #expect(store.recoveryEntries().isEmpty)
    }

    @MainActor @Test func idleMicrophoneStopIsRecoverable() throws {
        let capture = AudioCapture()
        capture.cancel()
        #expect(throws: AudioCaptureError.self) { _ = try capture.stop() }
    }
}
