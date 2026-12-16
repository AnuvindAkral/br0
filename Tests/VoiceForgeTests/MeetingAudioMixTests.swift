import AVFoundation
import Foundation
import Testing
@testable import VoiceForge

@MainActor
@Suite struct MeetingAudioMixTests {
    @Test func offsetsDifferentInputFormatsAndLeavesBothOriginalsIntact() async throws {
        guard #available(macOS 15.0, *) else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let systemURL = directory.appendingPathComponent("system.wav")
        let microphoneURL = directory.appendingPathComponent("microphone.wav")
        let outputURL = directory.appendingPathComponent("combined.wav")
        try writeTone(to: systemURL, rate: 48_000, channels: 2, duration: 1.2,
                      frequency: 440, audible: [0..<0.28, 0.60..<1.08])
        try writeTone(to: microphoneURL, rate: 44_100, channels: 1, duration: 1,
                      frequency: 710, audible: [0..<1])
        let systemOriginal = try Data(contentsOf: systemURL)
        let microphoneOriginal = try Data(contentsOf: microphoneURL)

        try await MeetingAudioMix.render(
            system: .init(url: systemURL, start: CMTime(seconds: 42, preferredTimescale: 48_000)),
            microphone: .init(url: microphoneURL, start: CMTime(seconds: 42.75, preferredTimescale: 48_000)),
            outputURL: outputURL
        )

        let audio = try AVAudioFile(forReading: outputURL)
        let rate = audio.processingFormat.sampleRate
        #expect(abs(Double(audio.length) / rate - 1.75) < 0.08)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)))
        try audio.read(into: buffer)
        try #require(Int(buffer.frameLength) >= Int(1.50 * rate))
        let channels = try #require(buffer.floatChannelData)
        let samples = channels[0]
        func magnitude(at window: Range<Double>) -> Double {
            let start = Int(window.lowerBound * rate)
            let end = Int(window.upperBound * rate)
            return sqrt((start..<end).reduce(0.0) { sum, frame in
                let sample = Double(samples[frame * buffer.stride])
                return sum + sample * sample
            } / Double(end - start))
        }
        func toneMagnitude(_ frequency: Double, at window: Range<Double>) -> Double {
            let frames = Int(window.lowerBound * rate)..<Int(window.upperBound * rate)
            var sine = 0.0
            var cosine = 0.0
            for frame in frames {
                let phase = 2 * Double.pi * frequency * Double(frame) / rate
                let sample = Double(samples[frame * buffer.stride])
                sine += sample * sin(phase)
                cosine += sample * cos(phase)
            }
            return 2 * hypot(sine, cosine) / Double(frames.count)
        }
        #expect(magnitude(at: 0.10..<0.20) > 0.07)  // System starts on its own.
        #expect(magnitude(at: 0.38..<0.50) < 0.04)  // The silence before the microphone survives.
        #expect(magnitude(at: 0.63..<0.71) > 0.07)  // System resumes before the microphone onset.
        #expect(toneMagnitude(710, at: 0.63..<0.71) < 0.04)
        #expect(toneMagnitude(440, at: 0.85..<1.0) > 0.07)
        #expect(toneMagnitude(710, at: 0.85..<1.0) > 0.07)  // Both tones survive the overlap.
        #expect(magnitude(at: 1.30..<1.50) > 0.07)  // Microphone continues after system audio ends.
        #expect(try Data(contentsOf: systemURL) == systemOriginal)
        #expect(try Data(contentsOf: microphoneURL) == microphoneOriginal)
    }

    @Test func refusesAnExistingDestinationAndRejectsUnrelatedClocks() async throws {
        guard #available(macOS 15.0, *) else { return }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let output = directory.appendingPathComponent("existing.wav")
        let original = Data("Existing recording".utf8)
        try original.write(to: output)
        let track = MeetingAudioMix.Track(url: directory.appendingPathComponent("input.wav"), start: .zero)
        let otherClock = MeetingAudioMix.Track(url: directory.appendingPathComponent("other.wav"),
                                               start: CMTime(value: 1, timescale: 1, flags: .valid, epoch: 1))

        await #expect(throws: MeetingAudioMix.RenderError.destinationExists) {
            try await MeetingAudioMix.render(system: track, microphone: track, outputURL: output)
        }
        #expect(try Data(contentsOf: output) == original)
        let absent = directory.appendingPathComponent("absent.wav")
        await #expect(throws: MeetingAudioMix.RenderError.invalidTiming) {
            try await MeetingAudioMix.render(system: track, microphone: otherClock, outputURL: absent)
        }
        #expect(!FileManager.default.fileExists(atPath: absent.path))
    }

    @available(macOS 15.0, *)
    private func writeTone(to url: URL, rate: Double, channels: AVAudioChannelCount, duration: Double,
                           frequency: Double, audible: [Range<Double>]) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
        let frames = AVAudioFrameCount(duration * rate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        let data = try #require(buffer.floatChannelData)
        buffer.frameLength = frames
        for frame in 0..<Int(frames) {
            let time = Double(frame) / rate
            let sample = audible.contains(where: { $0.contains(time) }) ? Float(0.6 * sin(2 * .pi * frequency * time)) : 0
            for channel in 0..<Int(channels) { data[channel][frame] = sample }
        }
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16,
        ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        try file.write(from: buffer)
        file.close()
    }
}
