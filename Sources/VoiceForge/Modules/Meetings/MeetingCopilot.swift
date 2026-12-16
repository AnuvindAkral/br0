import AVFoundation
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Suggestion contract

struct CopilotSuggestion: Equatable, Sendable {
    let line: String
    let bullets: [String]
}

enum CopilotContract {
    static let lineLimit = 140
    static let bulletLimit = 80
    static let maxBullets = 2

    /// Parses the strict text contract: one answer line, then at most two
    /// short bullets. Anything malformed is dropped rather than guessed at.
    static func parse(_ raw: String) -> CopilotSuggestion? {
        var line: String?
        var bullets: [String] = []
        for rawLine in raw.split(whereSeparator: \.isNewline) {
            var text = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let range = text.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) {
                text = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                if bullets.count < maxBullets {
                    bullets.append(truncate(text, to: bulletLimit))
                }
                continue
            }
            let isBullet = text.hasPrefix("-") || text.hasPrefix("•") || text.hasPrefix("*")
            if isBullet {
                text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty, bullets.count < maxBullets else { continue }
                bullets.append(truncate(text, to: bulletLimit))
            } else if line == nil {
                line = truncate(text, to: lineLimit)
            }
        }
        guard let line, !line.isEmpty else { return nil }
        return CopilotSuggestion(line: line, bullets: bullets)
    }

    /// Every number and date word in the suggestion must already appear in the
    /// supplied context. This is the anti-invention guard for a live answer.
    static func numbersMatch(_ suggestion: CopilotSuggestion, context: String) -> Bool {
        let text = ([suggestion.line] + suggestion.bullets).joined(separator: " ")
        for token in numericTokens(in: text) where !contains(token, in: context, numeric: true) {
            return false
        }
        for word in dateWords(in: text) where !contains(word, in: context, numeric: false) {
            return false
        }
        return true
    }

    static func truncate(_ text: String, to limit: Int) -> String {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > limit else { return cleaned }
        let cut = String(cleaned.prefix(max(0, limit - 1)))
        if let space = cut.lastIndex(where: \.isWhitespace) {
            return String(cut[..<space]).trimmingCharacters(in: .whitespaces) + "…"
        }
        return cut + "…"
    }

    static func numericTokens(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,:/-]\d+)*"#) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }

    static func dateWords(in text: String) -> [String] {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter })
        return words.map(String.init).filter { dateVocabulary.contains($0) }
    }

    private static func contains(_ token: String, in context: String, numeric: Bool) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: token)
        let pattern = numeric
            ? "(?i)(?<![0-9])\(escaped)(?![0-9])"
            : "(?i)(?<![a-z])\(escaped)(?![a-z])"
        return context.range(of: pattern, options: .regularExpression) != nil
    }

    private static let dateVocabulary: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "may", "june", "july", "august",
        "september", "october", "november", "december",
        "today", "tomorrow", "tonight", "yesterday",
    ]
}

// MARK: - Question detection

enum CopilotQuestionVerdict: Equatable, Sendable {
    case strong, medium, ambiguous, none
}

/// Deterministic detector, no model. Strong: a question that addresses the
/// user directly. Medium: any other question on the other speaker's track.
/// Ambiguous: no question mark but a question opener plus second person; the
/// decider path is slice 2, so slice 1 does not act on it.
struct CopilotQuestionDetector: Sendable {
    static let secondPerson: Set<String> = [
        "you", "your", "yours", "yourself", "you're", "youre", "you've", "youve", "u",
    ]
    static let questionOpeners: Set<String> = [
        "what", "when", "where", "why", "how", "which", "who", "whom",
        "can", "could", "would", "will", "do", "did", "does", "are", "is", "was", "were",
        "should", "shall", "may", "might", "have", "has", "had",
    ]

    func verdict(for raw: String, userName: String) -> CopilotQuestionVerdict {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .none }
        let words = Self.words(in: text)
        guard !words.isEmpty else { return .none }
        let asks = Self.endsWithQuestion(text)
        if !asks, words.count < 3 { return .none }
        let addressesUser = words.contains { Self.secondPerson.contains($0) }
        let namesUser = Self.namesUser(text, words: words, userName: userName)
        if asks, addressesUser || namesUser { return .strong }
        if asks { return .medium }
        if let first = words.first, Self.questionOpeners.contains(first), addressesUser {
            return .ambiguous
        }
        return .none
    }

    static func words(in text: String) -> [String] {
        text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
            .map(String.init)
    }

    static func endsWithQuestion(_ text: String) -> Bool {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let closers: Set<Character> = ["\"", "'", "”", "’", ")", "]", "}"]
        while let last = trimmed.last, closers.contains(last) {
            trimmed.removeLast()
            trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed.last == "?"
    }

    static func namesUser(_ text: String, words: [String], userName: String) -> Bool {
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !name.isEmpty else { return false }
        return words.contains(name) || text.lowercased().contains(name)
    }
}

