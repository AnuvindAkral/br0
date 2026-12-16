import Darwin
import Foundation

struct MeetingCheckpoint: Codable, Equatable {
    struct Action: Codable, Equatable {
        let id: UUID
        let task: String
        let owner: String
        let deadline: String
        let evidence: String
        let status: String

        init(_ item: ActionItem) {
            id = item.id
            task = item.task
            owner = item.owner
            deadline = item.deadline
            evidence = item.evidence
            status = item.status
        }

        var item: ActionItem {
            ActionItem(id: id, task: task, owner: owner, deadline: deadline, evidence: evidence, status: status)
        }
    }

    let id: UUID
    let recordingName: String
    let title: String
    let startTime: Date
    let notes: String
    let language: String
    let actions: [Action]
    let scratchpad: String

    var notesFilename: String { "meeting-\(id.uuidString).md" }
    var actionItems: [ActionItem] { actions.map(\.item) }
}

enum MeetingCheckpointError: LocalizedError, Equatable {
    case invalidRecording, unreadable, tooLarge, stagingFailed, notesUnavailable, followUpsUnavailable, cleanupUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidRecording: "The recovery recording could not be verified."
        case .unreadable: "The saved meeting checkpoint could not be read."
        case .tooLarge: "The meeting is too large to keep a recovery checkpoint."
        case .stagingFailed: "The meeting checkpoint could not be saved."
        case .notesUnavailable: "The meeting notes could not be saved."
        case .followUpsUnavailable: "Notes are in History. Follow-ups could not be saved."
        case .cleanupUnavailable: "The saved meeting’s recovery files could not be cleaned up."
        }
    }
}

@MainActor
struct MeetingCheckpointStore {
    static let directoryName = "MeetingCheckpoints"
    private static let maximumBytes = 8 * 1024 * 1024
    private static let maximumActions = 4096

    private struct Document: Codable {
        let version: Int
        let checkpoint: MeetingCheckpoint
        // Only a marked checkpoint may be discarded after its audio has gone away.
        var committed: Bool
    }

    let root: URL
    private var recovery: URL { root.appendingPathComponent("Recovery", isDirectory: true) }
    private var checkpoints: URL { root.appendingPathComponent(Self.directoryName, isDirectory: true) }

    func load(for recording: URL) throws -> MeetingCheckpoint? {
        let name = try recordingName(for: recording)
        return try read(name)?.checkpoint
    }

    func stage(for recording: URL, title: String, startTime: Date, notes: String, language: String,
               actions: [ActionItem], scratchpad: String) throws -> MeetingCheckpoint {
        let name = try recordingName(for: recording)
        if let existing = try read(name) { return existing.checkpoint }
        guard notes.utf8.count <= Self.maximumBytes, actions.count <= Self.maximumActions,
              scratchpad.utf8.count <= 64_000 else { throw MeetingCheckpointError.tooLarge }
        let checkpoint = MeetingCheckpoint(id: UUID(), recordingName: name, title: title, startTime: startTime,
                                           notes: notes, language: language, actions: actions.map(MeetingCheckpoint.Action.init),
                                           scratchpad: scratchpad)
        let document = Document(version: 1, checkpoint: checkpoint, committed: false)
        do {
            if try write(document, replacing: false) { return checkpoint }
            guard let existing = try read(name) else { throw MeetingCheckpointError.stagingFailed }
            return existing.checkpoint
        } catch let error as MeetingCheckpointError {
            throw error
        } catch {
            throw MeetingCheckpointError.stagingFailed
        }
    }

    // The JSON remains available across either write failing, including a crash between them.
    func commit(_ checkpoint: MeetingCheckpoint, database: SQLiteStore) throws {
        guard let document = try read(checkpoint.recordingName), document.checkpoint == checkpoint else {
            throw MeetingCheckpointError.unreadable
        }
        do {
            let notesURL = root.appendingPathComponent(checkpoint.notesFilename)
            if let attributes = try attributes(at: notesURL) {
                guard attributes[.type] as? FileAttributeType == .typeRegular else { throw MeetingCheckpointError.notesUnavailable }
            } else {
                // A concurrent replay may win this creation. Preserve the first complete file.
                try writeAtomically(Data(checkpoint.notes.utf8), to: notesURL, replacing: false)
            }
        } catch {
            throw MeetingCheckpointError.notesUnavailable
        }
        do {
            try database.saveMeetingAndActions(id: checkpoint.id.uuidString, title: checkpoint.title,
                                               startTime: checkpoint.startTime, audioFile: nil,
                                               transcriptFile: nil, notesFile: checkpoint.notesFilename,
                                               language: checkpoint.language, actions: checkpoint.actionItems,
                                               preserveExisting: true)
        } catch {
            throw MeetingCheckpointError.followUpsUnavailable
        }
    }

    // Call only after commit succeeds. Mark the checkpoint before removing its recovery audio.
    func finish(_ checkpoint: MeetingCheckpoint, recording: URL, keepAudio: Bool = false) throws {
        do {
            let name = try recordingName(for: recording)
            guard name == checkpoint.recordingName, var document = try read(name), document.checkpoint == checkpoint else {
                throw MeetingCheckpointError.cleanupUnavailable
            }
            if !document.committed {
                document.committed = true
                try write(document, replacing: true)
            }
            if keepAudio {
                let folder = try LocalStore(root: root).recordingsFolder()
                let destination = folder.appendingPathComponent(name)
                try FileManager.default.moveItem(at: recording, to: destination)
            } else {
                try FileManager.default.removeItem(at: recording)
            }
            try FileManager.default.removeItem(at: checkpointURL(for: name))
        } catch {
            throw MeetingCheckpointError.cleanupUnavailable
        }
    }

