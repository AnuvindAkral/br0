import AVFoundation
import Foundation
import Testing
@testable import VoiceForge

private final class MockCopilotGenerator: CopilotGenerating, @unchecked Sendable {
    let reply: String?
    let delay: TimeInterval
    init(reply: String?, delay: TimeInterval = 0) {
        self.reply = reply
        self.delay = delay
    }
    func answer(question: String, context: String) async -> String? {
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        return reply
    }
}

@Suite struct CopilotQuestionDetectorTests {
    let detector = CopilotQuestionDetector()

    @Test func directQuestionIsStrong() {
        #expect(detector.verdict(for: "Can you send the deck by Friday?", userName: "") == .strong)
        #expect(detector.verdict(for: "Could you share your screen?", userName: "") == .strong)
    }

    @Test func nameAddressedQuestionIsStrongWithoutSecondPerson() {
        #expect(detector.verdict(for: "Is Anuvind joining today?", userName: "Anuvind") == .strong)
    }

    @Test func otherQuestionIsMedium() {
        #expect(detector.verdict(for: "What time is the launch?", userName: "") == .medium)
    }

    @Test func statementIsNone() {
        #expect(detector.verdict(for: "I will send the deck on Friday.", userName: "") == .none)
        #expect(detector.verdict(for: "The launch moved to next week.", userName: "Anuvind") == .none)
    }

    @Test func backchannelIsNone() {
        #expect(detector.verdict(for: "Right.", userName: "") == .none)
        #expect(detector.verdict(for: "mm-hm", userName: "") == .none)
    }

    @Test func questionWithoutPunctuationIsAmbiguousOnlyWithSecondPerson() {
        #expect(detector.verdict(for: "can you send the deck", userName: "") == .ambiguous)
        #expect(detector.verdict(for: "what time is the launch", userName: "") == .none)
    }

    @Test func trailingQuoteKeepsQuestionMark() {
        #expect(CopilotQuestionDetector.endsWithQuestion("Can you send it? ") == true)
        #expect(CopilotQuestionDetector.endsWithQuestion("“Can you send it?”") == true)
        #expect(CopilotQuestionDetector.endsWithQuestion("Can you send it") == false)
    }
}

@Suite struct CopilotTurnEndpointTests {
    @Test func silenceWithoutSpeechNeverFires() {
        var endpoint = CopilotTurnEndpoint()
        #expect(endpoint.feed(rms: 0.001, text: "", at: 0) == false)
        #expect(endpoint.feed(rms: 0.001, text: "", at: 1) == false)
    }

    @Test func shortPauseDoesNotFire() {
        var endpoint = CopilotTurnEndpoint()
        #expect(endpoint.feed(rms: 0.2, text: "Can you send", at: 0) == false)
        #expect(endpoint.feed(rms: 0.001, text: "Can you send", at: 0.15) == false)
        #expect(endpoint.feed(rms: 0.001, text: "Can you send", at: 0.3) == false)
    }

    @Test func firesAfterSilenceWindowWithStableText() {
        var endpoint = CopilotTurnEndpoint()
        _ = endpoint.feed(rms: 0.2, text: "Can you send the deck?", at: 0)
        #expect(endpoint.feed(rms: 0.001, text: "Can you send the deck?", at: 0.2) == false)
        #expect(endpoint.feed(rms: 0.001, text: "Can you send the deck?", at: 0.45) == true)
        // Same text does not fire twice.
        #expect(endpoint.feed(rms: 0.001, text: "Can you send the deck?", at: 0.9) == false)
    }

    @Test func changingTextDefersEndpointUntilStable() {
        var endpoint = CopilotTurnEndpoint()
        _ = endpoint.feed(rms: 0.2, text: "Can you send", at: 0)
        _ = endpoint.feed(rms: 0.001, text: "Can you send", at: 0.15)
        #expect(endpoint.feed(rms: 0.001, text: "Can you send the deck by Friday?", at: 0.3) == false)
        #expect(endpoint.feed(rms: 0.001, text: "Can you send the deck by Friday?", at: 0.5) == false)
        #expect(endpoint.feed(rms: 0.001, text: "Can you send the deck by Friday?", at: 0.56) == true)
    }
}

@Suite struct CopilotContractTests {
    @Test func parsesLineAndTwoBullets() {
        let suggestion = CopilotContract.parse("Yes, I can send the deck by Friday.\n- 12 slides\n- Ask who presents")
        #expect(suggestion?.line == "Yes, I can send the deck by Friday.")
        #expect(suggestion?.bullets == ["12 slides", "Ask who presents"])
    }

    @Test func capsBulletsAndTruncatesLongLine() {
        let long = String(repeating: "word ", count: 60)
        let raw = "\(long)\n- one\n- two\n- three"
        let suggestion = CopilotContract.parse(raw)
        #expect(suggestion != nil)
        #expect((suggestion?.line.count ?? 0) <= CopilotContract.lineLimit)
        #expect(suggestion?.line.hasSuffix("…") == true)
        #expect(suggestion?.bullets.count == 2)
    }

