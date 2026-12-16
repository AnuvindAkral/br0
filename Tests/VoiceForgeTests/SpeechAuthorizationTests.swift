import Foundation
import Speech
import Testing
@testable import VoiceForge

@Suite struct SpeechAuthorizationTests {
    @MainActor @Test func legacyAuthorizationMayCompleteFromABackgroundQueue() async {
        let value = await withCheckedContinuation { continuation in
            let callback = SpeechAuthorizationBridge.callback(for: continuation)
            DispatchQueue.global().async { callback(.authorized) }
        }
        #expect(value == .authorized)
    }
}
