import AppKit
import SwiftUI

/// In-memory messaging carry owned by the workspace presentation. Closing the
/// sheet keeps the goal, recipient and last accepted draft for 25 minutes; the
/// window scope itself never carries.
@MainActor final class MessagingCarry: ObservableObject {
    @Published var session: MessagingSession

    init(session: MessagingSession = MessagingSession()) {
        self.session = session
    }
}

@MainActor final class MessagingSheetModel: ObservableObject {
    @Published var goal: String {
        didSet {
            guard goal != session.goal else { return }
            var next = session
            next.setGoal(goal)
            session = next
            carry.session = next
            if source != nil {
                summaryText = nil
                summaryCitations = []
                locatedLines = []
            }
        }
    }
    @Published var recipientEntry = ""
    @Published var draftText = ""
    @Published private(set) var session: MessagingSession
    @Published private(set) var source: GuideSource?
    @Published private(set) var windowLabel: String?
    @Published private(set) var windowHeader: String?
    @Published private(set) var candidates: [PersonCandidate] = []
    @Published private(set) var summaryText: String?
    @Published private(set) var summaryCitations: [String] = []
    @Published private(set) var locatedLines: [String] = []
    @Published private(set) var generatedDraft: String?
    @Published private(set) var language: ChatLanguageTag = .unknown
    @Published private(set) var activity: String?
    @Published var status: String?
    @Published private(set) var notice: String?
    @Published private(set) var lastRecordedText: String?

    let desktop = TeachingDesktop()
    private let carry: MessagingCarry
    private let picker = GuideWindowPicker()
    private var memories: [PersonalMemory] = []
    private var task: Task<Void, Never>?
    private var operation: UUID?
    private var autoSummaryOperation: UUID?
    private var suppressionSeen = false

    init(carry: MessagingCarry) {
        self.carry = carry
        var current = carry.session
        let expired = current.expireIfNeeded(at: Date())
        self.session = current
        self.goal = current.goal
        carry.session = current
        if expired {
            status = "The previous messaging session expired after 25 minutes. Pick a window to start again."
        }
    }

    var confirmedRecipient: String? { session.confirmedRecipient }
    var isBusy: Bool { activity != nil }
    var hasDraft: Bool { !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var canDraft: Bool { source != nil && !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy }
    var hasWindow: Bool { desktop.messagingScope != nil }
    var continuationNotice: String? {
        guard source == nil, !hasWindow else { return nil }
        return MessagingSheetPolicy.continuationCopy(recipient: session.confirmedRecipient, goal: goal)
    }

    private func resetReadingState() {
        source = nil
        windowLabel = nil
        windowHeader = nil
        candidates = []
        summaryText = nil
        summaryCitations = []
        locatedLines = []
        draftText = ""
        generatedDraft = nil
        language = .unknown
        lastRecordedText = nil
        recipientEntry = ""
    }

    private func updateSession(_ body: (inout MessagingSession) -> Void) {
        var next = session
        body(&next)
        session = next
        carry.session = next
    }

    @discardableResult
    private func expireIfNeeded() -> Bool {
        var next = session
        guard next.expireIfNeeded(at: Date()) else { return false }
        let clearedGoal = next.goal
        session = next
        carry.session = next
        goal = clearedGoal
        desktop.clear()
        resetReadingState()
        status = "The previous messaging session expired after 25 minutes. Previous recipients are still available. Pick a window again."
        return true
    }

    private func loadMemories() {
        memories = (try? PersonalMemoryStore().load()) ?? []
    }

    private func refuseRemoteProvider(_ configuration: AssistantConfiguration, event: String = "messaging_scope_refused") {
        guard let refusal = MessagingLocalGuard.refusal(for: configuration) else { return }
        status = refusal
        AmbientWatchAuditLog.live().append(event: event, bundleID: desktop.messagingScope?.bundleID, reason: "remote_provider")
    }

    func chooseWindow(assistant: AssistantWorkspace, isSuppressed: Bool) {
        guard activity == nil, !desktop.isBusy else { return }
        if expireIfNeeded() { return }
        if MessagingLocalGuard.refusal(for: assistant.configuration) != nil {
            refuseRemoteProvider(assistant.configuration)
            return
        }
        desktop.stopWatching()
        suppressionSeen = isSuppressed
        status = nil
        notice = nil
        let configuration = assistant.configuration
        picker.choose({ [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error) where error is CancellationError:
                break
            case .failure(let error):
                if case .sensitiveWindow? = error as? GuideSourceError {
                    AmbientWatchAuditLog.live().append(event: "messaging_scope_refused", bundleID: nil, reason: "sensitive_window")
                    self.status = GuideSourceError.sensitiveWindow.localizedDescription
                } else if case .empty? = error as? GuideSourceError {
                    guard self.desktop.messagingScope != nil else {
                        AmbientWatchAuditLog.live().append(event: "messaging_scope_refused", bundleID: nil, reason: "no_scope")
                        self.status = GuideSourceError.invalidWindow.localizedDescription
                        return
                    }
                    let placeholder = GuideSource(label: self.desktop.scopeLabel ?? "Chosen window", text: "", capturedWindow: true)
                    self.processPicked(placeholder, assistant: assistant, configuration: configuration, isSuppressed: isSuppressed)
                } else {
                    self.status = (error as? GuideSourceError)?.localizedDescription ?? GuideSourceError.invalidWindow.localizedDescription
                }
            case .success(let ocr):
                self.processPicked(ocr, assistant: assistant, configuration: configuration, isSuppressed: isSuppressed)
            }
        }, onSelection: { [weak self] filter in
            self?.desktop.selectWindow(filter)
        })
    }

