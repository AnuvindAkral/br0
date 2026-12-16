import AVFoundation
import Foundation
import Testing
@testable import VoiceForge

@MainActor
@Suite struct SpeechFileTranscriptionTests {
    @Test func shortDictationUsesOriginalURLOnceAndForwardsPartials() async throws {
        let fixture = try Fixture(seconds: 2)
        defer { fixture.remove() }
        var partials: [String] = []
        var progress: [SpeechFileProgress] = []
        var calls = 0
        let text = try await SpeechFileTranscription.run(url: fixture.url,
            onProgress: { progress.append($0) }, onPartial: { partials.append($0) }
        ) { url, partial in
            #expect(url == fixture.url)
            calls += 1
            partial?("quick")
            return "quick note"
        }
        #expect(calls == 1)
        #expect(text == "quick note")
        #expect(partials == ["quick"])
        #expect(progress.map(\.fractionCompleted) == [0, 1])
        #expect(progress.last?.segment == .init(startSeconds: 0, endSeconds: 2, text: text))
        try fixture.checkOriginal()
    }

    @Test func pauseCutPreservesEveryFrameAndReportsCumulativeTextAndSourceTimes() async throws {
        let fixture = try Fixture(seconds: 91, pause: 42.2..<42.9)
        defer { fixture.remove() }
        var partials: [String] = []
        var progress: [SpeechFileProgress] = []
        var samples: [Float] = []
        var chunks: [URL] = []
        let result = try await SpeechFileTranscription.run(url: fixture.url,
            onProgress: { progress.append($0) }, onPartial: { partials.append($0) }
        ) { url, partial in
            #expect(url != fixture.url)
            let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
            #expect(files == [url.lastPathComponent])
            chunks.append(url)
            let audio = try AVAudioFile(forReading: url)
            #expect(audio.processingFormat.sampleRate == Fixture.rate)
            #expect(audio.length <= Int64(45 * Fixture.rate))
            samples += try Fixture.samples(at: url)
            switch chunks.count {
            case 1: return " First "
            case 2: partial?("sec"); return "second"
            default: return "third."
            }
        }
        #expect(result == "First second third.")
        #expect(partials == ["First", "First sec", "First second", result])
        #expect(chunks.count == 3)
        #expect(try samples.elementsEqual(Fixture.samples(at: fixture.url)))
        #expect(progress.first?.fractionCompleted == 0)
        #expect(progress.last?.fractionCompleted == 1)
        let segments = progress.compactMap(\.segment)
        try #require(segments.count == 3)
        #expect(segments.map(\.text) == ["First", "second", "third."])
        #expect(segments[0].startSeconds == 0)
        #expect((42.2..<42.9).contains(segments[0].endSeconds))
        #expect(segments[1].startSeconds == segments[0].endSeconds)
        #expect(segments[2].startSeconds == segments[1].endSeconds)
        #expect(segments[2].endSeconds == 91)
        #expect(segments[2].endSeconds - segments[2].startSeconds >= 5)
        try fixture.checkOriginal(after: chunks)
    }

    @Test func silenceAdvancesTimeWithoutInventingTextOrDroppingRepeatedWords() async throws {
        let fixture = try Fixture(seconds: 145)
        defer { fixture.remove() }
        var progress: [SpeechFileProgress] = []
        var calls = 0
        let text = try await SpeechFileTranscription.run(url: fixture.url, onProgress: { progress.append($0) }) { _, partial in
            #expect(partial == nil)
            calls += 1
            if calls == 2 { throw SpeechError.noSpeechDetected }
            if calls == 3 { throw NSError(domain: "kAFAssistantErrorDomain", code: 1110) }
            return "yes"
        }
        #expect(text == "yes yes")
        #expect(progress.map(\.completedSeconds) == [0, 45, 90, 135, 145])
        #expect(progress.compactMap(\.segment?.text) == ["yes", "", "", "yes"])
        try fixture.checkOriginal()
    }

    @Test func allSilentIsAnErrorAndCleanupLeavesRecoveryIntact() async throws {
        let fixture = try Fixture(seconds: 55, pause: 0..<55)
        defer { fixture.remove() }
        var chunks: [URL] = []
        do {
            _ = try await SpeechFileTranscription.run(url: fixture.url) { url, _ in
                chunks.append(url)
                throw SpeechError.noSpeechDetected
            }
            Issue.record("An empty transcript must not count as success.")
        } catch SpeechError.noSpeechDetected {}
        #expect(chunks.count == 2)
        try fixture.checkOriginal(after: chunks)
    }

    @Test func midFileFailureNeverReturnsAPartialSuccess() async throws {
        let fixture = try Fixture(seconds: 110)
        defer { fixture.remove() }
        var chunks: [URL] = []
        var progress: [Double] = []
        do {
            _ = try await SpeechFileTranscription.run(url: fixture.url, onProgress: { progress.append($0.completedSeconds) }) {
                url, _ in
                chunks.append(url)
                if chunks.count == 1 { return "first" }
                throw NSError(domain: "fixture", code: 1110)
            }
            Issue.record("A failed request must abort the file.")
        } catch let SpeechError.partialFailure(transcript, completedSeconds) {
            #expect(transcript == "first")
            #expect(completedSeconds == 45)
        }
        #expect(chunks.count == 2)
        #expect(progress == [0, 45])
        try fixture.checkOriginal(after: chunks)
    }

