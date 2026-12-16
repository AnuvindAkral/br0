import Speech

enum SpeechAuthorizationBridge {
    // Speech may invoke its legacy callback on a background queue. Construct
    // the callback outside AppState's MainActor rather than inheriting it.
    nonisolated static func callback(
        for continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>
    ) -> @Sendable (SFSpeechRecognizerAuthorizationStatus) -> Void {
        { status in continuation.resume(returning: status) }
    }
}
