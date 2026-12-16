import Testing
@testable import VoiceForge

@Suite struct VoiceShortcutAndTimingTests {
    @Test(arguments: [UInt16(54), UInt16(55)])
    func startsOnSecondReleaseOfSameCommandKey(key: UInt16) {
        var shortcut = CommandDictationGesture()
        let events = [(true, 1.0), (false, 1.1), (true, 1.2), (false, 1.3), (true, 1.4), (false, 1.5)]
        let toggles = events.map { pressed, timestamp in
            shortcut.change(key: key, pressed: pressed, commandOnly: true, timestamp: timestamp, isRecording: false)
        }
        #expect(toggles == [nil, nil, nil, .startToggle, nil, nil])
    }

    @Test func ignoresChordsShortHoldsAndAlternatingCommandKeys() {
        var shortcut = CommandDictationGesture()
        let events: [(UInt16, Bool, Bool, Double)] = [
            (54, true, true, 1), (54, false, true, 1.5),
            (54, true, true, 1.6), (54, false, false, 1.7),
            (55, true, true, 1.8), (55, false, true, 1.9),
            (54, true, true, 2), (54, false, true, 2.1),
        ]
        let toggles = events.map { key, pressed, commandOnly, timestamp in
            shortcut.change(key: key, pressed: pressed, commandOnly: commandOnly, timestamp: timestamp, isRecording: false)
        }
        #expect(toggles.allSatisfy { $0 == nil })
    }

    @Test func aSingleTapStopsToggleRecordingButACommandChordDoesNot() {
        var shortcut = CommandDictationGesture()
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 1, isRecording: true) == nil)
        #expect(shortcut.change(key: 55, pressed: false, commandOnly: true, timestamp: 1.1, isRecording: true) == .stopToggle)
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 2, isRecording: true) == nil)
        #expect(shortcut.cancelChord(commandPressed: true) == nil)
        #expect(shortcut.change(key: 55, pressed: false, commandOnly: true, timestamp: 2.1, isRecording: true) == nil)
    }

    @Test(arguments: [UInt16(54), UInt16(55)])
    func holdStartsAtTwoSecondsAndStopsOnRelease(key: UInt16) {
        var shortcut = CommandDictationGesture()
        #expect(shortcut.change(key: key, pressed: true, commandOnly: true, timestamp: 10, isRecording: false) == nil)
        #expect(shortcut.pendingHoldKey == key)
        #expect(shortcut.holdDue(timestamp: 11.99, isRecording: false) == nil)
        #expect(shortcut.holdDue(timestamp: 12, isRecording: false) == .startHeld)
        #expect(shortcut.holdDue(timestamp: 12.2, isRecording: true) == nil)
        #expect(shortcut.pendingHoldKey == nil)
        #expect(shortcut.change(key: key, pressed: false, commandOnly: true, timestamp: 12.5, isRecording: true) == .stopHeld)
        #expect(shortcut.change(key: key, pressed: false, commandOnly: true, timestamp: 12.6, isRecording: false) == nil)
    }

    @Test func chordCancelsPendingHoldUntilCommandIsReleased() {
        var shortcut = CommandDictationGesture()
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 1, isRecording: false) == nil)
        #expect(shortcut.cancelChord(commandPressed: true) == nil)
        #expect(shortcut.pendingHoldKey == nil)
        #expect(shortcut.holdDue(timestamp: 4, isRecording: false) == nil)
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 5, isRecording: false) == nil)
        #expect(shortcut.pendingHoldKey == nil)
        #expect(shortcut.change(key: 55, pressed: false, commandOnly: true, timestamp: 6, isRecording: false) == nil)
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 7, isRecording: false) == nil)
        #expect(shortcut.holdDue(timestamp: 9, isRecording: false) == .startHeld)
    }

    @Test func repeatedModifierPressDoesNotMoveTheHoldDeadline() {
        var shortcut = CommandDictationGesture()
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 1, isRecording: false) == nil)
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 2.5, isRecording: false) == nil)
        #expect(shortcut.holdDue(timestamp: 3, isRecording: false) == .startHeld)
        #expect(shortcut.cancelChord(commandPressed: true) == .stopHeld)
        #expect(shortcut.cancelChord(commandPressed: true) == nil)
        #expect(shortcut.change(key: 55, pressed: false, commandOnly: true, timestamp: 3.2, isRecording: false) == nil)
    }

    @Test func otherModifiersAndBackwardTimeCannotTriggerRecording() {
        var shortcut = CommandDictationGesture()
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: false, timestamp: 1, isRecording: false) == nil)
        #expect(shortcut.holdDue(timestamp: 4, isRecording: false) == nil)
        #expect(shortcut.change(key: 55, pressed: false, commandOnly: false, timestamp: 4.1, isRecording: false) == nil)
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 5, isRecording: false) == nil)
        #expect(shortcut.change(key: 55, pressed: false, commandOnly: true, timestamp: 4.9, isRecording: false) == nil)
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: .nan, isRecording: false) == nil)
        #expect(shortcut.pendingHoldKey == nil)
    }

    @Test func anAlreadyRecordingSessionDoesNotStartAHeldSession() {
        var shortcut = CommandDictationGesture()
        #expect(shortcut.change(key: 55, pressed: true, commandOnly: true, timestamp: 1, isRecording: true) == nil)
        #expect(shortcut.pendingHoldKey == nil)
        #expect(shortcut.holdDue(timestamp: 4, isRecording: true) == nil)
        #expect(shortcut.change(key: 55, pressed: false, commandOnly: true, timestamp: 4.1, isRecording: true) == nil)
    }

    @Test func audioTimelineRepairsGapsWithinBoundAndRejectsBackwardsTime() throws {
        #expect(try MeetingAudioTimeline.gapFrames(secondsFromFirstSample: 0.502, sampleRate: 16_000, framesWritten: 8_000) == 0)
        #expect(try MeetingAudioTimeline.gapFrames(secondsFromFirstSample: 0.75, sampleRate: 16_000, framesWritten: 8_000) == 4_000)
        #expect(throws: SystemAudioCaptureError.self) {
            _ = try MeetingAudioTimeline.gapFrames(secondsFromFirstSample: 0.25, sampleRate: 16_000, framesWritten: 8_000)
        }
        #expect(throws: SystemAudioCaptureError.self) {
            _ = try MeetingAudioTimeline.gapFrames(secondsFromFirstSample: 65, sampleRate: 16_000, framesWritten: 8_000)
        }
    }
}