    private func processPicked(_ ocr: GuideSource, assistant: AssistantWorkspace, configuration: AssistantConfiguration, isSuppressed: Bool) {
        guard let scope = desktop.messagingScope else {
            AmbientWatchAuditLog.live().append(event: "messaging_scope_refused", bundleID: nil, reason: "no_scope")
            status = desktop.status ?? GuideSourceError.invalidWindow.localizedDescription
            return
        }
        let switchedApp = session.scopeBundleID != nil && session.scopeBundleID != (scope.bundleID ?? "unknown")
        updateSession { next in
            _ = next.beginScope(bundleID: scope.bundleID ?? "unknown")
        }
        if switchedApp {
            notice = "Switched apps. This window is now the chosen chat; the recipient still needs to match its header."
        }
        loadMemories()
        resetReadingState()
        windowLabel = desktop.scopeLabel
        let id = UUID()
        operation = id
        activity = "Reading the chosen window locally…"
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.operation == id { self.activity = nil; self.operation = nil; self.task = nil } }
            do {
                var material = ocr
                if material.windowTitle == nil { material.windowTitle = try? self.desktop.currentWindowTitle() }
                let merged = try await self.desktop.prepareMessagingSource(material)
                try Task.checkCancellation()
                guard self.operation == id, self.desktop.messagingScope == scope else { return }
                guard !merged.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.status = GuideSourceError.empty.localizedDescription
                    return
                }
                self.windowLabel = self.desktop.scopeLabel
                self.source = merged
                let title = (try? self.desktop.currentWindowTitle()) ?? merged.windowTitle
                let header = MessagingReader.headerText(windowTitle: title, lines: merged.lines)
                self.windowHeader = header
                self.language = ChatLanguageClassifier.tag(merged.text)
                self.candidates = MessagingSheetPolicy.candidates(windowHeader: header, memories: self.memories,
                                                                  previousRecipients: self.session.previousRecipients)
                self.status = nil
                if !isSuppressed, !self.suppressionSeen {
                    self.activity = nil
                    self.operation = nil
                    self.task = nil
                    self.summarize(assistant: assistant, configuration: configuration, automatic: true)
                }
            } catch is CancellationError {
                return
            } catch {
                guard self.operation == id else { return }
                self.status = error.localizedDescription
            }
        }
    }

    func summarize(assistant: AssistantWorkspace) {
        autoSummaryOperation = nil
        summarize(assistant: assistant, configuration: assistant.configuration, automatic: false)
    }

    private func summarize(assistant: AssistantWorkspace, configuration: AssistantConfiguration, automatic: Bool) {
        guard activity == nil, let source else { return }
        if expireIfNeeded() { return }
        if MessagingLocalGuard.refusal(for: configuration) != nil {
            refuseRemoteProvider(configuration)
            return
        }
        var requestSource = source
        if MessagingSheetPolicy.isLookupGoal(goal) {
            guard let located = MessagingSheetPolicy.locatedSource(source, for: goal) else {
                summaryText = nil
                summaryCitations = []
                locatedLines = []
                status = MessagingSheetPolicy.lookupMissingCopy
                return
            }
            requestSource = located
            locatedLines = located.lines.map(\.text)
        } else {
            locatedLines = []
        }
        guard let request = MessagingSheetPolicy.reviewRequest(goal: goal, source: requestSource) else { return }
        let preferences = assistant.effectiveWritingPreferences
        let examples = assistant.effectiveWritingExamples
        let goalSnapshot = goal
        let id = UUID()
        operation = id
        if automatic { autoSummaryOperation = id } else { autoSummaryOperation = nil }
        activity = "Summarising locally…"
        status = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.operation == id {
                    self.activity = nil
                    self.operation = nil
                    self.task = nil
                    if self.autoSummaryOperation == id { self.autoSummaryOperation = nil }
                }
            }
            do {
                let answer = try await assistant.guideReply(request.messages, configuration: configuration,
                                                            writingPreferences: preferences, writingExamples: examples)
                try Task.checkCancellation()
                guard self.operation == id, self.goal == goalSnapshot else { return }
                self.summaryText = answer
                self.summaryCitations = request.citedLines(in: answer)
            } catch is CancellationError {
                return
            } catch {
                guard self.operation == id else { return }
                self.status = error.localizedDescription
            }
        }
    }

    func draft(assistant: AssistantWorkspace) {
        guard activity == nil else { return }
        autoSummaryOperation = nil
        if expireIfNeeded() { return }
        let configuration = assistant.configuration
        if MessagingLocalGuard.refusal(for: configuration) != nil {
            refuseRemoteProvider(configuration)
            return
        }
        guard let source else {
            status = "Choose a chat window first."
            return
        }
        guard let request = MessagingSheetPolicy.draftRequest(goal: goal, source: source, acceptedDraft: session.lastAcceptedDraft) else {
            status = "Say what you want to reply before drafting."
            return
        }
        let preferences = assistant.messagingWritingPreferences(for: session.confirmedRecipient)
        let examples = assistant.effectiveWritingExamples
        let bundleID = desktop.messagingScope?.bundleID
        let goalSnapshot = goal
        let id = UUID()
        operation = id
        activity = "Drafting locally…"
        status = nil
        notice = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.operation == id { self.activity = nil; self.operation = nil; self.task = nil } }
            do {
                let answer = try await assistant.guideReply(request.messages, configuration: configuration,
                                                            writingPreferences: preferences, writingExamples: examples)
                try Task.checkCancellation()
                guard self.operation == id, self.goal == goalSnapshot else { return }
                let cleaned = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty else {
                    self.status = "The local model returned an empty draft. Try again or rephrase your goal."
                    return
                }
                self.draftText = cleaned
                self.generatedDraft = cleaned
                self.status = nil
                AmbientWatchAuditLog.live().append(event: "messaging_draft_created", bundleID: bundleID, reason: "local")
            } catch is CancellationError {
                return
            } catch {
                guard self.operation == id else { return }
                self.status = error.localizedDescription
            }
        }
    }

    @discardableResult
    func confirmRecipient(_ name: String) -> Bool {
        var confirmed: String?
        updateSession { next in confirmed = next.confirmRecipient(name) }
        guard let confirmed else {
            status = "Enter the recipient name on one line."
            return false
        }
        recipientEntry = ""
        status = nil
        notice = "Recipient confirmed as \(confirmed). Check it matches the chat header before inserting."
        return true
    }

    func clearRecipient() {
        updateSession { $0.clearRecipient() }
        notice = nil
        status = nil
    }

    func copyDraft() {
        guard hasDraft else { return }
        if ClipboardSnapshot.copyText(draftText) {
            status = "Copied. The draft stays on your clipboard until you replace it."
        } else {
            status = "Couldn’t copy safely. Select the text in the draft box and copy it."
        }
    }

    func keep(assistant: AssistantWorkspace) {
        guard activity == nil else { return }
        if expireIfNeeded() { return }
        guard let source, hasDraft else { return }
        let text = draftText
        let alreadyRecorded = assistant.learnFromEdits && lastRecordedText == text
        let kept = assistant.keepMessagingDraft(text: text, generated: generatedDraft, source: source, goal: goal,
                                                languageTag: alreadyRecorded ? nil : language,
                                                confirmedPerson: alreadyRecorded ? nil : session.confirmedRecipient)
        if kept {
            updateSession { $0.acceptDraft(text, language: language) }
            if assistant.learnFromEdits { lastRecordedText = text }
            status = assistant.error ?? "Kept in History and your saved sources."
            notice = nil
        } else {
            status = assistant.error ?? "Couldn’t keep this draft. Try again."
        }
    }

    private func recordAcceptance(_ text: String, assistant: AssistantWorkspace) {
        updateSession { $0.acceptDraft(text, language: language) }
        guard assistant.learnFromEdits, lastRecordedText != text else { return }
        assistant.recordMessagingAcceptance(text: text, languageTag: language, confirmedPerson: session.confirmedRecipient)
        lastRecordedText = text
    }

    private func refuseInsert(_ gate: MessagingInsertGate, bundleID: String?) {
        let confirmed = session.confirmedRecipient ?? ""
        status = gate.refusalCopy(confirmed: confirmed) ?? "BR0 will not insert here."
        AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: bundleID,
                                          reason: MessagingSheetPolicy.insertReason(gate) ?? "refused")
    }

    private func refuseInsertTarget(_ error: Error, bundleID: String?) {
        status = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: bundleID, reason: "target_refused")
    }

    func insertDraft(state: AppState, assistant: AssistantWorkspace) {
        guard activity == nil else { return }
        if expireIfNeeded() { return }
        if MessagingLocalGuard.refusal(for: assistant.configuration) != nil {
            status = MessagingLocalGuard.refusalCopy
            AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: desktop.messagingScope?.bundleID, reason: "remote_provider")
            return
        }
        let draftSnapshot = draftText
        let scope = desktop.messagingScope
        let earlyGate = MessagingInsertPolicy.gate(draft: draftSnapshot, confirmedRecipient: session.confirmedRecipient,
                                                   hasWindow: scope != nil, revalidation: .matches)
        guard earlyGate == .allowed else {
            refuseInsert(earlyGate, bundleID: scope?.bundleID)
            return
        }
        let id = UUID()
        operation = id
        activity = "Checking the chosen window…"
        status = nil
        notice = nil
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.operation == id { self.activity = nil; self.operation = nil; self.task = nil } }
            do {
                if self.expireIfNeeded() { return }
                guard let scope else {
                    let gate = MessagingInsertPolicy.gate(draft: draftSnapshot, confirmedRecipient: self.session.confirmedRecipient,
                                                          hasWindow: false, revalidation: nil)
                    self.refuseInsert(gate, bundleID: nil)
                    return
                }
                var header: String?
                do {
                    header = try await self.desktop.freshMessagingHeader()
                } catch GuideSourceError.empty {
                    header = nil
                } catch GuideSourceError.sensitiveWindow {
                    self.status = GuideSourceError.sensitiveWindow.localizedDescription
                    AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: scope.bundleID, reason: "sensitive_window")
                    return
                }
                try Task.checkCancellation()
                let revalidation = header.map { PersonResolver.revalidate(confirmed: self.session.confirmedRecipient ?? "", windowHeader: $0) }
                let gate = MessagingInsertPolicy.gate(draft: draftSnapshot, confirmedRecipient: self.session.confirmedRecipient,
                                                      hasWindow: true, revalidation: revalidation)
                guard gate == .allowed else {
                    self.refuseInsert(gate, bundleID: scope.bundleID)
                    return
                }
                guard let app = NSRunningApplication(processIdentifier: scope.processID), app.activate(options: []) else {
                    self.status = "Couldn’t bring the chosen chat forward. Click its message field, then choose Insert again."
                    AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: scope.bundleID, reason: "activation_failed")
                    return
                }
                let activationDeadline = Date().addingTimeInterval(0.9)
                while Date() < activationDeadline {
                    if NSWorkspace.shared.frontmostApplication?.processIdentifier == scope.processID { break }
                    try await Task.sleep(for: .milliseconds(60))
                    try Task.checkCancellation()
                }
                try Task.checkCancellation()
                guard self.desktop.messagingScope == scope,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == scope.processID else {
                    self.status = "The chosen chat didn’t come forward. Click its message field, then choose Insert again."
                    AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: scope.bundleID, reason: "window_changed")
                    return
                }
                let target: TextInserter.Target
                do {
                    target = try self.desktop.strictMessagingTarget(expected: scope)
                } catch {
                    self.refuseInsertTarget(error, bundleID: scope.bundleID)
                    return
                }
                let inserted = state.insertStrict(draftSnapshot, into: target, isValid: { [weak self] in
                    guard let self else { return false }
                    return self.desktop.isStrictMessagingTargetCurrent(expected: scope, element: target.element)
                })
                guard inserted else {
                    self.status = TeachingDesktop.insertRefusedCopy
                    AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: scope.bundleID, reason: "target_refused")
                    return
                }
                self.recordAcceptance(draftSnapshot, assistant: assistant)
                self.status = "Inserted in \(self.desktop.scopeLabel ?? "the chosen window"). Review it there and send it yourself."
            } catch is CancellationError {
                return
            } catch {
                guard self.operation == id else { return }
                self.status = error.localizedDescription
                AmbientWatchAuditLog.live().append(event: "messaging_insert_refused", bundleID: scope?.bundleID, reason: "window_changed")
            }
        }
    }

    func checkExpiry() {
        _ = expireIfNeeded()
    }

    func suppressionDidStart() {
        suppressionSeen = true
        guard let automatic = autoSummaryOperation, operation == automatic else { return }
        task?.cancel()
        task = nil
        operation = nil
        autoSummaryOperation = nil
        activity = nil
        status = "Quiet mode started. The automatic summary stopped and won’t resume on its own."
    }

    func resetStyle(assistant: AssistantWorkspace) {
        guard let person = session.confirmedRecipient else { return }
        assistant.resetMessagingStyle(for: person)
        lastRecordedText = nil
        notice = "Forgot learned style for this chat. Other style learning stays on."
    }

    func stop() {
        operation = nil
        autoSummaryOperation = nil
        picker.cancel()
        task?.cancel()
        task = nil
        activity = nil
    }

    func close() {
        stop()
        desktop.clear()
    }
}

