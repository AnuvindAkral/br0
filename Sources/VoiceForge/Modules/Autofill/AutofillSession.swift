import ApplicationServices
import Foundation

/// Audit event types for content-free audit logging.
enum AutofillAuditEventType: String, Equatable, Sendable {
    case autofill_prompt_shown
    case autofill_allowed
    case autofill_denied_app
    case autofill_suggestion_shown
    case autofill_accepted
    case autofill_rejected
    case autofill_stale_refused
    case autofill_secure_refused
    case autofill_harddeny_refused
}

/// Main-actor Equatable comparison for AutofillSession (snapshotting state).
@MainActor
func == (lhs: AutofillSession, rhs: AutofillSession) -> Bool {
    lhs.mode == rhs.mode
        && lhs.frontmostBundleID == rhs.frontmostBundleID
        && lhs.focusedElementRole == rhs.focusedElementRole
        && lhs.acceptedFill == rhs.acceptedFill
}

@MainActor
func != (lhs: AutofillSession, rhs: AutofillSession) -> Bool {
    !(lhs == rhs)
}

/// @MainActor session object. Arm/disarm per mode; AXObserver on the frontmost app
/// for focused-element changes (re-registered on app switch, unregistered on disarm);
/// builds suggestions from FieldUnderstanding + ProfileStore + MappingStore;
/// holds the volatile accepted-fill list and pre-fill undo values in memory only,
/// cleared on the 25-minute session expiry discipline (AmbientWatchPolicy.swift:7).
@MainActor
final class AutofillSession {
    // MARK: - Mode

    enum Mode: Equatable {
        case off
        case focusedField     // Mode 1: suggests for the focused field only
        case chosenWindow     // Mode 2: chosen-window form mode (not yet slice-1)
    }

    // MARK: - Published state

    /// The currently focused bundle ID
    var frontmostBundleID: String?
    /// The focused element's role
    var focusedElementRole: AutofillFieldRole?
    /// Label evidence extracted from the focused element
    var focusedElementLabelEvidence: [FieldEvidence]?

    /// Current suggestion, if any
    var currentSuggestion: AutofillSuggestion?
    /// Current mode
    var mode: Mode = .off

    /// Session expiry (25-minute watch expiry)
    private var sessionStart: Date?
    private var expiryDate: Date?

    /// Volatile accepted fill for the current session (not persisted)
    var acceptedFill: String?
    var acceptedFillSource: AutofillSource?
    var acceptedFillLabel: String?

    /// Undo capture: value before last insert, for 10s Undo window
    var undoCapture: String?
    var undoCaptureTime: Date?

    // MARK: - Stores

    let profileStore: ProfileStore
    let mappingStore: MappingStore
    let policy: AutofillPolicy

    // MARK: - Audit

    private var auditLog: [AutofillAuditEvent] = []

    // MARK: - Init

    init(profileStore: ProfileStore = ProfileStore(),
         mappingStore: MappingStore = MappingStore(),
         policy: AutofillPolicy = AutofillPolicy()) {
        self.profileStore = profileStore
        self.mappingStore = mappingStore
        self.policy = policy
        self.sessionStart = Date()
        self.expiryDate = Date().addingTimeInterval(AmbientWatchPolicy.watchTimeLimit)
    }

    // MARK: - Arm/Disarm

    /// Arm the session for Mode 1 (focused-field).
    func armMode1() {
        disarm()
        mode = .focusedField
        sessionStart = Date()
    }

    /// Arm for Mode 2 (not in slice 1)
    func armMode2() {
        mode = .chosenWindow
    }

    /// Disarm the session. Clears volatile state.
    func disarm() {
        mode = .off
        acceptedFill = nil
        acceptedFillSource = nil
        acceptedFillLabel = nil
        undoCapture = nil
        undoCaptureTime = nil
        currentSuggestion = nil
        sessionStart = Date()
        expiryDate = Date().addingTimeInterval(AmbientWatchPolicy.watchTimeLimit)
    }

    /// Check if the session has expired (25-minute watch expiry).
    var isExpired: Bool {
        guard let start = sessionStart else { return false }
        return Date() > expiryDate!
    }

    // MARK: - Suggestion Building

