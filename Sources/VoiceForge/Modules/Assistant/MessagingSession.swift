import Foundation

enum MessagingInsertGate: Equatable, Sendable {
    case allowed
    case noDraft
    case noWindow
    case recipientUnconfirmed
    case recipientMismatch(read: String)
    case headerUnreadable

    /// Pure gate for the draft insert button. Dictation keeps its own path.
    func refusalCopy(confirmed: String) -> String? {
        switch self {
        case .allowed: nil
        case .noDraft: "Write or draft a message first."
        case .noWindow: "Pick the chat window before inserting."
        case .recipientUnconfirmed: "Confirm the recipient before inserting."
        case .recipientMismatch(let read): PersonResolver.refusalCopy(confirmed: confirmed, read: read)
        case .headerUnreadable: PersonResolver.unreadableCopy(confirmed: confirmed)
        }
    }
}

enum MessagingInsertPolicy {
    static func gate(draft: String, confirmedRecipient: String?, hasWindow: Bool,
                     revalidation: RecipientRevalidation?) -> MessagingInsertGate {
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .noDraft }
        guard hasWindow else { return .noWindow }
        guard let recipient = confirmedRecipient?.trimmingCharacters(in: .whitespacesAndNewlines),
              !recipient.isEmpty else { return .recipientUnconfirmed }
        switch revalidation {
        case .matches: return .allowed
        case .mismatch(let read): return .recipientMismatch(read: read)
        case .unreadable, nil: return .headerUnreadable
        }
    }
}

/// In-memory messaging carry for one chosen-window session. No raw chat text is
/// persisted here; expiry mirrors the 25-minute watch discipline.
struct MessagingSession: Equatable {
    static let lifetime: TimeInterval = 25 * 60
    private static let recipientLimit = 120
    private static let historyLimit = 20

    private(set) var goal: String = ""
    private(set) var confirmedRecipient: String?
    private(set) var previousRecipients: [String]
    private(set) var lastAcceptedDraft: String?
    private(set) var languageTag: ChatLanguageTag = .unknown
    private(set) var scopeBundleID: String?
    private(set) var startedAt: Date
    private(set) var expiresAt: Date

    init(startedAt: Date = Date(), previousRecipients: [String] = []) {
        self.startedAt = startedAt
        self.expiresAt = startedAt.addingTimeInterval(Self.lifetime)
        self.previousRecipients = previousRecipients
    }

    mutating func setGoal(_ text: String) {
        goal = String(text.prefix(2_000))
    }

    /// Returns the stored recipient or nil when the name is empty or too long.
    /// Confirmation is always a distinct user action; this only records it.
    @discardableResult
    mutating func confirmRecipient(_ name: String) -> String? {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= Self.recipientLimit,
              cleaned.rangeOfCharacter(from: .newlines) == nil else { return nil }
        confirmedRecipient = cleaned
        previousRecipients.removeAll {
            $0.compare(cleaned, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }
        previousRecipients.insert(cleaned, at: 0)
        previousRecipients = Array(previousRecipients.prefix(Self.historyLimit))
        return cleaned
    }

    mutating func clearRecipient() {
        confirmedRecipient = nil
    }

    mutating func acceptDraft(_ text: String, language: ChatLanguageTag) {
        lastAcceptedDraft = text
        languageTag = language
    }

    /// Records which app's scope was picked. Returns true when this switched
    /// apps, meaning the caller must require a fresh window pick.
    @discardableResult
    mutating func beginScope(bundleID: String) -> Bool {
        let changed = scopeBundleID != nil && scopeBundleID != bundleID
        scopeBundleID = bundleID
        return changed
    }

    @discardableResult
    mutating func expireIfNeeded(at now: Date = Date()) -> Bool {
        guard now >= expiresAt else { return false }
        goal = ""
        confirmedRecipient = nil
        lastAcceptedDraft = nil
        languageTag = .unknown
        scopeBundleID = nil
        startedAt = now
        expiresAt = now.addingTimeInterval(Self.lifetime)
        return true
    }

    func canInsert(draft: String) -> Bool {
        confirmedRecipient != nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    mutating func reset() {
        let now = Date()
        goal = ""
        confirmedRecipient = nil
        lastAcceptedDraft = nil
        languageTag = .unknown
        scopeBundleID = nil
        startedAt = now
        expiresAt = now.addingTimeInterval(Self.lifetime)
    }
}
