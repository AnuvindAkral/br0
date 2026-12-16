import Combine
import Foundation

/// An explicitly armed, half-duplex session. Recognition is finalized after
/// Finish; this coordinator does not imply streaming ASR or voice activity detection.
@MainActor final class VoiceConversationCoordinator: ObservableObject {
    enum Phase: String, Equatable {
        case idle, listening, transcribing, thinking, speaking, waiting, failed
    }

    struct Driver {
        var readiness: @MainActor () -> String? = { "Voice conversation is not configured." }
        var beginCapture: @MainActor (UUID) -> String? = { _ in "The microphone is unavailable." }
        var finishCapture: @MainActor (UUID) -> Void = { _ in }
        var cancelCapture: @MainActor (UUID) -> Void = { _ in }
        var submit: @MainActor (UUID, String) -> Void = { _, _ in }
        var cancelReply: @MainActor (UUID) -> Void = { _ in }
        var speak: @MainActor (UUID, String) -> Bool = { _, _ in false }
        var stopSpeaking: @MainActor (UUID) -> Void = { _ in }
        var scheduleNextTurn: @MainActor (UUID) -> Void = { _ in }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isActive = false
    @Published private(set) var turnID: UUID?
    @Published private(set) var status = "Voice conversation is off."
    var driver = Driver()

    func begin() {
        guard !isActive else { return }
        if let reason = driver.readiness() { fail(reason); return }
        isActive = true
        startTurn()
    }

    func finishTurn() {
        guard isActive, phase == .listening, let turnID else { return }
        phase = .transcribing
        status = "Transcribing this turn on your Mac…"
        driver.finishCapture(turnID)
    }

    func transcribed(_ text: String, turnID: UUID) {
        guard accepts(turnID, phase: .transcribing) else { return }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { fail("No speech was recognized. Start voice again when you’re ready."); return }
        phase = .thinking
        status = "Thinking on your Mac. The microphone is off."
        driver.submit(turnID, text)
    }

    func receivedReply(_ text: String, turnID: UUID) {
        guard accepts(turnID, phase: .thinking) else { return }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            fail("The model returned no reply. Your question is kept locally."); return
        }
        phase = .speaking
        status = "br0 is speaking. The microphone is off."
        if !driver.speak(turnID, text) {
            fail("The reply is saved, but speech is unavailable. Start voice again to continue.")
        }
    }

    func finishedSpeaking(turnID: UUID) {
        guard accepts(turnID, phase: .speaking) else { return }
        phase = .waiting
        status = "Voice is still on. Listening again shortly…"
        driver.scheduleNextTurn(turnID)
    }

    /// Called after the speaker-tail delay. The old ID prevents a canceled
    /// timer or speech callback from restarting a stopped/newer session.
    func resumeListening(turnID: UUID) {
        guard accepts(turnID, phase: .waiting) else { return }
        startTurn()
    }

    func failed(_ reason: String, turnID: UUID) {
        guard isActive, self.turnID == turnID else { return }
        fail(reason)
    }

    /// A deliberate interruption starts a new turn; Stop never starts another.
    func interrupt() {
        guard isActive else { return }
        cancelCurrentTurn()
        // Speak again is an explicit request for a new turn. Keep the mic off
        // through the speaker tail and cancellation drain, just as on completion.
        let id = UUID()
        turnID = id
        phase = .waiting
        status = "Previous turn stopped. Voice is still on; listening again shortly…"
        driver.scheduleNextTurn(id)
    }

    func stop(_ reason: String = "Voice conversation stopped. The microphone is off.") {
        isActive = false
        cancelCurrentTurn()
        phase = .idle
        status = reason
    }

    private func startTurn() {
        guard isActive else { return }
        if let reason = driver.readiness() { fail(reason); return }
        let id = UUID()
        turnID = id
        phase = .listening
        status = "Listening. Choose Finish when you’re done, or Stop voice to end the session."
        if let reason = driver.beginCapture(id) { fail(reason) }
    }

    private func fail(_ reason: String) {
        isActive = false
        cancelCurrentTurn()
        phase = .failed
        status = reason
    }

    private func cancelCurrentTurn() {
        guard let id = turnID else { return }
        // Invalidate first: stopping a device can synchronously call back.
        turnID = nil
        driver.cancelCapture(id)
        driver.cancelReply(id)
        driver.stopSpeaking(id)
    }

    private func accepts(_ id: UUID, phase: Phase) -> Bool {
        isActive && turnID == id && self.phase == phase
    }
}