    @Test func rejectsEmptyOrBulletOnlyOutput() {
        #expect(CopilotContract.parse("") == nil)
        #expect(CopilotContract.parse("- only a bullet") == nil)
    }

    @Test func numberMustAppearInContext() {
        let context = "Question: Can you send the deck by Friday?"
        let ok = CopilotSuggestion(line: "Yes, I can send it by Friday.", bullets: ["Confirm the page count"])
        #expect(CopilotContract.numbersMatch(ok, context: context))
        let missing = CopilotSuggestion(line: "Yes, I can send 45 copies by Friday.", bullets: [])
        #expect(!CopilotContract.numbersMatch(missing, context: context))
        let missingDate = CopilotSuggestion(line: "Yes, I will send it Monday.", bullets: [])
        #expect(!CopilotContract.numbersMatch(missingDate, context: context))
    }
}

@Suite @MainActor struct MeetingCopilotSessionTests {
    private final class Recorder {
        var peeks: [CopilotSuggestion] = []
        var outcomes: [MeetingCopilotSession.Outcome] = []
        var clock: TimeInterval = 100
    }

    private func makeSession(generator: CopilotGenerating?,
                             config: MeetingCopilotSession.Config = .init(),
                             isDictating: @escaping () -> Bool = { false }) -> (MeetingCopilotSession, Recorder) {
        let recorder = Recorder()
        let session = MeetingCopilotSession(
            generator: generator,
            config: config,
            now: { recorder.clock },
            isDictating: isDictating
        )
        session.onPeek = { recorder.peeks.append($0) }
        session.onMetric = { outcome, _ in recorder.outcomes.append(outcome) }
        return (session, recorder)
    }

    @Test func strongQuestionShowsSuggestion() async {
        let generator = MockCopilotGenerator(reply: "Yes, I can send the deck by Friday.\n- Confirm the page count")
        let (session, recorder) = makeSession(generator: generator)
        session.noteFinalSystemSegment("Can you send the deck by Friday?")
        await session.drainForTesting()
        #expect(recorder.peeks.count == 1)
        #expect(recorder.peeks.first?.line == "Yes, I can send the deck by Friday.")
        #expect(recorder.outcomes.contains(.shown))
    }

    @Test func statementNeverGenerates() async {
        let generator = MockCopilotGenerator(reply: "Should not appear.")
        let (session, recorder) = makeSession(generator: generator)
        session.noteFinalSystemSegment("I will send the deck on Friday.")
        await session.drainForTesting()
        #expect(recorder.peeks.isEmpty)
    }

    @Test func ownSpeechSuppressesDisplay() async {
        let generator = MockCopilotGenerator(reply: "Yes, I can send the deck by Friday.")
        let (session, recorder) = makeSession(generator: generator)
        session.noteUserAudio(rms: 0.05, at: 100)
        session.noteFinalSystemSegment("Can you send the deck by Friday?")
        await session.drainForTesting()
        #expect(recorder.peeks.isEmpty)
        #expect(recorder.outcomes.contains(.suppressedOwnSpeech))
    }

    @Test func dictationSuppressesDisplay() async {
        let generator = MockCopilotGenerator(reply: "Yes, I can send the deck by Friday.")
        let (session, recorder) = makeSession(generator: generator, isDictating: { true })
        session.noteFinalSystemSegment("Can you send the deck by Friday?")
        await session.drainForTesting()
        #expect(recorder.peeks.isEmpty)
        #expect(recorder.outcomes.contains(.suppressedDictation))
    }

    @Test func cooldownSuppressesSecondQuestionInsideFourSeconds() async {
        let generator = MockCopilotGenerator(reply: "Yes, I can do that.")
        let (session, recorder) = makeSession(generator: generator)
        recorder.clock = 100
        session.noteFinalSystemSegment("Can you send the deck?")
        await session.drainForTesting()
        recorder.clock = 102
        session.noteFinalSystemSegment("Could you review the plan?")
        await session.drainForTesting()
        #expect(recorder.peeks.count == 1)
        #expect(recorder.outcomes.contains(.suppressedCooldown))
        recorder.clock = 106
        session.noteFinalSystemSegment("Would you join the call?")
        await session.drainForTesting()
        #expect(recorder.peeks.count == 2)
    }

    @Test func repeatedSegmentTextIsNotActedTwice() async {
        let generator = MockCopilotGenerator(reply: "Yes, I can do that.")
        let (session, recorder) = makeSession(generator: generator)
        session.noteFinalSystemSegment("Can you send the deck?")
        await session.drainForTesting()
        recorder.clock = 105
        session.noteFinalSystemSegment("Can you send the deck?")
        await session.drainForTesting()
        #expect(recorder.peeks.count == 1)
    }

