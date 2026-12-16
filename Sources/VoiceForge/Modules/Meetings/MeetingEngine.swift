import Foundation
import AppKit
import IOKit.hidsystem
import AVFoundation
import EventKit
import ScreenCaptureKit
import CoreMedia

// MARK: - Meeting detection

@MainActor
final class MeetingDetector {
    private let store = EKEventStore()

    var hasAccess: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    func requestAccess() async -> Bool {
        if hasAccess { return true }
        do {
            if #available(macOS 14.0, *) {
                return try await store.requestFullAccessToEvents()
            } else {
                return try await store.requestAccess(to: .event)
            }
        } catch { return false }
    }

    // Read-only refreshes never trigger an OS permission prompt.
    func snapshot(now: Date = Date()) -> [ScheduledMeeting] {
        let meetings = matchingEvents(now: now, interval: 24 * 60 * 60)
            .compactMap(scheduledMeeting).filter { $0.joinURL != nil }
        return ScheduledMeeting.upcoming(meetings, now: now)
    }

    func nextNotchEvent(now: Date) -> ScheduledMeeting? {
        matchingEvents(now: now, interval: 24 * 60 * 60).lazy.compactMap(scheduledMeeting).first
    }

    private func scheduledMeeting(_ event: EKEvent) -> ScheduledMeeting? {
        let eventID = event.eventIdentifier ?? event.calendarItemIdentifier
        guard !eventID.isEmpty, eventID.utf8.count <= 1024,
              let start = event.startDate, let end = event.endDate else { return nil }
        let link = event.url.flatMap(MeetingJoinLink.validated)
            ?? MeetingJoinLink.first(in: [event.location ?? "", event.notes ?? ""])
        return ScheduledMeeting(eventID: eventID, title: String((event.title ?? "Untitled meeting").prefix(512)),
                                start: start, end: end, joinURL: link?.url, provider: link?.provider ?? .calendar)
    }

    // The morning brief includes all-day entries and stops at local midnight.
    // This read never asks for access or arms recording.
    func remainingToday(now: Date = Date(), calendar: Calendar = .current) -> [EKEvent] {
        guard hasAccess, let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return [] }
        let predicate = store.predicateForEvents(withStart: calendar.startOfDay(for: now), end: end, calendars: nil)
        var seen = Set<String>()
        return store.events(matching: predicate).filter { event in
            guard event.status != .canceled, let start = event.startDate, let finish = event.endDate,
                  finish > now, start < end,
                  !(event.attendees ?? []).contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) else { return false }
            let identifier = event.eventIdentifier ?? event.calendarItemIdentifier
            return seen.insert("\(identifier)|\(start.timeIntervalSinceReferenceDate)").inserted
        }.sorted { $0.startDate < $1.startDate }
    }

    private func matchingEvents(now: Date, interval: TimeInterval) -> [EKEvent] {
        guard hasAccess else { return [] }
        let end = now.addingTimeInterval(interval)
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let events = store.events(matching: predicate)
        var seen = Set<String>()
        return events.filter { event in
            guard !event.isAllDay, event.status != .canceled,
                  let start = event.startDate, let finish = event.endDate,
                  finish > now, start < end, finish > start,
                  !(event.attendees ?? []).contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) else { return false }
            let eventID = event.eventIdentifier ?? event.calendarItemIdentifier
            return seen.insert("\(eventID)|\(start.timeIntervalSinceReferenceDate)").inserted
        }.sorted { $0.startDate < $1.startDate }
    }
}

// MARK: - System audio capture

enum SystemAudioCaptureError: LocalizedError {
    case busy
    case inactive
    case noDisplay
    case noAudio
    case invalidAudioFormat
    case unreadableFile
    case microphoneUnavailable
    case screenCaptureDenied
    case invalidAudioTiming
    case incomplete(String, recoveryURL: URL?)
    case partialTracks(String, recoveryURLs: [URL])

    var recoveryURL: URL? {
        guard case let .incomplete(_, url) = self else { return nil }
        return url
    }

