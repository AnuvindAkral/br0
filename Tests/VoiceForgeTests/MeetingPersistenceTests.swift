import Foundation
import SQLite3
import Testing
@testable import VoiceForge

@Suite struct MeetingPersistenceTests {
    @MainActor @Test func savesMeetingAndLinkedFollowUpsTogether() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("fixture.db")
        let store = SQLiteStore(path: path)
        let action = ActionItem(task: "Send the proposal", owner: "Maya", deadline: "Friday",
                                evidence: "Maya will send the proposal by Friday", status: "identified")

        try store.saveMeetingAndActions(id: "meeting", title: "Client call", startTime: Date(),
                                        audioFile: nil, transcriptFile: nil, notesFile: "meeting.md",
                                        language: "en", actions: [action])

        let reopened = SQLiteStore(path: path)
        let saved = try #require(reopened.listActions().first)
        #expect(saved.id == action.id.uuidString)
        #expect(saved.meetingId == "meeting")
        #expect(saved.owner == "Maya")
        #expect(saved.deadline == "Friday")
        #expect(saved.evidence == action.evidence)
        #expect(try scalar("SELECT notes_file FROM meetings WHERE id = 'meeting';", at: path) == "meeting.md")
    }

    @MainActor @Test func actionFailureRollsBackMeetingAndEarlierActionsWhileKeepingRecoveryFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = LocalStore(root: folder)
        let audio = folder.appendingPathComponent("fixture.wav")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let audioData = Data([0x52, 0x49, 0x46, 0x46])
        try audioData.write(to: audio)
        let recovery = try files.keepRecording(audio, prefix: "meeting")
        let notes = "# Meeting notes\n\n## Source transcript\n\nPlease send the proposal.\n"
        try files.save(name: "meeting.md", content: notes)
        let path = folder.appendingPathComponent("fixture.db")
        let store = SQLiteStore(path: path)
        let original = ActionItem(task: "Original action", owner: "", deadline: "", evidence: "Original source", status: "identified")
        try store.saveMeetingAndActions(id: "meeting", title: "Original meeting", startTime: Date(),
                                        audioFile: nil, transcriptFile: nil, notesFile: "original.md",
                                        language: "en", actions: [original])
        try execute("""
            CREATE TRIGGER reject_action BEFORE INSERT ON actions
            WHEN NEW.task = 'Reject this action'
            BEGIN SELECT RAISE(ABORT, 'fixture action failure'); END;
            """, at: path)
        let first = ActionItem(task: "First new action", owner: "", deadline: "", evidence: "First source", status: "identified")
        let rejected = ActionItem(task: "Reject this action", owner: "", deadline: "", evidence: "Second source", status: "identified")

        #expect(throws: NSError.self) {
            try store.saveMeetingAndActions(id: "meeting", title: "Replacement meeting", startTime: Date(),
                                            audioFile: nil, transcriptFile: nil, notesFile: "meeting.md",
                                            language: "en", actions: [first, rejected])
        }

        #expect(try scalar("SELECT title FROM meetings WHERE id = 'meeting';", at: path) == "Original meeting")
        #expect(try scalar("SELECT notes_file FROM meetings WHERE id = 'meeting';", at: path) == "original.md")
        #expect(store.listActions().map(\.id) == [original.id.uuidString])
        #expect(try String(contentsOf: folder.appendingPathComponent("meeting.md"), encoding: .utf8) == notes)
        #expect(try Data(contentsOf: recovery) == audioData)
        #expect(files.recoveryEntries().map(\.lastPathComponent) == [recovery.lastPathComponent])

        try execute("DROP TRIGGER reject_action;", at: path)
        try store.saveMeetingAndActions(id: "retry", title: "Retry", startTime: Date(),
                                        audioFile: nil, transcriptFile: nil, notesFile: "meeting.md",
                                        language: "en", actions: [first])
        #expect(store.listActions().contains { $0.id == first.id.uuidString && $0.meetingId == "retry" })
    }

    @MainActor @Test func unavailableDatabaseThrowsInsteadOfReportingSuccess() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SQLiteStore(path: folder)

        #expect(throws: NSError.self) {
            try store.saveMeetingAndActions(id: "meeting", title: "Meeting", startTime: Date(),
                                            audioFile: nil, transcriptFile: nil, notesFile: "meeting.md",
                                            language: "en", actions: [])
        }
    }

    private func execute(_ sql: String, at path: URL) throws {
        var db: OpaquePointer?
        let opened = sqlite3_open(path.path, &db)
        defer { sqlite3_close(db) }
        guard opened == SQLITE_OK, let db else { throw failure("Couldn’t open the fixture database.") }
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw failure(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func scalar(_ sql: String, at path: URL) throws -> String? {
        var db: OpaquePointer?
        let opened = sqlite3_open_v2(path.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(db) }
        guard opened == SQLITE_OK, let db else { throw failure("Couldn’t read the fixture database.") }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else {
            throw failure(String(cString: sqlite3_errmsg(db)))
        }
        return sqlite3_column_text(statement, 0).map { String(cString: $0) }
    }

    private func failure(_ message: String) -> NSError {
        NSError(domain: "Saytuck.MeetingPersistenceTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
