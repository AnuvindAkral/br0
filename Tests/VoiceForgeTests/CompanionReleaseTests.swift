import Foundation
import Testing
@testable import VoiceForge

@Suite struct CompanionReleaseTests {
    @Test(arguments: ReviewedProvider.allCases)
    func singleRequestContainsOnlyReviewedText(_ provider: ReviewedProvider) throws {
        let request = try ReviewedRequest(provider: provider, endpoint: "https://example.com/v1/chat/completions",
                                          model: "fixture-test", question: "Question", source: nil)
        let network = try request.makeRequest(key: "FAKE-CREDENTIAL")
        let bytes = try #require(network.httpBody)
        let json = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(network.url?.scheme == "https")
        if provider != .custom { #expect(network.url?.absoluteString == provider.endpoint) }
        #expect(!String(decoding: bytes, as: UTF8.self).contains("FAKE-CREDENTIAL"))
        #expect(network.httpShouldHandleCookies == false)
        #expect(network.httpMethod == "POST")
        #expect(request.prompt == "Question")
        #expect(network.value(forHTTPHeaderField: provider.usesMessages ? "x-api-key" : "Authorization") != nil)
        if provider.usesResponses {
            #expect(json["input"] as? String == "Question")
            #expect(json["store"] as? Bool == false)
            let response = #"{"status":"completed","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"ok"}]}]}"#
            #expect(try request.decode(Data(response.utf8)) == "ok")
        } else {
            let messages = try #require(json["messages"] as? [[String: String]])
            #expect(messages == [["role": "user", "content": "Question"]])
            let answer = provider.usesMessages ? #"{"content":[{"type":"text","text":"ok"}]}"# : #"{"choices":[{"message":{"content":"ok"}}]}"#
            #expect(try request.decode(Data(answer.utf8)) == "ok")
        }
    }

    @Test func rejectsUnsafeRequestsAndTruncatedAnswers() throws {
        for bad in ["http://example.com/v1", "https://user@example.com/api", "https://a.b/api?a=key",
                    "https://a.b/api#secret", "https://a.b/%2f/v1", "https://"] {
            #expect(throws: AssistantClientError.invalidEndpoint) {
                try ReviewedRequest(provider: .custom, endpoint: bad, model: "ok", question: "why", source: nil)
            }
        }
        let request = try ReviewedRequest(provider: .gemini, endpoint: "", model: "model", question: "review", source: "selected")
        #expect(request.prompt.hasSuffix("selected"))
        #expect(throws: AssistantClientError.invalidAPIKey) { try request.makeRequest(key: "x\r\nother") }
        #expect(throws: ReviewedRequest.Failure.self) {
            try request.decode(Data(#"{"choices":[{"finish_reason":"length","message":{"content":"partial"}}]}"#.utf8))
        }
        #expect(throws: AssistantClientError.invalidResponse) { try request.decode(Data(repeating: 0, count: 2_097_153)) }
    }

    @MainActor @Test func staleReviewedRepliesCannotOverwriteANewQuestion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let name = UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: name))
        defer { try? FileManager.default.removeItem(at: root); prefs.removePersistentDomain(forName: name) }
        let store = AssistantWorkspace(defaults: prefs, archive: AssistantArchive(directory: root),
                                       library: KnowledgeLibrary(root: root.appendingPathComponent("Library")))
        let request = try ReviewedRequest(provider: .openAI, endpoint: "", model: "test", question: "why", source: nil)
        store.draft = "changed"
        #expect(!store.acceptReviewedReply("ok", request: request, context: nil, conversationID: store.conversation.id))
        #expect(store.draft == "changed")
        store.draft = "why"
        #expect(store.acceptReviewedReply("ok", request: request, context: nil, conversationID: store.conversation.id))
        #expect(store.messages.last?.content == "ok")
        #expect(store.draft.isEmpty)
        #expect(store.learnFromEdits == false)
        store.learnFromEdits = true
        store.resetAfterDeletion()
        #expect(!store.learnFromEdits)
    }

    @Test func habitsKeepCountsFromEditedDraftsOnly() throws {
        var habits = WritingHabits()
        let text = "Hi Maya, could you send the revised timeline?"
        habits.observe(original: nil, saved: text)
        habits.observe(original: text, saved: text)
        #expect(habits.count == 0)
        habits.observe(original: "different", saved: text)
        #expect(habits.guidance.isEmpty)
        for i in 1...10 { habits.observe(original: "Original \(i)", saved: text + "\(i)") }
        #expect(habits.count == 8)
        #expect(habits.guidance.contains("greeting"))
        let data = try JSONEncoder().encode(habits)
        #expect(!String(decoding: data, as: UTF8.self).contains("Maya"))
        #expect(try JSONDecoder().decode(WritingHabits.self, from: data) == habits)
    }

    @Test func sourceSearchAndCopyRespectBoundaries() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LocalStore(root: root)
        let summary = String(repeating: "generated ", count: 40)
        let notes = summary + "\n## Source transcript\n\nCafé on Friday 👋"
        try store.save(name: "meeting-\(UUID()).md", content: notes)
        try store.save(name: "transcript-\(UUID()).md", content: "# Transcript\n\nCafé on Friday\n\n## Output (clean)\n\ngenerated")
        let memory = PersonalMemory(id: UUID(), text: "Café on Friday", sourceLabel: "Preference", createdAt: Date(), updatedAt: Date(), confirmation: .userConfirmed)
        let lookup = Recall(root: root)
        let hits = try lookup.search("friday cafe", memories: [memory]).matches
        #expect(hits.count == 3)
        #expect(try lookup.search("generated", memories: []).matches.isEmpty)
        let capture = RecentCapture(kind: .meeting, content: notes)
        #expect(capture.preview.count == 260)
        #expect(capture.copyText == summary.trimmingCharacters(in: .whitespaces))
    }

    @Test func highlightsPreserveDatesLinksAndUncertainty() {
        #expect(MeetingNotesEngine.highlights("A thought. A thought.").components(separatedBy: "A thought.").count == 2)
        #expect(MeetingNotesEngine.highlights("").contains("Meeting highlights"))
        let transcript = "First point. Second point. Third point. We agreed on $19.95. Can you send https://example.com/a?x=1 by Friday? I won’t share that."
        let summary = MeetingNotesEngine.highlights(transcript)
        #expect(summary.contains("We agreed on $19.95."))
        #expect(summary.contains("https://example.com/a?x=1 by Friday?"))
        let tasks = ActionIntelligenceEngine.detect(in: transcript)
        #expect(tasks.count == 1)
        #expect(tasks.first?.deadline == "Friday")
        #expect(tasks.first?.owner == "Needs confirmation")
    }

    @MainActor @Test func trackedPersonalTaskSurvivesReloadAndCompletion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("tasks.db")
        let db = SQLiteStore(path: path)
        let id = try db.trackPersonalTask("Send the proposal by Monday")
        let record = try #require(try db.listActionsChecked().first)
        #expect(record.state == .tracked)
        #expect(record.deadline == "Monday")
        #expect(record.meetingId == nil)
        try db.updateActionStatus(id: id, status: .done)
        #expect(try SQLiteStore(path: path).listActionsChecked().first?.state == .done)
        #expect(throws: (any Error).self) { try db.trackPersonalTask("  ") }
    }
}
