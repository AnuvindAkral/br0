import Foundation
import AVFoundation
import Accelerate

// MARK: - Audio capture (microphone)

@MainActor
final class AudioCapture {
    private var engine: AVAudioEngine?
    private var recordingFile: MicRecordingFile?
    private var url: URL?

    var onLevel: ((Float) -> Void)?
    var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?

    func start() throws {
        guard engine == nil else { throw AudioCaptureError.alreadyRecording }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw AudioCaptureError.microphoneNotAuthorized
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioCaptureError.microphoneUnavailable
        }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("speakez-\(UUID().uuidString).wav")
        let recordingFile: MicRecordingFile
        do {
            var settings = format.settings
            settings[AVLinearPCMIsNonInterleaved] = false
            recordingFile = MicRecordingFile(
                file: try AVAudioFile(
                    forWriting: url,
                    settings: settings,
                    commonFormat: format.commonFormat,
                    interleaved: format.isInterleaved
                )
            )
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable [weak self] buffer, _ in
            recordingFile.write(buffer)
            self?.onBuffer?(buffer)
            let frameLength = Int(buffer.frameLength)
            if let channel = buffer.floatChannelData?[0], frameLength > 0 {
                var rms: Float = 0
                vDSP_rmsqv(channel, vDSP_Stride(buffer.stride), &rms, vDSP_Length(frameLength))
                let power = min(0, 20 * log10f(max(0.0001, rms)))
                let level = (power + 80) / 80
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.url == url else { return }
                    self.onLevel?(level)
                }
            }
        }

        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            engine.stop()
            _ = recordingFile.finish()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        self.engine = engine
        self.recordingFile = recordingFile
        self.url = url
    }

    func stop() throws -> URL {
        guard let (url, hasAudio, writeError) = finish() else { throw AudioCaptureError.notRecording }
        guard hasAudio else {
            try? FileManager.default.removeItem(at: url)
            throw writeError ?? AudioCaptureError.emptyRecording
        }
        if let writeError {
            throw AudioCaptureError.incompleteRecording(url: url, underlyingError: writeError)
        }
        return url
    }

    func cancel() {
        guard let (url, _, _) = finish() else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func finish() -> (URL, Bool, Error?)? {
        guard let engine, let recordingFile, let url else { return nil }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        let (hasAudio, writeError) = recordingFile.finish()
        self.engine = nil
        self.recordingFile = nil
        self.url = nil
        return (url, hasAudio, writeError)
    }
}

private final class MicRecordingFile: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var hasAudio = false
    private var writeError: Error?

    init(file: AVAudioFile) {
        self.file = file
    }

    func write(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard let file, buffer.frameLength > 0, writeError == nil else { return }
            do {
                try file.write(from: buffer)
                hasAudio = true
            } catch {
                writeError = error
            }
        }
    }

    func finish() -> (Bool, Error?) {
        lock.withLock {
            if #available(macOS 15.0, *) { file?.close() }
            file = nil
            return (hasAudio, writeError)
        }
    }
}

enum AudioCaptureError: LocalizedError {
    case alreadyRecording
    case microphoneNotAuthorized
    case microphoneUnavailable
    case notRecording
    case emptyRecording
    case incompleteRecording(url: URL, underlyingError: Error)

    var errorDescription: String? {
        switch self {
        case .alreadyRecording: return "A microphone recording is already in progress."
        case .microphoneNotAuthorized: return "Allow microphone access in System Settings."
        case .microphoneUnavailable: return "No usable microphone is available. Check your input device in Sound settings."
        case .notRecording: return "There is no microphone recording to stop."
        case .emptyRecording: return "The microphone did not return any audio."
        case .incompleteRecording(let url, let error):
            return "Recording stopped early. The audio captured so far is at \(url.path). \(error.localizedDescription)"
        }
    }
}
