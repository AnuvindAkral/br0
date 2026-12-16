import Testing
@testable import VoiceForge

@Suite struct CompanionNotchActivityTests {
    @Test func realCaptureKeepsPriorityOverVoiceAndSpeechPresentation() {
        for phase in [VoiceConversationCoordinator.Phase.listening, .transcribing, .thinking, .speaking, .waiting] {
            #expect(CompanionNotchActivity.current(voiceActive: true, voicePhase: phase,
                                                  assistantSpeaking: true, captureBusy: true) == nil)
        }
    }

    @Test func speakingNeedsRealSpeechAndStoppedVoiceDoesNotPresentStalePhases() {
        #expect(CompanionNotchActivity.current(voiceActive: true, voicePhase: .speaking,
                                              assistantSpeaking: false, captureBusy: false) == nil)
        #expect(CompanionNotchActivity.current(voiceActive: false, voicePhase: .idle,
                                              assistantSpeaking: true, captureBusy: false) == .speaking)
        for phase in [VoiceConversationCoordinator.Phase.thinking, .speaking, .waiting, .failed] {
            #expect(CompanionNotchActivity.current(voiceActive: false, voicePhase: phase,
                                                  assistantSpeaking: false, captureBusy: false) == nil)
        }
    }

    @Test func armedVoiceTracksThinkingAndSpeakerTailWithoutClaimingTheMicrophoneIsRecording() {
        #expect(CompanionNotchActivity.current(voiceActive: true, voicePhase: .thinking,
                                              assistantSpeaking: false, captureBusy: false) == .thinking)
        #expect(CompanionNotchActivity.current(voiceActive: true, voicePhase: .waiting,
                                              assistantSpeaking: false, captureBusy: false) == .waiting)
        #expect(CompanionNotchActivity.current(voiceActive: true, voicePhase: .listening,
                                              assistantSpeaking: false, captureBusy: false) == nil)
    }
}
