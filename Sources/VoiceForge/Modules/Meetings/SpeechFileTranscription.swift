import AVFoundation
import Foundation

/// Times are positions in the original recording, including pauses, not word alignments.
struct SpeechFileProgress: Equatable, Sendable {
    struct Segment: Equatable, Sendable {
        let startSeconds: TimeInterval
        let endSeconds: TimeInterval
        let text: String
    }

    let totalSeconds: TimeInterval
    /// Nil at the start. An empty text means this window had no recognizable speech.
    let segment: Segment?
    var completedSeconds: TimeInterval { segment?.endSeconds ?? 0 }
    var fractionCompleted: Double { completedSeconds / totalSeconds }
}

/// File reads and PCM writes run off the main actor. Only the recognizer and callbacks need it.
enum SpeechFileTranscription {
    typealias Partial = @MainActor (String) -> Void
    typealias Recognize = @MainActor (URL, Partial?) async throws -> String

    static func run(
        url: URL,
        onProgress: (@MainActor (SpeechFileProgress) -> Void)? = nil,
        onPartial: Partial? = nil,
        chunkTimeout: Duration = .seconds(90),
        recognize: @escaping Recognize
    ) async throws -> String {
        try Task.checkCancellation()
        guard url.isFileURL else { throw SpeechError.unreadableAudio }
        let input = try AVAudioFile(forReading: url)
        let frames = input.length
        let rate = input.processingFormat.sampleRate
        // SFSpeechRecognizer advises planning for one minute. Leave headroom per request.
        guard frames > 0, rate.isFinite, rate > 0,
              let limit = Int64(exactly: (rate * 45).rounded(.down)), limit > 0 else {
            throw SpeechError.unreadableAudio
        }
        let total = Double(frames) / rate
        await onProgress?(.init(totalSeconds: total, segment: nil))
        try Task.checkCancellation()

        // Short dictation goes straight to the existing recognizer without decoding or staging.
        if frames <= limit {
            let text = try await recognizeChunk(url, timeout: chunkTimeout, onPartial: onPartial, recognize: recognize)
            try Task.checkCancellation()
            guard !text.isEmpty else { throw SpeechError.noSpeechDetected }
            await onProgress?(.init(totalSeconds: total, segment: .init(startSeconds: 0, endSeconds: total, text: text)))
            try Task.checkCancellation()
            return text
        }

        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }

        var transcript = ""
        var position: Int64 = 0
        while position < frames {
            try Task.checkCancellation()
            let chunk = directory.appendingPathComponent("\(position).wav")
            let count = try autoreleasepool {
                try writeChunk(from: input, remaining: frames - position, limit: limit, to: chunk)
            }
            try Task.checkCancellation()
            // A truncated or unfinalized staging file must not retire the original.
            guard try AVAudioFile(forReading: chunk).length == count else { throw SpeechError.unreadableAudio }
            let partial: Partial?
            if let onPartial {
                partial = { [prefix = transcript] update in
                    guard !Task.isCancelled else { return }
                    var draft = prefix
                    append(update.trimmingCharacters(in: .whitespacesAndNewlines), to: &draft)
                    onPartial(draft)
                }
            } else {
                partial = nil
            }

            let text: String
            do {
                text = try await recognizeChunk(chunk, timeout: chunkTimeout, onPartial: partial, recognize: recognize)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                try Task.checkCancellation()
                // Only skip explicit no-speech results. A failed request must never produce
                // a partial "success" that lets the caller retire the recovery recording.
                let failure = error as NSError
                if case SpeechError.noSpeechDetected = error {
                    text = ""
                } else if failure.domain == "kAFAssistantErrorDomain", failure.code == 1110 {
                    text = "" // SFSpeechRecognitionTask's documented "failed to recognize any speech".
                } else if !transcript.isEmpty {
                    throw SpeechError.partialFailure(transcript: transcript,
                                                     completedSeconds: Double(position) / rate)
                } else {
                    throw error
                }
            }
            try files.removeItem(at: chunk)
            try Task.checkCancellation()
            append(text, to: &transcript)
            let start = position
            position += count
            if position == frames && transcript.isEmpty { throw SpeechError.noSpeechDetected }
            await onPartial?(transcript)
            try Task.checkCancellation()
            await onProgress?(.init(totalSeconds: total, segment: .init(
                startSeconds: Double(start) / rate, endSeconds: Double(position) / rate, text: text
            )))
        }
        try Task.checkCancellation()
        return transcript
    }

    // The legacy task also has its own 60-second timer. Bound stalls in the modern
    // analyzer too, and wait for cancellation to unwind before removing its input.
    private static func recognizeChunk(_ url: URL, timeout: Duration, onPartial: Partial?,
                                       recognize: @escaping Recognize) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await recognize(url, onPartial) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw SpeechError.timedOut
            }
            guard let text = try await group.next() else { throw CancellationError() }
            return text
        }
    }

    /// Sequential, nonoverlapping reads. Prefer a 150 ms pause in the last three
    /// seconds and leave at least five seconds for the tail, even just over the limit.
    private static func writeChunk(from input: AVAudioFile, remaining: Int64, limit: Int64, to url: URL) throws -> Int64 {
        let format = input.processingFormat
        let rate = format.sampleRate
        let last = remaining <= limit
        let target = last ? remaining : min(limit, remaining - Int64(5 * rate))
        let blockSize = AVAudioFrameCount(min(8_192, max(1, rate * 0.05)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: blockSize) else {
            throw SpeechError.unreadableAudio
        }
        let output = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
        ])
        defer { if #available(macOS 15.0, *) { output.close() } }

        var written: Int64 = 0
        var quietFrames: Int64 = 0
        while written < target {
            try Task.checkCancellation()
            let count = AVAudioFrameCount(min(Int64(blockSize), target - written))
            try input.read(into: buffer, frameCount: count)
            guard buffer.frameLength > 0 else { throw SpeechError.unreadableAudio }
            try output.write(from: buffer)
            written += Int64(buffer.frameLength)
            if !last, written >= target - Int64(3 * rate) {
                quietFrames = MeetingAudioLevel.rms(in: buffer) < 0.008 ? quietFrames + Int64(buffer.frameLength) : 0
                if Double(quietFrames) >= rate * 0.15 { break }
            }
        }
        return written
    }

    /// Use the same spacing between analyzer results and between audio windows.
    static func append(_ text: String, to transcript: inout String) {
        guard let first = text.first else { return }
        if let last = transcript.last, !last.isWhitespace, !first.isWhitespace,
           !".,!?;:%)]}’”。，、！？：；…」』】）".contains(first),
           !"([{‘“「『【（".contains(last), !unspaced(last), !unspaced(first) {
            transcript.append(" ")
        }
        transcript.append(text)
    }

    private static func unspaced(_ character: Character) -> Bool {
        String(character).range(
            of: #"[\p{Han}\p{Hiragana}\p{Katakana}\p{Thai}\p{Lao}\p{Khmer}\p{Myanmar}\u3000-\u303f\uff01-\uff65]"#,
            options: .regularExpression
        ) != nil
    }
}
