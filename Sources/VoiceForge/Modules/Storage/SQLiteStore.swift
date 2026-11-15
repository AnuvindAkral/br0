import Foundation
import SQLite3

// MARK: - SQLite storage for structured records

final class SQLiteStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let path: URL

    static let shared = SQLiteStore()

    private init() {
        let appDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let speakezDir = appDir.appendingPathComponent("SpeakEZ", isDirectory: true)
        try? FileManager.default.createDirectory(at: speakezDir, withIntermediateDirectories: true)
        self.path = speakezDir.appendingPathComponent("speakez.db")
        open()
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
            db = nil
        }
    }

    private func createTables() {
        guard let db = db else { return }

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

    // MARK: - Meetings

    func insertMeeting(id: String, title: String, startTime: Date, endTime: Date? = nil,
                       audioFile: String?, transcriptFile: String?, notesFile: String?,
                       language: String?) {
        guard let db = db else { return }
        let sql = "INSERT OR REPLACE INTO meetings (id, title, start_time, end_time, audio_file, transcript_file, notes_file, language, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, (id as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_bind_text(stmt, 2, (title as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_bind_text(stmt, 3, (iso8601(startTime) as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if let endTime = endTime {
                sqlite3_bind_text(stmt, 4, (iso8601(endTime) as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 4)
            }
            if let audioFile = audioFile {
                sqlite3_bind_text(stmt, 5, (audioFile as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 5)
            }
            if let transcriptFile = transcriptFile {
                sqlite3_bind_text(stmt, 6, (transcriptFile as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 6)
            }
            if let notesFile = notesFile {
                sqlite3_bind_text(stmt, 7, (notesFile as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 7)
            }
            if let language = language {
                sqlite3_bind_text(stmt, 8, (language as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 8)
            }
            sqlite3_bind_text(stmt, 9, (iso8601(Date()) as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) != SQLITE_DONE {
                print("SpeakEZ: Failed to insert meeting")
            }
            sqlite3_finalize(stmt)
        }
    }

    func insertAction(id: String, meetingId: String?, task: String, owner: String?,
                      deadline: String?, evidence: String?, status: String?, draft: String?) {
        guard let db = db else { return }
        let sql = "INSERT OR REPLACE INTO actions (id, meeting_id, task, owner, deadline, evidence, status, draft, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, (id as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if let meetingId = meetingId {
                sqlite3_bind_text(stmt, 2, (meetingId as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 2)
            }
            sqlite3_bind_text(stmt, 3, (task as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if let owner = owner {
                sqlite3_bind_text(stmt, 4, (owner as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 4)
            }
            if let deadline = deadline {
                sqlite3_bind_text(stmt, 5, (deadline as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 5)
            }
            if let evidence = evidence {
                sqlite3_bind_text(stmt, 6, (evidence as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 6)
            }
            if let status = status {
                sqlite3_bind_text(stmt, 7, (status as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 7)
            }
            if let draft = draft {
                sqlite3_bind_text(stmt, 8, (draft as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            } else {
                sqlite3_bind_null(stmt, 8)
            }
            sqlite3_bind_text(stmt, 9, (iso8601(Date()) as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) != SQLITE_DONE {
                print("SpeakEZ: Failed to insert action")
            }
            sqlite3_finalize(stmt)
        }
    }

    func listActions() -> [ActionRecord] {
        guard let db = db else { return [] }
        var result: [ActionRecord] = []
        let sql = "SELECT id, meeting_id, task, owner, deadline, evidence, status, draft, created_at FROM actions ORDER BY created_at DESC;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                result.append(ActionRecord(
                    id: String(cString: sqlite3_column_text(stmt, 0)),
                    meetingId: sqlite3_column_text(stmt, 1).map { String(cString: $0) },
                    task: String(cString: sqlite3_column_text(stmt, 2)),
                    owner: sqlite3_column_text(stmt, 3).map { String(cString: $0) },
                    deadline: sqlite3_column_text(stmt, 4).map { String(cString: $0) },
                    evidence: sqlite3_column_text(stmt, 5).map { String(cString: $0) },
                    status: sqlite3_column_text(stmt, 6).map { String(cString: $0) },
                    draft: sqlite3_column_text(stmt, 7).map { String(cString: $0) },
                    createdAt: String(cString: sqlite3_column_text(stmt, 8))
                ))
            }
        }
        sqlite3_finalize(stmt)
        return result
    }

    func updateActionStatus(id: String, status: String) {
        guard let db = db else { return }
        let sql = "UPDATE actions SET status = ? WHERE id = ?;"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, (status as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            sqlite3_bind_text(stmt, 2, (id as NSString).utf8String, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            if sqlite3_step(stmt) != SQLITE_DONE {
                print("SpeakEZ: Failed to update action status")
            }
            sqlite3_finalize(stmt)
        }
    }
}

private func iso8601(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
}

struct ActionRecord {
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
