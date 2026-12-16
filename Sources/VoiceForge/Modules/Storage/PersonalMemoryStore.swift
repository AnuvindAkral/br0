import Foundation

/// A fact or preference deliberately kept by the person, never inferred from a conversation.
struct PersonalMemory: Codable, Equatable, Identifiable, Sendable {
    enum Confirmation: String, Codable, Sendable { case userConfirmed }

    let id: UUID
    let text: String
    let sourceLabel: String
    let createdAt: Date
    let updatedAt: Date
    let confirmation: Confirmation

    var sourceText: String {
        """
        User-confirmed personal memory
        Source: \(sourceLabel)
        Kept: \(createdAt.formatted(date: .abbreviated, time: .shortened))
        Updated: \(updatedAt.formatted(date: .abbreviated, time: .shortened))

        \(text)
        """
    }
}

/// Lives inside the existing Library ownership boundary for local export and deletion.
@MainActor
struct PersonalMemoryStore {
    static let limit = 200
    static let textLimit = 1_000
    static let sourceLabelLimit = 160
    static let fileSizeLimit = 2 * 1_024 * 1_024

    let root: URL
    var directory: URL { root.appendingPathComponent("Library", isDirectory: true) }
    var fileURL: URL { directory.appendingPathComponent("PersonalMemory.json") }

    init(root: URL = LocalStore.shared.root) { self.root = root }

    private struct Document: Codable {
        let version: Int
        let entries: [PersonalMemory]
    }

    func load() throws -> [PersonalMemory] {
        try validateDirectories()
        guard let attributes = try attributes(fileURL) else { return [] }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber,
              size.int64Value <= Int64(Self.fileSizeLimit) else { throw StoreError.invalidFile }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.fileSizeLimit + 1) ?? Data()
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let document = try JSONDecoder().decode(Document.self, from: data)
        guard document.version == 1 else { throw StoreError.unsupportedVersion }
        try validate(document.entries)
        return document.entries.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func search(_ query: String) throws -> [PersonalMemory] {
        let terms = query.prefix(1_000).split(whereSeparator: \.isWhitespace).map(String.init)
        return try load().filter { entry in
            terms.allSatisfy { term in
                (entry.text + " " + entry.sourceLabel).range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    @discardableResult
    func save(text: String, sourceLabel: String, replacing previous: PersonalMemory? = nil) throws -> PersonalMemory {
        let cleanedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSource = sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedText.isEmpty, cleanedText.count <= Self.textLimit,
              !cleanedSource.isEmpty, cleanedSource.count <= Self.sourceLabelLimit,
              cleanedSource.rangeOfCharacter(from: .newlines) == nil else { throw StoreError.invalidFields }
        var entries = try load()
        if let previous {
            guard entries.first(where: { $0.id == previous.id }) == previous else { throw StoreError.changed }
        } else if entries.count >= Self.limit {
            throw StoreError.limitReached
        }
        let now = Date()
        let saved = PersonalMemory(id: previous?.id ?? UUID(), text: cleanedText,
                                   sourceLabel: previous?.sourceLabel ?? cleanedSource,
                                   createdAt: previous?.createdAt ?? now, updatedAt: now,
                                   confirmation: .userConfirmed)
        entries.removeAll { $0.id == saved.id }
        entries.insert(saved, at: 0)
        try persist(entries)
        return saved
    }

    func delete(_ memory: PersonalMemory) throws {
        var entries = try load()
        guard entries.first(where: { $0.id == memory.id }) == memory else { throw StoreError.changed }
        entries.removeAll { $0.id == memory.id }
        try persist(entries)
    }

    private func persist(_ entries: [PersonalMemory]) throws {
        try validate(entries)
        try validateDirectories()
        if let existing = try attributes(fileURL), existing[.type] as? FileAttributeType != .typeRegular {
            throw StoreError.invalidFile
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Document(version: 1, entries: entries))
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: fileURL, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    private func validate(_ entries: [PersonalMemory]) throws {
        guard entries.count <= Self.limit else { throw StoreError.limitReached }
        guard Set(entries.map(\.id)).count == entries.count,
              entries.allSatisfy({
                  !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.count <= Self.textLimit
                  && !$0.sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  && $0.sourceLabel.count <= Self.sourceLabelLimit
                  && $0.sourceLabel.rangeOfCharacter(from: .newlines) == nil
                  && $0.createdAt.timeIntervalSinceReferenceDate.isFinite
                  && $0.updatedAt.timeIntervalSinceReferenceDate.isFinite
                  && $0.updatedAt >= $0.createdAt && $0.confirmation == .userConfirmed
              }) else { throw StoreError.invalidFile }
    }

    private func validateDirectories() throws {
        guard root.isFileURL else { throw StoreError.invalidFile }
        for folder in [root, directory] {
            if let existing = try attributes(folder), existing[.type] as? FileAttributeType != .typeDirectory {
                throw StoreError.invalidFile
            }
        }
    }

    private func attributes(_ url: URL) throws -> [FileAttributeKey: Any]? {
        do { return try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    enum StoreError: LocalizedError {
        case invalidFields, invalidFile, unsupportedVersion, limitReached, changed

        var errorDescription: String? {
            switch self {
            case .invalidFields: "Keep a memory of up to 1,000 characters and a one-line source of up to 160 characters."
            case .invalidFile: "Personal memory couldn’t be read safely. The existing file has been left in place."
            case .unsupportedVersion: "This personal memory file was created by a newer version of br0."
            case .limitReached: "You can keep 200 personal memories. Remove one before adding another."
            case .changed: "This memory changed or was deleted. Reload personal memory before editing it."
            }
        }
    }
}
