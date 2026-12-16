import Foundation
import SQLite3
import Testing
@testable import VoiceForge

@MainActor
@Suite struct MeetingCheckpointTests {
    @Test func keptAudioMovesOnlyAfterCommitAndIsIncludedInDeletionAndExport() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let checkpoint = try fixture.stage(actions: [])
        try fixture.checkpoints.commit(checkpoint, database: fixture.database)
        try fixture.checkpoints.finish(checkpoint, recording: fixture.recording, keepAudio: true)
        let local = LocalStore(root: fixture.root)
        let archived = try local.recordingsFolder().appendingPathComponent(fixture.recording.lastPathComponent)
        #expect(try Data(contentsOf: archived) == fixture.audio)
        #expect(local.recoveryEntries().isEmpty)
        let exported = try local.export(to: fixture.root, database: fixture.database)
        try local.deleteAll()
        #expect(!FileManager.default.fileExists(atPath: archived.path))
        #expect(try Data(contentsOf: exported.appendingPathComponent("Recordings").appendingPathComponent(archived.lastPathComponent)) == fixture.audio)
    }

    @Test func exportedUnfinishedMeetingCanResumeAfterOriginalRecoveryIsDeleted() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let action = ActionItem(task: "Review the quote", owner: "Maya", deadline: "Friday",
                                evidence: "Maya will review the quote by Friday", status: "identified")
        let checkpoint = try fixture.stage(actions: [action])
        let exports = fixture.root.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: false)
        let local = LocalStore(root: fixture.root)
        let exportedRoot = try local.export(to: exports, database: fixture.database)
        let exportedRecording = exportedRoot.appendingPathComponent("Recovery", isDirectory: true)
            .appendingPathComponent(fixture.recording.lastPathComponent)

        // An export must retain generated work, not just audio that needs another model call.
        let exportedStore = MeetingCheckpointStore(root: exportedRoot)
        let saved = try exportedStore.load(for: exportedRecording)
        let exported = try #require(saved)
        #expect(exported == checkpoint) // Includes IDs, source notes, action evidence and scratchpad.
        #expect(try Data(contentsOf: exportedRecording) == fixture.audio)

        try local.deleteAll()
        #expect(!FileManager.default.fileExists(atPath: fixture.recording.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.checkpointURL.path))
        let exportedDatabase = SQLiteStore(path: exportedRoot.appendingPathComponent("speakez.db"))
        try exportedStore.commit(exported, database: exportedDatabase)
        try exportedStore.commit(exported, database: exportedDatabase)
        let actions = exportedDatabase.listActions()
        #expect(actions.map(\.id) == [action.id.uuidString])
        #expect(actions.map(\.meetingId) == [checkpoint.id.uuidString])
        #expect(try String(contentsOf: exportedRoot.appendingPathComponent(checkpoint.notesFilename), encoding: .utf8) == checkpoint.notes)
        try exportedStore.finish(exported, recording: exportedRecording)
        #expect(!FileManager.default.fileExists(atPath: exportedRecording.path))
        #expect(!FileManager.default.fileExists(atPath: exportedRoot.appendingPathComponent(MeetingCheckpointStore.directoryName)
            .appendingPathComponent(fixture.checkpointURL.lastPathComponent).path))
    }

    @Test func exportRejectsSymlinkedMeetingCheckpointsAndRemovesIncompleteExport() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.stage(actions: [])
        let checkpoints = fixture.checkpointURL.deletingLastPathComponent()
        let held = fixture.root.appendingPathComponent("held-checkpoints", isDirectory: true)
        try FileManager.default.moveItem(at: checkpoints, to: held)
        try FileManager.default.createSymbolicLink(at: checkpoints, withDestinationURL: held)
        let exports = fixture.root.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: false)

        #expect(throws: CocoaError(.fileReadCorruptFile)) {
            _ = try LocalStore(root: fixture.root).export(to: exports, database: fixture.database)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: exports.path).isEmpty)
        #expect(try Data(contentsOf: fixture.recording) == fixture.audio)
        #expect(FileManager.default.fileExists(atPath: held.appendingPathComponent(fixture.checkpointURL.lastPathComponent).path))
    }

    @Test func replaysAfterDatabaseFailureAndPreservesHumanEditsOnLaterReplay() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let first = ActionItem(task: "Send the proposal", owner: "Maya", deadline: "Friday",
                               evidence: "Maya will send the proposal by Friday", status: "identified")
        let second = ActionItem(task: "Review the quote", owner: "", deadline: "", evidence: "Please review the quote", status: "identified")
        let checkpoint = try fixture.stage(actions: [first, second])
        let saved = try fixture.checkpoints.load(for: fixture.recording)
        let loaded = try #require(saved)
        #expect(loaded == checkpoint)
        #expect(loaded.actionItems.map(\.id) == [first.id, second.id])
        #expect(loaded.scratchpad == "Send pricing options")
        let permissions = try FileManager.default.attributesOfItem(atPath: fixture.checkpointURL.path)[.posixPermissions] as? NSNumber
        #expect(permissions?.intValue == 0o600)

        try fixture.execute("""
            CREATE TRIGGER fail_action BEFORE INSERT ON actions WHEN NEW.task = 'Review the quote'
            BEGIN SELECT RAISE(ABORT, 'fixture follow-up failure'); END;
            """)
        #expect(throws: MeetingCheckpointError.followUpsUnavailable) {
            try fixture.checkpoints.commit(loaded, database: fixture.database)
        }
        #expect(fixture.database.listActions().isEmpty)
        #expect(try String(contentsOf: fixture.notesURL(checkpoint), encoding: .utf8) == checkpoint.notes)
        #expect(try Data(contentsOf: fixture.recording) == fixture.audio)

        try fixture.execute("DROP TRIGGER fail_action;")
        let reopened = MeetingCheckpointStore(root: fixture.root)
        let reloaded = try reopened.load(for: fixture.recording)
        let retry = try #require(reloaded)
        try reopened.commit(retry, database: fixture.database)
        #expect(Set(fixture.database.listActions().map(\.meetingId)) == [checkpoint.id.uuidString])
        try fixture.database.updateActionStatus(id: first.id.uuidString, status: .done)
        try fixture.execute("UPDATE meetings SET title = 'Edited meeting'; UPDATE actions SET draft = 'My draft' WHERE task = 'Send the proposal'; DELETE FROM actions WHERE task = 'Review the quote';")
        try "My edited note".write(to: fixture.notesURL(checkpoint), atomically: true, encoding: .utf8)

        // Repeating the commit after interruption must repair only missing artifacts.
        try reopened.commit(retry, database: fixture.database)
        let restored = fixture.database.listActions()
        #expect(Set(restored.map(\.id)) == [first.id.uuidString, second.id.uuidString])
        let edited = try #require(restored.first { $0.id == first.id.uuidString })
        #expect(edited.state == .done)
        #expect(edited.draft == "My draft")
        #expect(try fixture.scalar("SELECT title FROM meetings;") == "Edited meeting")
        #expect(try String(contentsOf: fixture.notesURL(checkpoint), encoding: .utf8) == "My edited note")

        try reopened.finish(retry, recording: fixture.recording)
        #expect(!FileManager.default.fileExists(atPath: fixture.recording.path))
        #expect(!FileManager.default.fileExists(atPath: fixture.checkpointURL.path))
        #expect(LocalStore(root: fixture.root).entries().map(\.lastPathComponent) == [checkpoint.notesFilename])
    }

    @Test func resumesWhenMarkdownWriteFailedBeforeDatabaseCommit() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let checkpoint = try fixture.stage(actions: [])
        let notes = fixture.notesURL(checkpoint)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: false)

        #expect(throws: MeetingCheckpointError.notesUnavailable) {
            try fixture.checkpoints.commit(checkpoint, database: fixture.database)
        }
        #expect(try fixture.scalar("SELECT count(*) FROM meetings;") == "0")
        #expect(try fixture.checkpoints.load(for: fixture.recording) == checkpoint)
        try FileManager.default.removeItem(at: notes)
        try fixture.checkpoints.commit(checkpoint, database: fixture.database)
        #expect(try String(contentsOf: notes, encoding: .utf8) == checkpoint.notes)
        #expect(try fixture.scalar("SELECT notes_file FROM meetings;") == checkpoint.notesFilename)
    }

    @Test func corruptCheckpointIsAnErrorAndProtectedRecoveryAudioStays() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        #expect(try fixture.checkpoints.load(for: fixture.recording) == nil)
        _ = try fixture.stage(actions: [])
        let corrupt = Data("broken checkpoint".utf8)
        try corrupt.write(to: fixture.checkpointURL)

        #expect(throws: MeetingCheckpointError.unreadable) { _ = try fixture.checkpoints.load(for: fixture.recording) }
        #expect(throws: MeetingCheckpointError.unreadable) { _ = try fixture.stage(actions: []) }
        #expect(try Data(contentsOf: fixture.checkpointURL) == corrupt)
        #expect(try Data(contentsOf: fixture.recording) == fixture.audio)
    }

    @Test func acceptsOnlyAppOwnedCombinedAndPartialMeetingRecordings() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let recovery = fixture.recording.deletingLastPathComponent()
        let id = UUID().uuidString
        for name in ["system-\(id).m4a", "system-\(id)-mac.wav", "meeting-\(id)-mic.wav"] {
            let recording = recovery.appendingPathComponent(name)
            try fixture.audio.write(to: recording)
            let checkpoint = try fixture.checkpoints.stage(for: recording, title: "Meeting", startTime: Date(),
                                                           notes: "Notes", language: "en", actions: [], scratchpad: "")
            #expect(checkpoint.recordingName == name)
        }
        for recording in [recovery.appendingPathComponent("system-\(id)-mic.wav"),
                          fixture.root.appendingPathComponent("system-\(id).m4a")] {
            try fixture.audio.write(to: recording)
            #expect(throws: MeetingCheckpointError.invalidRecording) { _ = try fixture.checkpoints.load(for: recording) }
        }
    }

    @Test func startupOnlyDiscardsCompletedOrphanCheckpoints() throws {
        let completed = try Fixture()
        let unfinished = try Fixture()
        defer { completed.remove(); unfinished.remove() }
        let done = try completed.stage(actions: [])
        try completed.checkpoints.commit(done, database: completed.database)
        _ = try unfinished.stage(actions: [])

        // Simulate interruption after the committed marker and audio removal.
        let contents = try Data(contentsOf: completed.checkpointURL)
        let json = try JSONSerialization.jsonObject(with: contents)
        var data = try #require(json as? [String: Any])
        data["committed"] = true
        try JSONSerialization.data(withJSONObject: data).write(to: completed.checkpointURL)
        try FileManager.default.removeItem(at: completed.recording)
        try FileManager.default.removeItem(at: unfinished.recording)
        try completed.checkpoints.reconcileOrphans()
        try unfinished.checkpoints.reconcileOrphans()

        #expect(!FileManager.default.fileExists(atPath: completed.checkpointURL.path))
        #expect(FileManager.default.fileExists(atPath: unfinished.checkpointURL.path))
        #expect(try String(contentsOf: completed.notesURL(done), encoding: .utf8) == done.notes)
    }

    @MainActor
    private struct Fixture {
        let root: URL
        let recording: URL
        let database: SQLiteStore
        let audio = Data([0x52, 0x49, 0x46, 0x46])
        var databaseURL: URL { root.appendingPathComponent("fixture.db") }
        var checkpoints: MeetingCheckpointStore { MeetingCheckpointStore(root: root) }
        var checkpointURL: URL {
            root.appendingPathComponent(MeetingCheckpointStore.directoryName).appendingPathComponent(recording.lastPathComponent).appendingPathExtension("json")
        }

        init() throws {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let temporary = folder.appendingPathComponent("fixture.wav")
            try audio.write(to: temporary)
            root = folder
            recording = try LocalStore(root: folder).keepRecording(temporary, prefix: "meeting")
            database = SQLiteStore(path: folder.appendingPathComponent("fixture.db"))
        }

        func stage(actions: [ActionItem]) throws -> MeetingCheckpoint {
            try checkpoints.stage(for: recording, title: "Client meeting", startTime: Date(timeIntervalSince1970: 1_800_000_000),
                                  notes: "# Meeting\n\n## Source transcript\n\nPlease review the quote.",
                                  language: "en", actions: actions, scratchpad: "Send pricing options")
        }

        func notesURL(_ checkpoint: MeetingCheckpoint) -> URL { root.appendingPathComponent(checkpoint.notesFilename) }
        func remove() { try? FileManager.default.removeItem(at: root) }

        func execute(_ sql: String) throws {
            try withDatabase { db in
                guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw databaseError(db) }
            }
        }

        func scalar(_ sql: String) throws -> String? {
            try withDatabase { db in
                var statement: OpaquePointer?
                defer { sqlite3_finalize(statement) }
                guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_ROW else { throw databaseError(db) }
                return sqlite3_column_text(statement, 0).map { String(cString: $0) }
            }
        }

        private func withDatabase<T>(_ operation: (OpaquePointer) throws -> T) throws -> T {
            var db: OpaquePointer?
            let opened = sqlite3_open(databaseURL.path, &db)
            defer { sqlite3_close(db) }
            guard opened == SQLITE_OK, let db else { throw databaseError(db) }
            return try operation(db)
        }

        private func databaseError(_ db: OpaquePointer?) -> NSError {
            NSError(domain: "Saytuck.MeetingCheckpointTests", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
        }
    }
}
