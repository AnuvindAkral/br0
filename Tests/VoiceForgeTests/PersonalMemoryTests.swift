import AppKit
import Testing
@testable import VoiceForge

@MainActor
@Suite struct PersonalMemoryTests {
    private struct FixtureDocument: Encodable {
        var version = 1
        let entries: [PersonalMemory]
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("br0-personal-memory-\(UUID().uuidString)")
    }

    @Test func copyUsesOnlyTheKeptAnswerAndPreservesItsFile() throws {
        try checkCopyUsesOnlyTheKeptAnswerAndPreservesItsFile(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitCopyUsesOnlyTheKeptAnswerAndPreservesItsFile() throws {
        try withPrivatePasteboard(checkCopyUsesOnlyTheKeptAnswerAndPreservesItsFile)
    }

    private func checkCopyUsesOnlyTheKeptAnswerAndPreservesItsFile(_ board: any TextClipboard) throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)
        let saved = try store.save(text: "Kochi, Kerala\nOpen to remote work.", sourceLabel: "Application profile")
        let original = try Data(contentsOf: store.fileURL)
        let model = PersonalMemoryEditor(store: store)
        model.load()
        model.requestSelection(saved)
        model.copySavedText(to: board)
        #expect(model.didCopy)
        #expect(model.error == nil)
        #expect(board.firstString == saved.text)
        #expect(board.pasteboardItems?.count == 1)
        #expect(try Data(contentsOf: store.fileURL) == original)
        model.requestSelection(nil)
        #expect(!model.didCopy)
    }

    @Test func newAndEditedMemoriesCannotReplaceTheClipboardUntilKept() throws {
        try checkNewAndEditedMemoriesCannotReplaceTheClipboardUntilKept(InMemoryClipboard())
    }

    @Test(.requiresPrivatePasteboard) func appKitNewAndEditedMemoriesCannotReplaceTheClipboardUntilKept() throws {
        try withPrivatePasteboard(checkNewAndEditedMemoriesCannotReplaceTheClipboardUntilKept)
    }