// MARK: - Endpointing

/// Fires when the other speaker has stopped: RMS under the speech floor for
/// 400 ms and the live text has not changed for 250 ms. The text-stability
/// check is what stops a mid-sentence pause from cutting a question in half.
struct CopilotTurnEndpoint: Sendable {
    static let silenceRMS: Float = 0.008
    static let silenceWindow: TimeInterval = 0.4
    static let stabilityWindow: TimeInterval = 0.25

    private var lastLoudAt: TimeInterval = 0
    private var lastTextChangeAt: TimeInterval = 0
    private var lastText = ""
    private var hasAudio = false
    private var lastFiredText = ""

    mutating func feed(rms: Float, text: String, at now: TimeInterval) -> Bool {
        guard now.isFinite else { return false }
        if rms >= Self.silenceRMS {
            lastLoudAt = now
            hasAudio = true
        }
        if text != lastText {
            lastText = text
            lastTextChangeAt = now
        }
        return due(at: now)
    }

    mutating func due(at now: TimeInterval) -> Bool {
        guard hasAudio, !lastText.isEmpty, lastText != lastFiredText,
              now - lastLoudAt >= Self.silenceWindow,
              now - lastTextChangeAt >= Self.stabilityWindow else { return false }
        lastFiredText = lastText
        return true
    }

    mutating func reset() {
        self = CopilotTurnEndpoint()
    }
}

// MARK: - Context

struct CopilotContext: Sendable {
    private(set) var otherSegments: [String] = []
    private(set) var scratchpad = ""
    private(set) var memory: [String] = []

    mutating func addOther(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        otherSegments.append(String(cleaned.prefix(240)))
        if otherSegments.count > 6 { otherSegments.removeFirst(otherSegments.count - 6) }
    }

    mutating func configure(scratchpad: String, memory: [String]) {
        self.scratchpad = String(scratchpad.suffix(800))
        self.memory = Array(memory.prefix(3)).map { String($0.prefix(200)) }
    }

    /// Hard-capped prompt, at most about 2,000 characters including the question.
    func prompt(question: String) -> String {
        var parts: [String] = []
        let other = capped(otherSegments, total: 900)
        if !other.isEmpty { parts.append("Other speaker:\n" + other.map { "- \($0)" }.joined(separator: "\n")) }
        let facts = capped(memory, total: 600)
        if !facts.isEmpty { parts.append("Known facts about the user:\n" + facts.map { "- \($0)" }.joined(separator: "\n")) }
        if !scratchpad.isEmpty { parts.append("The user's notes:\n\(scratchpad)") }
        parts.append("Question: \(String(question.prefix(240)))")
        return String(parts.joined(separator: "\n\n").prefix(2_000))
    }

    private func capped(_ values: [String], total: Int) -> [String] {
        var result: [String] = []
        var used = 0
        for value in values.reversed() {
            guard used + value.count <= total else { break }
            result.insert(value, at: 0)
            used += value.count
        }
        return result
    }
}

// MARK: - Generation

protocol CopilotGenerating: AnyObject, Sendable {
    func answer(question: String, context: String) async -> String?
}

/// Warm Apple Foundation Models session, created once per meeting. The
/// instructions are fixed; per-question context goes in the prompt so the
/// model does not have to re-read a growing transcript.
final class AppleFMCopilotGenerator: CopilotGenerating, @unchecked Sendable {
    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private final class Box {
        let session: LanguageModelSession
        init() {
            session = LanguageModelSession(model: .default, instructions: """
                You suggest what the user can say next in a live meeting.
                Answer only from the supplied context. If the context does not contain the answer, say that in one short line instead of inventing one.
                Never invent numbers, dates, names, prices, or commitments.
                Output exactly one answer line of at most 140 characters, then at most two bullets of at most 80 characters each.
                Do not add headings, quotes, or commentary.
                \(OutputStyle.instructions)
                """)
        }
    }

