import SwiftUI
import UniformTypeIdentifiers

struct AssistantView: View {
    @ObservedObject var state: AppState
    @ObservedObject var assistant: AssistantWorkspace
    @ObservedObject private var voice: VoiceConversationCoordinator
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var questionFocused: Bool
    @StateObject private var presentation = Presentation()

    // The window owns this object so resizing or changing destinations cannot
    // discard an unfinished review or its selected source.
    @MainActor final class Presentation: ObservableObject {
        @Published var showSample = false
        @Published var sourceExpanded = false
        @Published var styleExpanded = false
        @Published var editedDraft: String?
        @Published var editedText = ""
        @Published var source: AssistantContext?
        @Published var checkedSource = false
        @Published var keepReviewedVersion = false
        @Published var confirmCloseDraft = false
        @Published var showLibrary = false
        @Published var libraryQuery = ""
        @Published var libraryMatches: [WikiMatch] = []
        @Published var librarySearched = false
        @Published var confirmNewConversation = false
        @Published var showGmail = false
        @Published var showProvider = false
        @Published var guide: GuidePurpose?
        @Published var showMessaging = false
        @Published var showProjects = false
        @Published var showSetup = false
        @Published var showMemory = false
        @Published var pendingMemory: PersonalMemory?
        @Published var confirmMemoryReplacement = false
        var replyID: UUID?

        func reset() {
            showSample = false
            sourceExpanded = false
            styleExpanded = false
            editedDraft = nil
            editedText = ""
            source = nil
            checkedSource = false
            keepReviewedVersion = false
            confirmCloseDraft = false
            showLibrary = false
            libraryMatches = []
            libraryQuery = ""
            librarySearched = false
            confirmNewConversation = false
            showGmail = false
            showProvider = false
            guide = nil
            showMessaging = false
            showProjects = false
            showSetup = false
            showMemory = false
            pendingMemory = nil
            confirmMemoryReplacement = false
            replyID = nil
        }
    }

    private let sampleSource = "Maya: Could you send the revised proposal by Friday?\nMe: Monday, not Friday. I’ll keep the pilot at 12 seats until we review usage.\nMaya: Monday works."
    private let sampleReply = "Hi Maya, I’ll send the revised proposal on Monday and keep the pilot at 12 seats until we’ve reviewed usage."

    init(state: AppState, assistant: AssistantWorkspace, compact: Bool = false,
         presentation: Presentation? = nil) {
        self.state = state
        self.assistant = assistant
        self.voice = state.voiceConversation
        self.compact = compact
        _presentation = StateObject(wrappedValue: presentation ?? Presentation())
    }

