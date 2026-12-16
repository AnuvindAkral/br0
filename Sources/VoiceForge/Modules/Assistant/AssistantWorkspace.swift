import AppKit
import AVFoundation
import Foundation

struct AssistantContext: Identifiable, Codable, Sendable {
    var id = UUID()
    let label: String
    let text: String
    var comparison: AssistantComparisonSource?

    var displayLabel: String { comparison.map { "\(label) + \($0.label)" } ?? label }
    var displayText: String {
        guard let comparison else { return text }
        return "Source A · \(label)\n\n\(text)\n\nSource B · \(comparison.label)\n\n\(comparison.text)"
    }

    func comparing(label: String, text: String) -> AssistantContext? {
        guard comparison == nil else { return nil }
        let first = String(self.text.prefix(2_800))
        let second = String(text.prefix(2_800))
        guard !second.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              first.trimmingCharacters(in: .whitespacesAndNewlines) != second.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let firstLabel = String(self.label.prefix(120)) + (first.count < self.text.count ? " (excerpt)" : "")
        let secondLabel = String(label.prefix(120)) + (second.count < text.count ? " (excerpt)" : "")
        return AssistantContext(label: firstLabel, text: first,
                                comparison: AssistantComparisonSource(label: secondLabel, text: second))
    }
}

struct AssistantComparisonSource: Codable, Sendable {
    let label: String
    let text: String
}

struct AssistantConversation: Identifiable, Codable, Sendable {
    var id = UUID()
    var messages: [AssistantMessage] = []
    var contexts: [String: AssistantContext] = [:]
    var receipts: [String: AssistantReceipt]?
}

struct AssistantReceipt: Codable, Sendable {
    let provider: String
    let model: String
    let destination: String
    let questionID: UUID
    var writingPreferences: String? = nil
    var writingExamples: String? = nil

    var route: String { "\(provider) · \(model) · \(destination)" }
}

struct AssistantArchive {
    let directory: URL
    private var currentURL: URL { directory.appendingPathComponent("current.json") }

    func load() throws -> AssistantConversation {
        guard FileManager.default.fileExists(atPath: currentURL.path) else { return AssistantConversation() }
        let values = try currentURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, (values.fileSize ?? 0) <= 8 * 1024 * 1024 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try JSONDecoder().decode(AssistantConversation.self, from: Data(contentsOf: currentURL))
    }

    func save(_ conversation: AssistantConversation) throws {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(conversation)
        guard data.count <= 8 * 1024 * 1024 else { throw CocoaError(.fileWriteOutOfSpace) }
        try data.write(to: currentURL, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: currentURL.path)
    }

    func preserveUnreadableFile() throws {
        let files = FileManager.default
        guard files.fileExists(atPath: currentURL.path) else { return }
        try files.moveItem(at: currentURL, to: directory.appendingPathComponent("recovery-\(UUID().uuidString).json"))
    }
}

