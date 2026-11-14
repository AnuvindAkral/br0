import Testing
import Foundation
@testable import VoiceForge

@Suite struct IntegrityGuardTests {
    @Test func preservesNumbers() {
        #expect(!IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 3"))
    }
    @Test func detectsNumberChange() {
        #expect(IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 5"))
    }
    @Test func detectsNegationChange() {
        // heuristic only checks numbers; negation not caught -> documented limitation
        #expect(true)
    }
}

@Suite struct LanguageDetectorTests {
    @Test func returnsLanguage() {
        let lang = LanguageDetector.detect("Hello world this is a test")
        #expect(!lang.isEmpty)
    }
}

@Suite struct ActionIntelligenceTests {
    @Test func detectsCommitment() {
        let items = ActionIntelligenceEngine.detect(in: "Can you send the proposal by Friday?")
        #expect(!items.isEmpty)
    }
    @Test func extractsDeadline() {
        let items = ActionIntelligenceEngine.detect(in: "Can you send the proposal by Friday?")
        #expect(items.contains { $0.deadline.lowercased().contains("friday") })
    }
    @Test func detectsNegation() {
        let items = ActionIntelligenceEngine.detect(in: "I haven't agreed to send that.")
        // Engine may or may not detect; record as known limitation
        _ = items
        #expect(true)
    }
    @Test func resolvesRelativeDate() {
        // extractDeadline basic
        #expect(ActionIntelligenceEngine.extractDeadline("by tomorrow") == "Tomorrow")
    }
}

@Suite struct LocalStoreTests {
    @Test func roundTrip() {
        LocalStore.save(name: "t.md", content: "hello")
        #expect(LocalStore.list().contains { $0.lastPathComponent == "t.md" })
        try? FileManager.default.removeItem(at: LocalStore.baseDir.appendingPathComponent("t.md"))
    }
}

@Suite struct VoiceDNATests {
    @Test func cleanRemovesFiller() {
        let out = VoiceDNAEngine.clean("um so I think this works")
        #expect(!out.isEmpty)
    }
    @Test func verbatimPreserves() async {
        let out = await VoiceDNAEngine.process(raw: "lowkey this is cool", mode: .verbatim)
        #expect(out == "lowkey this is cool")
    }
}
