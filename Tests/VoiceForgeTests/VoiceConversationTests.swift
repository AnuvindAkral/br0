import Foundation
import Testing
@testable import VoiceForge

@Suite struct VoiceConversationTests {
    @MainActor private final class Harness {
        let coordinator = VoiceConversationCoordinator()
        var readinessError: String?
        var captureError: String?
        var playbackAvailable = true
        var captures: [UUID] = []
        var finishedCaptures: [UUID] = []
        var canceledCaptures: [UUID] = []
        var canceledReplies: [UUID] = []
        var stoppedPlayback: [UUID] = []
        var submitted: [(UUID, String)] = []
        var spoken: [(UUID, String)] = []
        var scheduled: [UUID] = []
        var callbackDuringCancel = false

        init() {
            coordinator.driver = .init(
                readiness: { [unowned self] in readinessError },
                beginCapture: { [unowned self] id in captures.append(id); return captureError },
                finishCapture: { [unowned self] id in finishedCaptures.append(id) },
                cancelCapture: { [unowned self] id in
                    canceledCaptures.append(id)
                    if callbackDuringCancel { coordinator.transcribed("stale", turnID: id) }
                },
                submit: { [unowned self] id, text in submitted.append((id, text)) },
                cancelReply: { [unowned self] id in canceledReplies.append(id) },
                speak: { [unowned self] id, text in spoken.append((id, text)); return playbackAvailable },
                stopSpeaking: { [unowned self] id in stoppedPlayback.append(id) },
                scheduleNextTurn: { [unowned self] id in scheduled.append(id) })
        }

        func beginThinking() throws -> UUID {
            coordinator.begin()
            let id = try #require(coordinator.turnID)
            coordinator.finishTurn()
            coordinator.transcribed("  My rough thought.  ", turnID: id)
            return id
        }
    }

    @MainActor @Test func completeTurnIsHalfDuplexAndExplicitlyArmed() throws {
        let fixture = Harness()
        let id = try fixture.beginThinking()
        #expect(fixture.finishedCaptures == [id])
        #expect(fixture.submitted.count == 1)
        #expect(fixture.submitted.first?.1 == "My rough thought.")
        #expect(fixture.coordinator.phase == .thinking)
        fixture.coordinator.receivedReply("Try a small experiment.", turnID: id)
        #expect(fixture.coordinator.phase == .speaking)
        #expect(fixture.captures.count == 1)
        fixture.coordinator.finishedSpeaking(turnID: id)
        #expect(fixture.coordinator.phase == .waiting)
        #expect(fixture.captures.count == 1)
        #expect(fixture.scheduled == [id])
        fixture.coordinator.resumeListening(turnID: id)
        #expect(fixture.coordinator.phase == .listening)
        #expect(fixture.captures.count == 2)
        #expect(fixture.coordinator.turnID != id)
    }

    @MainActor @Test func missingReadinessDoesNotStartCaptureOrRequest() {
        let fixture = Harness()
        fixture.readinessError = "Microphone permission is missing."
        fixture.coordinator.begin()
        #expect(!fixture.coordinator.isActive)
        #expect(fixture.coordinator.phase == .failed)
        #expect(fixture.coordinator.status == fixture.readinessError)
        #expect(fixture.captures.isEmpty)
        #expect(fixture.submitted.isEmpty)
    }

    @MainActor @Test func stopCancelsEveryStageAndLateCallbacksCannotRearm() throws {
        let fixture = Harness()
        let id = try fixture.beginThinking()
        fixture.coordinator.stop()
        #expect(fixture.canceledCaptures == [id])
        #expect(fixture.canceledReplies == [id])
        #expect(fixture.stoppedPlayback == [id])
        fixture.coordinator.transcribed("late speech", turnID: id)
        fixture.coordinator.receivedReply("late reply", turnID: id)
        fixture.coordinator.finishedSpeaking(turnID: id)
        fixture.coordinator.resumeListening(turnID: id)
        #expect(fixture.coordinator.phase == .idle)
        #expect(!fixture.coordinator.isActive)
        #expect(fixture.captures.count == 1)
        #expect(fixture.spoken.isEmpty)
        #expect(fixture.scheduled.isEmpty)
    }

    @MainActor @Test func interruptionInvalidatesBeforeSynchronousCancellationCallbacks() throws {
        let fixture = Harness()
        let oldID = try fixture.beginThinking()
        fixture.coordinator.receivedReply("Old reply", turnID: oldID)
        fixture.callbackDuringCancel = true
        fixture.coordinator.interrupt()
        let newID = try #require(fixture.coordinator.turnID)
        #expect(newID != oldID)
        #expect(fixture.coordinator.phase == .waiting)
        #expect(fixture.submitted.count == 1)
        #expect(fixture.stoppedPlayback == [oldID])
        fixture.coordinator.finishedSpeaking(turnID: oldID)
        fixture.coordinator.failed("late failure", turnID: oldID)
        #expect(fixture.coordinator.turnID == newID)
        #expect(fixture.coordinator.phase == .waiting)
        #expect(fixture.scheduled == [newID])
        #expect(fixture.captures.count == 1)
        fixture.coordinator.resumeListening(turnID: newID)
        #expect(fixture.coordinator.phase == .listening)
        #expect(fixture.captures.count == 2)
    }

    @MainActor @Test func permissionsAndCaptureReadinessAreRecheckedBeforeEveryTurn() throws {
        let fixture = Harness()
        let id = try fixture.beginThinking()
        fixture.coordinator.receivedReply("Reply", turnID: id)
        fixture.coordinator.finishedSpeaking(turnID: id)
        fixture.readinessError = "Meeting capture is active."
        fixture.coordinator.resumeListening(turnID: id)
        #expect(!fixture.coordinator.isActive)
        #expect(fixture.coordinator.phase == .failed)
        #expect(fixture.captures.count == 1)
        #expect(fixture.coordinator.status == "Meeting capture is active.")
    }