    @Test func numberDriftIsDropped() async {
        let generator = MockCopilotGenerator(reply: "I will send 45 copies by Friday.")
        let (session, recorder) = makeSession(generator: generator)
        session.noteFinalSystemSegment("Can you send the deck by Friday?")
        await session.drainForTesting()
        #expect(recorder.peeks.isEmpty)
        #expect(recorder.outcomes.contains(.numberDriftDropped))
    }

    @Test func malformedOutputIsDropped() async {
        let generator = MockCopilotGenerator(reply: "- bullet only")
        let (session, recorder) = makeSession(generator: generator)
        session.noteFinalSystemSegment("Can you send the deck?")
        await session.drainForTesting()
        #expect(recorder.peeks.isEmpty)
        #expect(recorder.outcomes.contains(.contractDropped))
    }

    @Test func slowGenerationTimesOutSilently() async {
        let generator = MockCopilotGenerator(reply: "Late answer.", delay: 1.0)
        var config = MeetingCopilotSession.Config()
        config.generationTimeout = 0.05
        let (session, recorder) = makeSession(generator: generator, config: config)
        session.noteFinalSystemSegment("Can you send the deck?")
        await session.drainForTesting()
        #expect(recorder.peeks.isEmpty)
        #expect(recorder.outcomes.contains(.timeoutDropped))
    }

    @Test func twoMediumDismissalsStopMediumQuestionsForTheMeeting() async {
        let generator = MockCopilotGenerator(reply: "The launch is next week.")
        let (session, recorder) = makeSession(generator: generator)
        recorder.clock = 100
        session.noteFinalSystemSegment("What time is the launch?")
        await session.drainForTesting()
        session.noteDismissed()
        recorder.clock = 106
        session.noteFinalSystemSegment("Who owns the launch?")
        await session.drainForTesting()
        session.noteDismissed()
        recorder.clock = 112
        session.noteFinalSystemSegment("Where is the launch?")
        await session.drainForTesting()
        #expect(recorder.peeks.count == 2)
        // Strong questions still act.
        recorder.clock = 118
        session.noteFinalSystemSegment("Can you confirm the time?")
        await session.drainForTesting()
        #expect(recorder.peeks.count == 3)
    }

    @Test func clearSuggestionDropsPendingGeneration() async {
        let generator = MockCopilotGenerator(reply: "Yes, I can do that.", delay: 0.05)
        let (session, recorder) = makeSession(generator: generator)
        session.noteFinalSystemSegment("Can you send the deck?")
        session.clearSuggestion()
        await session.drainForTesting()
        #expect(recorder.peeks.isEmpty)
    }
}

@Suite struct CopilotNotchAndLogTests {
    @Test @MainActor func copilotPhaseUsesActiveVoiceLayout() {
        let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let voice = NotchOverlay.layout(frame: frame, visibleFrame: frame, left: nil, right: nil,
                                        topInset: 0, placement: .automatic, expanded: false, activeVoice: true)
        let idle = NotchOverlay.layout(frame: frame, visibleFrame: frame, left: nil, right: nil,
                                       topInset: 0, placement: .automatic, expanded: false, activeVoice: false)
        #expect(voice.frame.width == 400)
        #expect(voice.frame.height == 70)
        #expect(idle.frame.width < voice.frame.width)
        #expect(NotchOverlay.shouldShowPanel(attached: true, phase: .copilot, expanded: false, notification: false))
    }

    @Test func copilotMetricsRoundTripAndOldLinesDecode() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("copilot-log-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = RunTimingLog(root: root)
        log.append(.init(ts: "2026-12-16T10:00:00Z", kind: "copilot", outcome: "shown",
                         transcribeMs: 0, cleanMs: nil, insertMs: nil, totalMs: 2100,
                         copilotQuestionToVisibleMs: 2100, copilotOutcome: "shown"))
        let text = try String(contentsOf: root.appendingPathComponent("runs.jsonl"), encoding: .utf8)
        #expect(text.contains("\"copilotOutcome\":\"shown\""))
        #expect(text.contains("\"copilotQuestionToVisibleMs\":2100"))
        let old = "{\"ts\":\"2026-12-16T10:00:00Z\",\"kind\":\"dictation\",\"outcome\":\"inserted\",\"transcribeMs\":1,\"totalMs\":2}"
        let entry = try JSONDecoder().decode(RunTimingLog.Entry.self, from: Data(old.utf8))
        #expect(entry.copilotOutcome == nil)
        #expect(entry.copilotQuestionToVisibleMs == nil)
    }

    @Test @MainActor func sessionCanBeStoppedWithoutAudio() {
        let session = MeetingCopilotSession(generator: nil)
        session.stop()
        #expect(session.isActive == false)
    }
}
