import Foundation
import Testing
@testable import VoiceForge

@Suite struct AssistantUpgradeTests {
    @MainActor @Test func explicitlyKeptEditsRetainTheOriginalSourceWithoutChangingTheModelReply() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "Saytuck.EditedKnowledge.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let question = AssistantMessage(role: "user", content: "Confirm the pilot size")
        let reply = AssistantMessage(role: "assistant", content: "Keep 120 seats.")
        var conversation = AssistantConversation()
        conversation.messages = [question, reply]
        conversation.contexts = [question.id.uuidString: AssistantContext(label: "Client call", text: "Keep 12 seats.")]
        conversation.receipts = [reply.id.uuidString: AssistantReceipt(provider: "Fixture", model: "Fixture", destination: "On this Mac", questionID: question.id)]
        let archive = AssistantArchive(directory: folder.appendingPathComponent("Assistant"))
        try archive.save(conversation)
        let library = KnowledgeLibrary(root: folder.appendingPathComponent("Library"))
        let workspace = AssistantWorkspace(defaults: defaults, archive: archive, library: library)
        #expect(workspace.keepReviewedVersion("Keep 12 seats.", replyID: reply.id))
        #expect(workspace.keepReviewedVersion("Keep 12 seats.", replyID: reply.id))
        #expect(try library.stats().noteCount == 1)
        let found = try #require(library.search("pilot").first)
        #expect(found.excerpt == "Keep 12 seats.")
        let kept = try String(contentsOf: found.pageURL, encoding: .utf8)
        #expect(kept.contains("## Answer\n\nKeep 12 seats."))
        #expect(!kept.contains("120 seats"))
        #expect(workspace.messages.last?.content == "Keep 120 seats.")
    }

    @MainActor @Test func writingStyleIsBoundedAndOldReceiptsRemainReadable() throws {
        let suite = "Saytuck.Style.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = AssistantWorkspace(defaults: defaults, archive: AssistantArchive(directory: folder))
        workspace.writingPreferences = String(repeating: "a", count: 950)
        #expect(workspace.effectiveWritingPreferences.count == 800)
        let reopened = AssistantWorkspace(defaults: defaults, archive: AssistantArchive(directory: folder))
        #expect(reopened.effectiveWritingPreferences.count == 800)
        let old = """
        {"provider":"Fixture","model":"On-device","destination":"On this Mac","questionID":"00000000-0000-0000-0000-000000000001"}
        """
        #expect(try JSONDecoder().decode(AssistantReceipt.self, from: Data(old.utf8)).writingPreferences == nil)
        reopened.resetAfterDeletion()
        #expect(reopened.effectiveWritingPreferences.isEmpty)
    }

    @MainActor @Test func localDataExportAndDeletionIncludeKnowledgeAndPendingPlans() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = LocalStore(root: folder.appendingPathComponent("Data"))
        let library = KnowledgeLibrary(root: files.root.appendingPathComponent("Library"))
        _ = try library.save(title: "Pilot", sourceLabel: "Chosen note", sourceText: "Keep the pilot at 12 seats.",
                             question: "How many seats?", answer: "12 seats.")
        let scheduleFolder = files.root.appendingPathComponent("MeetingAssist")
        try FileManager.default.createDirectory(at: scheduleFolder, withIntermediateDirectories: true)
        try Data("fixture schedule".utf8).write(to: scheduleFolder.appendingPathComponent("schedule.json"))
        let exports = folder.appendingPathComponent("Exports")
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        let fixtureDB = SQLiteStore(path: folder.appendingPathComponent("fixture.db"))
        let exported = try files.export(to: exports, preferences: ["writingPreferences": "Keep my voice"], database: fixtureDB)
        #expect(try KnowledgeLibrary(root: exported.appendingPathComponent("Library")).search("12 seats").count == 1)
        #expect(FileManager.default.fileExists(atPath: exported.appendingPathComponent("MeetingAssist/schedule.json").path))
        let prefs = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: exported.appendingPathComponent("preferences.json")))
        #expect(prefs["writingPreferences"] == "Keep my voice")
        try files.deleteAll()
        #expect(!FileManager.default.fileExists(atPath: files.root.appendingPathComponent("Library").path))
        #expect(!FileManager.default.fileExists(atPath: scheduleFolder.path))
        #expect(try KnowledgeLibrary(root: exported.appendingPathComponent("Library")).search("12 seats").count == 1)
    }
}
