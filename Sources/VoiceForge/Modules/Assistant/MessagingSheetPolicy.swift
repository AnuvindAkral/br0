import Foundation

/// Messaging reads and drafts never leave the Mac. Remote provider settings
/// are refused here with messaging-specific copy, separate from Talk's
/// one-request external handoff.
enum MessagingLocalGuard {
    static let refusalCopy = "Messages reads and drafts stay on this Mac. Choose Apple Intelligence or a loopback model in Settings. For one external request, use Ask another AI in Talk."

    static func refusal(for configuration: AssistantConfiguration) -> String? {
        do {
            try configuration.validateLocalProcessing()
            return nil
        } catch {
            return refusalCopy
        }
    }

    static func destination(for configuration: AssistantConfiguration) -> String {
        if configuration.provider == .apple { return "Apple Intelligence · On this Mac" }
        guard let url = try? configuration.endpointURL(), let host = url.host else {
            return "\(configuration.provider.label) · loopback on this Mac"
        }
        let address = url.port.map { "\(host):\($0)" } ?? host
        return "\(configuration.provider.label) · loopback \(address) on this Mac"
    }
}

/// Pure decisions for the Messages sheet: what to ask the local decider, how
/// candidates are offered, and content-free audit reason codes.
enum MessagingSheetPolicy {
    static let defaultReviewGoal = "Summarise the visible conversation briefly: who said what, decisions, dates, numbers and open questions."
    static let visibleLimitCopy = "I can only check windows you pick, and only the text visible in them. No app databases, no scrolling, no history beyond the screen."
    static let lookupMissingCopy = "Not in the visible text of the windows you picked. Open the chat and pick that window if you want me to read it."

    private static let lookupStarters: Set<String> = [
        "which", "what", "who", "whom", "whose", "when", "where", "why", "how", "does", "did",
        "is", "are", "was", "were", "can", "could", "should", "would", "has", "have", "find", "check", "search",
    ]
    private static let searchStopWords: Set<String> = [
        "which", "what", "who", "whom", "whose", "when", "where", "why", "how", "does", "did", "do",
        "is", "are", "was", "were", "can", "could", "should", "would", "has", "have", "had", "this", "that",
        "these", "those", "the", "a", "an", "about", "in", "on", "of", "to", "for", "and", "or", "with", "my",
        "me", "i", "we", "you", "chat", "chats", "message", "messages", "text", "thread", "threads", "window",
        "windows", "find", "check", "search", "look", "mention", "mentions", "mentioned", "say", "says", "said",
        "anything", "someone", "any", "something", "it", "its", "from", "at", "by", "as", "but", "if", "not",
        "no", "yes", "please", "tell", "show", "give", "know", "see",
    ]
    private static let compareOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    static func isLookupGoal(_ goal: String) -> Bool {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if trimmed.contains("?") { return true }
        let first = trimmed.lowercased().split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        return lookupStarters.contains(first)
    }

