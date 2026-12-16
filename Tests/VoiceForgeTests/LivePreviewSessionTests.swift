import AVFoundation
import Testing
@testable import VoiceForge

@Suite struct LivePreviewSessionTests {
    @Test func inactiveSessionAppendAndStopAreSafeNoOps() {
        let session = LivePreviewSession()
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        buffer.frameLength = 1024
        session.append(buffer)
        session.stop()
        session.stop()
        #expect(session.isActive == false)
    }

    @Test func unsupportedLocaleNeverStarts() async {
        let session = LivePreviewSession()
        let started = await session.start(localeIdentifier: "xx-YY", vocabulary: [])
        #expect(started == false)
        #expect(session.isActive == false)
    }

    @Test func previewCompositionJoinsFinalAndVolatile() {
        #expect(LivePreviewSession.composePreview(finalized: "", volatile: "hel") == "hel")
        #expect(LivePreviewSession.composePreview(finalized: "hello", volatile: "") == "hello")
        #expect(LivePreviewSession.composePreview(finalized: "hello", volatile: "wor") == "hello wor")
        #expect(LivePreviewSession.composePreview(finalized: "  hello ", volatile: " wor ") == "hello wor")
    }
}