    var errorDescription: String? {
        switch self {
        case .busy: "A system audio recording is already in progress."
        case .inactive: "There is no active system audio recording."
        case .noDisplay: "No display is available for system audio capture."
        case .noAudio: "No system audio was captured."
        case .invalidAudioFormat: "The system audio stream delivered an unsupported format."
        case .unreadableFile: "The captured audio file could not be finalized."
        case .microphoneUnavailable: "Recording both sources requires macOS 15 or later and microphone access."
        case .screenCaptureDenied: "Screen recording permission is off for this copy of br0. Remove older br0 entries in Privacy & Security, enable this exact copy under Screen Recording, then try again."
        case .invalidAudioTiming: "Audio timing was interrupted."
        case let .incomplete(reason, _): "System audio recording ended with an error. \(reason)"
        case let .partialTracks(reason, _): "Couldn’t combine the two audio sources. \(reason)"
        }
    }
}

@MainActor
final class SystemAudioCapture {
    private struct Session {
        let id: UUID
        let stream: SCStream
        let output: SystemAudioOutput
        let microphone: SystemAudioOutput?
    }

    private enum State {
        case idle, starting, recording(Session), stopping
    }

    private var state = State.idle
    private var levelSession = MeetingAudioLevelSession()
    private var levelWatch: Task<Void, Never>?
    var onInterruption: (@MainActor (SystemAudioCaptureError) -> Void)?
    var onFinished: (@MainActor (URL) -> Void)?
    var onLevel: (@MainActor (Float) -> Void)?
    /// Copilot tap. Delivered on the main actor after the file write, so a
    /// copilot failure can never affect the recording. The buffer is retained
    /// by the box until the hop completes.
    var onCopilotBuffer: (@MainActor (MeetingCopilotBuffer) -> Void)?

    func start(includeMicrophone: Bool = false) async throws {
        guard case .idle = state else { throw SystemAudioCaptureError.busy }
        if includeMicrophone {
            guard #available(macOS 15.0, *), AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
                throw SystemAudioCaptureError.microphoneUnavailable
            }
        }
        state = .starting
        defer {
            if case .starting = state { state = .idle }
        }

        let content = try await SCShareableContent.current
        try Task.checkCancellation()
        guard let display = content.displays.first else {
            throw SystemAudioCaptureError.noDisplay
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        if #available(macOS 15.0, *), includeMicrophone {
            config.channelCount = 1
            config.captureMicrophone = true
            config.microphoneCaptureDeviceID = AVCaptureDevice.default(for: .audio)?.uniqueID
        }

