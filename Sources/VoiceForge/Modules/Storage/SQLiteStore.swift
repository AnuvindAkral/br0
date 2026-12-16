import Foundation
import SQLite3

// MARK: - SQLite storage for structured records

@MainActor
final class SQLiteStore {
    nonisolated(unsafe) private var db: OpaquePointer?
    private let path: URL

    static let shared = SQLiteStore()

    init(path: URL = LocalStore.shared.root.appendingPathComponent("speakez.db")) {
        try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.deletingLastPathComponent().path)
        self.path = path
        open()
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
        createTables()
    }

    deinit {
        if let db = db {
            sqlite3_close(db)
        }
    }

    private func open() {
        if sqlite3_open(path.path, &db) != SQLITE_OK {
            print("SpeakEZ: Failed to open database at \(path.path)")
            if let db { sqlite3_close(db) }
            db = nil
        }
    }

    private func createTables() {
        guard db != nil else { return }

        let meetingsSQL = """
        CREATE TABLE IF NOT EXISTS meetings (
            id TEXT PRIMARY KEY,
            title TEXT,
            start_time TEXT,
            end_time TEXT,
            audio_file TEXT,
            transcript_file TEXT,
            notes_file TEXT,
            language TEXT,
            created_at TEXT
        );
        """
        let actionsSQL = """
        CREATE TABLE IF NOT EXISTS actions (
            id TEXT PRIMARY KEY,
            meeting_id TEXT,
            task TEXT,
            owner TEXT,
            deadline TEXT,
            evidence TEXT,
            status TEXT,
            draft TEXT,
            created_at TEXT,
            FOREIGN KEY(meeting_id) REFERENCES meetings(id)
        );
        """
        let transcriptsSQL = """
        CREATE TABLE IF NOT EXISTS transcripts (
            id TEXT PRIMARY KEY,
            meeting_id TEXT,
            content TEXT,
            raw_content TEXT,
            language TEXT,
            duration_seconds REAL,
            created_at TEXT,
            FOREIGN KEY(meeting_id) REFERENCES meetings(id)
        );
        """

        exec(meetingsSQL)
        exec(actionsSQL)
        exec(transcriptsSQL)
    }

    private func exec(_ sql: String) {
        guard let db = db else { return }
        var errMsg: UnsafeMutablePointer<Int8>? = nil
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            if let errMsg = errMsg {
                let msg = String(cString: errMsg)
                sqlite3_free(errMsg)
                print("SpeakEZ: SQL error: \(msg)")
            }
        }
    }

    func deleteAll() throws {
        guard let db else { throw storageError("Couldn’t open the local database.") }
        let sql = "PRAGMA secure_delete=ON; BEGIN; DELETE FROM actions; DELETE FROM transcripts; DELETE FROM meetings; COMMIT;"
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            let detail = String(cString: sqlite3_errmsg(db))
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            throw storageError(detail)
        }
    }

    func backupIfPresent(to url: URL) throws {
        guard let db else { throw storageError("Couldn’t open the local database.") }
        var destination: OpaquePointer?
        let openResult = sqlite3_open(url.path, &destination)
        defer { sqlite3_close(destination) }
        guard openResult == SQLITE_OK, let destination,
              let copy = sqlite3_backup_init(destination, "main", db, "main") else {
            throw storageError("Couldn’t create the database export.")
        }
        let result = sqlite3_backup_step(copy, -1)
        let finish = sqlite3_backup_finish(copy)
        guard result == SQLITE_DONE, finish == SQLITE_OK else {
            throw storageError("Couldn’t complete the database export.")
        }
    }

    private func storageError(_ message: String) -> NSError {
        NSError(domain: "SpeakEZ.Storage", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - Meetings

    func saveMeetingAndActions(id: String, title: String, startTime: Date, endTime: Date? = nil,
                               audioFile: String?, transcriptFile: String?, notesFile: String?,
                               language: String?, actions: [ActionItem], preserveExisting: Bool = false) throws {
        guard let db else { throw storageError("Couldn’t open the local database.") }
        try executeChecked("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try insertMeetingChecked(id: id, title: title, startTime: startTime, endTime: endTime,
                                     audioFile: audioFile, transcriptFile: transcriptFile,
                                     notesFile: notesFile, language: language, preserveExisting: preserveExisting)
            for item in actions {
                try insertActionChecked(id: item.id.uuidString, meetingId: id, task: item.task,
                                        owner: item.owner, deadline: item.deadline, evidence: item.evidence,
                                        status: item.status, draft: nil, preserveExisting: preserveExisting)
            }
            try executeChecked("COMMIT;")
        } catch {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            throw error
        }
    }

    func insertMeeting(id: String, title: String, startTime: Date, endTime: Date? = nil,
                       audioFile: String?, transcriptFile: String?, notesFile: String?,
                       language: String?) {
        do {
            try insertMeetingChecked(id: id, title: title, startTime: startTime, endTime: endTime,
                                     audioFile: audioFile, transcriptFile: transcriptFile,
                                     notesFile: notesFile, language: language)
        } catch {
            print("SpeakEZ: Failed to insert meeting: \(error.localizedDescription)")
        }
    }

    private func insertMeetingChecked(id: String, title: String, startTime: Date, endTime: Date?,
                                      audioFile: String?, transcriptFile: String?, notesFile: String?,
                                      language: String?, preserveExisting: Bool = false) throws {
        let command = preserveExisting ? "INSERT" : "INSERT OR REPLACE"
        let values = preserveExisting ? "SELECT ?, ?, ?, ?, ?, ?, ?, ?, ? WHERE NOT EXISTS (SELECT 1 FROM meetings WHERE id = ?);"
            : "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"
        let sql = "\(command) INTO meetings (id, title, start_time, end_time, audio_file, transcript_file, notes_file, language, created_at) \(values)"
        try insertChecked(sql, values: [id, title, iso8601(startTime), endTime.map(iso8601),
                                        audioFile, transcriptFile, notesFile, language, iso8601(Date())] + (preserveExisting ? [id] : []))
    }

    func trackPersonalTask(_ text: String) throws -> String {
        let task = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty, task.count <= 500, !task.contains("\0") else { throw storageError("Enter 1–500 characters.") }
        let id = UUID().uuidString
        try insertActionChecked(id: id, meetingId: nil, task: task, owner: "Me",
                                deadline: ActionIntelligenceEngine.extractDeadline(task.lowercased()),
                                evidence: task, status: ActionRecord.State.tracked.rawValue, draft: nil)
        return id
    }

    func insertAction(id: String, meetingId: String?, task: String, owner: String?,
                      deadline: String?, evidence: String?, status: String?, draft: String?) {
        do {
            try insertActionChecked(id: id, meetingId: meetingId, task: task, owner: owner,
                                    deadline: deadline, evidence: evidence, status: status, draft: draft)
        } catch {
            print("SpeakEZ: Failed to insert action: \(error.localizedDescription)")
        }
    }

    private func insertActionChecked(id: String, meetingId: String?, task: String, owner: String?,
                                     deadline: String?, evidence: String?, status: String?, draft: String?,
                                     preserveExisting: Bool = false) throws {
        let command = preserveExisting ? "INSERT" : "INSERT OR REPLACE"
        let values = preserveExisting ? "SELECT ?, ?, ?, ?, ?, ?, ?, ?, ? WHERE NOT EXISTS (SELECT 1 FROM actions WHERE id = ?);"
            : "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"
        let sql = "\(command) INTO actions (id, meeting_id, task, owner, deadline, evidence, status, draft, created_at) \(values)"
        try insertChecked(sql, values: [id, meetingId, task, owner, deadline, evidence, status, draft, iso8601(Date())]
                          + (preserveExisting ? [id] : []))
    }

    private func executeChecked(_ sql: String) throws {
        guard let db else { throw storageError("Couldn’t open the local database.") }
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw storageError(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func insertChecked(_ sql: String, values: [String?]) throws {
        guard let db else { throw storageError("Couldn’t open the local database.") }
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK else { throw storageError(String(cString: sqlite3_errmsg(db))) }
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            let bound: Int32
            if let value {
                bound = sqlite3_bind_text(statement, position, (value as NSString).utf8String, -1,
                                          unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                bound = sqlite3_bind_null(statement, position)
            }
            guard bound == SQLITE_OK else { throw storageError(String(cString: sqlite3_errmsg(db))) }
        }
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw storageError(String(cString: sqlite3_errmsg(db)))
        }
    }

    func listActions() -> [ActionRecord] {
        (try? listActionsChecked()) ?? []
    }

    func listActionsChecked() throws -> [ActionRecord] {
        guard let db = db else { throw storageError("Couldn’t open saved follow-ups.") }
        var result: [ActionRecord] = []
        let sql = "SELECT id, meeting_id, task, owner, deadline, evidence, status, draft, created_at FROM actions ORDER BY created_at DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw storageError("Couldn’t read saved follow-ups.")
        }
        defer { sqlite3_finalize(stmt) }
        var step = sqlite3_step(stmt)
        while step == SQLITE_ROW {
            defer { step = sqlite3_step(stmt) }
            guard let id = sqlite3_column_text(stmt, 0), let task = sqlite3_column_text(stmt, 2) else {
                throw storageError("A saved follow-up is incomplete. The list couldn’t be read safely.")
            }
            result.append(ActionRecord(
                    id: String(cString: id),
                    meetingId: sqlite3_column_text(stmt, 1).map { String(cString: $0) },
                    task: String(cString: task),
                    owner: sqlite3_column_text(stmt, 3).map { String(cString: $0) },
                    deadline: sqlite3_column_text(stmt, 4).map { String(cString: $0) },
                    evidence: sqlite3_column_text(stmt, 5).map { String(cString: $0) },
                    status: sqlite3_column_text(stmt, 6).map { String(cString: $0) },
                    draft: sqlite3_column_text(stmt, 7).map { String(cString: $0) },
                    createdAt: sqlite3_column_text(stmt, 8).map { String(cString: $0) } ?? ""
            ))
        }
        guard step == SQLITE_DONE else { throw storageError("Couldn’t finish reading saved follow-ups.") }
        return result
    }

    func updateActionStatus(id: String, status: ActionRecord.State) throws {
        guard let db else { throw storageError("Couldn’t open the local database.") }
        let sql = "UPDATE actions SET status = ? WHERE id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw storageError("Couldn’t prepare the follow-up update.")
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (status.rawValue as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(stmt, 2, (id as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(stmt) == SQLITE_DONE, sqlite3_changes(db) == 1 else {
            throw storageError("The follow-up could not be saved.")
        }
    }
}

private func iso8601(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
}

struct ActionRecord: Identifiable {
    enum State: String { case identified, tracked, done }
    var state: State {
        State(rawValue: status ?? "") ?? .identified
    }
    let id: String
    let meetingId: String?
    let task: String
    let owner: String?
    let deadline: String?
    let evidence: String?
    let status: String?
    let draft: String?
    let createdAt: String
}
