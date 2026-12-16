import AVFoundation
import Foundation
import Testing
@testable import VoiceForge

@Suite struct MeetingAudioLevelTests {
    @Test(arguments: [false, true])
    func readsEveryChannelInSupportedPCMFormats(interleaved: Bool) throws {
        let formats: [AVAudioCommonFormat] = [.pcmFormatFloat32, .pcmFormatFloat64, .pcmFormatInt16, .pcmFormatInt32]
        for format in formats {
            let buffer = try pcm(format: format, interleaved: interleaved, amplitudes: [0, 0.5])
            #expect(abs(MeetingAudioLevel.rms(in: buffer) - Float(sqrt(0.125))) < 0.000_01)
        }
    }

    @Test func handlesSilenceEmptyBuffersInvalidSamplesAndClipping() throws {
        let silence = try pcm(amplitudes: [0, 0])
        #expect(MeetingAudioLevel.rms(in: silence) == 0)
        silence.frameLength = 0
        #expect(MeetingAudioLevel.rms(in: silence) == 0)
        #expect(MeetingAudioLevel.rms(in: try pcm(amplitudes: [.nan, .infinity])) == 0)
        #expect(MeetingAudioLevel.rms(in: try pcm(format: .pcmFormatFloat64, amplitudes: [4, -4])) == 1)
        let long = try pcm(amplitudes: [0.5, 0.5], frames: 16_384)
        #expect(MeetingAudioLevel.rms(in: long) == 0.5)
        #expect(MeetingAudioLevel.displayLevel(rms: 0) == 0)
        #expect(MeetingAudioLevel.displayLevel(rms: .nan) == 0)
        #expect(MeetingAudioLevel.displayLevel(rms: .infinity) == 0)
        #expect(MeetingAudioLevel.displayLevel(rms: -1) == 0)
        #expect(MeetingAudioLevel.displayLevel(rms: 4) == 1)
        #expect(MeetingAudioLevel.displayLevel(rms: 0.5) > MeetingAudioLevel.displayLevel(rms: 0.25))
    }

    @Test func throttleBoundsUpdatesAndRejectsInvalidOrReversedTime() {
        var throttle = MeetingAudioLevelThrottle()
        let times: [TimeInterval] = [.nan, .infinity, -1, 0, 0.01, 0.06, 0.04, 0.12]
        let emissions = times.map { throttle.shouldEmit(at: $0) }
        #expect(emissions == [false, false, false, true, false, true, false, true])
        var sustained = MeetingAudioLevelThrottle()
        let count = (0..<1_000).filter { sustained.shouldEmit(at: Double($0) / 1_000) }.count
        #expect((17...19).contains(count))
    }

    @Test func quietSourceCannotEraseRecentSpeechAndBothSourcesCanExpire() {
        var meter = MeetingAudioLevelSession()
        let session = UUID()
        meter.begin(session)
        let speaking = meter.receive(rms: 0.5, source: .system, session: session, observedAt: 0, now: 0)
        #expect(speaking == MeetingAudioLevel.displayLevel(rms: 0.5))
        #expect(meter.receive(rms: 0, source: .microphone, session: session, observedAt: 0.01, now: 0.01) == nil)
        #expect(meter.receive(rms: 0, source: .microphone, session: session, observedAt: 0.06, now: 0.06) == speaking)
        #expect(meter.expire(session: session, now: 0.2) == nil)
        #expect(meter.expire(session: session, now: 0.3) == 0)
        #expect(meter.expire(session: session, now: 0.4) == nil)
    }

    @Test func lateDeliveriesCannotReviveStoppedOrReplacedSessions() {
        var meter = MeetingAudioLevelSession()
        let old = UUID(), current = UUID()
        meter.begin(old)
        #expect(meter.receive(rms: 1, source: .system, session: old, observedAt: 0, now: 0) == 1)
        let ended = meter.end(old)
        #expect(ended)
        #expect(meter.receive(rms: 1, source: .system, session: old, observedAt: 0.1, now: 0.1) == nil)
        meter.begin(current)
        let endedOldAgain = meter.end(old)
        #expect(!endedOldAgain)
        #expect(meter.receive(rms: 1, source: .system, session: old, observedAt: 1, now: 1) == nil)
        #expect(meter.expire(session: old, now: 1) == nil)
        #expect(meter.receive(rms: 0, source: .system, session: current, observedAt: 1, now: 1) == 0)
        #expect(meter.receive(rms: 0.5, source: .microphone, session: current, observedAt: 1.1, now: 1.1)
            == MeetingAudioLevel.displayLevel(rms: 0.5))
    }

    @Test func rejectsDelayedAndOutOfOrderSourceObservations() {
        var meter = MeetingAudioLevelSession()
        let session = UUID()
        meter.begin(session)
        #expect(meter.receive(rms: 1, source: .system, session: session, observedAt: 0, now: 1) == nil)
        #expect(meter.receive(rms: 0.5, source: .system, session: session, observedAt: 1, now: 1)
            == MeetingAudioLevel.displayLevel(rms: 0.5))
        #expect(meter.receive(rms: 1, source: .system, session: session, observedAt: 0.9, now: 1.1) == nil)
        #expect(meter.receive(rms: 0, source: .microphone, session: session, observedAt: 1.2, now: 1.2)
            == MeetingAudioLevel.displayLevel(rms: 0.5))
        #expect(meter.receive(rms: 1, source: .system, session: session, observedAt: 2, now: .nan) == nil)
        #expect(meter.receive(rms: 1, source: .system, session: session, observedAt: .infinity, now: 2) == nil)
        #expect(meter.receive(rms: 1, source: .system, session: session, observedAt: 3, now: 2) == nil)
    }

    private func pcm(format common: AVAudioCommonFormat = .pcmFormatFloat32,
                     interleaved: Bool = false, amplitudes: [Double], frames: AVAudioFrameCount = 8) throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(commonFormat: common, sampleRate: 48_000,
                                               channels: AVAudioChannelCount(amplitudes.count), interleaved: interleaved))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for (bufferIndex, audio) in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList).enumerated() {
            let data = try #require(audio.mData)
            for frame in 0..<Int(frames) {
                for channel in 0..<Int(audio.mNumberChannels) {
                    let value = amplitudes[interleaved ? channel : bufferIndex]
                    let index = frame * Int(audio.mNumberChannels) + channel
                    switch common {
                    case .pcmFormatFloat32: data.assumingMemoryBound(to: Float.self)[index] = Float(value)
                    case .pcmFormatFloat64: data.assumingMemoryBound(to: Double.self)[index] = value
                    case .pcmFormatInt16: data.assumingMemoryBound(to: Int16.self)[index] = Int16(value * 32_768)
                    case .pcmFormatInt32: data.assumingMemoryBound(to: Int32.self)[index] = Int32(value * 2_147_483_648)
                    default: break
                    }
                }
            }
        }
        return buffer
    }
}