        let id = UUID()
        let directory = if includeMicrophone {
            try LocalStore.shared.prepareRecoveryDirectory()
        } else { FileManager.default.temporaryDirectory }
        let interruption: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in await self?.handleInterruption(sessionID: id) }
        }
        let output = SystemAudioOutput(url: directory.appendingPathComponent("system-\(id.uuidString)-mac.wav"),
            preserveTiming: includeMicrophone, source: .system,
            onFailure: interruption, onLevel: { [weak self] rms, uptime in
                Task { @MainActor [weak self] in
                    self?.receiveLevel(rms, source: .system, sessionID: id, observedAt: uptime)
                }
            }, onBuffer: { [weak self] buffer in
                let box = MeetingCopilotBuffer(buffer: buffer, source: .system)
                Task { @MainActor [weak self] in self?.onCopilotBuffer?(box) }
            })
        let microphone = includeMicrophone ? SystemAudioOutput(
            url: directory.appendingPathComponent("meeting-\(id.uuidString)-mic.wav"),
            preserveTiming: true, source: .microphone,
            onFailure: interruption, onLevel: { [weak self] rms, uptime in
                Task { @MainActor [weak self] in
                    self?.receiveLevel(rms, source: .microphone, sessionID: id, observedAt: uptime)
                }
            }, onBuffer: { [weak self] buffer in
                let box = MeetingCopilotBuffer(buffer: buffer, source: .microphone)
                Task { @MainActor [weak self] in self?.onCopilotBuffer?(box) }
            }) : nil
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        let session = Session(id: id, stream: stream, output: output, microphone: microphone)

        do {
            try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
            if #available(macOS 15.0, *), let microphone {
                try stream.addStreamOutput(microphone, type: .microphone, sampleHandlerQueue: microphone.queue)
            }
            try await stream.startCapture()
            try Task.checkCancellation()
            if let error = output.currentFailure ?? microphone?.currentFailure { throw error }
            state = .recording(session)
            startLevelUpdates(sessionID: id)
        } catch {
            try? await stream.stopCapture()
            try? stream.removeStreamOutput(output, type: .audio)
            let result = await output.finish()
            if #available(macOS 15.0, *), let microphone {
                try? stream.removeStreamOutput(microphone, type: .microphone)
                let micResult = await microphone.finish()
                let tracks = [result.url, micResult.url].compactMap { $0 }
                if !tracks.isEmpty { throw SystemAudioCaptureError.partialTracks(error.localizedDescription, recoveryURLs: tracks) }
            }
            if let url = result.url {
                throw SystemAudioCaptureError.incomplete(error.localizedDescription, recoveryURL: url)
            }
            let nsError = error as NSError
            if nsError.domain == SCStreamErrorDomain,
               nsError.code == SCStreamError.Code.userDeclined.rawValue {
                throw SystemAudioCaptureError.screenCaptureDenied
            }
            throw error
        }
    }

    func stop() async throws -> URL {
        switch state {
        case .idle: throw SystemAudioCaptureError.inactive
        case .starting, .stopping: throw SystemAudioCaptureError.busy
        case let .recording(session): return try await finish(session)
        }
    }

    private func finish(_ session: Session) async throws -> URL {
        state = .stopping
        levelWatch?.cancel()
        levelWatch = nil
        if levelSession.end(session.id) { onLevel?(0) }
        defer { state = .idle }

        var stopError: Error?
        do {
            try await session.stream.stopCapture()
        } catch {
            stopError = error
        }
        try? session.stream.removeStreamOutput(session.output, type: .audio)
        let result = await session.output.finish()
        if #available(macOS 15.0, *), let microphone = session.microphone {
            try? session.stream.removeStreamOutput(microphone, type: .microphone)
            let micResult = await microphone.finish()
            let recovery = [result.url, micResult.url].compactMap { $0 }
            if let error = result.error ?? micResult.error ?? stopError {
                throw SystemAudioCaptureError.partialTracks(error.localizedDescription, recoveryURLs: recovery)
            }
            guard let macURL = result.url, let macStart = result.start,
                  let micURL = micResult.url, let micStart = micResult.start else {
                throw SystemAudioCaptureError.partialTracks("One source delivered no usable audio.", recoveryURLs: recovery)
            }
            let output = macURL.deletingLastPathComponent().appendingPathComponent("system-\(session.id.uuidString).wav")
            do {
                try await MeetingAudioMix.render(system: .init(url: macURL, start: macStart),
                                                 microphone: .init(url: micURL, start: micStart), outputURL: output)
            } catch {
                throw SystemAudioCaptureError.partialTracks(error.localizedDescription, recoveryURLs: recovery)
            }
            // The combined recovery file is already durable before releasing input tracks.
            for input in recovery { try? FileManager.default.removeItem(at: input) }
            return output
        }
        if let error = result.error ?? stopError {
            throw SystemAudioCaptureError.incomplete(error.localizedDescription, recoveryURL: result.url)
        }
        guard let url = result.url else { throw SystemAudioCaptureError.noAudio }
        return url
    }

    private func startLevelUpdates(sessionID: UUID) {
        levelSession.begin(sessionID)
        onLevel?(0)
        levelWatch = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, case let .recording(session) = state, session.id == sessionID else { return }
                if let level = levelSession.expire(session: sessionID, now: ProcessInfo.processInfo.systemUptime) {
                    onLevel?(level)
                }
            }
        }
    }

    private func receiveLevel(_ rms: Float, source: MeetingAudioLevelSession.Source,
                              sessionID: UUID, observedAt: TimeInterval) {
        guard case let .recording(session) = state, session.id == sessionID else { return }
        if let level = levelSession.receive(rms: rms, source: source, session: sessionID,
                                           observedAt: observedAt, now: ProcessInfo.processInfo.systemUptime) {
            onLevel?(level)
        }
    }

    private func handleInterruption(sessionID: UUID) async {
        guard case let .recording(session) = state, session.id == sessionID else { return }
        do {
            let url = try await finish(session)
            onFinished?(url)
        } catch let error as SystemAudioCaptureError {
            onInterruption?(error)
        } catch {
            onInterruption?(.incomplete(error.localizedDescription, recoveryURL: nil))
        }
    }
}

