import Foundation
import Speech
import NaturalLanguage

// MARK: - Speech engine (on-device ASR)

@MainActor
final class SpeechEngine {
    static let shared = SpeechEngine()

    private init() {}

    /// Transcribe an audio file URL. Returns the final transcript.
    /// onPartial receives incremental partial results for real-time feedback.
    func transcribe(url: URL, onPartial: ((String) -> Void)? = nil) async throws -> String {
        let authStatus = SFSpeechRecognizer.authorizationStatus()
        guard authStatus == .authorized else {
            throw SpeechError.notAuthorized(status: authStatus.rawValue)
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            throw SpeechError.noRecognizer
        }
        guard recognizer.isAvailable else {
            throw SpeechError.recognizerUnavailable
        }

        recognizer.defaultTaskHint = .dictation
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.shouldReportPartialResults = true

        return try await withCheckedThrowingContinuation { cont in
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let error = error {
                    cont.resume(throwing: error)
                    return
                }
                guard let result = result else { return }
                if result.isFinal {
                    cont.resume(returning: result.bestTranscription.formattedString)
                } else {
                    onPartial?(result.bestTranscription.formattedString)
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                task.cancel()
            }
        }
    }

    var isOnDeviceSupported: Bool {
        SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.supportsOnDeviceRecognition ?? false
    }
    var isRecognizerAvailable: Bool {
        SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.isAvailable ?? false
    }
    var speechAuthStatus: Int {
        SFSpeechRecognizer.authorizationStatus().rawValue
    }
}

enum SpeechError: LocalizedError {
    case notAuthorized(status: Int)
    case noRecognizer
    case recognizerUnavailable

    var errorDescription: String? {
        switch self {
        case .notAuthorized(let s):
            return "Speech Recognition not authorized (status: \(s)). Grant in System Settings."
        case .noRecognizer:
            return "No recognizer for en-US"
        case .recognizerUnavailable:
            return "Recognizer not available"
        }
    }
}

