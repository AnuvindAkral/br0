import Foundation
import EventKit
import ScreenCaptureKit
import CoreMedia

// MARK: - Meeting detection

@MainActor
final class MeetingDetector {
    private let store = EKEventStore()
    func requestAccess() async -> Bool {
        do {
            if #available(macOS 14.0, *) {
                return try await store.requestFullAccessToEvents()
            } else {
                return try await store.requestAccess(to: .event)
            }
        } catch { return false }
    }
    func upcomingMeetings(within minutes: Int = 30) -> [EKEvent] {
        let now = Date()
        let end = now.addingTimeInterval(TimeInterval(minutes * 60))
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let events = store.events(matching: predicate)
        return events.filter { ev in
            let title = (ev.title ?? "").lowercased()
            return title.contains("zoom") || title.contains("meet") || title.contains("teams") || title.contains("call") || ev.location?.lowercased().contains("http") == true || ev.url != nil
        }
    }
}

// MARK: - System audio capture

@MainActor
final class SystemAudioCapture: NSObject {
    private var stream: SCStream?
    private var outputURL: URL?
    private(set) var lastAudioURL: URL?
    private(set) var lastTranscript: String = ""

    func start() async throws -> URL {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first else {
            throw NSError(domain: "VF", code: 2, userInfo: [NSLocalizedDescriptionKey: "No display"])
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("speakez-sys-\(UUID().uuidString).mov")
        self.outputURL = url

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        self.stream = stream

        if #available(macOS 15.0, *) {
            let recConfig = SCRecordingOutputConfiguration()
            recConfig.outputURL = url
            recConfig.videoCodecType = .h264
            let recordingOutput = SCRecordingOutput(configuration: recConfig, delegate: self)
            try stream.addRecordingOutput(recordingOutput)
        }
        try await stream.startCapture()
        return url
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        if let videoURL = outputURL {
            let audioURL = videoURL.deletingPathExtension().appendingPathExtension("m4a")
            let asset = AVURLAsset(url: videoURL)
            if let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
                exporter.outputURL = audioURL
                exporter.outputFileType = .m4a
                let dur = (try? await asset.load(.duration)) ?? .zero
                exporter.timeRange = CMTimeRange(start: .zero, duration: dur)
                await exporter.export()
                if exporter.status == .completed {
                    lastAudioURL = audioURL
                }
            }
        }
    }
}

extension SystemAudioCapture: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) { }
}

@available(macOS 15.0, *)
extension SystemAudioCapture: SCRecordingOutputDelegate {
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) { }
    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) { }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { }
}

// MARK: - Keyboard shortcut engine

@MainActor
final class ShortcutEngine {
    weak var state: AppState?
    private var lastRightCommandTap: Date?
    private var monitors: [Any] = []

    init(state: AppState?) { self.state = state }

    func start() {
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.handle(e) } ?? 0)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.handle(e); return e } ?? 0)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { self?.cancel() } } ?? 0)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { self?.cancel() }; return e } ?? 0)
    }

    private func handle(_ e: NSEvent) {
        guard let state = state else { return }
        if e.keyCode == 54 && e.modifierFlags.contains(.command) {
            let now = Date()
            if let last = lastRightCommandTap, now.timeIntervalSince(last) < 0.35 {
                lastRightCommandTap = nil
                Task { @MainActor in state.toggleRecording() }
            } else {
                lastRightCommandTap = now
            }
        }
        if e.keyCode == 62 {
            if e.modifierFlags.contains(.control) {
                if !state.isRecording { Task { @MainActor in state.startRecording() } }
            } else {
                if state.isRecording { Task { @MainActor in state.stopRecording() } }
            }
        }
    }

    private func cancel() {
        guard let state = state, state.isRecording else { return }
        state.cancelRecording()
    }
}
