import Foundation
import Testing
@testable import VoiceForge

@Suite @MainActor struct ClipboardFavoritesTests {
    @Test func onlyExplicitFavoritesSurviveRestartWithOriginalTextAndIdentity() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardFavorites(root: root)
        let history = NotchClipboard(favoritesStore: store)
        let text = "Keep my exact words.\n  Preserve indentation and 🫶."
        #expect(history.remember(text))
        let entry = try #require(history.entries.first)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(try history.toggleFavorite(entry.id))
        #expect(history.favorites == [entry])
        for number in 0..<12 { #expect(history.remember("Temporary clip \(number)")) }
        #expect(history.entries.count == 10)
        #expect(!history.entries.contains { $0.id == entry.id })
        #expect(history.getEntry(entry.id)?.text == text)
        history.stop()
        #expect(history.entries.isEmpty)
        #expect(history.favorites == [entry])
        #expect(history.getEntry(entry.id)?.text == text)

        let reopened = NotchClipboard(favoritesStore: store)
        #expect(reopened.entries.isEmpty)
        #expect(reopened.favorites == [entry])
        #expect(reopened.getEntry(entry.id)?.text == text)
        #expect(reopened.remember(text))
        #expect(reopened.entries.first?.id == entry.id)
        #expect(try !reopened.toggleFavorite(entry.id))
        #expect(try store.load().isEmpty)
    }

    @Test func clearingFavoritesRemovesTheFileAndRetainsRecentItems() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardFavorites(root: root)
        let history = NotchClipboard(favoritesStore: store)
        #expect(history.remember("A synthetic favorite"))
        let entry = try #require(history.entries.first)
        #expect(try history.toggleFavorite(entry.id))
        try history.clearFavorites()
        #expect(history.favorites.isEmpty)
        #expect(history.entries == [entry])
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(try store.load().isEmpty)
    }

    @Test func capacityFailurePreservesExistingFavoritesAndDiskState() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardFavorites(root: root)
        let entries = (0..<ClipboardFavorites.limit).map { NotchClipboard.Entry(text: "Favorite \($0)") }
        try store.save(entries)
        let history = NotchClipboard(favoritesStore: store)
        #expect(history.remember("The eleventh favorite"))
        let candidate = try #require(history.entries.first)
        #expect(throws: ClipboardFavorites.StorageError.self) { try history.toggleFavorite(candidate.id) }
        #expect(history.favorites == entries)
        #expect(try store.load() == entries)
        #expect(try !history.toggleFavorite(entries[0].id))
        #expect(try history.toggleFavorite(candidate.id))
        #expect(history.favorites.count == ClipboardFavorites.limit)
    }

    @Test func invalidDataFailsClosedWithoutReplacingTheFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardFavorites(root: root)
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let original = Data("This is not JSON".utf8)
        try original.write(to: store.fileURL)
        let history = NotchClipboard(favoritesStore: store)
        #expect(history.favorites.isEmpty)
        #expect(history.favoritesStatus != nil)
        #expect(history.remember("New text"))
        let entry = try #require(history.entries.first)
        #expect(throws: (any Error).self) { try history.toggleFavorite(entry.id) }
        #expect(try Data(contentsOf: store.fileURL) == original)
        try history.clearFavorites()
        #expect(history.favoritesStatus == nil)
        #expect(try history.toggleFavorite(entry.id))
    }

    @Test func boundsAndDuplicatesAreRejectedBeforeWriting() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardFavorites(root: root)
        let valid = NotchClipboard.Entry(text: String(repeating: "a", count: ClipboardFavorites.textLimit))
        try store.save([valid])
        #expect(try store.load() == [valid])
        let duplicate = NotchClipboard.Entry(text: valid.text)
        #expect(throws: ClipboardFavorites.StorageError.self) { try store.save([valid, duplicate]) }
        #expect(throws: ClipboardFavorites.StorageError.self) {
            try store.save([NotchClipboard.Entry(text: valid.text + "b")])
        }
        #expect(throws: ClipboardFavorites.StorageError.self) { try store.save([NotchClipboard.Entry(text: " \n")]) }
        #expect(try store.load() == [valid])
    }

    @Test func failedSaveDoesNotPublishAFavorite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardFavorites(root: root)
        let history = NotchClipboard(favoritesStore: store)
        #expect(history.remember("A synthetic favorite"))
        let entry = try #require(history.entries.first)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("Blocking file".utf8).write(to: store.directory)
        #expect(throws: (any Error).self) { try history.toggleFavorite(entry.id) }
        #expect(history.favorites.isEmpty)
        #expect(history.entries == [entry])
    }

    @Test func linkedDirectoryIsRejectedAndTargetContentSurvives() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardFavorites(root: root)
        let target = root.appendingPathComponent("Elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let marker = target.appendingPathComponent("favorites.json")
        let original = Data("Keep this fixture".utf8)
        try original.write(to: marker)
        try FileManager.default.createSymbolicLink(at: store.directory, withDestinationURL: target)
        #expect(throws: ClipboardFavorites.StorageError.self) { try store.load() }
        #expect(throws: ClipboardFavorites.StorageError.self) {
            try store.save([NotchClipboard.Entry(text: "New clip")])
        }
        #expect(throws: ClipboardFavorites.StorageError.self) { try store.clear() }
        #expect(try Data(contentsOf: marker) == original)
    }
}
