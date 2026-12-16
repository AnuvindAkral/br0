import AVFoundation
import Foundation
import Speech

/// Live partial-transcript preview while recording, for the notch only.
/// Preview text is provisional and is never inserted anywhere: finals always
/// come from the existing file transcription path at stop. Prefers the
/// SpeechAnalyzer volatile-results path on macOS 26+, falling back silently
/// to the legacy partial-results recognizer.
final class LivePreviewSession: @unchecked Sendable {
    private enum Backend { case none, legacy, modern }

    private let lock = NSLock()
    private var backend: Backend = .none
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var modernEngine: AnyObject?
    /// Composed preview (settled text plus the live tail), for the notch.
    var onPartial: (@MainActor (String) -> Void)?
    /// The current provisional utterance only. Never inserted, never stored.
    var onLiveText: (@MainActor (String) -> Void)?
    /// A settled segment. The meeting copilot uses these as detection input.
    var onFinalSegment: (@MainActor (String) -> Void)?

    var isActive: Bool {
        lock.withLock { backend != .none }
    }

    @discardableResult
    func start(localeIdentifier: String, vocabulary: [String]) async -> Bool {
        stop()
        if #available(macOS 26.0, *),
           let engine = await ModernPreviewEngine.tryStart(
               localeIdentifier: localeIdentifier,
               onPreview: onPartial, onLiveText: onLiveText, onFinalSegment: onFinalSegment) {
            lock.withLock {
                modernEngine = engine
                backend = .modern
            }
            return true
        }
        return startLegacy(localeIdentifier: localeIdentifier, vocabulary: vocabulary)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        switch lock.withLock({ backend }) {
        case .modern:
            if #available(macOS 26.0, *),
               let engine = lock.withLock({ modernEngine as? ModernPreviewEngine }) {
                engine.append(buffer)
            }
        case .legacy:
            lock.withLock { request?.append(buffer) }
        case .none:
            break
        }
    }

    func stop() {
        var legacyPair: (SFSpeechAudioBufferRecognitionRequest?, SFSpeechRecognitionTask?) = (nil, nil)
        var modern: AnyObject?
        lock.withLock {
            legacyPair = (request, task)
            request = nil
            task = nil
            modern = modernEngine
            modernEngine = nil
            backend = .none
        }
        legacyPair.0?.endAudio()
        legacyPair.1?.cancel()
        if #available(macOS 26.0, *), let engine = modern as? ModernPreviewEngine {
            engine.stop()
        }
    }

    static func composePreview(finalized: String, volatile: String) -> String {
        let settled = finalized.trimmingCharacters(in: .whitespacesAndNewlines)
        let live = volatile.trimmingCharacters(in: .whitespacesAndNewlines)
        if settled.isEmpty { return live }
        if live.isEmpty { return settled }
        return settled + " " + live
    }

    private func startLegacy(localeIdentifier: String, vocabulary: [String]) -> Bool {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else { return false }
        recognizer.defaultTaskHint = .dictation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        if !vocabulary.isEmpty { request.contextualStrings = vocabulary }
        lock.withLock {
            self.request = request
            backend = .legacy
        }
        let task = recognizer.recognitionTask(with: request) { [weak self] result, _ in
            guard let self, let result else { return }
            let text = result.bestTranscription.formattedString
            let callback = self.onPartial
            let live = self.onLiveText
            Task { @MainActor in
                callback?(text)
                live?(text)
            }
        }
        lock.withLock { self.task = task }
        return true
    }
}

@available(macOS 26.0, *)
private final class ModernPreviewEngine: @unchecked Sendable {
    private let lock = NSLock()
    private let analyzer: SpeechAnalyzer
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let targetFormat: AVAudioFormat
    private let onPreview: (@MainActor (String) -> Void)?
    private let onLiveText: (@MainActor (String) -> Void)?
    private let onFinalSegment: (@MainActor (String) -> Void)?
    private var converter: AVAudioConverter?
    private var finalized = ""
    private var volatile = ""
    private var resultsTask: Task<Void, Never>?

    private init(analyzer: SpeechAnalyzer,
                 continuation: AsyncStream<AnalyzerInput>.Continuation,
                 targetFormat: AVAudioFormat,
                 onPreview: (@MainActor (String) -> Void)?,
                 onLiveText: (@MainActor (String) -> Void)?,
                 onFinalSegment: (@MainActor (String) -> Void)?) {
        self.analyzer = analyzer
        self.continuation = continuation
        self.targetFormat = targetFormat
        self.onPreview = onPreview
        self.onLiveText = onLiveText
        self.onFinalSegment = onFinalSegment
    }

    static func tryStart(localeIdentifier: String,
                         onPreview: (@MainActor (String) -> Void)?,
                         onLiveText: (@MainActor (String) -> Void)?,
                         onFinalSegment: (@MainActor (String) -> Void)?) async -> ModernPreviewEngine? {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeIdentifier))
        else { return nil }
        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: [.audioTimeRange]
        )
        guard await AssetInventory.status(forModules: [transcriber]) == .installed,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        else { return nil }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let engine = ModernPreviewEngine(analyzer: analyzer, continuation: continuation,
                                         targetFormat: format, onPreview: onPreview,
                                         onLiveText: onLiveText, onFinalSegment: onFinalSegment)
        do {
            try await analyzer.start(inputSequence: stream)
        } catch {
            return nil
        }
        engine.resultsTask = Task {
            do {
                for try await result in transcriber.results {
                    let segment = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    let preview = engine.ingest(segment: segment, isFinal: result.isFinal)
                    let settled = engine.onFinalSegment
                    let live = engine.onLiveText
                    let onPreview = engine.onPreview
                    await MainActor.run {
                        if result.isFinal { settled?(segment) } else { live?(segment) }
                        onPreview?(preview)
                    }
                }
            } catch {
                // Session ended or failed; preview simply stops.
            }
        }
        return engine
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let converted = convert(buffer) else { return }
        continuation.yield(AnalyzerInput(buffer: converted))
    }

    func stop() {
        continuation.finish()
        let analyzer = self.analyzer
        let task = resultsTask
        Task {
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            task?.cancel()
        }
    }

    private func ingest(segment: String, isFinal: Bool) -> String {
        lock.withLock {
            if isFinal {
                if !segment.isEmpty {
                    SpeechFileTranscription.append(segment, to: &finalized)
                }
                volatile = ""
            } else {
                volatile = segment
            }
            return LivePreviewSession.composePreview(finalized: finalized, volatile: volatile)
        }
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == targetFormat { return buffer }
        let converter = lock.withLock { () -> AVAudioConverter? in
            if let existing = self.converter { return existing }
            let created = AVAudioConverter(from: buffer.format, to: targetFormat)
            self.converter = created
            return created
        }
        guard let converter else { return nil }
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 4096
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return nil }
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            outStatus.pointee = .haveData
            return buffer
        }
        guard error == nil, status != .error, output.frameLength > 0 else { return nil }
        return output
    }
}