    private func checkNewAndEditedMemoriesCannotReplaceTheClipboardUntilKept(_ board: any TextClipboard) throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)
        let model = PersonalMemoryEditor(store: store)
        model.load()
        try board.seed("Earlier copy")
        let original = board.changeCount
        model.text = "Answers go here"
        model.copySavedText(to: board)
        #expect(board.changeCount == original)
        model.keep()
        model.text = "I can start on Monday."
        model.copySavedText(to: board)
        #expect(!model.didCopy)
        #expect(board.changeCount == original)
        model.keep()
        model.copySavedText(to: board)
        #expect(model.didCopy)
        #expect(board.firstString == "I can start on Monday.")
    }

    @Test func failedCopyRestoresEarlierContentsAndClearsStaleSuccess() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let model = PersonalMemoryEditor(store: PersonalMemoryStore(root: root))
        model.load()
        model.text = "Kept answer"
        model.keep()
        let board = InMemoryClipboard()
        model.copySavedText(to: board)
        try #require(model.didCopy)
        try board.seed("Earlier copy")
        board.failedWrites = [board.writes + 1]
        model.copySavedText(to: board)
        #expect(!model.didCopy)
        #expect(model.error != nil)
        #expect(board.firstString == "Earlier copy")
        #expect(board.preparations.allSatisfy { $0 == .currentHostOnly })

        model.copySavedText(to: board)
        #expect(model.didCopy)
        #expect(model.error == nil)
        #expect(board.firstString == "Kept answer")
        model.text = "Unsaved change"
        model.copySavedText(to: board)
        #expect(!model.didCopy)
        #expect(board.firstString == "Kept answer")
    }

    private func fixture(_ text: String, id: UUID = UUID()) -> PersonalMemory {
        PersonalMemory(id: id, text: text, sourceLabel: "Synthetic fixture", createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                       updatedAt: Date(timeIntervalSince1970: 1_700_000_000), confirmation: .userConfirmed)
    }

    private func write(_ entries: [PersonalMemory], to store: PersonalMemoryStore, version: Int = 1) throws {
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(FixtureDocument(version: version, entries: entries)).write(to: store.fileURL)
    }

    @Test func readingAnEmptyMemoryDoesNotCreateFilesOrIngestOtherNotes() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)
        #expect(try store.load().isEmpty)
        #expect(try store.search("anything").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try "Do not retain this nearby text".write(to: store.directory.appendingPathComponent("unselected.md"), atomically: true, encoding: .utf8)
        #expect(try store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test func explicitKeepPersistsOnlyTheSelectedTextAndSearchesWithSource() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)
        let memory = try store.save(text: "  I prefer café chats and short replies.\n", sourceLabel: "Written by me")
        #expect(try PersonalMemoryStore(root: root).load() == [memory])
        #expect(memory.text == "I prefer café chats and short replies.")
        #expect(memory.confirmation == .userConfirmed)
        #expect(try store.search("CAFE replies") == [memory])
        #expect(try store.search("written me") == [memory])
        #expect(try store.search("unrelated").isEmpty)
        #expect(memory.sourceText.contains("Source: Written by me"))
        #expect(memory.sourceText.contains(memory.text))
        let mode = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
    }

    @Test func editingPreservesIdentityAndOriginalProvenanceAndRejectsStaleWrites() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)
        let original = try store.save(text: "I prefer short replies.", sourceLabel: "Chosen conversation")
        let updated = try store.save(text: "I prefer short, concrete replies.", sourceLabel: "Attempt to replace origin", replacing: original)
        #expect(updated.id == original.id)
        #expect(updated.createdAt == original.createdAt)
        #expect(updated.sourceLabel == original.sourceLabel)
        #expect(updated.updatedAt >= original.updatedAt)
        #expect(updated.confirmation == original.confirmation)
        let bytes = try Data(contentsOf: store.fileURL)
        #expect(throws: PersonalMemoryStore.StoreError.self) {
            try store.save(text: "Stale change", sourceLabel: original.sourceLabel, replacing: original)
        }
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.delete(original) }
        #expect(try Data(contentsOf: store.fileURL) == bytes)
        try store.delete(updated)
        #expect(try store.load().isEmpty)
    }

    @Test func fieldLimitsRejectBeforeWritingAndCapacityDoesNotEvictExistingMemories() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)
        for text in [" \n", String(repeating: "x", count: PersonalMemoryStore.textLimit + 1)] {
            #expect(throws: PersonalMemoryStore.StoreError.self) { try store.save(text: text, sourceLabel: "Written by me") }
        }
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.save(text: "Valid memory", sourceLabel: "Source\nInjected line") }
        #expect(throws: PersonalMemoryStore.StoreError.self) {
            try store.save(text: "Valid memory", sourceLabel: String(repeating: "s", count: PersonalMemoryStore.sourceLabelLimit + 1))
        }
        #expect(!FileManager.default.fileExists(atPath: root.path))
        let boundary = try store.save(text: String(repeating: "x", count: PersonalMemoryStore.textLimit), sourceLabel: "Written by me")
        #expect(try store.load() == [boundary])
        let full = (0..<PersonalMemoryStore.limit).map { fixture("Memory \($0)") }
        try write(full, to: store)
        let bytes = try Data(contentsOf: store.fileURL)
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.save(text: "One too many", sourceLabel: "Written by me") }
        #expect(try Data(contentsOf: store.fileURL) == bytes)
        let edited = try store.save(text: "Allowed edit at capacity", sourceLabel: full[0].sourceLabel, replacing: full[0])
        #expect(try store.load().count == PersonalMemoryStore.limit)
        #expect(edited.id == full[0].id)
    }

    @Test func corruptOversizedAndUnrecognizedDocumentsFailClosed() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        for data in [Data("not JSON".utf8), Data(repeating: 32, count: PersonalMemoryStore.fileSizeLimit + 1)] {
            try data.write(to: store.fileURL)
            #expect(throws: (any Error).self) { try store.load() }
            #expect(throws: (any Error).self) { try store.save(text: "New memory", sourceLabel: "Written by me") }
            #expect(try Data(contentsOf: store.fileURL) == data)
        }
        try write([], to: store, version: 2)
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.load() }
        let memory = fixture("Duplicate identity")
        try write([memory, memory], to: store)
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.load() }
        try write([fixture(String(repeating: "x", count: PersonalMemoryStore.textLimit + 1))], to: store)
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.load() }
        try write((0...PersonalMemoryStore.limit).map { fixture("\($0)") }, to: store)
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.load() }
    }

    @Test func linkedDirectoriesAndFilesAreRejectedWithoutReadingOrChangingTheirTargets() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("Unrelated", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let store = PersonalMemoryStore(root: root)
        try FileManager.default.createSymbolicLink(at: store.directory, withDestinationURL: target)
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.load() }
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.save(text: "No linked writes", sourceLabel: "Written by me") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
        try FileManager.default.removeItem(at: store.directory)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let targetFile = target.appendingPathComponent("keep.txt")
        let original = Data("Unrelated file".utf8)
        try original.write(to: targetFile)
        try FileManager.default.createSymbolicLink(at: store.fileURL, withDestinationURL: targetFile)
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.load() }
        #expect(throws: PersonalMemoryStore.StoreError.self) { try store.save(text: "No linked writes", sourceLabel: "Written by me") }
        #expect(try Data(contentsOf: targetFile) == original)
    }

    @Test func existingLibraryExportAndDeleteOwnershipIncludesPersonalMemory() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let appRoot = root.appendingPathComponent("App", isDirectory: true)
        let store = PersonalMemoryStore(root: appRoot)
        let memory = try store.save(text: "Keep concise replies.", sourceLabel: "Written by me")
        let local = LocalStore(root: appRoot)
        let database = SQLiteStore(path: appRoot.appendingPathComponent("fixture.db"))
        let exported = try local.export(to: root, database: database)
        #expect(try PersonalMemoryStore(root: exported).load() == [memory])
        try local.deleteAll()
        #expect(try store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(try PersonalMemoryStore(root: exported).load() == [memory])
    }
}