    /// Content terms for deterministic all-terms matching against visible lines.
    static func searchTerms(_ goal: String) -> [String] {
        let folded = goal.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var seen = Set<String>()
        var terms: [String] = []
        for raw in folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let token = String(raw)
            guard token.count >= 2, !searchStopWords.contains(token), seen.insert(token).inserted else { continue }
            terms.append(token)
            if terms.count == 12 { break }
        }
        return terms
    }

    /// Deterministic lookup first: for a question-style goal, keeps only the
    /// minimal span of visible lines that contains every content term, with one
    /// line of context on each side. Returns nil for an honest negative.
    static func locatedSource(_ source: GuideSource, for goal: String) -> GuideSource? {
        guard isLookupGoal(goal) else { return source }
        let terms = searchTerms(goal)
        guard !terms.isEmpty else { return source }
        let plainLines = source.text.split(whereSeparator: \.isNewline).map(String.init)
        let lines = source.lines.isEmpty
            ? plainLines.map { GuideLine(text: $0, boundingBox: nil, source: .plain) }
            : source.lines
        guard !lines.isEmpty else { return nil }
        let lineTerms: [Set<Int>] = lines.map { line in
            Set(terms.indices.filter { line.text.range(of: terms[$0], options: compareOptions) != nil })
        }
        var counts = [Int](repeating: 0, count: terms.count)
        var have = 0
        var left = 0
        var best: Range<Int>?
        for right in lines.indices {
            for term in lineTerms[right] {
                counts[term] += 1
                if counts[term] == 1 { have += 1 }
            }
            while have == terms.count {
                if best == nil || (right - left) < (best!.upperBound - best!.lowerBound) {
                    best = left..<(right + 1)
                }
                for term in lineTerms[left] {
                    counts[term] -= 1
                    if counts[term] == 0 { have -= 1 }
                }
                left += 1
            }
        }
        guard let best else { return nil }
        let lower = max(0, best.lowerBound - 1)
        let upper = min(lines.count, best.upperBound + 1)
        let chosen = Array(lines[lower..<upper].prefix(60))
        let text = String(chosen.map(\.text).joined(separator: "\n").prefix(GuideSource.excerptLimit))
        guard terms.allSatisfy({ text.range(of: $0, options: compareOptions) != nil }) else { return nil }
        return GuideSource(label: source.label, text: text, windowID: source.windowID,
                           windowProcessID: source.windowProcessID, capturedWindow: source.capturedWindow,
                           coverage: "Showing \(chosen.count) visible line(s) around the matches of \(lines.count).",
                           lines: chosen, windowTitle: source.windowTitle)
    }

    static func continuationCopy(recipient: String?, goal: String) -> String? {
        guard let recipient = recipient?.trimmingCharacters(in: .whitespacesAndNewlines), !recipient.isEmpty else { return nil }
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Continuing \(recipient). Pick the window to read it." }
        return "Continuing \(recipient) and \(String(trimmed.prefix(60))). Pick the window to read it."
    }

    private static let questionStarters: [String] = [
        "which", "what", "who", "whom", "whose", "when", "where", "why", "how", "does", "did", "is", "are",
        "was", "were", "can", "could", "should", "would", "has", "have", "summarise", "summarize", "summary",
        "find", "check", "explain",
    ]

    /// A goal that reads like a question or lookup is used as the review
    /// question. A drafting directive still gets a neutral thread summary so
    /// the summary keeps its line citations.
    static func reviewGoal(_ goal: String) -> String {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultReviewGoal }
        if trimmed.contains("?") { return trimmed }
        let first = trimmed.lowercased().split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        if questionStarters.contains(first) { return trimmed }
        return defaultReviewGoal
    }

    /// Offers people with provenance. A readable header resolves through the
    /// deterministic PersonResolver; without a header the user still gets
    /// known people to tap, never an automatic confirmation.
    static func candidates(windowHeader: String?, memories: [PersonalMemory], previousRecipients: [String]) -> [PersonCandidate] {
        if let header = windowHeader?.trimmingCharacters(in: .whitespacesAndNewlines), !header.isEmpty {
            return PersonResolver.resolve(query: header, windowHeader: header,
                                          memories: memories, previousRecipients: previousRecipients).candidates
        }
        struct Raw {
            let name: String
            let kind: PersonSourceKind
            let detail: String
        }
        var raw: [Raw] = []
        for memory in memories {
            let label = memory.sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard label.lowercased().hasPrefix("person:") else { continue }
            let name = String(label.dropFirst("person:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            raw.append(Raw(name: String(name.prefix(80)), kind: .savedMemory,
                           detail: "Saved memory · \(label) · \(memory.updatedAt.formatted(date: .abbreviated, time: .omitted))"))
        }
        for recipient in previousRecipients {
            let name = recipient.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            raw.append(Raw(name: String(name.prefix(80)), kind: .previousRecipient, detail: "Previously confirmed"))
        }
        var byName: [String: Raw] = [:]
        var order: [String] = []
        for entry in raw {
            let key = PersonResolver.normalise(entry.name)
            guard !key.isEmpty else { continue }
            if let existing = byName[key] {
                if entry.kind.priority < existing.kind.priority || (entry.kind == existing.kind && entry.name.count > existing.name.count) {
                    byName[key] = entry
                }
            } else {
                byName[key] = entry
                order.append(key)
            }
        }
        return order.prefix(8).compactMap { key in
            guard let entry = byName[key] else { return nil }
            return PersonCandidate(name: entry.name, kind: entry.kind, detail: entry.detail, score: 0)
        }
    }

    static func draftRequest(goal: String, source: GuideSource?, acceptedDraft: String?) -> GuideRequest? {
        guard let source else { return nil }
        return GuideRequest(purpose: .draft, goal: goal, viewpoint: "", label: source.label,
                            excerpt: source.text, priorStep: nil, coverage: source.coverage,
                            acceptedDraftContext: acceptedDraft)
    }

    static func reviewRequest(goal: String, source: GuideSource?) -> GuideRequest? {
        guard let source else { return nil }
        return GuideRequest(purpose: .review, goal: reviewGoal(goal), viewpoint: "", label: source.label,
                            excerpt: source.text, priorStep: nil, coverage: source.coverage)
    }

    static func insertReason(_ gate: MessagingInsertGate) -> String? {
        switch gate {
        case .allowed: nil
        case .noDraft: "no_draft"
        case .noWindow: "no_window"
        case .recipientUnconfirmed: "recipient_unconfirmed"
        case .recipientMismatch: "recipient_mismatch"
        case .headerUnreadable: "header_unreadable"
        }
    }

    static func suppressionCopy(_ reason: MessagingSuppressionPolicy.Reason) -> String {
        switch reason {
        case .captureBusy: "Quiet mode: br0 is recording or capturing audio. Draft summaries wait for you to ask."
        case .calendarMeeting: "Quiet mode: a calendar meeting is on now or starts within 2 minutes."
        case .quietHours: "Quiet mode: quiet hours are 9 pm to 8 am."
        case .voiceConversation: "Quiet mode: a voice conversation is active."
        }
    }
}
