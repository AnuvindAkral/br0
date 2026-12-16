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

/// The state of a project memory passage — whether it was kept, edited, or forgotten.
enum MemoryState: String, Codable, Sendable {
    case kept      = "kept"       ///< User kept the passage as-is
    case edited    = "edited"     ///< User edited the passage
    case forgotten = "forgotten"  ///< User chose to forget this passage
}

/// A project memory passage with Keep/Edit/Forget state and evidence tracking.
struct ProjectMemory: Codable, Equatable, Identifiable, Sendable {
    /// Links to the original personal memory if this is a correction/ edit
    let originalID: UUID?
    /// The state of this memory passage
    let state: MemoryState
    /// Optional evidence range from the original source (e.g., "characters 100-250")
    let evidenceRange: String?
    /// If this is an edit, which original passage it corrects
    let correctionOf: UUID?
    /// When this passage was corrected/changed
    let correctionAt: Date?
    /// Why the user kept or edited this (free text, optional)
    let keepReason: String?

    let id: UUID
    let text: String
    let sourceLabel: String
    let createdAt: Date
    let updatedAt: Date
    let confirmation: PersonalMemory.Confirmation

    var sourceText: String {
        """
        Project memory passage
        State: \(state.rawValue)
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
    static let projectLimit = 100
    static let fileSizeLimit = 2 * 1_024 * 1_024

    let root: URL
    var directory: URL { root.appendingPathComponent("Library", isDirectory: true) }
    var fileURL: URL { directory.appendingPathComponent("PersonalMemory.json") }

    init(root: URL = LocalStore.shared.root) { self.root = root }

    private struct PersonalDocument: Codable {
        let version: Int
        let entries: [PersonalMemory]
    }

    private struct ProjectDocument: Codable {
        let version: Int
        let entries: [ProjectMemory]
    }

    func loadPersonal() throws -> [PersonalMemory] {
        try validateDirectories()
        guard let attributes = try attributes(fileURL) else { return [] }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber,
              size.int64Value <= Int64(Self.fileSizeLimit) else { throw StoreError.invalidFile }
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.fileSizeLimit + 1) ?? Data()
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let document = try JSONDecoder().decode(PersonalDocument.self, from: data)
        guard document.version == 1 else { throw StoreError.unsupportedVersion }
        try validatePersonal(document.entries)
        return document.entries.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func loadProject() throws -> [ProjectMemory] {
        let projectURL = directory.appendingPathComponent("ProjectMemory.json")
        guard FileManager.default.fileExists(atPath: projectURL.path) else { return [] }
        guard let attributes = try attributes(projectURL) else { return [] }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber,
              size.int64Value <= Int64(Self.fileSizeLimit) else { throw StoreError.invalidFile }
        let handle = try FileHandle(forReadingFrom: projectURL)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.fileSizeLimit + 1) ?? Data()
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let document = try JSONDecoder().decode(ProjectDocument.self, from: data)
        guard document.version == 1 else { throw StoreError.unsupportedVersion }
        try validateProject(document.entries)
        return document.entries.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    func searchPersonal(_ query: String) throws -> [PersonalMemory] {
        let terms = query.prefix(1_000).split(whereSeparator: \.isWhitespace).map(String.init)
        return try loadPersonal().filter { entry in
            terms.allSatisfy { term in
                (entry.text + " " + entry.sourceLabel).range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    func searchProject(_ query: String) throws -> [ProjectMemory] {
        let terms = query.prefix(1_000).split(whereSeparator: \.isWhitespace).map(String.init)
        return try loadProject().filter { entry in
            terms.allSatisfy { term in
                (entry.text + " " + entry.sourceLabel).range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    /// Save a personal memory (existing behavior, unchanged).
    @discardableResult
    func savePersonal(text: String, sourceLabel: String, replacing previous: PersonalMemory? = nil) throws -> PersonalMemory {
        let cleanedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSource = sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedText.isEmpty, cleanedText.count <= Self.textLimit,
              !cleanedSource.isEmpty, cleanedSource.count <= Self.sourceLabelLimit,
              cleanedSource.rangeOfCharacter(from: .newlines) == nil else { throw StoreError.invalidFields }
        var entries = try loadPersonal()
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
        try persistPersonal(entries)
        return saved
    }

    /// Save a project memory with Keep/Edit/Forget state.
    /// - Parameters:
    ///   - text: The passage text
    ///   - sourceLabel: Source identification (e.g., app name, meeting label)
    ///   - state: Keep, Edit, or Forget
    ///   - originalID: If editing, links to the original ProjectMemory ID
    ///   - evidenceRange: Optional range from original source (e.g., "chars 50-150")
    ///   - correctionOf: If editing, which original passage this corrects
    ///   - correctionAt: When the correction happened
    ///   - keepReason: Why the user kept/edited this (free text)
    /// - Returns: The saved ProjectMemory
    @discardableResult
    func saveProject(text: String, sourceLabel: String, state: MemoryState,
                     originalID: UUID? = nil, evidenceRange: String? = nil,
                     correctionOf: UUID? = nil, correctionAt: Date? = nil,
                     keepReason: String? = nil) throws -> ProjectMemory {
        guard !text.isEmpty, text.count <= Self.textLimit,
              !sourceLabel.isEmpty, sourceLabel.count <= Self.sourceLabelLimit,
              sourceLabel.rangeOfCharacter(from: .newlines) == nil else { throw StoreError.invalidFields }

        var entries = try loadProject()

        // Enforce project memory limit
        if entries.count >= Self.projectLimit {
            throw StoreError.limitReached
        }

        // If this is an edit, validate the original exists
        if let correctionOf, correctionOf != originalID {
            guard entries.first(where: { $0.id == correctionOf }) != nil else {
                throw StoreError.changed
            }
        }

        let now = Date()
        let saved = ProjectMemory(
            id: originalID ?? UUID(),
            text: text,
            sourceLabel: sourceLabel,
            createdAt: originalID.map { _ in try? loadProject().first(where: { $0.id == $0.id })?.createdAt ?? now } ?? now,
            updatedAt: now,
            confirmation: .userConfirmed,
            originalID: originalID,
            state: state,
            evidenceRange: evidenceRange,
            correctionOf: correctionOf,
            correctionAt: correctionAt,
            keepReason: keepReason
        )

        // If this is a keep/edit of existing, remove the old entry; if forget, also remove or mark
        if let originalID = originalID {
            entries.removeAll { $0.id == originalID }
        }
        // For forget state, we can either remove or keep marked-as-forgotten
        // Here we remove for simplicity; the UI can show forgotten separately
        if state == .forgotten {
            // Remove the original if it exists
            entries.removeAll { $0.id == saved.id }
        }
        entries.insert(saved, at: 0)
        try persistProject(entries)
        return saved
    }

    /// Edit a project memory — user modifies the text, saves as .edited
    /// - Parameters:
    ///   - newText: The edited passage text
    ///   - originalID: The ProjectMemory being edited
    ///   - keepReason: Why the user edited this
    func editProject(newText: String, originalID: UUID, keepReason: String?) throws {
        var entries = try loadProject()
        guard let index = entries.firstIndex(where: { $0.id == originalID }) else { throw StoreError.changed }

        // Cap the new text length
        let cappedText = newText.count <= Self.textLimit ? newText : String(newText.prefix(Self.textLimit))

        entries[index].text = cappedText
        entries[index].updatedAt = Date()
        entries[index].state = .edited
        entries[index].correctionAt = Date()
        entries[index].keepReason = keepReason

        try persistProject(entries)
    }

    /// Forget a project memory — mark as forgotten, remove from active view
    func forgetProject(_ memory: ProjectMemory) throws {
        var entries = try loadProject()
        entries.removeAll { $0.id == memory.id }
        // Also remove any personal memory that was derived from this
        try? deletePersonal(memory.id)  // deletePersonal will be added below
        try persistProject(entries)
    }

    /// Delete a personal memory (helper for forget flow)
    func deletePersonal(_ id: UUID) throws {
        var entries = try loadPersonal()
        guard entries.first(where: { $0.id == id }) != nil else { throw StoreError.changed }
        entries.removeAll { $0.id == id }
        try persistPersonal(entries)
    }

    /// Remove a personal memory by ID
    @discardableResult
    func removePersonal(_ memory: PersonalMemory) throws -> PersonalMemory {
        var entries = try loadPersonal()
        guard entries.first(where: { $0.id == memory.id }) == memory else { throw StoreError.changed }
        entries.removeAll { $0.id == memory.id }
        try persistPersonal(entries)
        return memory
    }

    // MARK: - Personal Persistence (unchanged core)

    func loadPersonalFromFile() throws -> [PersonalMemory] {
        // Same as loadPersonal() - kept for backward compat
        return try loadPersonal()
    }

    // MARK: - Project Persistence

    private func persistPersonal(_ entries: [PersonalMemory]) throws {
        try validatePersonal(entries)
        try validateDirectories()
        if let existing = try attributes(fileURL), existing[.type] as? FileAttributeType != .typeRegular {
            throw StoreError.invalidFile
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(PersonalDocument(version: 1, entries: entries))
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: fileURL, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    private func persistProject(_ entries: [ProjectMemory]) throws {
        try validateProject(entries)
        try validateDirectories()
        // Use a separate project file alongside personal memory
        let projectURL = directory.appendingPathComponent("ProjectMemory.json")
        if let existing = try attributes(projectURL), existing[.type] as? FileAttributeType != .typeRegular {
            throw StoreError.invalidFile
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(ProjectDocument(version: 1, entries: entries))
        guard data.count <= Self.fileSizeLimit else { throw StoreError.invalidFile }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: projectURL, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: projectURL.path)
    }

    private func validatePersonal(_ entries: [PersonalMemory]) throws {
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

    private func validateProject(_ entries: [ProjectMemory]) throws {
        guard entries.count <= Self.projectLimit else { throw StoreError.limitReached }
        guard Set(entries.map(\.id)).count == entries.count,
              entries.allSatisfy({
                  !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.count <= Self.textLimit
                  && !$0.sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  && $0.sourceLabel.count <= Self.sourceLabelLimit
                  && $0.sourceLabel.rangeOfCharacter(from: .newlines) == nil
                  && $0.createdAt.timeIntervalSinceReferenceDate.isFinite
                  && $0.updatedAt.timeIntervalSinceReferenceDate.isFinite
                  && $0.updatedAt >= $0.createdAt
                  && $0.state != nil
                  && $0.confirmation == .userConfirmed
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
            case .invalidFile: "Personal memory couldn't be read safely. The existing file has been left in place."
            case .unsupportedVersion: "This personal memory file was created by a newer version of br0."
            case .limitReached: "You can keep 200 personal memories. Remove one before adding another."
            case .changed: "This memory changed or was deleted. Reload personal memory before editing it."
            }
        }
    }
}
