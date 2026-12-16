import AVFoundation
import Foundation
import Speech

enum LocalSpeechModelStatus: Equatable, Sendable {
    case legacy
    case ready
    case needsDownload
    case downloading
    case unsupported
}

@MainActor
final class SpeechEngine {
    static let shared = SpeechEngine()
    private var isTranscribing = false

    private init() {}

    func localModelStatus(localeIdentifier: String) async -> LocalSpeechModelStatus {
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if let transcriber = await modernTranscriber(localeIdentifier: localeIdentifier) {
                let status = await modernStatus(for: transcriber)
                if status != .unsupported { return status }
            }
            return supportsLegacyRecognition(localeIdentifier: localeIdentifier) ? .legacy : .unsupported
        }
        #endif
        return .legacy
    }

    func installLocalModel(localeIdentifier: String) async throws {
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(macOS 26.0, *),
           let transcriber = await modernTranscriber(localeIdentifier: localeIdentifier) {
            let status = await modernStatus(for: transcriber)
            if status == .ready { return }
            guard status != .unsupported else { throw SpeechError.onDeviceUnavailable(localeIdentifier) }
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
            let installedStatus = await modernStatus(for: transcriber)
            if installedStatus == .ready { return }
            if installedStatus == .downloading { throw SpeechError.modelDownloading(localeIdentifier) }
            throw SpeechError.modelDownloadRequired(localeIdentifier)
        }
        #endif
        throw SpeechError.onDeviceUnavailable(localeIdentifier)
    }

    func transcribe(
        url: URL,
        localeIdentifier: String = "en-US",
        vocabulary: [String] = [],
        onProgress: (@MainActor (SpeechFileProgress) -> Void)? = nil,
        onPartial: (@MainActor (String) -> Void)? = nil
    ) async throws -> String {
        try Task.checkCancellation()
        guard !isTranscribing else { throw SpeechError.recognitionAlreadyRunning }
        isTranscribing = true
        defer { isTranscribing = false }

        // Keep the same exclusive session across reads, recognizer calls and cleanup.
        return try await SpeechFileTranscription.run(url: url, onProgress: onProgress, onPartial: onPartial) {
            file, partial in
            try await self.recognize(url: file, localeIdentifier: localeIdentifier,
                                     vocabulary: vocabulary, onPartial: partial)
        }
    }

    private func recognize(
        url: URL,
        localeIdentifier: String,
        vocabulary: [String],
        onPartial: (@MainActor (String) -> Void)?
    ) async throws -> String {
        try Task.checkCancellation()
        #if compiler(>=6.2) && canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if let transcriber = await modernTranscriber(localeIdentifier: localeIdentifier) {
                switch await modernStatus(for: transcriber) {
                case .ready:
                    return try await transcribeModern(url: url, transcriber: transcriber, vocabulary: vocabulary, onPartial: onPartial)
                case .needsDownload:
                    throw SpeechError.modelDownloadRequired(localeIdentifier)
                case .downloading:
                    throw SpeechError.modelDownloading(localeIdentifier)
                case .unsupported, .legacy:
                    break
                }
            }
            guard supportsLegacyRecognition(localeIdentifier: localeIdentifier) else {
                throw SpeechError.onDeviceUnavailable(localeIdentifier)
            }
        }
        #endif
        return try await transcribeLegacy(url: url, localeIdentifier: localeIdentifier, vocabulary: vocabulary, onPartial: onPartial)
    }

    private func transcribeLegacy(
        url: URL,
        localeIdentifier: String,
        vocabulary: [String],
        onPartial: (@MainActor (String) -> Void)?
    ) async throws -> String {
        try Task.checkCancellation()
        let authStatus = SFSpeechRecognizer.authorizationStatus()
        guard authStatus == .authorized else {
            throw SpeechError.notAuthorized(status: authStatus.rawValue)
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)) else {
            throw SpeechError.noRecognizer(localeIdentifier)
        }
        guard recognizer.supportsOnDeviceRecognition else {
            throw SpeechError.onDeviceUnavailable(localeIdentifier)
        }
        guard recognizer.isAvailable else {
            throw SpeechError.recognizerUnavailable
        }

        recognizer.defaultTaskHint = .dictation
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.contextualStrings = vocabulary
        request.shouldReportPartialResults = onPartial != nil
        let run = SpeechRecognitionRun(recognizer: recognizer, onPartial: onPartial)

        let transcript = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                run.start(request: request, continuation: continuation)
            }
        } onCancel: {
            Task { @MainActor in run.cancel() }
        }
        try Task.checkCancellation()
        return transcript
    }

    private func supportsLegacyRecognition(localeIdentifier: String) -> Bool {
        SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))?.supportsOnDeviceRecognition ?? false
    }

    var isOnDeviceSupported: Bool {
        supportsLegacyRecognition(localeIdentifier: "en-US")
    }
    var isRecognizerAvailable: Bool {
        SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.isAvailable ?? false
    }
    var speechAuthStatus: Int {
        SFSpeechRecognizer.authorizationStatus().rawValue
    }
}