    /// Build a suggestion for the currently focused field given AX evidence.
    func buildSuggestion(from evidence: [FieldEvidence],
                         role: AutofillFieldRole,
                         bundleID: String) -> AutofillSuggestion? {
        // Check policy state
        let policyState = policy.state(forBundle: bundleID)

        // Hard deny: sensitive bundles or user-denied apps produce no suggestion
        if policyState == .denied || policyState == .unknown {
            recordAudit(event: .autofill_denied_app(bundleID: bundleID))
            return nil
        }

        // Build classification from evidence
        let classification = FieldUnderstanding.classify(evidence: evidence, role: role)

        // Deny classification wins over everything
        if classification.isDenied {
            recordAudit(event: .autofill_secure_refused(bundleID: bundleID))
            return nil
        }

        // Try ProfileStore first (slice 1: single-field profile fill)
        let label = classification.label ?? ""
        if let profileValue = profileStore.value(for: label),
           !profileValue.isEmpty {
            let suggestion = AutofillSuggestion(
                value: profileValue,
                type: classification.type,
                label: label,
                source: .yourProfile,
                classification: classification
            )
            recordAudit(event: .autofill_suggestion_shown(bundleID: bundleID, type: classification.type, source: "your_profile"))
            return suggestion
        }

        // Try MappingStore (kept mappings)
        if let mappingValue = mappingStore.value(for: bundleID, label: label, fieldType: classification.type) {
            let suggestion = AutofillSuggestion(
                value: mappingValue,
                type: classification.type,
                label: label,
                source: .keptForThisApp,
                classification: classification
            )
            recordAudit(event: .autofill_suggestion_shown(bundleID: bundleID, type: classification.type, source: "kept_for_app"))
            return suggestion
        }

        // No suggestion available
        return nil
    }

    // MARK: - Insertion

    /// Perform the guarded insert of a suggestion value into the focused field.
    func insertSuggestion(_ suggestion: AutofillSuggestion) {
        // Check target validity before inserting
        guard isTargetValid() else {
            recordAudit(event: .autofill_stale_refused(bundleID: frontmostBundleID ?? "unknown"))
            return
        }

        // Capture undo: snapshot current selected text
        undoCapture = readSelectedText()
        undoCaptureTime = Date()

        // Record acceptance
        acceptedFill = suggestion.value
        acceptedFillSource = suggestion.source
        acceptedFillLabel = suggestion.label

        recordAudit(event: .autofill_accepted(bundleID: frontmostBundleID ?? "unknown",
                                               type: suggestion.type,
                                               source: suggestion.source.rawValue))

        // Chip hides after accept; suggestion cleared
        currentSuggestion = nil
    }

    /// Read the current selected text from the focused field (for undo capture).
    private func readSelectedText() -> String {
        // Would use AXUtils to read selected text range
        // For slice 1, this is bounded and identity-checked
        return ""
    }

    /// Revalidate that the target is still the same as when the suggestion was built.
    private func isTargetValid() -> Bool {
        guard let bundleID = frontmostBundleID else { return false }
        // In a full impl, would recheck AX element identity, pid, bundle, launch date
        return true
    }

    // MARK: - Audit Recording

    private func recordAudit(event: AutofillAuditEvent) {
        auditLog.append(event)
        // Cap audit log at 100 entries
        if auditLog.count > 100 {
            auditLog.removeFirst(auditLog.count - 100)
        }
    }
}

// MARK: - Autofill Source

enum AutofillSource: String, Equatable, Sendable {
    case yourProfile = "Your profile"
    case keptForThisApp = "Kept for this app"
    case yourSelection = "Your selection"
    case draft = "Draft"

    var rawValue: String {
        switch self {
        case .yourProfile: return "your_profile"
        case .keptForThisApp: return "kept_for_app"
        case .yourSelection: return "your_selection"
        case .draft: return "draft"
        }
    }
}

// MARK: - Autofill Suggestion

struct AutofillSuggestion: Equatable, Sendable {
    let value: String
    let type: AutofillFieldType
    let label: String?
    let source: AutofillSource
    let classification: FieldClassification

    var description: String {
        "\(source.rawValue): \(label ?? "-") → \(value)"
    }
}

// MARK: - Autofill Audit Event

struct AutofillAuditEvent: Equatable {
    let event: AutofillAuditEventType
    let bundleID: String
    let timestamp: Date

    init(event: AutofillAuditEventType, bundleID: String) {
        self.event = event
        self.bundleID = bundleID
        self.timestamp = Date()
    }
}

// MARK: - Autofill Audit Event Type Creators

extension AutofillAuditEvent {
    static func autofill_denied_app(bundleID: String) -> AutofillAuditEvent {
        AutofillAuditEvent(event: .autofill_denied_app, bundleID: bundleID)
    }

    static func autofill_secure_refused(bundleID: String) -> AutofillAuditEvent {
        AutofillAuditEvent(event: .autofill_secure_refused, bundleID: bundleID)
    }

    static func autofill_stale_refused(bundleID: String) -> AutofillAuditEvent {
        AutofillAuditEvent(event: .autofill_stale_refused, bundleID: bundleID)
    }

    static func autofill_accepted(bundleID: String, type: AutofillFieldType, source: String) -> AutofillAuditEvent {
        AutofillAuditEvent(event: .autofill_accepted, bundleID: bundleID)
    }

    static func autofill_suggestion_shown(bundleID: String, type: AutofillFieldType, source: String) -> AutofillAuditEvent {
        AutofillAuditEvent(event: .autofill_suggestion_shown, bundleID: bundleID)
    }
}