struct MeetingCopilotBuffer: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    let source: MeetingAudioLevelSession.Source
}

// ScreenCaptureKit delivers audio on queue. Delegate errors and finalization use that same queue.
private final class SystemAudioOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "speakez.system-audio")
    private let url: URL
    private let source: MeetingAudioLevelSession.Source
    private let onFailure: @Sendable () -> Void
    private let onLevel: @Sendable (Float, TimeInterval) -> Void
    private let onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?
    private var levelThrottle = MeetingAudioLevelThrottle()
    private let preserveTiming: Bool
    private var firstTime: CMTime?
    private var framesWritten: Int64 = 0
    private var file: AVAudioFile?
    private var hasAudio = false
    private var failure: Error?
    private var finished = false

    init(url: URL, preserveTiming: Bool, source: MeetingAudioLevelSession.Source,
         onFailure: @escaping @Sendable () -> Void,
         onLevel: @escaping @Sendable (Float, TimeInterval) -> Void,
         onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)? = nil) {
        self.url = url
        self.preserveTiming = preserveTiming
        self.source = source
        self.onFailure = onFailure
        self.onLevel = onLevel
        self.onBuffer = onBuffer
    }

    var currentFailure: Error? { queue.sync { failure } }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard isAudio(type), !finished, failure == nil,
              sampleBuffer.isValid, sampleBuffer.dataReadiness == .ready, sampleBuffer.numSamples > 0 else { return }
        let uptime = ProcessInfo.processInfo.systemUptime
        do {
            guard var description = sampleBuffer.formatDescription?.audioStreamBasicDescription,
                  description.mFormatID == kAudioFormatLinearPCM,
                  let format = AVAudioFormat(streamDescription: &description),
                  format.commonFormat != .otherFormat,
                  let frameCount = AVAudioFrameCount(exactly: sampleBuffer.numSamples),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
                throw SystemAudioCaptureError.invalidAudioFormat
            }
            buffer.frameLength = frameCount
            try sampleBuffer.copyPCMData(fromRange: 0..<sampleBuffer.numSamples, into: buffer.mutableAudioBufferList)

            let audioFile = try file ?? AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVLinearPCMBitDepthKey: 16,
            ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            file = audioFile
            guard audioFile.processingFormat == format else {
                throw SystemAudioCaptureError.invalidAudioFormat
            }
            if preserveTiming {
                let time = sampleBuffer.presentationTimeStamp
                if firstTime == nil { firstTime = time }
                guard let firstTime else { throw SystemAudioCaptureError.invalidAudioTiming }
                let offset = CMTimeGetSeconds(CMTimeSubtract(time, firstTime))
                let gap = try MeetingAudioTimeline.gapFrames(secondsFromFirstSample: offset,
                    sampleRate: format.sampleRate, framesWritten: framesWritten)
                try writeSilence(frames: gap, format: format, file: audioFile)
                framesWritten += gap
            }
            try audioFile.write(from: buffer)
            framesWritten += Int64(frameCount)
            hasAudio = true
            if levelThrottle.shouldEmit(at: uptime) {
                onLevel(MeetingAudioLevel.rms(in: buffer), uptime)
            }
            onBuffer?(buffer)
        } catch {
            recordFailure(error)
        }
    }

    private func isAudio(_ type: SCStreamOutputType) -> Bool {
        if type == .audio { return true }
        if #available(macOS 15.0, *), type == .microphone { return true }
        return false
    }

    private func writeSilence(frames: Int64, format: AVAudioFormat, file: AVAudioFile) throws {
        guard frames > 0 else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096) else {
            throw SystemAudioCaptureError.invalidAudioFormat
        }
        buffer.frameLength = buffer.frameCapacity
        for channel in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList) {
            if let data = channel.mData { memset(data, 0, Int(channel.mDataByteSize)) }
        }
        var remaining = frames
        while remaining > 0 {
            buffer.frameLength = AVAudioFrameCount(min(remaining, 4_096))
            try file.write(from: buffer)
            remaining -= Int64(buffer.frameLength)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { self.recordFailure(error) }
    }

    private func recordFailure(_ error: Error) {
        guard !finished, failure == nil else { return }
        failure = error
        onFailure()
    }

    func finish() async -> (url: URL?, error: Error?, start: CMTime?) {
        await withCheckedContinuation { continuation in
            queue.async {
                self.finished = true
                if #available(macOS 15.0, *) { self.file?.close() }
                self.file = nil

                let fileExists = FileManager.default.fileExists(atPath: self.url.path)
                let readable = fileExists && ((try? AVAudioFile(forReading: self.url).length) ?? 0) > 0
                if readable {
                    continuation.resume(returning: (self.url, self.failure, self.firstTime))
                } else if self.hasAudio {
                    let error = self.failure ?? SystemAudioCaptureError.unreadableFile
                    continuation.resume(returning: (fileExists ? self.url : nil, error, self.firstTime))
                } else {
                    if fileExists { try? FileManager.default.removeItem(at: self.url) }
                    continuation.resume(returning: (nil, self.failure, nil))
                }
            }
        }
    }
}