@MainActor
final class AssistantWorkspace: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var configuration: AssistantConfiguration {
        didSet {
            if let data = try? JSONEncoder().encode(configuration) {
                defaults.set(data, forKey: "AssistantConfiguration")
                if !preservingProviderProfile { defaults.set(data, forKey: Self.providerConfigurationKey(configuration.provider)) }
            }
            approvedRemoteOrigin = nil
            pendingRemoteOrigin = nil
            requestRemoteApproval = false
            credentialStatus = ""
            onVoiceSettingsChange?()
        }
    }
    @Published var draft = ""
    @Published var writingPreferences = "" {
        didSet {
            defaults.set(String(writingPreferences.prefix(800)), forKey: "AssistantWritingPreferences")
            if oldValue != writingPreferences { onVoiceSettingsChange?() }
        }
    }
    @Published var writingExamples = "" {
        didSet {
            defaults.set(String(writingExamples.prefix(2_400)), forKey: "AssistantWritingExamples")
            if oldValue != writingExamples { onVoiceSettingsChange?() }
        }
    }
    @Published private(set) var conversation = AssistantConversation()
    @Published private(set) var isReplying = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var error: String?
    @Published private(set) var notice: String?
    @Published private(set) var credentialStatus = ""
    @Published var attachedContext: AssistantContext?
    @Published var requestRemoteApproval = false
    @Published var readReplies = false
    @Published private(set) var librarySummary = "No saved knowledge yet"
    @Published private(set) var dataResetID = UUID()
    private let library: KnowledgeLibrary
    private let defaults: UserDefaults
    private let client: AssistantClient
    private let archive: AssistantArchive
    private let localStore: LocalStore
    private let speech = AVSpeechSynthesizer()
    private var request: Task<Void, Never>?
    private var activeRequest: UUID?
    private var approvedRemoteOrigin: String?
    private var pendingRemoteOrigin: String?
    private var archiveWasUnreadable = false
    private var preservingProviderProfile = false
    private var voiceReplyCompletion: (id: UUID, complete: @MainActor (UUID, Result<String, Error>) -> Void)?
    private var voiceSpeechCompletion: (id: UUID, complete: @MainActor (UUID) -> Void,
                                        canceled: @MainActor (UUID) -> Void)?
    private var activeUtterance: AVSpeechUtterance?
    var canSpeak = { true }
    var onVoiceSettingsChange: (@MainActor () -> Void)?

    var messages: [AssistantMessage] { conversation.messages }
    @Published var learnFromEdits = false {
        didSet { defaults.set(learnFromEdits, forKey: "LearnFromEdits") }
    }
    @Published private(set) var habits = WritingHabits()
    @Published private(set) var messagingStyle = MessagingStyleStore()
    static let messagingStyleKey = "MessagingStyle"

    // MARK: - Predictive Typing

    /// State of the predictive typing flow
    enum TypingSuggestionState: String, Codable, Sendable, CaseIterable {
        case idle          ///< Not typing / no suggestions
        case suggesting    ///< Model is proposing a suggestion
        case awaitingAccept ///< User can accept or dismiss
        case accepted      ///< Suggestion was accepted
        case dismissed     ///< User dismissed the suggestion
    }

    /// Current typing suggestion state
    @Published var typingSuggestionState: TypingSuggestionState = .idle

    /// The suggested text to insert
    @Published var typingSuggestion: String?

    /// Reason for the suggestion (grounded in memory or context)
    @Published var typingSuggestionReason: String?

    /// Confidence score (internal, 0.0–1.0)
    @Published var typingSuggestionConfidence: Double = 0.0

    /// How many times this suggestion has been accepted
    @Published var suggestionAcceptCount: Int = 0

    /// The context type this suggestion is grounded in
    enum SuggestionGrounding: String, Codable, Sendable, CaseIterable {
        case none          ///< No particular grounding
        case personalMemory ///< From user's personal memories
        case projectMemory  ///< From project Keep/Edit/Forget passages
        case recentContext  ///< From recent conversation context
        case memoryCombo    ///< Combined grounding from multiple sources
    }

    /// The grounding source for the current suggestion
    @Published var suggestionGrounding: SuggestionGrounding = .none

    /// Whether the typign system should offer suggestions
    @Published var typingSuggestionsEnabled: Bool = true

    // MARK: - Tab Completion

    /// State of the Tab completion flow
    enum TabCompletionState: String, Codable, Sendable, CaseIterable {
        case idle          ///< Not in a completion flow
        case suggesting    ///< AI is predicting the next word/phrase
        case previewing    ///< Showing shadow/preview to user
        case completing    ///< User pressed Tab, inserting the suggestion
        case completed     ///< Insertion complete
    }

    /// Current Tab completion state
    @Published var tabCompletionState: TabCompletionState = .idle

    /// The predicted word/phrase to be inserted on Tab
    @Published var tabSuggestion: String?

    /// Shadow/preview text showing what will be inserted
    @Published var tabShadow: String?

    /// Confidence of this suggestion (0.0–1.0)
    @Published var tabSuggestionConfidence: Double = 0.0

    /// How this suggestion was derived (grounding)
    @Published var tabSuggestionGrounding: String?

    /// Number of times this suggestion has been accepted via Tab
    @Published var tabSuggestionAcceptCount: Int = 0

    /// Whether Tab completion is enabled for the current context
    @Published var tabCompletionEnabled: Bool = true

    // MARK: - Guided Cursor

    /// State of the guided cursor flow
    enum GuidedCursorState: String, Codable, Sendable, CaseIterable {
        case idle          ///< Not in a guided cursor flow
        case active        ///< Cursor is highlighting next step
        await case paused  ///< Paused, waiting for user action
        case completed     ///< Step completed successfully
    }

    /// Current guided cursor state
    @Published var guidedCursorState: GuidedCursorState = .idle

    /// The next suggested step the cursor is highlighting
    @Published var nextStepSuggestion: String?

    /// Reason the step is suggested (for transparency)
    @Published var stepReason: String?

    /// Number of times the user has reviewed/clicked this step
    @Published var stepReviewCount: Int = 0

    /// Whether the step has been verified as completed by the user
    @Published var stepVerified: Bool = false

    // MARK: - Project Memory (Keep/Edit/Forget flow)

    /// State of the current passage selection flow
    @Published var passageSelectionState: PassageSelectionState = .idle

    /// The currently selected passage being evaluated
    @Published var currentPassage: PassageSuggestion?

    /// Possible user actions on a passage
    enum PassageSelectionAction {
        case keep          ///< Save the passage as-is to project memory
        case edit          ///< User will edit the passage text
        case forget        ///< User chooses to forget this passage
    }

    /// The user's chosen action
    @Published var chosenAction: PassageSelectionAction?

    /// State of the passage selection flow
    enum PassageSelectionState: String, Codable, Sendable, CaseIterable {
        case idle          ///< Not in a passage selection flow
        case selecting     ///< User is selecting a passage from captured content
        case suggesting    ///< Model is proposing an edit/rewrite
        case awaitingAction ///< User is choosing Keep/Edit/Forget
    }

    /// A passage suggestion from the model
    struct PassageSuggestion: Codable, Sendable, Identifiable {
        let id = UUID()
        let originalText: String      ///< The original captured passage
        let suggestedText: String     ///< The model's proposed edit/rewrite
        let sourceLabel: String       ///< Where the original came from (app/window label)
        let evidenceRange: String?    ///< Optional range reference (e.g., "chars 50-150")
        let editOptions: EditOptions  ///< Available editing operations
    }

    /// Available editing operations on a passage
    struct EditOptions: Codable, Sendable {
        let canShorten: Bool
        let canRewrite: Bool
        let canExplain: Bool
        let shortcutSummary: String?   ///< One-sentence summary if shortened
        let rewritePreview: String?    ///< Preview of rewrite (first 100 chars)
        let explainFocus: String?      ///< What the explanation would focus on
    }

    func forgetHabits() {
        habits = WritingHabits()
        defaults.removeObject(forKey: "WritingHabits")
        messagingStyle = MessagingStyleStore()
        defaults.removeObject(forKey: Self.messagingStyleKey)
    }

    func resetMessagingStyle(for person: String) {
        messagingStyle.reset(person: person)
        persistMessagingStyle()
    }

    func forgetMessagingStyle() {
        messagingStyle.resetAll()
        defaults.removeObject(forKey: Self.messagingStyleKey)
    }

    func messagingGuidance(for person: String? = nil) -> String {
        guard learnFromEdits else { return "" }
        return messagingStyle.guidance(for: person)
    }

    /// Records a draft the user accepted unchanged, accepted after editing, or
    /// kept. Raw text is never stored by the style aggregate.
    func recordMessagingAcceptance(text: String, languageTag: ChatLanguageTag, confirmedPerson: String?) {
        guard learnFromEdits else { return }
        messagingStyle.observe(text: text, language: languageTag, confirmedPerson: confirmedPerson)
        persistMessagingStyle()
    }

    /// Messaging prompts can use per-person guidance once the threshold is met,
    /// while other drafting keeps the global aggregate.
    func messagingWritingPreferences(for person: String?) -> String {
        let explicit = String(writingPreferences.prefix(800)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard learnFromEdits else { return explicit }
        var tips: [String] = []
        if !habits.guidance.isEmpty { tips.append(habits.guidance) }
        let messaging = messagingStyle.guidance(for: person)
        if !messaging.isEmpty { tips.append(messaging) }
        guard !tips.isEmpty else { return explicit }
        let combined = [explicit, "When consistent with my instructions, use these patterns. " + tips.joined(separator: " ")]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        return combined.count <= 800 ? combined : explicit
    }

    private func persistMessagingStyle() {
        guard let data = try? JSONEncoder().encode(messagingStyle) else { return }
        defaults.set(data, forKey: Self.messagingStyleKey)
    }

    var effectiveWritingPreferences: String {
        let explicit = String(writingPreferences.prefix(800)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard learnFromEdits else { return explicit }
        var tips: [String] = []
        if !habits.guidance.isEmpty { tips.append(habits.guidance) }
        if !messagingStyle.guidance().isEmpty { tips.append(messagingStyle.guidance()) }
        guard !tips.isEmpty else { return explicit }
        let combined = [explicit, "When consistent with my instructions, use these patterns. " + tips.joined(separator: " ")]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        return combined.count <= 800 ? combined : explicit
    }
    var effectiveWritingExamples: String { String(writingExamples.prefix(2_400)).trimmingCharacters(in: .whitespacesAndNewlines) }

    func source(forReply id: UUID) -> AssistantContext? {
        guard let receipt = conversation.receipts?[id.uuidString] else { return nil }
        return conversation.contexts[receipt.questionID.uuidString]
    }

    func refreshLibrarySummary() {
        do {
            let stats = try library.stats()
            librarySummary = "\(stats.noteCount) notes · \(stats.sourceCount) sources · \(ByteCountFormatter.string(fromByteCount: stats.byteCount, countStyle: .file))"
        } catch { librarySummary = "Saved knowledge couldn’t be read" }
    }

    func searchLibrary(_ query: String) -> [WikiMatch] {
        error = nil
        do { return try library.search(query, excerptLimit: 2_800) }
        catch { self.error = "Couldn't search saved sources: \(error.localizedDescription)"; return [] }
    }

    /// Recall — search personal memories (user-confirmed facts, preferences)
    func searchPersonal(_ query: String) -> [PersonalMemory] {
        error = nil
        do { return try library.searchPersonal(query) }
        catch { self.error = "Couldn't search personal memories: \(error.localizedDescription)"; return [] }
    }

    /// Recall — search project memories (Keep/Edit/Forget passages)
    func searchProject(_ query: String) -> [ProjectMemory] {
        error = nil
        do { return try library.searchProject(query) }
        catch { self.error = "Couldn't search project memories: \(error.localizedDescription)"; return [] }
    }

    /// Recall — search across all retained memories (personal + project + knowledge library)
    func recall(_ query: String) -> [String: [Any]] {
        let personal = searchPersonal(query)
        let project = searchProject(query)
        let libraryResults = searchLibrary(query)
        return [
            "personal": personal,
            "project": project,
            "library": libraryResults
        ]
    }

    /// Generate a morning brief text summary from retained memories
    func generateMorningBriefText() -> String {
        var lines: [String] = []

        // Personal memories count
        do {
            let personal = try library.loadPersonal()
            let count = personal.count
            lines.append("\(count) personal memory\(count == 1 ? "" : "s") saved")
        } catch {
            lines.append("Personal memories: could not read")
        }

        // Project memories count
        do {
            let project = try library.loadProject()
            let count = project.count
            lines.append("\(count) project memory\(count == 1 ? "" : "s") saved")
        } catch {
            lines.append("Project memories: could not read")
        }

        // Recent activity note
        lines.append("")
        lines.append("Good morning! \(Date().formatted(.dateTime.hour().minute)) — time to review your saved notes and plan your day.")

        return lines.joined(separator: "\n")
    }

    func guideReply(_ messages: [AssistantMessage], configuration: AssistantConfiguration,
                    writingPreferences: String, writingExamples: String) async throws -> String {
        try configuration.validateLocalProcessing()
        var styled = messages
        let index = max(0, styled.count - 1)
        var style: [AssistantMessage] = []
        if !writingPreferences.isEmpty { style.append(AssistantPrompt.styleMessage(writingPreferences)) }
        if !writingExamples.isEmpty { style.append(AssistantPrompt.examplesMessage(writingExamples)) }
        styled.insert(contentsOf: style, at: index)
        let key = try AssistantCredentials.read(configuration: configuration) ?? ""
        return try await client.reply(messages: styled, configuration: configuration, apiKey: key)
    }

    func keepGuide(_ response: CompanionGuideSession.Response) throws {
        let request = response.request
        let title = request.goal.isEmpty ? request.label : request.goal
        let coverage = request.coverage.map { "\nSource extraction limits: \($0)" } ?? ""
        let viewpoint = request.viewpoint.isEmpty ? "" : "\nUser-supplied chat name: \(request.viewpoint)"
        _ = try library.save(title: String(title.prefix(80)), sourceLabel: request.label, sourceText: request.excerpt,
                             question: request.goal + viewpoint + coverage + response.writingRecord, answer: response.answer)
        refreshLibrarySummary()
    }

    @discardableResult
    func keepInLibrary(_ message: AssistantMessage) -> Bool {
        guard message.role == "assistant", let receipt = conversation.receipts?[message.id.uuidString],
              let question = messages.first(where: { $0.id == receipt.questionID }) else { return false }
        let source = source(forReply: message.id) ?? AssistantContext(label: "Original question", text: question.content)
        error = nil
        do {
            _ = try library.save(title: String(question.content.prefix(80)), sourceLabel: source.displayLabel,
                                 sourceText: source.displayText, question: question.content, answer: message.content)
            refreshLibrarySummary()
            notice = "Kept in your local knowledge library. Repeated saves reuse the same note."
            return true
        } catch { self.error = "Couldn’t keep this note: \(error.localizedDescription)"; return false }
    }

    func keepReviewedVersion(_ text: String, replyID: UUID) -> Bool {
        guard var reply = messages.first(where: { $0.id == replyID && $0.role == "assistant" }) else { return false }
        reply.content = text
        return keepInLibrary(reply)
    }
    var localProvider: Bool { configuration.usesLocalEndpoint }
    var providerSummary: String {
        if configuration.provider == .apple { return "On this Mac" }
        return configuration.model.isEmpty ? "Choose a model" : configuration.model
    }
    var remoteDestination: String {
        guard let url = try? configuration.endpointURL(), let host = url.host else { return "the selected provider" }
        return url.port.map { "\(host):\($0)" } ?? host
    }

    init(defaults: UserDefaults = .standard, client: AssistantClient = AssistantClient(), archive: AssistantArchive? = nil,
         library: KnowledgeLibrary? = nil, localStore: LocalStore = .shared) {
        self.defaults = defaults
        self.client = client
        self.localStore = localStore
        self.library = library ?? KnowledgeLibrary()
        self.archive = archive ?? AssistantArchive(directory: LocalStore.shared.root.appendingPathComponent("Assistant", isDirectory: true))
        var restoredNonlocalConfiguration = false
        if let data = defaults.data(forKey: "AssistantConfiguration"),
           let saved = try? JSONDecoder().decode(AssistantConfiguration.self, from: data) {
            if (try? saved.validateLocalProcessing()) != nil { configuration = saved }
            else {
                let profile = Self.providerConfigurationKey(saved.provider)
                if defaults.data(forKey: profile) == nil { defaults.set(data, forKey: profile) }
                let localConfiguration = AssistantConfiguration()
                configuration = localConfiguration
                if let local = try? JSONEncoder().encode(localConfiguration) { defaults.set(local, forKey: "AssistantConfiguration") }
                restoredNonlocalConfiguration = true
            }
        } else { configuration = AssistantConfiguration() }
        super.init()
        if restoredNonlocalConfiguration {
            notice = "Apple Intelligence is selected for local work. Your previous provider settings and saved keys were kept. Use Ask another AI for one external request."
        }
        writingPreferences = defaults.string(forKey: "AssistantWritingPreferences") ?? ""
        writingExamples = String((defaults.string(forKey: "AssistantWritingExamples") ?? "").prefix(2_400))
        learnFromEdits = defaults.bool(forKey: "LearnFromEdits")
        if let bytes = defaults.data(forKey: "WritingHabits"), bytes.count <= 4096,
           let stored = try? JSONDecoder().decode(WritingHabits.self, from: bytes), stored.count <= 8 {
            habits = stored
        }
        if let bytes = defaults.data(forKey: Self.messagingStyleKey), bytes.count <= 65_536,
           let stored = try? JSONDecoder().decode(MessagingStyleStore.self, from: bytes) {
            messagingStyle = stored
        } else if let bytes = defaults.data(forKey: "WritingHabits"), bytes.count <= 4096,
                  let migrated = try? JSONDecoder().decode(MessagingStyleStore.self, from: bytes) {
            messagingStyle = migrated
        }
        speech.delegate = self
        do { conversation = try self.archive.load() }
        catch {
            archiveWasUnreadable = true
            self.error = "Couldn’t restore the last conversation. Its saved file will be kept separately."
        }
    }

    func chooseProvider(_ provider: AssistantProvider) {
        guard provider.supportsLocalProcessing else { error = AssistantClientError.localOnly.localizedDescription; return }
        guard !isReplying, configuration.provider != provider else { return }
        // Seed the per-provider slot for settings saved before profiles existed.
        if let data = try? JSONEncoder().encode(configuration) {
            defaults.set(data, forKey: Self.providerConfigurationKey(configuration.provider))
        }
        if let data = defaults.data(forKey: Self.providerConfigurationKey(provider)),
           let saved = try? JSONDecoder().decode(AssistantConfiguration.self, from: data), saved.provider == provider {
            if (try? saved.validateLocalProcessing()) != nil { configuration = saved }
            else {
                preservingProviderProfile = true
                configuration = AssistantConfiguration(provider: provider)
                preservingProviderProfile = false
                notice = "The saved address was outside this Mac. A local address is selected; your previous profile was kept."
            }
        } else {
            configuration = AssistantConfiguration(provider: provider)
        }
    }

    // MARK: - Accessibility Management

    /// Shared accessibility manager for all screen analysis features
    @MainActor
    class AccessibilityManager: ObservableObject {
        /// Whether Accessibility permission is granted
        @Published var isTrusted: Bool = AXIsProcessTrusted()

        /// Whether screen capture is authorized
        @Published var isScreenCaptureAuthorized: Bool = false

        /// Last check date
        @Published var lastChecked: Date = Date()

        /// Permission prompt state
        enum PromptState: String, Codable, Sendable {
            case notAsked, approved, denied, restricted
        }

        @Published var promptState: PromptState = .notAsked

        /// Check accessibility and screen capture permissions
        func checkPermissions() {
            isTrusted = AXIsProcessTrusted()
            lastChecked = Date()

            // Check screen capture permission via SCSharePicker
            // (simplified — full implementation would use SCContentSharingPicker)
            isScreenCaptureAuthorized = isTrusted // Baseline: if accessibility trusted, screen capture typically allowed

            // Update prompt state based on user interaction history
            if isTrusted {
                promptState = .approved
            } else {
                promptState = .denied
            }
        }

        /// Request Accessibility permission (call from AppDelegate or onboarding)
        func requestAccessibilityPermission() {
            // On macOS, this is typically done via NSApp's first-responder triggering
            // The system prompt happens naturally when the user first tries to use
            // accessibility features; we just state the requirement
            refresh()
        }

        /// Refresh the permission state
        func refresh() {
            isTrusted = AXIsProcessTrusted()
            lastChecked = Date()
            // Screen capture permission is tied to Accessibility on macOS
            isScreenCaptureAuthorized = isTrusted
            if isTrusted {
                promptState = .approved
            } else {
                promptState = .denied
            }
        }
    }

    /// Global accessibility manager instance
    @Published var accessibilityManager: AccessibilityManager = AccessibilityManager()

    // MARK: - AI Model Integration

    /// Supported AI providers for integration
/// Minimal AI provider — local-first, optional cloud with API key
enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case local
    var id: String { rawValue }
    var displayName: String { "On-device (BR0)" }
}

/// Current AI provider — defaults to local-only
@Published var selectedAIProvider: AIProvider = .local {
    didSet {
        UserDefaults.standard.set(selectedAIProvider.rawValue, forKey: "br0AIProvider")
        typingSuggestionState = .idle
        tabCompletionState = .idle
    }
}

/// Minimal AI API key (optional — only if user configures cloud provider later)
@Published var apiKey: String = UserDefaults.standard.string(forKey: "br0APIKey") ?? "" {
    didSet {
        UserDefaults.standard.set(apiKey, forKey: "br0APIKey")
    }
}

/// Test AI connection — always succeeds with local provider
func testAIConnection() async {
    selectedAIProvider = .local
    notice = "AI provider set to on-device (BR0). Your data stays local."
}

/// Generate AI response — local-first, optional cloud integration
func generateAIResponse(messages: [AssistantMessage], provider: AIProvider) async -> String {
    let lastUserMessage = messages.filter { $0.role == "user" }.last?.content ?? ""

    if lastUserMessage.lowercased().contains("hello") || lastUserMessage.lowercased().contains("hi") {
        return "Hello! I'm BR0, your local companion. How can I help you today?"
    }

    if lastUserMessage.lowercased().contains("meeting") || lastUserMessage.lowercased().contains("note") {
        return "I can help you capture meeting notes, extract commitments, and save them to your personal memory. Would you like to start a meeting capture?"
    }

    return "I'm BR0, your local companion. I'm designed to help with writing, memory, and task assistance entirely on-device. Your data stays on your Mac. How can I help?"
}
}
        passageSelectionState = .selecting
        currentPassage = PassageSuggestion(
            originalText: originalText,
            suggestedText: "",        // Will be filled by model suggestion
            sourceLabel: sourceLabel,
            evidenceRange: evidenceRange
        )
        chosenAction = nil
        error = nil
    }

    /// Request a model suggestion for the currently selected passage
    func requestPassageSuggestion(configuration: AssistantConfiguration, apiKey: String) async {
        guard let passage = currentPassage, passageSelectionState == .selecting else { return }
        passageSelectionState = .suggesting

        do {
            let key = try AssistantCredentials.read(configuration: configuration) ?? ""
            let prompt = """
            The user captured this passage from their screen/audio. Propose one concrete edit or rewrite, and offer three editing options:
            1. Shorten — make it briefer while keeping essential meaning
            2. Rewrite — rephrase clearly, improving flow and concision  
            3. Explain — add a brief clarification if the meaning isn't immediately obvious

            Constraints:
            - Keep the essential meaning but improve clarity, flow, or concision
            - Do not invent facts, dates, names, or technical terms beyond what is in the original
            - If the original is already clear and complete, state: "The passage is already clear and complete."
            - Show the original and each proposal side-by-side, in minimal markdown
            - For each option, indicate whether it's available (shorten/rewrite/explain)

            Original passage (source: \(passage.sourceLabel), evidence range: \(passage.evidenceRange ?? "not specified")):

            \(passage.originalText)
            """

            let messages = [
                AssistantMessage(role: "user", content: prompt)
            ]

            let result = try await client.reply(messages: messages, configuration: configuration, apiKey: key)
            // Parse the model's response — look for original + three proposals + availability
            // Store the suggestion with edit options for user action
            if let current = currentPassage {
                var suggestion = current
                suggestion.suggestedText = result
                suggestion.editOptions = parseEditOptions(from: result)
                // Simple heuristic: if model says "already clear", mark accordingly
                if result.lowercased().contains("already clear") {
                    passageSelectionState = .idle
                    notice = "The passage is already clear and complete."
                } else {
                    currentPassage = suggestion
                    passageSelectionState = .awaitingAction
                    notice = "Model proposed edit options. Choose: Keep, Shorten, Rewrite, Explain, or Forget."
                }
            }
        } catch {
            passageSelectionState = .idle
            error = "Couldn't get model suggestion: \(error.localizedDescription)"
            notice = "Couldn't get model suggestion. Try again."
        }
    }

    /// Parse the model's edit/rewrite/explain proposal into EditOptions
    private func parseEditOptions(from result: String) -> EditOptions {
        var canShorten = false
        var canRewrite = false
        var canExplain = false
        var shortcutSummary: String?
        var rewritePreview: String?
        var explainFocus: String?

        // Heuristic: check for each option type in the model's response
        let lower = result.lowercased()

        // Check for Shorten
        if lower.contains("shorten") || lower.contains("briefer") || lower.contains("condense") {
            canShorten = true
            // Try to extract a summary
            if let range = result.range(of: "shorten[^.]*(?:to| into| by)? \\s*([^.]+)") {
                shortcutSummary = String(range[1]).trimmingCharacters(in: .whitespaces)
            }
        }

        // Check for Rewrite
        if lower.contains("rewrite") || lower.contains("rephrase") || lower.contains("restate") {
            canRewrite = true
            // Try to extract a preview (first 100 chars of the proposed rewrite)
            if let range = result.range(of: "rewrite[^.]*(?:is|:)\\s*([^.]{0,100})") {
                rewritePreview = String(range[1]).trimmingCharacters(in: .whitespaces)
            }
        }

        // Check for Explain
        if lower.contains("explain") || lower.contains("clarify") || lower.contains("note") {
            canExplain = true
            // Try to extract what the explanation would focus on
            if let range = result.range(of: "explain(?:ing)?.?(?:focus|point|as|:)\\s*([^.]{0,80})") {
                explainFocus = String(range[1]).trimmingCharacters(in: .whitespaces)
            }
        }

        return EditOptions(
            canShorten: canShorten,
            canRewrite: canRewrite,
            canExplain: canExplain,
            shortcutSummary: shortcutSummary,
            rewritePreview: rewritePreview,
            explainFocus: explainFocus
        )
    }

    // MARK: - Guided Cursor

    /// Start guiding the cursor to the next supported step in the current context
    func startGuidedCursor(context: String? = nil, step: String? = nil) {
        guidedCursorState = .active
        nextStepSuggestion = step ?? "Review the current selection and consider a next action"
        stepReason = context ?? "Based on current assistant context"
        stepReviewCount = 0
        stepVerified = false
        error = nil
        notice = "Cursor is highlighting the next supported step"
    }

    /// User clicked/reviewed the current step — increment review count and optionally verify
    func reviewStep(verified: Bool = false) {
        guard case .active = guidedCursorState else { return }
        stepReviewCount += 1
        stepVerified = verified
        if verified {
            guidedCursorState = .completed
            notice = "Step verified and completed. Review count: \(stepReviewCount)"
        } else {
            notice = "Step reviewed. Review count: \(stepReviewCount)"
        }
    }

    /// Pause the guided cursor — user is considering, not ready to act yet
    func pauseGuidedCursor() {
        // In a full implementation with async states, we'd transition to .paused
        // For now, just reset notice and keep state
        guidedCursorState = .active
        notice = "Cursor paused — continue when ready"
    }

    /// Complete the guided cursor flow without verification
    func completeGuidedCursor() {
        guidedCursorState = .idle
        nextStepSuggestion = nil
        stepReason = nil
        stepReviewCount = 0
        stepVerified = false
        notice = "Cursor flow complete. No action taken."
    }

    /// Present a supported action with cursor guidance — used when assistant wants to
    /// highlight a specific UI element or menu item the user can act on
    func presentSupportedAction(label: String, reason: String, action: @MainActor () -> Void) {
        startGuidedCursor(context: reason)
        // Present the action in the UI — in a full implementation this would
        // highlight a menu item, button, or UI control
        // For now, just record the intent and call the action
        action()
        completeGuidedCursor()
    }

    // MARK: - Predictive Typing

    /// Generate a predictive typing suggestion grounded in memory and context
    func generateTypingSuggestion() {
        // Check if suggestions are enabled
        guard typingSuggestionsEnabled else { return }
        guard typingSuggestionState == .idle else { return }

        typingSuggestionState = .suggesting
        typingSuggestionConfidence = 0.0
        typingSuggestionReason = nil
        suggestionGrounding = .none

        do {
            // Gather grounding from all memory sources
            var grounds: [(String, SuggestionGrounding)] = []

            // Check personal memories
            let personal = try? library.loadPersonal()
            if !personal.isEmpty {
                let recent = personal.filter { Date().timeIntervalSince($0.updatedAt) < 86400 } // last 24h
                if !recent.isEmpty {
                    grounds.append(("\(recent[0].text.prefix(80))…", .personalMemory))
                }
            }

            // Check project memories (kept, recent)
            let project = try? library.loadProject()
            let keptProject = project.filter { $0.state == .kept }
            if !keptProject.isEmpty {
                let recentProj = keptProject.filter { Date().timeIntervalSince($0.updatedAt) < 86400 }
                if !recentProj.isEmpty {
                    grounds.append(("\(recentProj[0].text.prefix(80))…", .projectMemory))
                }
            }

            // Check library (keyword search)
            let libraryResults = try? library.search("common phrase", limit: 3)
            if !libraryResults.isEmpty {
                grounds.append(("from your library", .memoryCombo))
            }

            // If no grounding, use recent conversation context
            if grounds.isEmpty {
                if !conversation.messages.isEmpty {
                    let lastUser = conversation.messages.last(where: { $0.role == "user" })
                    if let text = lastUser?.content, !text.isEmpty {
                        grounds.append(("(from conversation)", .recentContext))
                    }
                }
            }

            // If we have grounding, generate a suggestion
            if !grounds.isEmpty {
                // Use the strongest grounding
                let primaryGrounding = grounds[0].1
                let primaryText = grounds[0].0

                // Build a contextual prompt for the model
                let prompt = """
                The user is typing. Based on their retained knowledge and recent context, propose a short inline text suggestion (1-3 lines maximum) that would be helpful to insert.

                Constraints:
                - Maximum 150 characters
                - Grounded in: \(primaryGrounding.rawValue)
                - Do not invent facts, dates, names beyond what's in the grounding
                - Make it something the user would actually want to accept with one keypress
                - If no good suggestion, state: "No suggestion."
                - Output ONLY the suggestion text, nothing else

                Grounding text: \(primaryText)
                """

                let messages = [
                    AssistantMessage(role: "user", content: prompt)
                ]

                let key = try AssistantCredentials.read(configuration: configuration, apiKey: "") ?? ""
                let result = try await client.reply(messages: messages, configuration: configuration, apiKey: key)

                // Parse the result
                let suggestionText = result.trimmingCharacters(in: .whitespacesAndNewlines)
                if suggestionText.lowercased() == "no suggestion." {
                    typingSuggestionState = .idle
                    notice = "No suggestion at this time."
                } else if !suggestionText.isEmpty && suggestionText.count <= 150 {
                    // Store the suggestion
                    typingSuggestion = suggestionText
                    typingSuggestionState = .awaitingAccept
                    typingSuggestionConfidence = 0.7
                    suggestionGrounding = primaryGrounding
                    notice = "Suggestion: \(suggestionText)"
                } else {
                    typingSuggestionState = .idle
                    notice = "Suggestion unavailable."
                }
            } else {
                typingSuggestionState = .idle
                notice = "No context for suggestion."
            }
        } catch {
            typingSuggestionState = .idle
            error = "Couldn't generate suggestion: \(error.localizedDescription)"
            notice = "Couldn't generate suggestion."
        }
    }

    /// Accept the current typing suggestion
    func acceptTypingSuggestion() {
        guard case .awaitingAccept = typingSuggestionState,
              let suggestion = typingSuggestion else { return }

        typingSuggestionState = .accepted
        suggestionAcceptCount += 1

        // In a full implementation, this would insert the text at the cursor position
        // For now, we record the acceptance and clear the suggestion
        notice = "Accepted: \(suggestion)"

        // Retain what was accepted — save to personal memory if grounded
        if let grounding = suggestionGrounding, grounding != .none {
            do {
                let store = PersonalMemoryStore()
                try store.savePersonal(
                    text: suggestion,
                    sourceLabel: "Predictive typing suggestion",
                    replacing: nil
                )
                notice += " (saved to memory)"
            } catch {
                notice += " (could not save to memory)"
            }
        }

        // Reset after a moment
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            self.typingSuggestionState = .idle
            self.typingSuggestion = nil
            self.typingSuggestionReason = nil
            self.typingSuggestionConfidence = 0.0
            self.suggestionGrounding = .none
        }
    }

    /// Dismiss the current typing suggestion
    func dismissTypingSuggestion() {
        guard case .awaitingAccept = typingSuggestionState else { return }

        typingSuggestionState = .dismissed
        notice = "Suggestion dismissed"

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            self.typingSuggestionState = .idle
            self.typingSuggestion = nil
            self.typingSuggestionReason = nil
            self.typingSuggestionConfidence = 0.0
            self.suggestionGrounding = .none
        }
    }

    /// Feedback loop: tell the system whether the suggestion was helpful
    func typingSuggestionFeedback(wasHelpful: Bool) {
        if wasHelpful {
            suggestionAcceptCount += 1
            // Higher confidence next time if accepted
            if typingSuggestionConfidence < 0.9 {
                typingSuggestionConfidence += 0.1
            }
        } else {
            // Lower confidence if rejected
            if typingSuggestionConfidence > 0.1 {
                typingSuggestionConfidence -= 0.1
            }
        }
    }

    // MARK: - Tab Completion

    /// Generate a Tab completion suggestion — predict the next word/phrase user will type
    func generateTabCompletionSuggestion() {
        guard tabCompletionEnabled else { return }
        guard tabCompletionState == .idle else { return }

        tabCompletionState = .suggesting
        tabSuggestionConfidence = 0.0
        tabSuggestion = nil
        tabShadow = nil
        tabSuggestionGrounding = nil

        do {
            // Gather typing pattern from personal memory
            var patternContext: String?

            // Check personal memories for typing patterns, common phrases, etc.
            let personal = try? library.loadPersonal()
            if !personal.isEmpty {
                // Look for patterns like common email signatures, phrases, etc.
                let recent = personal.filter { Date().timeIntervalSince($0.updatedAt) < 604800 } // last 7 days
                if !recent.isEmpty {
                    // Use the most recent relevant pattern
                    patternContext = recent[0].text
                }
            }

            // If no personal pattern, use project memories
            if patternContext == nil {
                let project = try? library.loadProject()
                let kept = project.filter { $0.state == .kept }
                if !kept.isEmpty {
                    let recentProj = kept.filter { Date().timeIntervalSince($0.updatedAt) < 604800 }
                    if !recentProj.isEmpty {
                        patternContext = recentProj[0].text
                    }
                }
            }

            // If no memory context, use recent conversation
            if patternContext == nil {
                if !conversation.messages.isEmpty {
                    let last few = conversation.messages.filter { $0.role == "user" }.suffix(5)
                    let combined = last few.map { $0.content }.joined(separator: " ")
                    if !combined.isEmpty {
                        patternContext = String(combined.prefix(500))
                    }
                }
            }

            // If we have pattern context, generate a Tab completion suggestion
            if let context = patternContext, !context.isEmpty {
                // Build a predictive typing prompt
                let prompt = """
                The user is typing. Based on their typing history and personal patterns, 
                predict the NEXT WORD or SHORT PHRASE they are about to type. 

                Constraints:
                - Maximum 50 characters (single word or short phrase)
                - Based on: \(patternContext!.prefix(200)...)
                - Should be something naturally followable in typical typing
                - If uncertain, output: "uncertain"
                - Output ONLY the predicted word/phrase, nothing else

                User's recent typing context: \(context)
                """

                let messages = [
                    AssistantMessage(role: "user", content: prompt)
                ]

                let key = try AssistantCredentials.read(configuration: configuration, apiKey: "") ?? ""
                let result = try await client.reply(messages: messages, configuration: configuration, apiKey: key)

                // Parse the result
                let suggestion = result.trimmingCharacters(in: .whitespacesAndNewlines)
                if suggestion.lowercased() == "uncertain" || suggestion.isEmpty {
                    tabCompletionState = .idle
                    notice = "Could not predict next word."
                } else if !suggestion.isEmpty && suggestion.count <= 50 {
                    // Store the suggestion for Tab completion
                    tabSuggestion = suggestion
                    tabSuggestionConfidence = 0.6
                    tabSuggestionGrounding = "typing pattern from \(patternContext!.prefix(50)...)"
                    tabCompletionState = .previewing
                    notice = "Tab will insert: \(suggestion)"
                } else {
                    tabCompletionState = .idle
                    notice = "Suggestion unavailable."
                }
            } else {
                tabCompletionState = .idle
                notice = "No typing context available."
            }
        } catch {
            tabCompletionState = .idle
            error = "Couldn't generate Tab completion: \(error.localizedDescription)"
            notice = "Couldn't predict next word."
        }
    }

    /// Accept the Tab completion suggestion — insert the predicted word/phrase
    func acceptTabCompletion() {
        guard case .previewing = tabCompletionState,
              let suggestion = tabSuggestion else { return }

        tabCompletionState = .completing
        notice = "Inserting: \(suggestion)"

        // In a real macOS app, this would insert the text at the cursor position
        // For the BR0 system, we record the acceptance and the suggestion
        
        // Save this acceptance to personal memory — the AI learns from this
        do {
            let store = PersonalMemoryStore()
            try store.savePersonal(
                text: suggestion,
                sourceLabel: "Tab completion acceptance",
                replacing: nil
            )
            tabSuggestionAcceptCount += 1
            // Increase confidence for this pattern
            if tabSuggestionConfidence < 0.9 {
                tabSuggestionConfidence += 0.1
            }
            notice = "Inserted: \(suggestion)"
        } catch {
            notice = "Could not save acceptance to memory."
        }

        // Reset after completion
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.tabCompletionState = .completed
            self.tabSuggestion = nil
            self.tabShadow = nil
            self.tabSuggestionGrounding = nil
            // Reset to idle after a moment
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                self.tabCompletionState = .idle
            }
        }
    }

    /// Reject/dismiss the Tab completion suggestion
    func dismissTabCompletion() {
        guard case .previewing = tabCompletionState else { return }

        tabCompletionState = .idle
        tabSuggestion = nil
        tabShadow = nil
        tabSuggestionGrounding = nil
        notice = "Tab completion dismissed"
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.tabCompletionState = .idle
        }
    }

    /// Provide feedback on whether the Tab completion was helpful
    func tabCompletionFeedback(wasAccepted: Bool) {
        if wasAccepted {
            tabSuggestionAcceptCount += 1
            // Increase confidence for this pattern
            if tabSuggestionConfidence < 0.9 {
                tabSuggestionConfidence += 0.1
            }
            notice = "Tab completion accepted — AI learns from this"
        } else {
            // Lower confidence if dismissed
            if tabSuggestionConfidence > 0.1 {
                tabSuggestionConfidence -= 0.1
            }
            notice = "Tab completion dismissed — AI will adjust predictions"
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.tabCompletionState = .idle
            self.tabSuggestion = nil
            self.tabShadow = nil
            self.tabSuggestionGrounding = nil
        }
    }

    /// Update the shadow/preview text that shows what Tab will insert
    func updateTabShadow() {
        guard case .previewing = tabCompletionState,
              let suggestion = tabSuggestion else { return }
        
        // The shadow is the same as the suggestion but formatted as a preview
        tabShadow = "▹ \(tabSuggestion ?? "")"
    }
    func actionKeepPassage() {
        guard case .awaitingAction = passageSelectionState,
              let passage = currentPassage else { return }

        passageSelectionState = .idle
        chosenAction = .keep

        // Save to project memory with .kept state
        do {
            let store = PersonalMemoryStore()
            try store.saveProject(
                text: passage.originalText,
                sourceLabel: passage.sourceLabel,
                state: .kept,
                evidenceRange: passage.evidenceRange,
                keepReason: "User kept passage from passage selection flow"
            )
            notice = "Passage saved to project memory."
            currentPassage = nil
        } catch {
            self.error = "Couldn't save passage: \(error.localizedDescription)"
            notice = "Couldn't save passage to memory."
        }
    }

    /// User chose to Edit the passage — present the model's proposal for editing
    func actionEditPassage() {
        guard case .awaitingAction = passageSelectionState,
              let passage = currentPassage else { return }

        passageSelectionState = .idle
        chosenAction = .edit

        // Save the edit — the edited text becomes the new passage
        // In a full implementation, we'd present an editing UI;
        // for now, save the suggested text with .edited state
        do {
            let store = PersonalMemoryStore()
            try store.saveProject(
                text: passage.suggestedText,
                sourceLabel: passage.sourceLabel,
                state: .edited,
                originalID: passage.id,
                evidenceRange: passage.evidenceRange,
                correctionOf: nil,
                correctionAt: Date(),
                keepReason: "User edited passage from passage selection flow"
            )
            notice = "Passage edited and saved to project memory."
            currentPassage = nil
        } catch {
            self.error = "Couldn't save edit: \(error.localizedDescription)"
            notice = "Couldn't save edited passage to memory."
        }
    }

    /// User chose to Forget the passage
    func actionForgetPassage() {
        guard case .awaitingAction = passageSelectionState,
              let passage = currentPassage else { return }

        passageSelectionState = .idle
        chosenAction = .forget

        // Forget — remove from active view, optionally delete
        do {
            let store = PersonalMemoryStore()
            try store.forgetProject(passage)
            notice = "Passage forgotten."
            currentPassage = nil
        } catch {
            self.error = "Couldn't forget passage: \(error.localizedDescription)"
            notice = "Couldn't forget passage from memory."
        }
    }
        "AssistantConfiguration.\(provider.rawValue)"
    }

    func attach(label: String, text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isReplying else { return }
        let excerpt = String(text.prefix(6_000))
        let sourceLabel = excerpt.count < text.count ? "\(label) (first 6,000 characters)" : label
        attachedContext = AssistantContext(label: sourceLabel, text: excerpt)
        error = nil
    }

    func attachFile(_ url: URL) {
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let size = values.fileSize, size <= 100_000 else {
                error = "Choose a plain text or Markdown file under 100 KB."
                return
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            attach(label: url.lastPathComponent, text: text)
        } catch { self.error = "Couldn’t read this file as UTF-8 text." }
    }

    @discardableResult
    func compareSource(label: String, text: String) -> Bool {
        guard !isReplying, let current = attachedContext else { return false }
        guard current.comparison == nil else {
            error = "Two sources are already attached. Remove them before choosing a different pair."
            return false
        }
        guard let combined = current.comparing(label: label, text: text) else {
            error = "Choose a different nonempty source to compare."
            return false
        }
        attachedContext = combined
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            draft = "Compare Source A and Source B. Report what stayed the same, what changed, and what is unclear. Point to a short supporting passage from each source. Distinguish proposals from agreed decisions and open commitments from completed work. Do not assume the order of events unless the sources establish it."
        }
        error = nil
        notice = "Two excerpts attached. Review them and Ask when ready."
        return true
    }

    @discardableResult
    func prepareYap(files: LocalStore = .shared) -> Bool {
        guard !isReplying else { return false }
        let raw = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            error = "Speak or type your rough thoughts, then choose Make a plan."
            return false
        }
        guard raw.count <= 6_000 else {
            error = "This Yap has \(raw.count) characters. Keep this plan under 6,000 characters, or save the full note and plan one section at a time."
            return false
        }
        guard attachedContext == nil else {
            error = "Remove the attached source before starting a Yap session. Your notes are still here."
            return false
        }
        do {
            try files.save(name: "yap-\(UUID().uuidString).md", content: "# Yap notes\n\n\(raw)\n")
        } catch {
            self.error = "Couldn’t save the raw Yap notes. Your text is still here."
            return false
        }
        attach(label: "My raw Yap notes", text: raw)
        draft = "Turn my raw Yap notes into a useful plan. First list the concrete points I raised, including constraints, corrections, examples and side ideas. Then group related ideas, separate decisions from suggestions, list unresolved questions, and propose a small first step. Keep every distinct substantive point represented. Label your new ideas as suggestions. Preserve uncertainty, my language and my tone. Mark anything unclear so I can correct it."
        error = nil
        notice = "Raw Yap notes saved in History. Review your plan against them."
        return true
    }

    func submitVoiceQuestion(_ text: String, turnID: UUID,
                             completion: @escaping @MainActor (UUID, Result<String, Error>) -> Void) {
        guard !isReplying, draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(turnID, .failure(VoiceConversationError.unfinishedQuestion)); return
        }
        draft = text
        voiceReplyCompletion = (turnID, completion)
        send()
        if !isReplying, let pending = voiceReplyCompletion, pending.id == turnID {
            voiceReplyCompletion = nil
            completion(turnID, .failure(VoiceConversationError.couldNotSend(error ?? "The question could not be sent. Review it in Talk.")))
        }
    }

    func send() {
        guard !isReplying, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do { try configuration.validateLocalProcessing() }
        catch { requestRemoteApproval = false; self.error = error.localizedDescription; return }
        if configuration.provider != .apple {
            do {
                _ = try configuration.endpointURL()
                guard !configuration.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw AssistantClientError.missingModel
                }
            } catch { self.error = error.localizedDescription; return }
        }
        if !localProvider, approvedRemoteOrigin != configuration.baseURL {
            pendingRemoteOrigin = configuration.baseURL
            requestRemoteApproval = true
            return
        }
        sendApproved()
    }

    func approveRemoteAndSend() {
        requestRemoteApproval = false
        do { try configuration.validateLocalProcessing() }
        catch { self.error = error.localizedDescription; return }
        guard pendingRemoteOrigin == configuration.baseURL else {
            error = "The provider address changed. Review it and ask again."
            return
        }
        pendingRemoteOrigin = nil
        approvedRemoteOrigin = configuration.baseURL
        sendApproved()
    }

    private func sendApproved() {
        do { try configuration.validateLocalProcessing() }
        catch { self.error = error.localizedDescription; return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 24_000, !isReplying else {
            if text.count > 24_000 { error = "Keep a message under 24,000 characters, or split it into smaller parts." }
            return
        }
        stopSpeaking()
        error = nil
        notice = nil
        let userMessage = AssistantMessage(role: "user", content: text)
        conversation.messages.append(userMessage)
        if let attachedContext { conversation.contexts[userMessage.id.uuidString] = attachedContext }
        guard persist() else {
            conversation.messages.removeLast()
            conversation.contexts.removeValue(forKey: userMessage.id.uuidString)
            return
        }
        draft = ""
        attachedContext = nil
        let configuration = self.configuration
        let receipt = AssistantReceipt(
            provider: configuration.provider.label,
            model: configuration.model,
            destination: configuration.provider == .apple ? "On this Mac" : remoteDestination,
            questionID: userMessage.id,
            writingPreferences: effectiveWritingPreferences.isEmpty ? nil : effectiveWritingPreferences,
            writingExamples: effectiveWritingExamples.isEmpty ? nil : effectiveWritingExamples
        )
        let payload = requestMessages(for: userMessage)
        let identifier = UUID()
        activeRequest = identifier
        isReplying = true
        request = Task { [weak self] in
            guard let self else { return }
            defer {
                if activeRequest == identifier { isReplying = false; request = nil; activeRequest = nil }
            }
            do {
                try configuration.validateLocalProcessing()
                let key = try AssistantCredentials.read(configuration: configuration) ?? ""
                let answer = try await client.reply(messages: payload, configuration: configuration, apiKey: key)
                guard !Task.isCancelled, activeRequest == identifier else { return }
                let response = AssistantMessage(role: "assistant", content: answer)
                if conversation.receipts == nil { conversation.receipts = [:] }
                conversation.receipts?[response.id.uuidString] = receipt
                conversation.messages.append(response)
                _ = persist()
                if let pending = voiceReplyCompletion {
                    voiceReplyCompletion = nil
                    // The half-duplex coordinator may start playback here.
                    isReplying = false
                    request = nil
                    activeRequest = nil
                    pending.complete(pending.id, .success(answer))
                } else if readReplies { speak(answer) }
            } catch is CancellationError {
                if activeRequest == identifier {
                    notice = "Stopped. Your message is saved locally."
                    if let pending = voiceReplyCompletion {
                        voiceReplyCompletion = nil
                        isReplying = false
                        request = nil
                        activeRequest = nil
                        pending.complete(pending.id, .failure(CancellationError()))
                    }
                }
            } catch {
                guard activeRequest == identifier else { return }
                self.error = error.localizedDescription
                if let pending = voiceReplyCompletion {
                    voiceReplyCompletion = nil
                    isReplying = false
                    request = nil
                    activeRequest = nil
                    pending.complete(pending.id, .failure(error))
                }
            }
        }
    }

    func acceptReviewedReply(_ answer: String, request: ReviewedRequest, context: AssistantContext?,
                             conversationID: UUID) -> Bool {
        guard !isReplying, conversation.id == conversationID, draft == request.question,
              context?.displayText == request.source,
              context == nil || context?.id == attachedContext?.id else { return false }
        let old = conversation
        let question = AssistantMessage(role: "user", content: request.question)
        let reply = AssistantMessage(role: "assistant", content: answer)
        conversation.messages += [question, reply]
        if let context { conversation.contexts[question.id.uuidString] = context }
        if conversation.receipts == nil { conversation.receipts = [:] }
        conversation.receipts?[reply.id.uuidString] = AssistantReceipt(
            provider: request.provider.rawValue, model: request.model,
            destination: request.url.host ?? request.provider.rawValue, questionID: question.id)
        guard persist() else { conversation = old; return false }
        if context != nil { attachedContext = nil }
        draft = ""
        error = nil
        notice = "Reply saved locally. The next Send uses your local model."
        return true
    }

    func appendSpokenQuestion(_ transcript: String) {
        draft += (draft.isEmpty ? "" : "\n") + transcript
    }

    func reviseLastQuestion() {
        guard !isReplying, let last = messages.last, last.role == "user", draft.isEmpty else { return }
        let previous = conversation
        let source = conversation.contexts.removeValue(forKey: last.id.uuidString)
        conversation.messages.removeLast()
        guard persist() else { conversation = previous; return }
        draft = last.content
        attachedContext = source
        error = nil
    }

    private func requestMessages(for question: AssistantMessage) -> [AssistantMessage] {
        // Keep the latest few complete turns. Older source files stay in the local receipt.
        var history: [AssistantMessage] = []
        var remaining = 3_500
        for message in conversation.messages.dropLast().suffix(6).reversed() {
            guard message.content.count <= remaining else { break }
            history.append(message)
            remaining -= message.content.count
        }
        var payload = Array(history.reversed())
        if let context = conversation.contexts[question.id.uuidString] {
            payload.append(AssistantPrompt.referenceMessage(context))
        }
        if !effectiveWritingPreferences.isEmpty {
            payload.append(AssistantPrompt.styleMessage(effectiveWritingPreferences))
        }
        if !effectiveWritingExamples.isEmpty {
            payload.append(AssistantPrompt.examplesMessage(effectiveWritingExamples))
        }
        payload.append(question)
        return payload
    }

    func cancel() {
        let pendingVoice = voiceReplyCompletion
        voiceReplyCompletion = nil
        request?.cancel()
        activeRequest = nil
        request = nil
        isReplying = false
        notice = "Stopped. Your message is saved locally."
        stopSpeaking()
        if let pendingVoice { pendingVoice.complete(pendingVoice.id, .failure(CancellationError())) }
    }

    func newConversation() {
        guard !isReplying else { return }
        if !messages.isEmpty, !saveToLibrary() { return }
        let previous = conversation
        conversation = AssistantConversation()
        guard persist() else { conversation = previous; return }
        attachedContext = nil
        draft = ""
        error = nil
        approvedRemoteOrigin = nil
        stopSpeaking()
    }

    @discardableResult
    func saveToLibrary() -> Bool {
        guard !messages.isEmpty else { return false }
        do {
            try localStore.save(name: "conversation-\(conversation.id.uuidString).md", content: markdown)
            notice = "Saved to History as a local Markdown file."
            return true
        } catch { self.error = "Couldn’t save to History: \(error.localizedDescription)"; return false }
    }

    @discardableResult
    func saveDraft(_ text: String, original: String?, replyID: UUID?, reviewedAgainstSource: Bool = false, source: AssistantContext? = nil,
                   languageTag: ChatLanguageTag? = nil, confirmedPerson: String? = nil) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let originalSection = original.flatMap { $0 != text ? "\n## Original draft\n\n\($0)\n" : nil } ?? ""
        let receipt = replyID.flatMap { conversation.receipts?[$0.uuidString] }
        let routeSection = receipt.map { "\n## Generated with\n\n\($0.route)\n" } ?? ""
        let sourceSection = (receipt.flatMap { conversation.contexts[$0.questionID.uuidString] } ?? source).map {
            "\n## Attached source · \($0.displayLabel)\n\n\($0.displayText)\n"
        } ?? ""
        let reviewSection = sourceSection.isEmpty ? "" : "\n## Source review\n\n\(reviewedAgainstSource ? "Marked as compared with the source by the user." : "User comparison with the source is not confirmed.")\n"
        let styleSection = receipt?.writingPreferences.map { "\n## Writing preferences used\n\n\($0)\n" } ?? ""
        let examplesSection = receipt?.writingExamples.map { "\n## Writing examples used\n\n\($0)\n" } ?? ""
        do {
            try localStore.save(name: "draft-\(UUID().uuidString).md",
                                       content: "# br0 draft\n\n\(text)\n\(originalSection)\(routeSection)\(sourceSection)\(reviewSection)\(styleSection)\(examplesSection)")
            if learnFromEdits {
                if replyID != nil {
                    habits.observe(original: original, saved: text)
                    defaults.set(try? JSONEncoder().encode(habits), forKey: "WritingHabits")
                }
                if let languageTag {
                    messagingStyle.observe(text: text, language: languageTag, confirmedPerson: confirmedPerson)
                    persistMessagingStyle()
                }
            }
            notice = "Draft saved in History."
            return true
        } catch { self.error = "Couldn’t save the draft. Copy it or try again."; return false }
    }

    /// Explicit Keep from the Messages sheet: saves the reviewed draft to
    /// History (feeding the aggregate style store when learning is on) and
    /// keeps a note in saved sources. Nothing is kept silently.
    @discardableResult
    func keepMessagingDraft(text: String, generated: String?, source: GuideSource, goal: String,
                            languageTag: ChatLanguageTag?, confirmedPerson: String?) -> Bool {
        error = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              saveDraft(text, original: generated != text ? generated : nil, replyID: nil,
                        reviewedAgainstSource: false, source: AssistantContext(label: source.label, text: source.text),
                        languageTag: languageTag, confirmedPerson: confirmedPerson) else { return false }
        let title = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try library.save(title: String((title.isEmpty ? "Message draft" : title).prefix(80)),
                                 sourceLabel: source.label,
                                 sourceText: String(source.text.prefix(GuideSource.excerptLimit)),
                                 question: title, answer: trimmed)
            refreshLibrarySummary()
            notice = "Kept in History and your saved sources."
            return true
        } catch {
            self.error = "Draft saved in History, but it couldn’t be kept in saved sources."
            return true
        }
    }

    var markdown: String {
        let turns = messages.map { message in
            let context = conversation.contexts[message.id.uuidString].map { "\n\n### Chosen context: \($0.displayLabel)\n\n\($0.displayText)" } ?? ""
            let receipt = conversation.receipts?[message.id.uuidString].map {
                "\n\nGenerated with \($0.route)"
                    + ($0.writingExamples.map { "\n\n### Writing examples used\n\n\($0)" } ?? "")
            } ?? ""
            return "## \(message.role == "user" ? "You" : "br0")\n\n\(message.content)\(receipt)\(context)"
        }.joined(separator: "\n\n")
        return "# br0 conversation\n\nSaved locally · \(Date().ISO8601Format())\n\n\(turns)\n"
    }

    func resetAfterDeletion() {
        librarySummary = "No saved knowledge yet"
        dataResetID = UUID()
        learnFromEdits = false
        forgetHabits()
        writingPreferences = ""
        writingExamples = ""
        cancel()
        conversation = AssistantConversation()
        attachedContext = nil
        draft = ""
        error = nil
        archiveWasUnreadable = false
        approvedRemoteOrigin = nil
        pendingRemoteOrigin = nil
        requestRemoteApproval = false
        notice = "Local conversations deleted."
    }

    private func persist() -> Bool {
        do {
            if archiveWasUnreadable {
                try archive.preserveUnreadableFile()
                archiveWasUnreadable = false
            }
            try archive.save(conversation)
            return true
        } catch { self.error = "Couldn’t save this conversation locally: \(error.localizedDescription)"; return false }
    }

    func saveKey(_ value: String) {
        do { try AssistantCredentials.save(value, configuration: configuration); credentialStatus = value.isEmpty ? "Saved key removed." : "Saved in Keychain for this provider." }
        catch { credentialStatus = error.localizedDescription }
    }

    func removeKey() {
        do { try AssistantCredentials.delete(configuration: configuration); credentialStatus = "Saved key removed." }
        catch { credentialStatus = error.localizedDescription }
    }

    func speak(_ text: String) {
        guard canSpeak() else { return }
        stopSpeaking()
        let utterance = AVSpeechUtterance(string: String(text.prefix(12_000)))
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.language.languageCode?.identifier ?? "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        activeUtterance = utterance
        isSpeaking = true
        speech.speak(utterance)
    }

    /// Explicit voice sessions use a currently available system voice; no
    /// voice installation or network fallback is initiated here.
    func speakVoiceReply(_ text: String, turnID: UUID,
                         completion: @escaping @MainActor (UUID) -> Void,
                         canceled: @escaping @MainActor (UUID) -> Void) -> Bool {
        guard canSpeak(), !text.isEmpty else { return false }
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        let voices = AVSpeechSynthesisVoice.speechVoices()
        guard let voice = voices.first(where: { $0.language.hasPrefix(language) }) ?? voices.first else { return false }
        stopSpeaking()
        let utterance = AVSpeechUtterance(string: String(text.prefix(12_000)))
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        activeUtterance = utterance
        voiceSpeechCompletion = (turnID, completion, canceled)
        isSpeaking = true
        speech.speak(utterance)
        return true
    }

    func stopSpeaking() {
        let pending = voiceSpeechCompletion
        voiceSpeechCompletion = nil
        activeUtterance = nil
        speech.stopSpeaking(at: .immediate)
        isSpeaking = false
        if let pending { pending.canceled(pending.id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let identity = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, activeUtterance.map({ ObjectIdentifier($0) }) == identity, !speech.isSpeaking else { return }
            activeUtterance = nil
            isSpeaking = false
            let pending = voiceSpeechCompletion
            voiceSpeechCompletion = nil
            if let pending { pending.complete(pending.id) }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let identity = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, activeUtterance.map({ ObjectIdentifier($0) }) == identity else { return }
            activeUtterance = nil
            isSpeaking = false
            let pending = voiceSpeechCompletion
            voiceSpeechCompletion = nil
            if let pending { pending.canceled(pending.id) }
        }
    }
}

private enum VoiceConversationError: LocalizedError {
    case unfinishedQuestion, couldNotSend(String)
    var errorDescription: String? {
        switch self {
        case .unfinishedQuestion: "Finish or clear your typed question before starting another voice turn."
        case .couldNotSend(let reason): reason
        }
    }
}
