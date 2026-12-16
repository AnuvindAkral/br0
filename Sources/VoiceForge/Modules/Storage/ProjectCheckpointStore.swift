import Foundation

struct ProjectCheckpoint: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var leftOff: String
    var nextAction: String
    var updatedAt: Date

    var sourceText: String {
        """
        Project: \(name)
        Last saved: \(updatedAt.formatted(date: .abbreviated, time: .shortened))

        Where I left off
        \(leftOff)

        Next action
        \(nextAction)
        """
    }
}

@MainActor
struct ProjectCheckpointStore {
    static let directoryName = "Projects"
    static let nameLimit = 100
    static let noteLimit = 2_500

    let root: URL

    private var directory: URL { root.appendingPathComponent(Self.directoryName, isDirectory: true) }
    private var file: URL { directory.appendingPathComponent("checkpoints.json") }

    func load() throws -> [ProjectCheckpoint] {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
        let checkpoints = try JSONDecoder().decode([ProjectCheckpoint].self, from: data)
        guard Set(checkpoints.map(\.id)).count == checkpoints.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return checkpoints.sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ checkpoint: ProjectCheckpoint, replacing previous: ProjectCheckpoint?) throws -> [ProjectCheckpoint] {
        var updated = checkpoint
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.leftOff = updated.leftOff.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.nextAction = updated.nextAction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.name.isEmpty, !updated.leftOff.isEmpty, !updated.nextAction.isEmpty,
              updated.name.count <= Self.nameLimit, updated.leftOff.count <= Self.noteLimit,
              updated.nextAction.count <= Self.noteLimit else { throw StoreError.invalidFields }

        var checkpoints = try load()
        let current = checkpoints.first { $0.id == updated.id }
        guard current == previous else { throw StoreError.changed }
        updated.updatedAt = Date()
        checkpoints.removeAll { $0.id == updated.id }
        checkpoints.insert(updated, at: 0)
        try persist(checkpoints)
        return checkpoints
    }

    func delete(_ checkpoint: ProjectCheckpoint) throws -> [ProjectCheckpoint] {
        var checkpoints = try load()
        guard checkpoints.first(where: { $0.id == checkpoint.id }) == checkpoint else { throw StoreError.changed }
        checkpoints.removeAll { $0.id == checkpoint.id }
        try persist(checkpoints)
        return checkpoints
    }

    private func persist(_ checkpoints: [ProjectCheckpoint]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(checkpoints)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: .atomic)
    }

    enum StoreError: LocalizedError {
        case invalidFields, changed

        var errorDescription: String? {
            switch self {
            case .invalidFields: "Enter a project name, where you left off, and a next action within the field limits."
            case .changed: "This checkpoint changed or was deleted. Reopen Projects to get the current version."
            }
        }
    }
}