    @MainActor @Test func duplicateAndOutOfOrderEventsDoNotSubmitOrPlayTwice() throws {
        let fixture = Harness()
        fixture.coordinator.begin()
        let id = try #require(fixture.coordinator.turnID)
        fixture.coordinator.begin()
        fixture.coordinator.transcribed("too early", turnID: id)
        fixture.coordinator.receivedReply("too early", turnID: id)
        fixture.coordinator.finishedSpeaking(turnID: id)
        #expect(fixture.submitted.isEmpty)
        #expect(fixture.spoken.isEmpty)
        fixture.coordinator.finishTurn()
        fixture.coordinator.finishTurn()
        fixture.coordinator.transcribed("real turn", turnID: id)
        fixture.coordinator.transcribed("duplicate", turnID: id)
        fixture.coordinator.receivedReply("real reply", turnID: id)
        fixture.coordinator.receivedReply("duplicate", turnID: id)
        #expect(fixture.captures.count == 1)
        #expect(fixture.finishedCaptures == [id])
        #expect(fixture.submitted.count == 1)
        #expect(fixture.spoken.count == 1)
    }

    @MainActor @Test func canceledSpeakerTailCannotStartAnOldOrNewSession() throws {
        let fixture = Harness()
        let oldID = try fixture.beginThinking()
        fixture.coordinator.receivedReply("Reply", turnID: oldID)
        fixture.coordinator.finishedSpeaking(turnID: oldID)
        fixture.coordinator.stop()
        fixture.coordinator.begin()
        let newID = try #require(fixture.coordinator.turnID)
        fixture.coordinator.resumeListening(turnID: oldID)
        #expect(fixture.coordinator.turnID == newID)
        #expect(fixture.captures.count == 2)
    }

    @MainActor @Test func emptyRecognitionAndUnavailablePlaybackStopWithoutLooping() throws {
        let fixture = Harness()
        fixture.coordinator.begin()
        let id = try #require(fixture.coordinator.turnID)
        fixture.coordinator.finishTurn()
        fixture.coordinator.transcribed("  \n", turnID: id)
        #expect(fixture.coordinator.phase == .failed)
        #expect(fixture.submitted.isEmpty)
        #expect(!fixture.coordinator.isActive)

        fixture.playbackAvailable = false
        let next = try fixture.beginThinking()
        fixture.coordinator.receivedReply("Saved reply", turnID: next)
        #expect(fixture.coordinator.phase == .failed)
        #expect(!fixture.coordinator.isActive)
        #expect(fixture.scheduled.isEmpty)
    }

    @MainActor @Test func microphoneStartFailureCancelsOwnershipAndDoesNotSubmit() {
        let fixture = Harness()
        fixture.captureError = "The microphone could not open."
        fixture.coordinator.begin()
        #expect(fixture.coordinator.phase == .failed)
        #expect(!fixture.coordinator.isActive)
        #expect(fixture.coordinator.turnID == nil)
        #expect(fixture.canceledCaptures == fixture.captures)
        #expect(fixture.submitted.isEmpty)
    }

    @MainActor @Test func repeatedStopIsIdempotentAndAnIdleInterruptDoesNotArm() throws {
        let fixture = Harness()
        fixture.coordinator.interrupt()
        #expect(fixture.captures.isEmpty)
        fixture.coordinator.begin()
        let id = try #require(fixture.coordinator.turnID)
        fixture.coordinator.stop()
        fixture.coordinator.stop()
        fixture.coordinator.interrupt()
        #expect(fixture.canceledReplies == [id])
        #expect(fixture.stoppedPlayback == [id])
        #expect(fixture.captures.count == 1)
    }

    @MainActor @Test func interruptedPlaybackKeepsMicOffUntilLatestTailAndStopInvalidatesIt() throws {
        let fixture = Harness()
        let spokenID = try fixture.beginThinking()
        fixture.coordinator.receivedReply("Still speaking", turnID: spokenID)
        fixture.coordinator.interrupt()
        let firstTail = try #require(fixture.coordinator.turnID)
        #expect(fixture.coordinator.phase == .waiting)
        #expect(fixture.captures.count == 1)
        fixture.coordinator.interrupt()
        let latestTail = try #require(fixture.coordinator.turnID)
        #expect(firstTail != latestTail)
        fixture.coordinator.resumeListening(turnID: firstTail)
        #expect(fixture.coordinator.turnID == latestTail)
        #expect(fixture.captures.count == 1)
        fixture.coordinator.stop()
        fixture.coordinator.resumeListening(turnID: latestTail)
        #expect(!fixture.coordinator.isActive)
        #expect(fixture.captures.count == 1)
    }

    @MainActor @Test func modelAndWritingChangesNotifySessionOwnerWithoutDeviceCalls() throws {
        let suite = "Saytuck.VoiceSettings.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = AssistantWorkspace(defaults: defaults, archive: AssistantArchive(directory: folder),
                                           library: KnowledgeLibrary(root: folder.appendingPathComponent("Library")))
        var changes = 0
        workspace.onVoiceSettingsChange = { changes += 1 }
        workspace.configuration.model = "local-fixture"
        workspace.writingPreferences = "Keep my wording."
        workspace.writingExamples = "A short sample."
        workspace.writingPreferences = "Keep my wording."
        workspace.writingExamples = "A short sample."
        #expect(changes == 3)
        #expect(!workspace.isReplying)
        #expect(!workspace.isSpeaking)
    }
}