    var body: some View {
        conversationStage
        .foregroundStyle(SaytuckTheme.ink).tint(SaytuckTheme.accent)
        .confirmationDialog("Send to \(assistant.remoteDestination)?", isPresented: $assistant.requestRemoteApproval, titleVisibility: .visible) {
            Button("Send to provider") { assistant.approveRemoteAndSend() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your question, recent messages, selected sources, writing preferences and any pasted writing examples will go to this provider. This choice applies to the current conversation and model settings.")
        }
        .sheet(isPresented: Binding(get: { presentation.editedDraft != nil }, set: { if !$0 { requestCloseDraft() } })) {
            draftReview
        }
        .sheet(isPresented: $presentation.showLibrary) { librarySearch }
        .sheet(isPresented: $presentation.showProvider) { ProviderReviewView(assistant: assistant) }
        .sheet(item: $presentation.guide) { purpose in
            CompanionGuideView(purpose: purpose, assistant: assistant)
        }
        .sheet(isPresented: $presentation.showMessaging) {
            MessagingSheetView(state: state, assistant: assistant, carry: state.messagingCarry)
        }
        .sheet(isPresented: $presentation.showProjects) {
            projectSheet
        }
        .sheet(isPresented: $presentation.showSetup) { CompanionSetupView(state: state) }
        .sheet(isPresented: $presentation.showMemory, onDismiss: {
            if let memory = presentation.pendingMemory {
                if assistant.attachedContext != nil { presentation.confirmMemoryReplacement = true }
                else { attachMemory(memory) }
            }
        }) {
            PersonalMemoryView { memory in
                presentation.pendingMemory = memory
                presentation.showMemory = false
            }
        }
        .confirmationDialog("Replace the selected source?", isPresented: $presentation.confirmMemoryReplacement,
                            titleVisibility: .visible) {
            Button("Use this memory") {
                if let memory = presentation.pendingMemory { attachMemory(memory) }
            }
            Button("Keep selected source", role: .cancel) { presentation.pendingMemory = nil }
        } message: { Text("Your conversation keeps its previous sources. This memory will be used for your next question.") }
        .confirmationDialog("Start a new conversation?", isPresented: $presentation.confirmNewConversation, titleVisibility: .visible) {
            Button("Start new", role: .destructive) { startNewConversation() }
            Button("Keep working", role: .cancel) {}
        } message: {
            Text("This clears your unsent question and the selected source.")
        }
        .onAppear { applyCompanionAction() }
        .onChange(of: state.companionAction) { _, _ in applyCompanionAction() }
        .onChange(of: assistant.dataResetID) { _, _ in
            presentation.reset()
            state.yapMode = false
        }
        .onChange(of: assistant.attachedContext?.id) { _, _ in presentation.sourceExpanded = false }
        .onChange(of: hasOpenSheet) { _, opened in
            if opened && voice.isActive { state.stopVoiceConversation("Voice stopped while you review this. Start it again when you’re ready.") }
        }
    }

    private var hasOpenSheet: Bool {
        presentation.editedDraft != nil || presentation.showLibrary || presentation.guide != nil
            || presentation.showMessaging || presentation.showProjects || presentation.showSetup || presentation.showMemory
            || presentation.showProvider
    }

    private var projectSheet: some View {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Project checkpoints").font(SaytuckTheme.heading(27))
                    Spacer()
                    Button("Done", role: .cancel) { presentation.showProjects = false }
                }
                ScrollView {
                    ProjectCheckpointsView { label, text in
                        assistant.attach(label: label, text: text)
                        if assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            assistant.draft = "Help me pick up where I left off. Use the saved checkpoint to tell me the next action and one thing to verify before I do it."
                        }
                        presentation.showProjects = false
                    }
                }
            }
            .padding(24).frame(minWidth: 520, idealWidth: 640, minHeight: 470, idealHeight: 600)
            .background(SaytuckTheme.canvas).foregroundStyle(SaytuckTheme.ink)
    }

    private var conversationStage: some View {
        VStack(spacing: 0) {
            compactHeader
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if assistant.messages.isEmpty {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("What’s on your mind?")
                                    .font(SaytuckTheme.heading(compact ? 31 : 36)).accessibilityAddTraits(.isHeader)
                                Text("Talk it through. We’ll find the next step.")
                                    .font(.system(size: 14)).foregroundStyle(SaytuckTheme.secondary)
                            }.padding(.top, compact ? 8 : 22)
                            homeActions
                            Button(presentation.showSample ? "Close example" : "Try a client-call example") {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                    presentation.showSample.toggle()
                                }
                            }.buttonStyle(.link).font(.system(size: 13))
                            if presentation.showSample { example.id("assistant-example") }
                        }
                        ForEach(assistant.messages) { message in
                            messageRow(message)
                                .id(message.id)
                        }
                        if let error = assistant.error {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(.callout).foregroundStyle(SaytuckTheme.accent).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let notice = assistant.notice {
                            Text(notice).font(.callout).foregroundStyle(SaytuckTheme.secondary)
                        }
                    }
                    .padding(.horizontal, compact ? 23 : 30).padding(.vertical, 18)
                    .frame(maxWidth: 780, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(assistant.messages.isEmpty ? .top : .bottom)
                .onAppear {
                    if let last = assistant.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    else if presentation.showSample { proxy.scrollTo("assistant-example", anchor: .top) }
                }
                .onChange(of: presentation.showSample) { _, shown in
                    if shown {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            proxy.scrollTo("assistant-example", anchor: .top)
                        }
                    }
                }
                .onChange(of: assistant.messages.last?.id) { _, id in
                    guard let id else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            if voice.isActive {
                voiceControls
                    .padding(.horizontal, compact ? 16 : 30).padding(.bottom, 16)
                    .frame(maxWidth: 780).frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    compactComposer
                        .padding(.horizontal, compact ? 16 : 30).padding(.bottom, compact ? 16 : 20)
                        .frame(maxWidth: 780)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: composerViewportHeight)
            }
            providerDetails
                .padding(.horizontal, compact ? 28 : 42).padding(.bottom, compact ? 16 : 20)
                .frame(maxWidth: 804).frame(maxWidth: .infinity)
        }
        .background(SaytuckTheme.companionCanvas)
    }

    private var composerViewportHeight: CGFloat {
        var height: CGFloat = compact ? 154 : 158
        if assistant.attachedContext != nil { height += presentation.sourceExpanded ? 170 : 60 }
        if state.isRecordingQuestion { height += 32 }
        if voice.phase == .failed { height += 72 }
        if !assistant.effectiveWritingExamples.isEmpty { height += 24 }
        if !assistant.effectiveWritingPreferences.isEmpty { height += presentation.styleExpanded ? 98 : 28 }
        if state.yapMode { height += 36 }
        if state.isProcessing && !assistant.isReplying { height += 32 }
        if !assistant.isReplying && assistant.messages.last?.role == "user" && assistant.draft.isEmpty { height += 32 }
        return min(height, 260)
    }

    private var homeActions: some View {
        VStack(spacing: 2) {
            Button {
                state.yapMode = true
                questionFocused = true
            } label: {
                homeActionLabel("Think out loud", symbol: "waveform", detail: "Turn a rough thought into a plan")
            }
            Button { presentation.guide = .review } label: {
                homeActionLabel("Work with a note", symbol: "doc.text", detail: "Choose the context br0 can use")
            }
            Button { presentation.showMessaging = true } label: {
                homeActionLabel("Help me reply in a chat", symbol: "bubble.left.and.text.bubble.right",
                                detail: "Read one chat window you choose and draft locally")
            }
            Button { presentation.showProjects = true } label: {
                homeActionLabel("Pick up a project", symbol: "bookmark", detail: "Return to a saved checkpoint")
            }
        }
        .buttonStyle(CompanionRowStyle())
        .disabled(assistant.isReplying || voice.isActive)
        .padding(.vertical, 5)
    }

    private func homeActionLabel(_ title: String, symbol: String, detail: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: symbol).font(.system(size: 18, weight: .regular))
                .foregroundStyle(SaytuckTheme.companionSignal).frame(width: 24)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium))
                .foregroundStyle(SaytuckTheme.secondary).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 9)
        .contentShape(Rectangle())
        .help(detail).accessibilityHint(detail)
    }

    private var compactHeader: some View {
        HStack(spacing: 9) {
            if compact { Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high).frame(width: 29, height: 29).accessibilityHidden(true)
            }
            Text(compact ? "br0" : "Talk").font(SaytuckTheme.heading(compact ? 23 : 22))
            Spacer(minLength: 8)
            compactIcon("Today", symbol: "calendar") { state.showMorningBrief() }
            Menu {
                Button("New conversation", systemImage: "plus") { requestNewConversation() }
                    .disabled(assistant.isReplying || state.captureBusy || voice.isActive || !hasConversationContent)
                Button("Voice conversation…", systemImage: "waveform") { state.beginVoiceConversation() }
                    .disabled(voice.isActive || state.captureBusy || assistant.isReplying)
                Button("Voice and Calendar setup…", systemImage: "slider.horizontal.3") { presentation.showSetup = true }
                    .disabled(voice.isActive || state.captureBusy)
                Button("Personal memory…", systemImage: "brain") { presentation.showMemory = true }
                    .disabled(voice.isActive || assistant.isReplying)
                Button("Project checkpoints…", systemImage: "bookmark") { presentation.showProjects = true }
                    .disabled(voice.isActive || assistant.isReplying)
                Button("Save conversation", systemImage: "square.and.arrow.down") { assistant.saveToLibrary(); state.refreshHistory() }
                    .disabled(assistant.messages.isEmpty)
                Menu("Start with a prompt") { starterActions }.disabled(voice.isActive)
                Toggle("Read replies aloud", isOn: $assistant.readReplies).disabled(state.captureBusy || voice.isActive)
                Button("Open notch controls", systemImage: "menubar.rectangle") { state.openNotchControls() }
                    .disabled(state.captureBusy)
                SettingsLink { Label("Settings", systemImage: "gearshape") }
            } label: {
                Image(systemName: "ellipsis").frame(width: 28, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .tint(SaytuckTheme.companionSignal)
            .accessibilityLabel("More br0 actions").help("More br0 actions")
            compactIcon(compact ? "Open workspace" : "Compact view", symbol: compact ? "rectangle.expand.vertical" : "rectangle.compress.vertical") {
                state.compactWorkspace = !compact
            }
        }
        .padding(.horizontal, compact ? 20 : 30).padding(.vertical, 12)
        .background(SaytuckTheme.companionHeader)
    }

    private var compactComposer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let source = assistant.attachedContext {
                HStack(alignment: .top, spacing: 8) {
                    DisclosureGroup(source.displayLabel, isExpanded: $presentation.sourceExpanded) {
                        ScrollView { Text(source.displayText).font(.callout).textSelection(.enabled) }
                            .frame(maxHeight: 100)
                        if source.comparison == nil {
                            Button("Compare another saved source…") {
                                assistant.refreshLibrarySummary()
                                presentation.showLibrary = true
                            }.buttonStyle(.link).disabled(assistant.isReplying || voice.isActive)
                        }
                    }
                    .tint(SaytuckTheme.companionSignal)
                    compactIcon("Remove attached source", symbol: "xmark") { assistant.attachedContext = nil }
                        .disabled(assistant.isReplying || voice.isActive)
                }
                .font(.callout).padding(8)
                .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 9))
                .transition(.opacity)
            }
            TextEditor(text: $assistant.draft)
                .font(.system(size: 16)).scrollContentBackground(.hidden)
                .frame(height: 65)
                .overlay(alignment: .topLeading) {
                    if assistant.draft.isEmpty {
                        Text(state.yapMode ? "Get it all out…" : "Tell me what you’re working on…")
                            .font(.system(size: 16)).foregroundStyle(SaytuckTheme.secondary)
                            .padding(.leading, 5).padding(.top, 6)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Your question").disabled(assistant.isReplying || voice.isActive)
                .focused($questionFocused)
            if voice.isActive || voice.phase == .failed {
                voiceControls
            } else if state.isRecordingQuestion {
                HStack {
                    Label("Listening", systemImage: "waveform").foregroundStyle(SaytuckTheme.accent)
                    ProgressView(value: state.audioLevel).frame(maxWidth: 70).accessibilityLabel("Microphone level")
                    Spacer()
                    Button("Cancel") { state.cancelRecording() }.buttonStyle(.link)
                }.font(.callout).transition(.opacity)
            }
            HStack(spacing: 5) {
                if state.microphoneAuthorized && state.speechAuthorized {
                    Button {
                        state.toggleQuestionRecording()
                    } label: {
                        Label(state.isRecordingQuestion ? "Finish" : "Talk", systemImage: state.isRecordingQuestion ? "stop.fill" : "mic")
                            .font(.system(size: 13, weight: .medium)).padding(.horizontal, 9).frame(height: 32)
                    }.buttonStyle(CompanionIconStyle())
                        .accessibilityLabel(state.isRecordingQuestion ? "Finish speaking" : "Talk")
                        .disabled(voice.isActive || assistant.isReplying || (!state.isRecordingQuestion && state.captureBusy))
                } else {
                    Button { presentation.showSetup = true } label: {
                        Label("Voice setup", systemImage: "mic.slash").font(.system(size: 12)).frame(height: 32)
                    }.buttonStyle(CompanionIconStyle())
                        .accessibilityLabel("Set up voice").help("Set up microphone and on-device speech")
                        .disabled(state.captureBusy || assistant.isReplying || voice.isActive)
                }
                Menu { attachmentActions } label: { Image(systemName: "paperclip").frame(width: 26, height: 30) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .tint(SaytuckTheme.companionSignal)
                    .accessibilityLabel("Attach source").help("Attach source").disabled(assistant.isReplying || voice.isActive)
                compactIcon("Voice conversation", symbol: "waveform.circle") { state.beginVoiceConversation() }
                    .disabled(voice.isActive || state.captureBusy || assistant.isReplying || !assistant.draft.isEmpty || state.yapMode)
                compactIcon(state.yapMode ? "Exit Yap" : "Yap", symbol: state.yapMode ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right") {
                    state.yapMode.toggle()
                }.accessibilityValue(state.yapMode ? "On" : "Off").disabled(assistant.isReplying || voice.isActive)
                Spacer(minLength: 3)
                sendAction
            }
            if !assistant.effectiveWritingExamples.isEmpty {
                Text("Your writing examples are included.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            if !assistant.effectiveWritingPreferences.isEmpty {
                DisclosureGroup("Your writing style is included", isExpanded: $presentation.styleExpanded) {
                    ScrollView {
                        Text(assistant.effectiveWritingPreferences).font(.caption).textSelection(.enabled)
                    }.frame(maxHeight: 70)
                }.font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            if state.yapMode {
                Text("Make a plan saves your original note. Up to 6,000 characters.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            questionRecovery
        }
        .padding(12)
        .background(SaytuckTheme.companionInset, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(state.isRecordingQuestion ? SaytuckTheme.accent : SaytuckTheme.ink.opacity(0.14), lineWidth: 1)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: state.isRecordingQuestion)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: assistant.attachedContext != nil)
    }

    private func compactIcon(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 32, height: 32)
        }
        .buttonStyle(CompanionIconStyle()).accessibilityLabel(label).help(label)
    }

    private var voiceControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Br0Orb(state: voice.phase == .listening ? .listening : voice.phase == .speaking ? .speaking : .thinking,
                       size: 32, level: Double(state.audioLevel), isAnimating: voice.isActive)
                    .accessibilityHidden(true)
                Text(voice.status).font(.callout).fixedSize(horizontal: false, vertical: true)
            }.accessibilityElement(children: .combine)
            if voice.isActive {
                HStack(spacing: 12) {
                    if voice.phase == .listening {
                        ProgressView(value: state.audioLevel).frame(width: 50)
                            .accessibilityLabel("Microphone level")
                        Button("Finish turn") { state.finishVoiceConversationTurn() }
                    } else {
                        Button("Speak again") { state.interruptVoiceConversation() }
                    }
                    Spacer(minLength: 2)
                    Button("Stop voice") { state.stopVoiceConversation() }
                        .keyboardShortcut(".", modifiers: .command)
                }.font(.callout)
            }
        }.padding(10)
            .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 9))
    }

    private func attachMemory(_ memory: PersonalMemory) {
        guard !voice.isActive, !assistant.isReplying else { return }
        assistant.attach(label: "Personal memory", text: memory.sourceText)
        presentation.pendingMemory = nil
        questionFocused = true
    }

    private var providerDetails: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: assistant.localProvider ? "desktopcomputer" : "network")
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(assistant.configuration.provider.label).fontWeight(.medium)
                Text(assistant.localProvider ? assistant.providerSummary : assistant.remoteDestination)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Ask another AI…") { presentation.showProvider = true }
                .buttonStyle(.link).tint(SaytuckTheme.companionSignal)
                .disabled(state.captureBusy || voice.isActive || assistant.isReplying)
            SettingsLink { Text("Change model") }.fixedSize().disabled(voice.isActive)
                .buttonStyle(.link).tint(SaytuckTheme.companionSignal)
                .help("Choose the model and destination for your next question")
        }
        .font(.system(size: 12)).foregroundStyle(SaytuckTheme.secondary)
    }

    @ViewBuilder private var questionRecovery: some View {
        if state.isProcessing, !assistant.isReplying {
            HStack(alignment: .top, spacing: 8) {
                ProgressView().controlSize(.small)
                Text(state.status).fixedSize(horizontal: false, vertical: true)
            }.font(.callout).foregroundStyle(SaytuckTheme.secondary)
                .accessibilityElement(children: .combine)
        }
        if !voice.isActive, !assistant.isReplying, assistant.messages.last?.role == "user", assistant.draft.isEmpty {
            Button("Revise last question") {
                assistant.reviseLastQuestion()
                questionFocused = true
            }.font(.callout).buttonStyle(.link)
        }
    }

    private var hasConversationContent: Bool {
        !assistant.messages.isEmpty || !assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || assistant.attachedContext != nil
    }

    @ViewBuilder private var attachmentActions: some View {
                Button("Personal memory…") { presentation.showMemory = true }
                Button("Guide me in a window…") { presentation.guide = .teach }
                Button("Read a chat or file…") { presentation.guide = .review }
                Button("Help me reply in a chat…") { presentation.showMessaging = true }
                Button("Project checkpoints…") { presentation.showProjects = true }
                Button("Latest dictation") { assistant.attach(label: "Latest dictation", text: state.lastTranscript) }
                    .disabled(state.lastTranscript.isEmpty)
                Button("Latest meeting notes") { assistant.attach(label: "Latest meeting notes", text: state.meetingNotes) }
                    .disabled(state.meetingNotes.isEmpty)
                Button("Text from a file…") { attachFile() }
                Button("A saved source…") {
                    assistant.refreshLibrarySummary()
                    presentation.showLibrary = true
                }
    }

    @ViewBuilder private var sendAction: some View {
        if voice.isActive {
            EmptyView()
        } else if assistant.isReplying {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small).accessibilityLabel("Waiting for a reply")
                Button("Stop") { assistant.cancel() }.controlSize(.large)
                    .keyboardShortcut(".", modifiers: .command)
                    .help("Stop generating this reply (Command–period)")
            }
        } else {
            Button {
                if state.yapMode {
                    guard assistant.prepareYap() else { return }
                    state.yapMode = false
                    state.refreshHistory()
                }
                assistant.send()
            } label: { Label(state.yapMode ? "Make a plan" : "Send", systemImage: "arrow.up") }
                .buttonStyle(SaytuckPrimaryButton()).keyboardShortcut(.return, modifiers: .command)
                .disabled(assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !state.canSendAssistantQuestion)
        }
    }

    @ViewBuilder private var starterActions: some View {
        Button { stage("Walk me through this code or error. Explain the cause, suggest a minimal fix and a test, and flag any assumptions about the environment. Ask for missing details.") } label: {
            Label("Debug with me", systemImage: "chevron.left.forwardslash.chevron.right")
        }
        Button { stage("Draft an email from my input and any attached source. Include a subject and a concise body in my voice. Keep requests distinct from agreements. If the recipient or a fact is missing, leave it open.") } label: {
            Label("Draft an email", systemImage: "envelope")
        }
        Button { stage("Turn my rough thought into a useful AI prompt. State the goal, relevant context, constraints and requested output. Leave missing facts as questions; don’t invent them.") } label: {
            Label("Improve a prompt", systemImage: "text.cursor")
        }
        Menu {
            Button("Pressure-test an idea") { stage("Help me pressure-test my idea. Name the most consequential assumption, explain why it matters, and give me one better approach or a small test. Distinguish what you know from what you are inferring.") }
            Button("Teach me a tool") { stage("Help me learn the tool or workflow I name. Use what I tell or show you about my current step. Give me one concrete next step and why it works. Ask for the exact app, version or visible control when that would change the instruction.") }
            Button("Draft a follow-up") { stage("Draft a short follow-up from my notes. Separate requests from what I actually agreed to.") }
            Button("Summarize a note") { stage("Summarize my note in plain language. Preserve names, numbers, uncertainty and the speaker’s tone.") }
            Button("Explain a word") { stage("Explain the word or phrase I give you, with its meaning in this context and one short example. If it is slang or code-switching, preserve that register. Say when the meaning is uncertain.") }
            Button("Find insights") { stage("Find the useful patterns, unresolved questions and next steps in my chosen material. Separate observations from assumptions and avoid inventing commitments.") }
            Button("Think it through") { stage("Help me think this through. Start with what is clear, what is uncertain, and one useful next step.") }
        } label: {
            Label("More tasks", systemImage: "ellipsis")
        }
    }

    private var example: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("A request isn’t a promise").font(SaytuckTheme.heading(23))
            Text("Example conversation").font(.callout.weight(.medium))
            Text(sampleSource).font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
            Text("Friday was requested. Monday was agreed. Compare both before you send.")
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
            ViewThatFits(in: .horizontal) {
                HStack { exampleActions }
                VStack(alignment: .leading, spacing: 10) { exampleActions }
            }
            Text("Illustrative text. This example draft is prewritten, not a model result.")
                .font(.caption).foregroundStyle(SaytuckTheme.secondary)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var exampleActions: some View {
        Button("Use this source") {
            assistant.attach(label: "Example client call", text: sampleSource)
            stage("Draft a short follow-up from me to Maya. Confirm the date I agreed to, not the date initially requested.")
            presentation.showSample = false
        }.controlSize(.large).disabled(voice.isActive)
        Button("Review example draft") {
            review(sampleReply, source: AssistantContext(label: "Example client call", text: sampleSource))
        }.controlSize(.large)
    }

    private func messageRow(_ message: AssistantMessage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message.role == "user" ? "You" : "br0")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(SaytuckTheme.secondary)
            if message.role == "assistant",
               let formatted = try? AttributedString(markdown: message.content,
                  options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                Text(formatted).font(.system(size: compact ? 15 : 16)).lineSpacing(5).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(message.content).font(.system(size: compact ? 15 : 16)).lineSpacing(5).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let context = assistant.conversation.contexts[message.id.uuidString] {
                DisclosureGroup("Source: \(context.displayLabel)") {
                    Text(context.displayText).font(.callout).textSelection(.enabled).padding(.top, 6)
                    Button("Attach again") { assistant.attachedContext = context }
                        .disabled(assistant.isReplying || voice.isActive)
                }.font(.callout)
            }
            if message.role == "assistant" {
                HStack(spacing: 14) {
                    Button("Review draft") { review(message.content, replyID: message.id) }.controlSize(.large)
                    Button { state.copyText(message.content) } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Menu("More") {
                        Button("Read from notch", systemImage: "text.alignleft") {
                            state.openNotchReader(message.content)
                        }.disabled(state.captureBusy || assistant.isReplying || voice.isActive)
                        Button(assistant.isSpeaking ? "Stop reading" : "Read aloud") {
                            if assistant.isSpeaking { assistant.stopSpeaking() }
                            else { assistant.speak(message.content) }
                        }.disabled(state.captureBusy || voice.isActive)
                        Button("Keep in my knowledge library") { assistant.keepInLibrary(message) }
                    }
                }.font(.callout)
                if let receipt = assistant.conversation.receipts?[message.id.uuidString] {
                    DisclosureGroup("Generated with \(receipt.provider)") {
                        Text(receipt.route).textSelection(.enabled)
                    }.font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
            }
        }.padding(.vertical, 12)
    }

    private var draftReview: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Make it yours").font(SaytuckTheme.heading(28))
            Text("Check names, dates and who agreed to what. Edit before you reuse it.")
                .foregroundStyle(SaytuckTheme.secondary)
            GeometryReader { geometry in
                if geometry.size.width >= 680 {
                    HStack(alignment: .top, spacing: 20) {
                        reviewSource.frame(width: geometry.size.width * 0.42)
                        reviewEditor
                    }
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        reviewSource.frame(maxHeight: 150)
                        reviewEditor
                    }
                }
            }
            if let source = presentation.source {
                let extra = DraftReview.numbersToCheck(in: presentation.editedText, source: source.displayText)
                if !extra.isEmpty {
                    Label("Numbers absent from the source: \(extra.prefix(8).joined(separator: ", "))", systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(SaytuckTheme.ink)
                }
                Toggle("I compared this draft with the source", isOn: $presentation.checkedSource)
                    .toggleStyle(.checkbox).font(.callout)
            }
            if presentation.replyID != nil, presentation.editedText != presentation.editedDraft {
                Toggle("Learn my style from saved edits on this Mac", isOn: $assistant.learnFromEdits)
                    .toggleStyle(.checkbox).font(.callout)
                    .help("Use length, greetings and lists from the latest eight edited drafts. Manage in Settings.")
                Toggle("Also keep this edited version in my knowledge library", isOn: $presentation.keepReviewedVersion)
                    .toggleStyle(.checkbox).font(.callout)
            }
            HStack {
                Button("Close", role: .cancel) { requestCloseDraft() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Copy draft") { state.copyText(presentation.editedText) }
                    .disabled(presentation.editedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Save to history") { saveReviewedDraft() }.buttonStyle(SaytuckPrimaryButton())
                    .disabled(presentation.editedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = assistant.error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(SaytuckTheme.accent).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(26).frame(minWidth: 610, idealWidth: 800, minHeight: 540, idealHeight: 580)
        .background(SaytuckTheme.canvas).foregroundStyle(SaytuckTheme.ink)
        .interactiveDismissDisabled(hasDraftChanges)
        .confirmationDialog("Save changes before closing?", isPresented: $presentation.confirmCloseDraft, titleVisibility: .visible) {
            Button("Save to history") { saveReviewedDraft() }
                .disabled(presentation.editedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Discard changes", role: .destructive) { presentation.editedDraft = nil }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("Your draft has unsaved edits.")
        }
        .onChange(of: presentation.editedText) { _, _ in presentation.checkedSource = false }
    }

    private var reviewSource: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What was said").font(.system(size: 16, weight: .medium))
            if let source = presentation.source {
                Text(source.displayLabel).font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    .lineLimit(1).truncationMode(.middle).help(source.displayLabel)
                ScrollView {
                    Text(source.displayText).font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("No source was attached to this reply.").foregroundStyle(SaytuckTheme.secondary)
                Spacer()
            }
        }.padding(16).frame(maxHeight: .infinity, alignment: .topLeading)
            .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 12))
    }

    private var reviewEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your draft").font(.system(size: 16, weight: .medium))
            TextEditor(text: $presentation.editedText)
                .font(.system(size: 15)).scrollContentBackground(.hidden)
                .padding(10).background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Editable draft")
        }
    }

    private var librarySearch: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Your saved sources").font(SaytuckTheme.heading(27))
            Text("Search what you chose to keep, then attach an original excerpt. Nothing is read from other folders.")
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
            if let source = assistant.attachedContext {
                Text("Compare against \(source.label). Each comparison uses up to 2,800 characters from each source.")
                    .font(.callout).foregroundStyle(SaytuckTheme.secondary)
            }
            HStack {
                TextField("Search your knowledge", text: $presentation.libraryQuery)
                    .textFieldStyle(.roundedBorder).onSubmit { searchSavedSources() }
                Button("Search") { searchSavedSources() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(presentation.libraryMatches) { match in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(match.title).font(.system(size: 16, weight: .medium))
                            Text(String(match.excerpt.prefix(360))).font(.callout).textSelection(.enabled)
                            if match.excerpt.count > 360 {
                                DisclosureGroup("Read selected excerpt · \(match.excerpt.count) characters") {
                                    Text(match.excerpt).font(.callout).textSelection(.enabled)
                                }
                            }
                            HStack {
                                Button("Attach excerpt") {
                                    assistant.attach(label: match.title, text: match.excerpt)
                                    presentation.showLibrary = false
                                }
                                if assistant.attachedContext != nil, assistant.attachedContext?.comparison == nil {
                                    Button("Compare with attached source") {
                                        if assistant.compareSource(label: match.title, text: match.excerpt) {
                                            presentation.showLibrary = false
                                        }
                                    }
                                }
                                Button("Open saved note") { NSWorkspace.shared.open(match.pageURL) }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if presentation.librarySearched && presentation.libraryMatches.isEmpty {
                        Text("No matching source. Keep a useful reply from its More menu, then search again.")
                            .foregroundStyle(SaytuckTheme.secondary)
                    }
                }
            }
            HStack {
                Text(assistant.librarySummary).font(.caption).foregroundStyle(SaytuckTheme.secondary)
                Spacer()
                Button("Close", role: .cancel) { presentation.showLibrary = false }
            }
            if let error = assistant.error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(SaytuckTheme.accent).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(24).frame(width: 570, height: 480)
            .background(SaytuckTheme.canvas).foregroundStyle(SaytuckTheme.ink)
    }

    private func searchSavedSources() {
        presentation.libraryMatches = assistant.searchLibrary(presentation.libraryQuery)
        presentation.librarySearched = true
    }

    private func stage(_ prompt: String) {
        if voice.isActive { state.stopVoiceConversation("Voice stopped while you write a question.") }
        let existing = assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !existing.hasPrefix(prompt) else { return }
        assistant.draft = existing.isEmpty ? prompt : "\(prompt)\n\nMy input:\n\(existing)"
        questionFocused = true
    }

    private func requestNewConversation() {
        guard !assistant.isReplying, !state.captureBusy else { return }
        if !assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || assistant.attachedContext != nil {
            presentation.confirmNewConversation = true
        } else {
            startNewConversation()
        }
    }

    private func startNewConversation() {
        guard !assistant.isReplying, !state.captureBusy, !voice.isActive else { return }
        assistant.newConversation()
        state.yapMode = false
        questionFocused = true
        state.refreshHistory()
    }

    private func applyCompanionAction() {
        guard let action = state.companionAction else { return }
        state.companionAction = nil
        switch action {
        case .talk: state.yapMode = false
        case .yap: state.yapMode = true
        case .teach: presentation.guide = .teach
        }
    }

    private var hasDraftChanges: Bool {
        presentation.editedDraft.map { presentation.editedText != $0 } ?? false
    }

    private func requestCloseDraft() {
        if hasDraftChanges { presentation.confirmCloseDraft = true }
        else { presentation.editedDraft = nil }
    }

    private func saveReviewedDraft() {
        if assistant.saveDraft(presentation.editedText, original: presentation.editedDraft,
                               replyID: presentation.replyID, reviewedAgainstSource: presentation.checkedSource,
                               source: presentation.source) {
            if presentation.keepReviewedVersion, let replyID = presentation.replyID,
               !assistant.keepReviewedVersion(presentation.editedText, replyID: replyID) { return }
            state.refreshHistory()
            presentation.editedDraft = nil
        }
    }

    private func review(_ text: String, replyID: UUID? = nil, source: AssistantContext? = nil) {
        if voice.isActive { state.stopVoiceConversation("Voice stopped while you review this draft.") }
        presentation.confirmCloseDraft = false
        presentation.replyID = replyID
        presentation.source = source ?? replyID.flatMap { assistant.source(forReply: $0) }
        presentation.editedText = text
        presentation.checkedSource = false
        presentation.keepReviewedVersion = false
        presentation.editedDraft = text
    }

    private func attachFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .init(filenameExtension: "md") ?? .plainText]
        panel.allowsMultipleSelection = false
        panel.prompt = "Attach"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        assistant.attachFile(url)
    }
}