    // A crash after audio removal may leave a completed sidecar. Keep incomplete or unreadable entries.
    func reconcileOrphans() throws {
        guard try hasCheckpointDirectory() else { return }
        let files = try FileManager.default.contentsOfDirectory(at: checkpoints, includingPropertiesForKeys: nil,
                                                                options: [.skipsSubdirectoryDescendants])
        for file in files {
            if file.lastPathComponent.hasPrefix(".meeting-write-"),
               UUID(uuidString: String(file.lastPathComponent.dropFirst(".meeting-write-".count))) != nil,
               let values = try attributes(at: file), values[.type] as? FileAttributeType == .typeRegular,
               let modified = values[.modificationDate] as? Date, Date().timeIntervalSince(modified) > 86_400 {
                try FileManager.default.removeItem(at: file)
                continue
            }
            guard file.pathExtension == "json" else { continue }
            let name = file.deletingPathExtension().lastPathComponent
            guard Self.validRecordingName(name),
                  try attributes(at: recovery.appendingPathComponent(name)) == nil,
                  let document = try? read(name), document.committed,
                  try attributes(at: root.appendingPathComponent(document.checkpoint.notesFilename))?[.type] as? FileAttributeType == .typeRegular else {
                continue
            }
            try FileManager.default.removeItem(at: file)
        }
    }

    private func recordingName(for recording: URL) throws -> String {
        let name = recording.lastPathComponent
        guard Self.validRecordingName(name),
              recording.deletingLastPathComponent().resolvingSymlinksInPath().path == recovery.resolvingSymlinksInPath().path,
              try attributes(at: recovery)?[.type] as? FileAttributeType == .typeDirectory,
              try attributes(at: recording)?[.type] as? FileAttributeType == .typeRegular else {
            throw MeetingCheckpointError.invalidRecording
        }
        return name
    }

    private static func validRecordingName(_ name: String) -> Bool {
        let patterns = [("meeting-", ".wav"), ("system-", ".wav"), ("system-", ".m4a"),
                        ("system-", "-mac.wav"), ("meeting-", "-mic.wav")]
        for (prefix, suffix) in patterns where name.hasPrefix(prefix) && name.hasSuffix(suffix) {
            if UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))) != nil { return true }
        }
        return false
    }

    private func checkpointURL(for name: String) -> URL {
        checkpoints.appendingPathComponent(name).appendingPathExtension("json")
    }

    private func read(_ name: String) throws -> Document? {
        do {
            guard Self.validRecordingName(name) else { throw MeetingCheckpointError.unreadable }
            guard try hasCheckpointDirectory() else { return nil }
            let url = checkpointURL(for: name)
            guard let attributes = try attributes(at: url) else { return nil }
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let size = (attributes[.size] as? NSNumber)?.intValue, size <= Self.maximumBytes else {
                throw MeetingCheckpointError.unreadable
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: Self.maximumBytes + 1) ?? Data()
            guard data.count <= Self.maximumBytes else { throw MeetingCheckpointError.unreadable }
            let document = try JSONDecoder().decode(Document.self, from: data)
            let checkpoint = document.checkpoint
            guard document.version == 1, checkpoint.recordingName == name,
                  checkpoint.startTime.timeIntervalSinceReferenceDate.isFinite,
                  checkpoint.actions.count <= Self.maximumActions,
                  Set(checkpoint.actions.map(\.id)).count == checkpoint.actions.count else {
                throw MeetingCheckpointError.unreadable
            }
            return document
        } catch {
            throw MeetingCheckpointError.unreadable
        }
    }

    private func hasCheckpointDirectory() throws -> Bool {
        guard let attributes = try attributes(at: checkpoints) else { return false }
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { throw MeetingCheckpointError.unreadable }
        return true
    }

    private func attributes(at url: URL) throws -> [FileAttributeKey: Any]? {
        do {
            return try FileManager.default.attributesOfItem(atPath: url.path)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    @discardableResult
    private func write(_ document: Document, replacing: Bool) throws -> Bool {
        let data = try JSONEncoder().encode(document)
        guard data.count <= Self.maximumBytes else { throw MeetingCheckpointError.tooLarge }
        if try !hasCheckpointDirectory() {
            try FileManager.default.createDirectory(at: checkpoints, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            guard try hasCheckpointDirectory() else { throw MeetingCheckpointError.stagingFailed }
        }
        return try writeAtomically(data, to: checkpointURL(for: document.checkpoint.recordingName), replacing: replacing)
    }

    @discardableResult
    private func writeAtomically(_ data: Data, to url: URL, replacing: Bool) throws -> Bool {
        let temporary = checkpoints.appendingPathComponent(".meeting-write-\(UUID().uuidString)")
        let fm = FileManager.default
        guard fm.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? fm.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        try handle.synchronize()
        if replacing {
            guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
            return true
        }
        if renamex_np(temporary.path, url.path, UInt32(RENAME_EXCL)) == 0 { return true }
        if errno == EEXIST { return false }
        throw CocoaError(.fileWriteUnknown)
    }
}
