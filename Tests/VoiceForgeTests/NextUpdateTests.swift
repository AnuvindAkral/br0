import Foundation
import Testing
@testable import VoiceForge

@Suite struct NextUpdateTests {
    @Test func vocabularyPreservesUserSpellingsAndScopesMatching() {
        let phrases = SpeechVocabulary.phrases(from: " lowkey \nLOWKEY\n no   cap\nyaar\nFR\n\n")
        #expect(phrases == ["lowkey", "no cap", "yaar", "FR"])
        #expect(!SpeechVocabulary.losesPreferredPhrase(
            in: "lowkey that was wild, yaar, fr", rewritten: "Lowkey, that was wild, yaar. Fr.", phrases: phrases
        ))
        #expect(SpeechVocabulary.losesPreferredPhrase(
            in: "no cap, lowkey that was wild", rewritten: "Honestly, that was wild.", phrases: phrases
        ))
        #expect(!SpeechVocabulary.losesPreferredPhrase(in: "Friday", rewritten: "Monday", phrases: ["fr"]))
        #expect(SpeechVocabulary.phrases(from: (0...110).map { "word\($0)" }.joined(separator: "\n")).count == 100)
    }

    @Test func cleanKeepsSpokenRegisterAndVerbatimKeepsOriginal() async {
        let speech = "um lowkey that's wild — arre yaar, fr"
        let clean = await VoiceDNAEngine.process(raw: speech, mode: .clean)
        #expect(!clean.contains("—"))
        #expect(clean.localizedCaseInsensitiveContains("lowkey"))
        #expect(clean.contains("arre yaar, fr"))
        #expect(await VoiceDNAEngine.process(raw: speech, mode: .verbatim) == speech)
    }

    @Test func assistantSignatureFromTheEarlierAlphaIsRemoved() {
        #expect(OutputStyle.generated("Lowkey, Friday works — let’s do it.\n\n—Saytuck") ==
                "Lowkey, Friday works, let’s do it.")
        #expect(OutputStyle.generated("Hey team, Friday works.\n\nThanks,\nMaya") ==
                "Hey team, Friday works.\n\nThanks,\nMaya")
    }

    @MainActor @Test func followUpClosureAndReopenKeepTheSource() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("fixture.db")
        let quote = "Can you send the two options by Friday?"
        let store = SQLiteStore(path: path)
        store.insertAction(id: "follow-up", meetingId: "meeting", task: quote, owner: nil,
                           deadline: "Friday", evidence: quote, status: "identified", draft: nil)
        #expect(try #require(store.listActions().first).state == .identified)
        try store.updateActionStatus(id: "follow-up", status: .tracked)
        try store.updateActionStatus(id: "follow-up", status: .done)
        let reopened = SQLiteStore(path: path)
        let completed = try #require(reopened.listActions().first)
        #expect(completed.state == .done)
        #expect(completed.meetingId == "meeting")
        #expect(completed.evidence == quote)
        try reopened.updateActionStatus(id: completed.id, status: .tracked)
        #expect(try #require(store.listActions().first).state == .tracked)
        #expect(throws: NSError.self) {
            try reopened.updateActionStatus(id: "missing", status: .done)
        }
    }
}
