import Foundation

@MainActor
struct ClipboardFavorites {
    static let limit = 10
    static let textLimit = 64 * 1024
    private static let fileLimit = 4 * 1024 * 1024
    let directory: URL
    var fileURL: URL { directory.appendingPathComponent("favorites.json") }

    init(root: URL) {
        directory = root.appendingPathComponent("Clipboard", isDirectory: true)
    }

    private struct Document: Codable {
        let version: Int
        let entries: [NotchClipboard.Entry]
    }

    func load() throws -> [NotchClipboard.Entry] {
        try validateDirectory()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= Self.fileLimit else { throw StorageError.invalidFile }
        let data = try Data(contentsOf: fileURL)
        guard data.count <= Self.fileLimit else { throw StorageError.invalidFile }
        let document = try JSONDecoder().decode(Document.self, from: data)
        guard document.version == 1 else { throw StorageError.unsupportedVersion }
        try validate(document.entries)
        return document.entries
    }

    func save(_ entries: [NotchClipboard.Entry]) throws {
        try validate(entries)
        try validateDirectory()
        let manager = FileManager.default
        if manager.fileExists(atPath: fileURL.path) {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw StorageError.invalidFile }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(version: 1, entries: entries))
        guard data.count <= Self.fileLimit else { throw StorageError.invalidFile }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: fileURL, options: .atomic)
        // The private parent directory already protects access if permissions cannot be tightened.
        try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    func clear() throws {
        try validateDirectory()
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    private func validateDirectory() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw StorageError.invalidFile }
    }

    private func validate(_ entries: [NotchClipboard.Entry]) throws {
        guard entries.count <= Self.limit else { throw StorageError.limitReached }
        guard Set(entries.map(\.id)).count == entries.count,
              Set(entries.map(\.text)).count == entries.count,
              entries.allSatisfy({
                  $0.text.utf8.count <= Self.textLimit
                      && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }) else { throw StorageError.invalidFile }
    }

    enum StorageError: LocalizedError {
        case invalidFile, unsupportedVersion, limitReached

        var errorDescription: String? {
            switch self {
            case .invalidFile: "The saved clipboard favorites could not be read safely."
            case .unsupportedVersion: "These clipboard favorites were saved by a newer version of br0."
            case .limitReached: "You can save up to 10 clipboard favorites. Remove one to save another."
            }
        }
    }
}