    private let box: AnyObject?
    #endif

    init() {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            box = Box()
        } else {
            box = nil
        }
        #endif
    }

    func answer(question: String, context: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), let box = box as? Box {
            do {
                let response = try await box.session.respond(to: context)
                return response.content
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

// MARK: - Session

/// One meeting's copilot. RAM only: no transcript text, suggestion text, or
/// names are written anywhere. Metrics are counts and durations.
@MainActor
final class MeetingCopilotSession {
    enum Outcome: String, Sendable {
        case shown, used, dismissed
        case timeoutDropped, contractDropped, numberDriftDropped
        case suppressedOwnSpeech, suppressedDictation, suppressedAssistant, suppressedCooldown
        case noQuestion, unavailable
    }

    struct Config: Sendable {
        var cooldown: TimeInterval = 4
        var maxShown = 20
        var generationTimeout: TimeInterval = 1.6
        var userSpeechWindow: TimeInterval = 0.8
        var userSpeechRMS: Float = 0.012
    }

    private let preview = LivePreviewSession()
    private let generator: CopilotGenerating?
    private let detector = CopilotQuestionDetector()
    private let userName: String
    private let config: Config
    private let now: () -> TimeInterval
    private let isDictating: () -> Bool
    private let isAssistantSpeaking: () -> Bool
    private var context = CopilotContext()
    private var endpoint = CopilotTurnEndpoint()
    private var latestSystemText = ""
    private var lastUserVoiceAt: TimeInterval = -.infinity
    private var lastShownAt: TimeInterval = -.infinity
    private var shownCount = 0
    private var mediumDismissals = 0
    private var lastShownVerdict: CopilotQuestionVerdict = .none
    private var acted: [(text: String, at: TimeInterval)] = []
    private var generationToken = UUID()
    private var generationTask: Task<Void, Never>?
    private var endpointCheck: Task<Void, Never>?
    private(set) var isActive = false

    var onPeek: ((CopilotSuggestion) -> Void)?
    var onMetric: ((Outcome, Int?) -> Void)?

    init(generator: CopilotGenerating?,
         userName: String = "",
         scratchpad: String = "",
         memory: [String] = [],
         config: Config = Config(),
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         isDictating: @escaping () -> Bool = { false },
         isAssistantSpeaking: @escaping () -> Bool = { false }) {
        self.generator = generator
        self.userName = userName
        self.config = config
        self.now = now
        self.isDictating = isDictating
        self.isAssistantSpeaking = isAssistantSpeaking
        context.configure(scratchpad: scratchpad, memory: memory)
    }

    @discardableResult
    func start(localeIdentifier: String, vocabulary: [String]) async -> Bool {
        guard !isActive else { return true }
        preview.onLiveText = { [weak self] text in self?.noteSystemText(text) }
        preview.onFinalSegment = { [weak self] text in self?.noteFinalSystemSegment(text) }
        let started = await preview.start(localeIdentifier: localeIdentifier, vocabulary: vocabulary)
        isActive = started
        if !started { onMetric?(.unavailable, nil) }
        return started
    }

    func stop() {
        isActive = false
        generationToken = UUID()
        generationTask?.cancel()
        generationTask = nil
        endpointCheck?.cancel()
        endpointCheck = nil
        preview.onLiveText = nil
        preview.onFinalSegment = nil
        preview.stop()
        context = CopilotContext()
        endpoint.reset()
        latestSystemText = ""
        acted.removeAll()
    }

    /// Called on the main actor for every captured buffer. The microphone
    /// track only contributes voice activity; copilot never transcribes the user.
    func append(buffer: AVAudioPCMBuffer, source: MeetingAudioLevelSession.Source) {
        guard isActive else { return }
        let rms = MeetingAudioLevel.rms(in: buffer)
        switch source {
        case .microphone:
            noteUserAudio(rms: rms, at: now())
        case .system:
            preview.append(buffer)
            let t = now()
            if endpoint.feed(rms: rms, text: latestSystemText, at: t) {
                act(on: latestSystemText, at: t)
            }
        }
    }

    func noteUserAudio(rms: Float, at time: TimeInterval) {
        if rms >= config.userSpeechRMS { lastUserVoiceAt = time }
    }

    func noteSystemText(_ text: String) {
        latestSystemText = text
        if !isActive { return }
        let t = now()
        if endpoint.feed(rms: 0, text: text, at: t) {
            act(on: text, at: t)
        }
        // A call app can pause its audio output during silence, which would
        // stop buffer-driven endpoint checks. One timer per text change keeps
        // endpointing alive without polling.
        endpointCheck?.cancel()
        endpointCheck = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard let self, !Task.isCancelled, self.isActive else { return }
            let checkAt = self.now()
            if self.endpoint.due(at: checkAt) {
                self.act(on: self.latestSystemText, at: checkAt)
            }
        }
    }

    func noteFinalSystemSegment(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        context.addOther(cleaned)
        if latestSystemText == text { latestSystemText = "" }
        act(on: cleaned, at: now())
    }

    func noteDismissed() {
        if lastShownVerdict == .medium { mediumDismissals += 1 }
        onMetric?(.dismissed, nil)
    }

    func noteUsed() {
        onMetric?(.used, nil)
    }

    func clearSuggestion() {
        generationToken = UUID()
        generationTask?.cancel()
        generationTask = nil
    }

    private func act(on raw: String, at time: TimeInterval) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = Self.normalize(text)
        guard !normalized.isEmpty, !isRepeat(normalized, at: time) else { return }
        let verdict = detector.verdict(for: text, userName: userName)
        guard verdict == .strong || verdict == .medium else {
            if CopilotQuestionDetector.endsWithQuestion(text) { onMetric?(.noQuestion, nil) }
            return
        }
        if verdict == .medium, mediumDismissals >= 2 { return }
        markActed(normalized, at: time)
        guard !isDictating() else { onMetric?(.suppressedDictation, nil); return }
        guard !isAssistantSpeaking() else { onMetric?(.suppressedAssistant, nil); return }
        guard time - lastUserVoiceAt >= config.userSpeechWindow else { onMetric?(.suppressedOwnSpeech, nil); return }
        guard time - lastShownAt >= config.cooldown else { onMetric?(.suppressedCooldown, nil); return }
        guard shownCount < config.maxShown else { return }
        guard let generator else { onMetric?(.unavailable, nil); return }

        let token = UUID()
        generationToken = token
        generationTask?.cancel()
        let question = text
        let prompt = context.prompt(question: question)
        let timeout = config.generationTimeout
        generationTask = Task { [weak self] in
            let rawAnswer = await Self.withTimeout(timeout) {
                await generator.answer(question: question, context: prompt)
            }
            guard let self, !Task.isCancelled, self.generationToken == token else { return }
            guard let rawAnswer else { self.onMetric?(.timeoutDropped, nil); return }
            guard let suggestion = CopilotContract.parse(rawAnswer) else {
                self.onMetric?(.contractDropped, nil)
                return
            }
            guard CopilotContract.numbersMatch(suggestion, context: prompt) else {
                self.onMetric?(.numberDriftDropped, nil)
                return
            }
            let displayAt = self.now()
            guard !self.isDictating() else { self.onMetric?(.suppressedDictation, nil); return }
            guard !self.isAssistantSpeaking() else { self.onMetric?(.suppressedAssistant, nil); return }
            guard displayAt - self.lastUserVoiceAt >= self.config.userSpeechWindow else {
                self.onMetric?(.suppressedOwnSpeech, nil)
                return
            }
            self.lastShownAt = displayAt
            self.lastShownVerdict = verdict
            self.shownCount += 1
            self.onPeek?(suggestion)
            self.onMetric?(.shown, Int((displayAt - time) * 1000))
        }
    }

    private func markActed(_ normalized: String, at time: TimeInterval) {
        acted.append((normalized, time))
        if acted.count > 30 { acted.removeFirst(acted.count - 30) }
    }

    private func isRepeat(_ normalized: String, at time: TimeInterval) -> Bool {
        acted.contains { entry in
            guard time - entry.at < 12 else { return false }
            let shorter = min(entry.text.count, normalized.count)
            guard shorter >= 8 else { return false }
            return entry.text.hasPrefix(normalized) || normalized.hasPrefix(entry.text)
        }
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .filter { $0.isLetter || $0.isNumber || $0.isWhitespace }
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func withTimeout(_ seconds: TimeInterval,
                                    operation: @escaping @Sendable () async -> String?) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    func drainForTesting() async {
        await generationTask?.value
    }
}
