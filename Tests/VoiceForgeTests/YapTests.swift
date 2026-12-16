import Foundation
import Testing
@testable import VoiceForge

@Suite struct YapTests {
    @MainActor @Test func keepsRawPointsBeforeStagingThePlanWithoutCallingAModel() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "br0.Yap.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let files = LocalStore(root: folder.appendingPathComponent("Data"))
        let workspace = AssistantWorkspace(defaults: defaults, archive: AssistantArchive(directory: folder.appendingPathComponent("Assistant")))
        let raw = "Maybe a side quest app. No subscriptions. Budget 12, sorry, 8. What about offline? Also a language game."
        workspace.draft = raw
        #expect(workspace.prepareYap(files: files))
        let saved = try #require(files.entries().first)
        #expect(try String(contentsOf: saved, encoding: .utf8).contains(raw))
        #expect(workspace.attachedContext?.text == raw)
        #expect(workspace.draft.contains("every distinct substantive point"))
        #expect(workspace.draft.contains("suggestions"))
        #expect(workspace.messages.isEmpty)
        #expect(!workspace.isReplying)
    }

    @MainActor @Test func failedSaveAndOversizedInputKeepTheOriginalComposer() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let invalid = folder.appendingPathComponent("file-not-directory")
        try Data("fixture".utf8).write(to: invalid)
        let suite = "br0.YapFailure.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = AssistantWorkspace(defaults: defaults, archive: AssistantArchive(directory: folder.appendingPathComponent("Assistant")))
        workspace.draft = "My raw idea"
        #expect(!workspace.prepareYap(files: LocalStore(root: invalid)))
        #expect(workspace.draft == "My raw idea")
        #expect(workspace.attachedContext == nil)
        let long = String(repeating: "x", count: 6_001)
        workspace.draft = long
        #expect(!workspace.prepareYap(files: LocalStore(root: folder)))
        #expect(workspace.draft == long)
        #expect(workspace.messages.isEmpty)
    }
}
