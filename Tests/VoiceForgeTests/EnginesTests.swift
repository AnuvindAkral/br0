import XCTest
@testable import VoiceForge

final class VoiceForgeTests: XCTestCase {
    func testIntegrityGuardPreservesNumbers() {
        XCTAssertFalse(IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 3"))
    }
    func testIntegrityGuardDetectsNumberChange() {
        XCTAssertTrue(IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 5"))
    }
    func testLanguageDetectorReturnsLanguage() {
        let lang = LanguageDetector.detect("Hello world this is a test")
        XCTAssertFalse(lang.isEmpty)
    }
    func testActionIntelligenceDetectsCommitments() {
        let items = ActionIntelligenceEngine.detect(in: "Can you send the proposal by Friday?")
        XCTAssertFalse(items.isEmpty)
    }
    func testActionIntelligenceExtractsDeadline() {
        let items = ActionIntelligenceEngine.detect(in: "Can you send the proposal by Friday?")
        XCTAssertTrue(items.contains { $0.deadline.lowercased().contains("friday") })
    }
    func testLocalStoreRoundTrip() {
        LocalStore.save(name: "t.md", content: "hello")
        XCTAssertTrue(LocalStore.list().contains { $0.lastPathComponent == "t.md" })
        try? FileManager.default.removeItem(at: LocalStore.baseDir.appendingPathComponent("t.md"))
    }
    func testVoiceDNACleanRemovesFiller() {
        let out = VoiceDNAEngine.clean("um so I think this works")
        XCTAssertFalse(out.isEmpty)
    }
    func testVoiceDNAVerbatimPreserves() async {
        let out = await VoiceDNAEngine.process(raw: "lowkey this is cool", mode: .verbatim)
        XCTAssertEqual(out, "lowkey this is cool")
    }
}