// MARK: - Keyboard shortcut engine

enum VoiceShortcutPolicy: Equatable {
    case off, cancelInApp, local, global

    static let preference = "VoiceShortcutsEnabled"

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        // The old Command-only setting never opted in to background listening.
        defaults.object(forKey: preference) as? Bool ?? false
    }

    init(enabled: Bool, trusted: Bool, recording: Bool) {
        if enabled { self = trusted ? .global : .local }
        else { self = recording ? .cancelInApp : .off }
    }

    var localEvents: NSEvent.EventTypeMask {
        switch self {
        case .off: []
        case .cancelInApp: [.keyDown]
        case .local, .global: [.flagsChanged, .keyDown]
        }
    }
}

@MainActor
final class ShortcutEngine {
    weak var state: AppState?
    private var commandGesture = CommandDictationGesture()
    private var commandHold: Task<Void, Never>?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var rightControlDown = false
    private var rightControlStartedRecording = false
    private var lastEscapeAt: TimeInterval = 0

    nonisolated static func isDoubleEscape(previous: TimeInterval, current: TimeInterval) -> Bool {
        previous > 0 && current >= previous && current - previous < 1.0
    }
    private(set) var policy = VoiceShortcutPolicy.off

    init(state: AppState?) { self.state = state }

    func resetCommand() {
        commandHold?.cancel()
        commandHold = nil
        commandGesture.reset()
    }