// FoundationModels is present in the same macOS SDK generation as SpeechAnalyzer.
#if compiler(>=6.2) && canImport(FoundationModels)
@available(macOS 26.0, *)
private extension SpeechEngine {
    func modernTranscriber(localeIdentifier: String) async -> SpeechTranscriber? {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeIdentifier))
        else { return nil }
        return SpeechTranscriber(locale: locale, preset: .transcription)
    }

    func modernStatus(for transcriber: SpeechTranscriber) async -> LocalSpeechModelStatus {
        switch await AssetInventory.status(forModules: [transcriber]) {
        case .installed: return .ready
        case .downloading: return .downloading
        case .supported: return .needsDownload
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    func transcribeModern(
        url: URL,
        transcriber: SpeechTranscriber,
        vocabulary: [String],
        onPartial: (@MainActor (String) -> Void)?
    ) async throws -> String {
        try Task.checkCancellation()
        let audio = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings = [.general: vocabulary]
            try await analyzer.setContext(context)
        }
        return try await withTaskCancellationHandler {
            async let transcript = collectSpeech(from: transcriber, onPartial: onPartial)
            do {
                guard let end = try await analyzer.analyzeSequence(from: audio) else {
                    throw SpeechError.noSpeechDetected
                }
                try await analyzer.finalizeAndFinish(through: end)
                let text = try await transcript
                try Task.checkCancellation()
                guard !text.isEmpty else { throw SpeechError.noSpeechDetected }
                return text
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    func collectSpeech(
        from transcriber: SpeechTranscriber,
        onPartial: (@MainActor (String) -> Void)?
    ) async throws -> String {
        var transcript = ""
        for try await result in transcriber.results where result.isFinal {
            let segment = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !segment.isEmpty else { continue }
            SpeechFileTranscription.append(segment, to: &transcript)
            onPartial?(transcript)
        }
        return transcript
    }
}
#endif

@MainActor
private final class SpeechRecognitionRun {
    private let recognizer: SFSpeechRecognizer
    private let onPartial: (@MainActor (String) -> Void)?
    private var continuation: CheckedContinuation<String, Error>?
    private var task: SFSpeechRecognitionTask?
    private var timeout: Task<Void, Never>?

    private enum Event: Sendable {
        case partial(String)
        case final(String)
        case failure(Error)
    }

    init(recognizer: SFSpeechRecognizer, onPartial: (@MainActor (String) -> Void)?) {
        self.recognizer = recognizer
        self.onPartial = onPartial
    }

    func start(request: SFSpeechRecognitionRequest, continuation: CheckedContinuation<String, Error>) {
        self.continuation = continuation
        guard !Task.isCancelled else {
            cancel()
            return
        }
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let event: Event
            if let result, result.isFinal {
                event = .final(result.bestTranscription.formattedString)
            } else if let error {
                event = .failure(error)
            } else if let result {
                event = .partial(result.bestTranscription.formattedString)
            } else {
                return
            }
            Task { @MainActor [weak self] in self?.receive(event) }
        }
        armTimeout()
    }

    /// Stall timeout, not total timeout: partial results prove the recognizer
    /// is alive on long files, so each partial re-arms the timer.
    private func armTimeout() {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(60))
                self?.finish(with: .failure(SpeechError.timedOut))
            } catch is CancellationError {
                // A terminal recognition callback or caller cancellation stopped this timer.
            } catch {
                self?.finish(with: .failure(error))
            }
        }
    }

    func cancel() {
        finish(with: .failure(CancellationError()))
    }

    private func receive(_ event: Event) {
        guard continuation != nil else { return }
        switch event {
        case .partial(let text):
            armTimeout()
            onPartial?(text)
        case .final(let text):
            let transcript = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if transcript.isEmpty {
                finish(with: .failure(SpeechError.noSpeechDetected))
            } else {
                finish(with: .success(transcript))
            }
        case .failure(let error):
            finish(with: .failure(error))
        }
    }

    private func finish(with result: Result<String, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        timeout?.cancel()
        timeout = nil
        if case .failure = result { task?.cancel() }
        task = nil
        continuation.resume(with: result)
    }
}

enum SpeechError: LocalizedError {
    case notAuthorized(status: Int)
    case noRecognizer(String)
    case onDeviceUnavailable(String)
    case recognizerUnavailable
    case recognitionAlreadyRunning
    case timedOut
    case unreadableAudio
    case noSpeechDetected
    case modelDownloadRequired(String)
    case modelDownloading(String)
    case partialFailure(transcript: String, completedSeconds: Double)

    var errorDescription: String? {
        switch self {
        case .notAuthorized:
            return "Allow Speech Recognition in System Settings."
        case .noRecognizer(let locale):
            return "Speech Recognition does not support \(locale). Choose a different speech language."
        case .onDeviceUnavailable(let locale):
            return "On-device recognition is unavailable for \(locale). Choose a supported speech language."
        case .recognizerUnavailable:
            return "Speech Recognition is temporarily unavailable. Try again."
        case .recognitionAlreadyRunning:
            return "A transcription is already in progress."
        case .timedOut:
            return "Speech Recognition timed out. Try again with a shorter recording."
        case .unreadableAudio:
            return "Couldn’t read the complete local audio file."
        case .noSpeechDetected:
            return "No speech was detected."
        case .modelDownloadRequired(let locale):
            return "Download the local speech model for \(locale) before transcribing."
        case .modelDownloading(let locale):
            return "The local speech model for \(locale) is still downloading."
        case let .partialFailure(_, completedSeconds):
            return "Transcription stopped after \(Int(completedSeconds)) seconds. The completed part was preserved; the recording is saved to retry the rest."
        }
    }
}