struct MessagingSheetView: View {
    @ObservedObject var state: AppState
    @ObservedObject var assistant: AssistantWorkspace
    @ObservedObject var voice: VoiceConversationCoordinator
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: MessagingSheetModel

    init(state: AppState, assistant: AssistantWorkspace, carry: MessagingCarry) {
        self.state = state
        self.assistant = assistant
        self.voice = state.voiceConversation
        _model = StateObject(wrappedValue: MessagingSheetModel(carry: carry))
    }

    private var suppressionReason: MessagingSuppressionPolicy.Reason? {
        let now = Date()
        return MessagingSuppressionPolicy.suppression(.init(
            isCapturing: state.captureBusy,
            calendarBusy: MessagingSuppressionPolicy.isCalendarBusy(meetings: state.calendarMeetings, now: now),
            now: now,
            voiceConversationActive: voice.isActive))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Messages").font(SaytuckTheme.title()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done", role: .cancel) { dismiss() }
            }
            ScrollView {
                content
            }
        }
        .padding(24)
        .frame(minWidth: 560, idealWidth: 700, minHeight: 520, idealHeight: 700)
        .background(SaytuckTheme.canvas).foregroundStyle(SaytuckTheme.ink).tint(SaytuckTheme.accent)
        .onChange(of: suppressionReason) { _, reason in
            if reason != nil { model.suppressionDidStart() }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { return }
                model.checkExpiry()
            }
        }
        .onDisappear { model.close() }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let reason = suppressionReason {
                Label(MessagingSheetPolicy.suppressionCopy(reason), systemImage: "moon")
                    .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 10))
            }
            TextField("Draft a reply to Priya about Friday", text: $model.goal)
                .textFieldStyle(.roundedBorder).accessibilityLabel("Your goal")
                .disabled(model.isBusy)
            Text("Start with what you want to say, then read one chat window you choose. Nothing is read until you pick a window.")
                .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            if let continuation = model.continuationNotice {
                Label(continuation, systemImage: "arrow.triangle.branch")
                    .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let refusal = MessagingLocalGuard.refusal(for: assistant.configuration) {
                Text(refusal).font(.callout).foregroundStyle(SaytuckTheme.errorRed).fixedSize(horizontal: false, vertical: true)
                SettingsLink { Text("Open Settings") }.font(.callout)
            } else {
                Text(MessagingLocalGuard.destination(for: assistant.configuration))
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            windowSection
            if model.source != nil || model.hasWindow || model.confirmedRecipient != nil {
                recipientSection
            }
            if model.source != nil {
                summarySection
                draftSection
            }
            if let activity = model.activity {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(activity).font(.callout)
                    Spacer()
                    Button("Stop") { model.stop() }
                }
            }
            if let status = model.status {
                Text(status).font(.callout).foregroundStyle(SaytuckTheme.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if let notice = model.notice {
                Text(notice).font(.callout).foregroundStyle(SaytuckTheme.secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var localSettingsRefusal: Bool {
        MessagingLocalGuard.refusal(for: assistant.configuration) != nil
    }

    private var windowSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(model.source == nil ? "Choose chat window…" : "Choose another window…") {
                    model.chooseWindow(assistant: assistant, isSuppressed: suppressionReason != nil)
                }
                .disabled(model.isBusy || model.desktop.isBusy || localSettingsRefusal)
                Text("One window, screen level only. Sensitive windows are refused.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            if let label = model.windowLabel {
                Text(label).font(.callout.weight(.medium)).lineLimit(2)
            }
            if let source = model.source {
                if let coverage = source.coverage {
                    Text(coverage).font(.callout).foregroundStyle(SaytuckTheme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    if let header = model.windowHeader {
                        Text("Chat header: \(header)").font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    }
                    Text("Language: \(model.language.label)").font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var recipientSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let confirmed = model.confirmedRecipient {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.checkmark").foregroundStyle(SaytuckTheme.accent).accessibilityHidden(true)
                    Text("Recipient confirmed: \(confirmed)").font(.callout.weight(.medium))
                    Spacer()
                    Button("Change") { model.clearRecipient() }.buttonStyle(.link)
                }
                Text("Rechecked against the window header before any insert. BR0 never presses Send.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                if model.source != nil {
                    if let header = model.windowHeader {
                        switch PersonResolver.revalidate(confirmed: confirmed, windowHeader: header) {
                        case .mismatch(let read):
                            Label(PersonResolver.refusalCopy(confirmed: confirmed, read: read), systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(SaytuckTheme.errorRed)
                                .fixedSize(horizontal: false, vertical: true)
                        case .unreadable:
                            Text(PersonResolver.unreadableCopy(confirmed: confirmed))
                                .font(.callout).foregroundStyle(SaytuckTheme.errorRed)
                                .fixedSize(horizontal: false, vertical: true)
                        case .matches:
                            EmptyView()
                        }
                    } else {
                        Text(PersonResolver.unreadableCopy(confirmed: confirmed))
                            .font(.callout).foregroundStyle(SaytuckTheme.errorRed)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Pick the window to check this recipient against its header.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
                if assistant.messagingStyle.sampleCount(for: confirmed) > 0 {
                    HStack {
                        Text("\(assistant.messagingStyle.sampleCount(for: confirmed)) of 3 accepted drafts learned from this chat.")
                            .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                        Spacer()
                        Button("Forget learned style") { model.resetStyle(assistant: assistant) }
                            .buttonStyle(.link).font(.caption)
                    }
                }
            } else {
                Text("Recipient needs confirmation").font(.callout.weight(.medium))
                if !model.candidates.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(model.candidates, id: \.name) { candidate in
                            Button {
                                model.confirmRecipient(candidate.name)
                            } label: {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(candidate.name).font(.callout.weight(.medium))
                                    Spacer(minLength: 8)
                                    Text(candidate.detail).font(.caption).foregroundStyle(SaytuckTheme.secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 9).padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(candidate.detail)
                        }
                    }
                } else if model.windowHeader == nil {
                    Text("Couldn’t read the chat header. Type the recipient name to confirm.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
                if let header = model.windowHeader {
                    Button("Use window text as recipient: \(header)") { model.confirmRecipient(header) }
                        .buttonStyle(.link).font(.caption)
                }
                HStack {
                    TextField("Or type the recipient name", text: $model.recipientEntry)
                        .textFieldStyle(.roundedBorder).accessibilityLabel("Recipient name")
                        .onSubmit { model.confirmRecipient(model.recipientEntry) }
                    Button("Confirm name") { model.confirmRecipient(model.recipientEntry) }
                        .disabled(model.recipientEntry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private var summarySection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("What’s visible").font(.callout.weight(.medium))
                Spacer()
                Button(model.summaryText == nil ? "Summarise thread" : "Read again") { model.summarize(assistant: assistant) }
                    .disabled(model.isBusy)
            }
            if MessagingSheetPolicy.isLookupGoal(model.goal) {
                Text(MessagingSheetPolicy.visibleLimitCopy)
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let summary = model.summaryText {
                Text(summary).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !model.locatedLines.isEmpty {
                    DisclosureGroup("Located visible lines") {
                        Text(model.locatedLines.joined(separator: "\n")).font(.callout).textSelection(.enabled)
                    }
                }
                if !model.summaryCitations.isEmpty {
                    DisclosureGroup("Referenced lines") {
                        Text(model.summaryCitations.joined(separator: "\n\n")).font(.callout).textSelection(.enabled)
                    }
                }
            } else {
                Text("Summaries cite lines from the chosen window only. Suppression quiet mode skips the automatic summary; you can still ask explicitly.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 10))
    }

    private var draftSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Reply draft").font(.callout.weight(.medium))
                Spacer()
                Button("Draft reply") { model.draft(assistant: assistant) }
                    .buttonStyle(SaytuckPrimaryButton())
                    .disabled(!model.canDraft || localSettingsRefusal)
            }
            if model.generatedDraft == nil && model.draftText.isEmpty {
                Text(model.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "Say what you want to reply in the goal field first."
                     : "Drafting uses the chat’s language tag and your learned style when learning is on.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            } else {
                TextEditor(text: $model.draftText)
                    .font(.system(size: 15)).scrollContentBackground(.hidden)
                    .padding(9).frame(height: 126)
                    .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Editable message draft")
                if let source = model.source {
                    let extra = DraftReview.numbersToCheck(in: model.draftText, source: source.text)
                    if !extra.isEmpty {
                        Label("Numbers absent from the window: \(extra.prefix(8).joined(separator: ", "))",
                              systemImage: "exclamationmark.circle")
                            .font(.callout).foregroundStyle(SaytuckTheme.errorRed)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    Button("Copy") { model.copyDraft() }.disabled(!model.hasDraft || model.isBusy)
                    Button("Insert in chosen window") { model.insertDraft(state: state, assistant: assistant) }
                        .buttonStyle(SaytuckPrimaryButton()).disabled(!model.hasDraft || model.isBusy)
                    Button("Keep locally") {
                        model.keep(assistant: assistant)
                        state.refreshHistory()
                    }.disabled(!model.hasDraft || model.isBusy)
                }
                Text("Insert places the draft only in the chat field you focused in the chosen window. BR0 never presses Send; review it in the chat and send it yourself.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if assistant.learnFromEdits, let person = model.confirmedRecipient {
                    let tip = assistant.messagingGuidance(for: person)
                    if !tip.isEmpty {
                        Text("Style tip: \(tip)")
                            .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    }
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}
