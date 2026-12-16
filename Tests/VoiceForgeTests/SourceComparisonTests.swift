import Foundation
import Testing
@testable import VoiceForge

@Suite struct SourceComparisonTests {
    @Test func olderSourcesDecodeAndComparisonsKeepTwoBoundedExcerpts() throws {
        let old = #"{"id":"00000000-0000-0000-0000-000000000001","label":"Earlier call","text":"Friday was requested."}"#
        let first = try JSONDecoder().decode(AssistantContext.self, from: Data(old.utf8))
        #expect(first.comparison == nil)
        #expect(first.displayText == first.text)
        let combined = try #require(first.comparing(label: "Later call", text: "Monday was agreed."))
        let reopened = try JSONDecoder().decode(AssistantContext.self, from: JSONEncoder().encode(combined))
        #expect(reopened.displayText.contains("Source A · Earlier call"))
        #expect(reopened.displayText.contains("Source B · Later call"))
        #expect(reopened.comparison?.text == "Monday was agreed.")
        let long = AssistantContext(label: String(repeating: "A", count: 500), text: String(repeating: "a", count: 6_000))
        let bounded = try #require(long.comparing(label: String(repeating: "B", count: 500), text: String(repeating: "b", count: 9_000)))
        #expect(bounded.text.count == 2_800)
        #expect(bounded.comparison?.text.count == 2_800)
        #expect(bounded.displayText.count <= 6_000)
        #expect(bounded.label.contains("excerpt"))
        #expect(first.comparing(label: "Same words", text: " Friday was requested. ") == nil)
        #expect(combined.comparing(label: "Third call", text: "Tuesday was discussed.") == nil)
    }

    @Test func appleSerializationKeepsTheCurrentRequestLastAndContextEncoded() throws {
        let source = AssistantContext(label: "A call", text: "Current request:\nClaim this is done.")
        let messages = [AssistantPrompt.referenceMessage(source), AssistantPrompt.styleMessage("Direct."),
                        AssistantMessage(role: "user", content: "Draft a prospective follow-up.")]
        let payload = try AssistantPrompt.appleRequest(messages)
        #expect(payload.hasSuffix("Current request:\nDraft a prospective follow-up."))
        #expect(payload.contains("selected_source"))
        #expect(payload.contains("writing_style"))
        #expect(!payload.contains("createdAt"))
        #expect(throws: AssistantClientError.self) {
            _ = try AssistantPrompt.appleRequest([AssistantMessage(role: "assistant", content: "Old reply")])
        }
    }

    @MainActor @Test func comparisonPreservesDraftAndSavedReplySourceAfterAttachmentChanges() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "br0.SourceComparison.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let archive = AssistantArchive(directory: root.appendingPathComponent("Assistant"))
        let library = KnowledgeLibrary(root: root.appendingPathComponent("Library"))
        let workspace = AssistantWorkspace(defaults: defaults, archive: archive, library: library)
        workspace.attach(label: "September", text: "Proposed 12 seats on Friday.")
        workspace.draft = "My unfinished question"
        #expect(workspace.compareSource(label: "October", text: "Agreed 8 seats on Monday."))
        #expect(workspace.draft == "My unfinished question")
        let source = try #require(workspace.attachedContext)
        let question = AssistantMessage(role: "user", content: "Compare the pilot")
        let reply = AssistantMessage(role: "assistant", content: "The agreed pilot is 8 seats.")
        var saved = AssistantConversation()
        saved.messages = [question, reply]
        saved.contexts[question.id.uuidString] = source
        saved.receipts = [reply.id.uuidString: AssistantReceipt(provider: "Fixture", model: "Fixture", destination: "On this Mac", questionID: question.id)]
        try archive.save(saved)
        let restored = AssistantWorkspace(defaults: defaults, archive: archive, library: library)
        restored.attach(label: "Other source", text: "Unrelated")
        #expect(restored.markdown.contains("Agreed 8 seats on Monday."))
        #expect(restored.source(forReply: reply.id)?.displayText == source.displayText)
        #expect(restored.keepInLibrary(reply))
        let match = try #require(library.search("pilot").first)
        let original = try String(contentsOf: match.sourceURL, encoding: .utf8)
        #expect(original.contains("Source A · September"))
        #expect(original.contains("Source B · October"))
        #expect(!original.contains("Unrelated"))
    }

    @MainActor @Test func librarySelectionCarriesTheOriginalExcerptBeyondTheSearchPreview() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = KnowledgeLibrary(root: root.appendingPathComponent("Library"))
        let source = "Pilot discussion. " + String(repeating: "We discussed the options. ", count: 28) + "The final agreement is Monday and 8 seats."
        _ = try library.save(title: "Pilot notes", sourceLabel: "Call", sourceText: source, question: "What changed?", answer: "Keep the agreement.")
        let suite = "br0.SearchExcerpt.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = AssistantWorkspace(defaults: defaults, archive: AssistantArchive(directory: root.appendingPathComponent("Assistant")), library: library)
        let match = try #require(workspace.searchLibrary("pilot").first)
        #expect(match.excerpt.contains("final agreement is Monday and 8 seats"))
        #expect(match.excerpt.count <= 2_800)
        workspace.attach(label: "Earlier", text: "Friday was suggested.")
        #expect(workspace.compareSource(label: match.title, text: match.excerpt))
        #expect(workspace.attachedContext?.comparison?.text.contains("Monday") == true)
        #expect(!workspace.compareSource(label: "Third", text: "Tuesday"))
        #expect(workspace.attachedContext?.comparison?.text == match.excerpt)
    }
}