    @Test func cancellationReachesActiveRecognizerAndPreventsAnotherRequest() async throws {
        let fixture = try Fixture(seconds: 95)
        defer { fixture.remove() }
        var chunks: [URL] = []
        var cancelled = false
        let (started, signal) = AsyncStream<Void>.makeStream()
        let task = Task {
            defer { signal.finish() }
            return try await SpeechFileTranscription.run(url: fixture.url) { url, _ in
                chunks.append(url)
                signal.yield()
                do { try await Task.sleep(for: .seconds(5)) }
                catch is CancellationError { cancelled = true }
                return "stale result"
            }
        }
        for await _ in started { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(cancelled)
        #expect(chunks.count == 1)
        try fixture.checkOriginal(after: chunks)
    }

    @Test func cancellingAfterFirstProgressStopsBeforeNextChunk() async throws {
        let fixture = try Fixture(seconds: 100)
        defer { fixture.remove() }
        var chunks: [URL] = []
        let task = Task {
            try await SpeechFileTranscription.run(url: fixture.url, onProgress: { update in
                if update.segment != nil { withUnsafeCurrentTask { $0?.cancel() } }
            }) { url, _ in
                chunks.append(url)
                return "first"
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(chunks.count == 1)
        try fixture.checkOriginal(after: chunks)
    }

    @Test func nonFileURLIsRejectedBeforeRecognition() async throws {
        let url = try #require(URL(string: "https://example.invalid/meeting.wav"))
        do {
            _ = try await SpeechFileTranscription.run(url: url) { _, _ in
                Issue.record("Non-file input must not reach a recognizer.")
                return "unexpected"
            }
            Issue.record("Expected local audio only.")
        } catch SpeechError.unreadableAudio {}
    }

    @Test func stalledChunkTimesOutAndRemovesStaging() async throws {
        let fixture = try Fixture(seconds: 46)
        defer { fixture.remove() }
        var chunks: [URL] = []
        do {
            _ = try await SpeechFileTranscription.run(url: fixture.url, chunkTimeout: .milliseconds(50)) { url, _ in
                chunks.append(url)
                try await Task.sleep(for: .seconds(5))
                return "too late"
            }
            Issue.record("Expected a timeout.")
        } catch SpeechError.timedOut {}
        #expect(chunks.count == 1)
        try fixture.checkOriginal(after: chunks)
    }

    @Test func stalledShortDictationTimesOut() async throws {
        let fixture = try Fixture(seconds: 2)
        defer { fixture.remove() }
        do {
            _ = try await SpeechFileTranscription.run(url: fixture.url, chunkTimeout: .milliseconds(50)) { url, _ in
                #expect(url == fixture.url)
                try await Task.sleep(for: .seconds(5))
                return "too late"
            }
            Issue.record("Expected a timeout on the short-file path.")
        } catch SpeechError.timedOut {}
        try fixture.checkOriginal()
    }

    @Test func joinsRespectWritingSystemsAndPunctuation() {
        for (parts, expected) in [
            (["Hello", ",", "world", "!"], "Hello, world!"),
            (["明天", "见。", "再见"], "明天见。再见"),
            (["今日は", "いい", "天気"], "今日はいい天気"),
            (["สวัสดี", "ครับ"], "สวัสดีครับ"),
            (["안녕하세요", "여러분"], "안녕하세요 여러분"),
            (["next", "(", "draft", ")"], "next (draft)")
        ] {
            var text = ""
            for part in parts { SpeechFileTranscription.append(part, to: &text) }
            #expect(text == expected)
        }
    }

    private struct Fixture {
        static let rate = 8_000.0
        let url: URL
        let original: Data

        init(seconds: Int, pause: Range<Double> = 0..<0) throws {
            url = FileManager.default.temporaryDirectory.appendingPathComponent("meeting-\(UUID().uuidString).wav")
            let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
            let frames = seconds * Int(Self.rate)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
            buffer.frameLength = buffer.frameCapacity
            let data = try #require(buffer.floatChannelData)[0]
            for frame in 0..<frames {
                data[frame] = pause.contains(Double(frame) / Self.rate) ? 0 : Float(frame % 127 - 63) / 128
            }
            let destination = url
            try autoreleasepool {
                let output = try AVAudioFile(forWriting: destination, settings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Self.rate,
                    AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                ])
                try output.write(from: buffer)
                if #available(macOS 15.0, *) { output.close() }
            }
            original = try Data(contentsOf: url)
        }

        static func samples(at url: URL) throws -> [Float] {
            let input = try AVAudioFile(forReading: url)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: AVAudioFrameCount(input.length)))
            try input.read(into: buffer)
            let data = try #require(buffer.floatChannelData)[0]
            return Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
        }

        func checkOriginal(after chunks: [URL] = []) throws {
            #expect(try Data(contentsOf: url) == original)
            for chunk in chunks {
                #expect(!FileManager.default.fileExists(atPath: chunk.deletingLastPathComponent().path))
            }
        }

        func remove() { try? FileManager.default.removeItem(at: url) }
    }
}
