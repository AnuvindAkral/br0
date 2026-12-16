import Foundation
import Testing
@testable import VoiceForge

@Suite struct DraftReviewTests {
    @Test func flagsNewFullNumbersWithoutClaimingSemanticVerification() {
        #expect(DraftReview.numbersToCheck(in: "Keep 12 seats and charge 120, then 120 again.",
                                          source: "Pilot stays at 12 seats.") == ["120"])
        #expect(DraftReview.numbersToCheck(in: "15% is not 15.5% or 1,500.", source: "15%") == ["15.5%", "1,500"])
        #expect(DraftReview.numbersToCheck(in: "Monday, not Friday.", source: "Friday, not Monday.").isEmpty)
    }

    @MainActor @Test func sourceReviewUsesTheReplyReceiptRatherThanTheLatestAttachment() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = AssistantMessage(role: "user", content: "Draft from the call")
        let reply = AssistantMessage(role: "assistant", content: "Monday works.")
        let later = AssistantMessage(role: "user", content: "Another question")
        let original = AssistantContext(label: "Client call", text: "Monday, not Friday.")
        var conversation = AssistantConversation()
        conversation.messages = [first, reply, later]
        conversation.contexts = [first.id.uuidString: original,
                                 later.id.uuidString: AssistantContext(label: "Different note", text: "Friday")]
        conversation.receipts = [reply.id.uuidString: AssistantReceipt(provider: "Fixture", model: "Fixture",
                                                                     destination: "Fixture", questionID: first.id)]
        let archive = AssistantArchive(directory: folder)
        try archive.save(conversation)
        let defaults = try #require(UserDefaults(suiteName: "Saytuck.DraftReview.\(UUID())"))
        let workspace = AssistantWorkspace(defaults: defaults, archive: archive)
        #expect(workspace.source(forReply: reply.id)?.text == original.text)
        #expect(workspace.source(forReply: later.id) == nil)
    }
}
