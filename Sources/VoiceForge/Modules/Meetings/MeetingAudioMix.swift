import AVFoundation
import Foundation

@available(macOS 15.0, *)
@MainActor
enum MeetingAudioMix {
    struct Track: Sendable {
        let url: URL
        /// Presentation time of the first sample, measured on the shared stream clock.
        let start: CMTime
    }

    enum RenderError: LocalizedError {
        case invalidDestination
        case destinationExists
        case invalidTiming
        case missingAudio
        case cannotCreateTrack
        case cannotExport

        var errorDescription: String? {
            switch self {
            case .invalidDestination: "Choose a local WAV destination separate from both recordings."
            case .destinationExists: "A file already exists at the combined recording destination."
            case .invalidTiming: "The recording clocks could not be aligned or the capture exceeds four hours."
            case .missingAudio: "The combined recording needs readable audio from both capture sources."
            case .cannotCreateTrack: "Couldn’t prepare both audio tracks for transcription."
            case .cannotExport: "Couldn’t create a readable combined audio recording."
            }
        }
    }

    /// The input tracks must already include silence for any gaps after their first sample.
    /// Rendering preserves both originals and publishes the output only after checking it.
    static func render(system: Track, microphone: Track, outputURL: URL) async throws {
        let files = FileManager.default
        guard outputURL.isFileURL, outputURL.pathExtension.lowercased() == "wav",
              system.url.isFileURL, microphone.url.isFileURL,
              outputURL.standardizedFileURL != system.url.standardizedFileURL,
              outputURL.standardizedFileURL != microphone.url.standardizedFileURL else {
            throw RenderError.invalidDestination
        }
        guard !files.fileExists(atPath: outputURL.path) else { throw RenderError.destinationExists }
        guard system.start.isNumeric, microphone.start.isNumeric, system.start.epoch == microphone.start.epoch else {
            throw RenderError.invalidTiming
        }

        let staging = outputURL.deletingLastPathComponent()
            .appendingPathComponent(".saytuck-mix-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: staging) }
        let stagedOutput = staging.appendingPathComponent("meeting.wav")
        let origin = CMTimeMinimum(system.start, microphone.start)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1) else {
            throw RenderError.cannotCreateTrack
        }
        var aligned: [(file: AVAudioFile, offset: AVAudioFramePosition)] = []
        for (index, track) in [system, microphone].enumerated() {
            let file = try AVAudioFile(forReading: track.url)
            let rate = file.processingFormat.sampleRate
            guard file.length > 0, rate.isFinite, rate > 0 else { throw RenderError.missingAudio }
            let seconds = CMTimeGetSeconds(CMTimeSubtract(track.start, origin))
            let end = seconds + Double(file.length) / rate
            guard seconds >= 0, end.isFinite, end <= 4 * 60 * 60 else { throw RenderError.invalidTiming }
            let normalized = try await normalize(file, to: format,
                staging.appendingPathComponent("input-\(index).wav"))
            aligned.append((normalized, AVAudioFramePosition((seconds * format.sampleRate).rounded())))
        }
        try await mix(aligned, format: format, into: stagedOutput)
        try Task.checkCancellation()
        guard let rendered = try? AVAudioFile(forReading: stagedOutput), rendered.length > 0,
              rendered.fileFormat.channelCount > 0 else { throw RenderError.cannotExport }
        try files.moveItem(at: stagedOutput, to: outputURL)
    }

    private static let blockSize: AVAudioFrameCount = 8_192

    private static func normalize(_ input: AVAudioFile, to format: AVAudioFormat, _ url: URL) async throws -> AVAudioFile {
        if input.processingFormat == format { return input }
        guard let converter = AVAudioConverter(from: input.processingFormat, to: format),
              let source = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: blockSize),
              let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: blockSize) else {
            throw RenderError.cannotCreateTrack
        }
        converter.downmix = true
        converter.primeMethod = .none
        let output = try writer(for: url, format: format)
        defer { output.close() }
        var batches = 0
        while true {
            try Task.checkCancellation()
            var conversionError: NSError?
            var readError: Error?
            let status = converter.convert(to: converted, error: &conversionError) { packets, state in
                let remaining = input.length - input.framePosition
                guard remaining > 0 else {
                    state.pointee = .endOfStream
                    return nil
                }
                let count = min(remaining, Int64(packets), Int64(source.frameCapacity))
                do {
                    try input.read(into: source, frameCount: AVAudioFrameCount(count))
                    if source.frameLength > 0 {
                        state.pointee = .haveData
                        return source
                    }
                } catch {
                    readError = error
                }
                state.pointee = .endOfStream
                return nil
            }
            if let readError { throw readError }
            if let conversionError { throw conversionError }
            if status == .error { throw RenderError.cannotCreateTrack }
            if converted.frameLength > 0 { try output.write(from: converted) }
            if status == .endOfStream { break }
            guard converted.frameLength > 0 else { throw RenderError.cannotCreateTrack }
            batches += 1
            if batches.isMultiple(of: 32) { await Task.yield() }
        }
        output.close()
        let normalized = try AVAudioFile(forReading: url)
        guard normalized.length > 0 else { throw RenderError.missingAudio }
        return normalized
    }

    private static func mix(_ tracks: [(file: AVAudioFile, offset: AVAudioFramePosition)], format: AVAudioFormat,
                            into url: URL) async throws {
        guard let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: blockSize),
              let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: blockSize),
              let samples = source.floatChannelData?[0], let mixed = result.floatChannelData?[0] else {
            throw RenderError.cannotCreateTrack
        }
        let output = try writer(for: url, format: format)
        defer { output.close() }
        let end = tracks.map { $0.offset + $0.file.length }.max() ?? 0
        var position: AVAudioFramePosition = 0
        var batches = 0
        while position < end {
            try Task.checkCancellation()
            let count = min(Int64(blockSize), end - position)
            result.frameLength = AVAudioFrameCount(count)
            for frame in 0..<Int(count) { mixed[frame] = 0 }
            for (file, offset) in tracks {
                let lead = max(0, offset - position)
                let available = min(count - lead, file.length - file.framePosition)
                guard available > 0 else { continue }
                try file.read(into: source, frameCount: AVAudioFrameCount(available))
                guard source.frameLength == available else { throw RenderError.cannotExport }
                // Keep headroom when both tracks contain speech at the same moment.
                for frame in 0..<Int(available) { mixed[Int(lead) + frame] += samples[frame] * 0.5 }
            }
            try output.write(from: result)
            position += count
            batches += 1
            if batches.isMultiple(of: 32) { await Task.yield() }
        }
    }

    private static func writer(for url: URL, format: AVAudioFormat) throws -> AVAudioFile {
        try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }
}