    func configure(_ next: VoiceShortcutPolicy) {
        if policy != next {
            if rightControlStartedRecording { state?.releaseHeldShortcut() }
            if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
            resetCommand()
            rightControlDown = false
            rightControlStartedRecording = false
            policy = next
        }
        guard next != .off else { return }
        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: next.localEvents) { [weak self] event in
                if let self, self.policy == next { self.handle(event) }
                return event
            }
        }
        if next == .global, globalMonitor == nil {
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
                guard let self, self.policy == .global else { return }
                self.handle(event)
            }
        }
    }

    private func handle(_ event: NSEvent) {
        guard let state, policy != .off else { return }
        if event.type == .keyDown, event.keyCode == 53 {
            if Self.isDoubleEscape(previous: lastEscapeAt, current: event.timestamp) {
                lastEscapeAt = 0
                state.emergencyStopAll()
                return
            }
            lastEscapeAt = event.timestamp
        }
        if policy == .cancelInApp {
            if event.type == .keyDown, event.keyCode == 53, state.isRecording { state.cancelRecording() }
            return
        }
        guard state.voiceShortcutsEnabled else { return }
        if event.type == .keyDown {
            commandHold?.cancel()
            commandHold = nil
            let interrupted = commandGesture.cancelChord(commandPressed: event.modifierFlags.contains(.command))
            // Releasing a held shortcut calls stop (and transcribes). Escape must
            // discard the recording before that path can enqueue a paste.
            if event.keyCode == 53 { state.cancelRecording() }
            else { apply(interrupted, to: state) }
            return
        }
        if state.commandVoiceShortcut, event.keyCode == 54 || event.keyCode == 55 {
            let flags = event.modifierFlags
            let mask = event.keyCode == 54 ? UInt(NX_DEVICERCMDKEYMASK) : UInt(NX_DEVICELCMDKEYMASK)
            let other = event.keyCode == 54 ? UInt(NX_DEVICELCMDKEYMASK) : UInt(NX_DEVICERCMDKEYMASK)
            let isAlone = flags.intersection([.control, .option, .shift, .function]).isEmpty && flags.rawValue & other == 0
            let pressed = flags.rawValue & mask != 0
            let action = commandGesture.change(key: event.keyCode, pressed: pressed,
                commandOnly: isAlone, timestamp: event.timestamp,
                isRecording: state.isRecording && !state.isRecordingQuestion)
            apply(action, to: state)
            if pressed, let key = commandGesture.pendingHoldKey, commandHold == nil {
                commandHold = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(CommandDictationGesture.holdDuration)) } catch { return }
                    guard let self, let state = self.state else { return }
                    commandHold = nil
                    let current = NSEvent.modifierFlags
                    let side = key == 54 ? UInt(NX_DEVICERCMDKEYMASK) : UInt(NX_DEVICELCMDKEYMASK)
                    let otherSide = key == 54 ? UInt(NX_DEVICELCMDKEYMASK) : UInt(NX_DEVICERCMDKEYMASK)
                    guard state.voiceShortcutsEnabled, state.commandVoiceShortcut, current.rawValue & side != 0,
                          current.rawValue & otherSide == 0,
                          current.intersection([.control, .option, .shift, .function]).isEmpty else {
                        apply(commandGesture.cancelChord(commandPressed: current.contains(.command)), to: state)
                        return
                    }
                    apply(commandGesture.holdDue(timestamp: ProcessInfo.processInfo.systemUptime,
                        isRecording: state.isRecording && !state.isRecordingQuestion), to: state)
                }
            } else if !pressed || !isAlone {
                commandHold?.cancel()
                commandHold = nil
            }
        } else {
            commandHold?.cancel()
            commandHold = nil
            apply(commandGesture.cancelChord(commandPressed: event.modifierFlags.contains(.command)), to: state)
        }
        if event.keyCode == 62 {
            let pressed = event.modifierFlags.rawValue & UInt(NX_DEVICERCTLKEYMASK) != 0
            guard pressed != rightControlDown else { return }
            rightControlDown = pressed
            if pressed {
                guard event.modifierFlags.intersection([.command, .option, .shift, .function]).isEmpty,
                      !state.captureBusy else { return }
                state.startRecording(heldShortcut: true)
                rightControlStartedRecording = state.isRecording && !state.isRecordingQuestion
            } else if rightControlStartedRecording {
                rightControlStartedRecording = false
                state.releaseHeldShortcut()
            }
        }
    }

    private func apply(_ action: CommandDictationGesture.Action?, to state: AppState) {
        switch action {
        case .startToggle: state.hotkeyVoiceRequest()
        case .stopToggle:
            if state.isRecording && !state.isRecordingQuestion { state.stopRecording() }
        case .startHeld: state.startRecording(heldShortcut: true)
        case .stopHeld: state.releaseHeldShortcut()
        case nil: break
        }
    }
}
