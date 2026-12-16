import AppKit
import Speech
import SwiftUI

struct SaytuckMenu: View {
    @ObservedObject var state: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Open br0") {
            Br0AppDelegate.prepareUserWorkspace()
            openWindow(id: "workspace")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Open workspace") {
            Br0AppDelegate.prepareUserWorkspace()
            state.compactWorkspace = false
            openWindow(id: "workspace")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Find saved work…") { state.openRecall() }
        Button("Voice and call setup…") {
            Br0AppDelegate.prepareUserWorkspace()
            openWindow(id: "workspace")
            NSApp.activate(ignoringOtherApps: true)
            state.showingSetup = true
        }
        Toggle("Keep br0 at the notch", isOn: $state.showIdleNotch)
        Button("Open notch controls") {
            let settings = openSettings
            state.openSettingsWindow = { settings() }
            state.openNotchControls()
        }
        .disabled(state.captureBusy)
        Button("Show today’s brief") { state.showMorningBrief() }
        Button("Open an app…") {
            if let app = AppPicker.choose(), !NSWorkspace.shared.open(app) { state.status = "Couldn’t open the app." }
        }
        Button(state.isCompanionPanelVisible ? "Hide br0 panel" : "Show br0 panel") { [state] in
            if state.isCompanionPanelVisible {
                state.companionPanel.hide()
                state.isCompanionPanelVisible = false
            } else {
                let open = openWindow
                state.companionPanel.show(onAction: { [weak state] action in
                    state?.openWorkspace = { open(id: "workspace") }
                    state?.openCompanion(action, speak: action == .talk)
                }, onClose: { [weak state] in
                    state?.isCompanionPanelVisible = false
                })
                state.isCompanionPanelVisible = state.companionPanel.isVisible
            }
        }
        Button("Ask About Selected Text") {
            state.askAboutSelectedText()
            openWindow(id: "workspace")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        Button(state.isRecordingQuestion ? "Finish Question" : state.isRecording ? "Stop Dictation" : "Start Dictation") { state.toggleRecording() }
            .disabled(!state.isRecording && state.captureBusy)
        Button("Copy Latest Output") { state.copyText(state.lastOutput) }
            .disabled(state.lastOutput.isEmpty)
        Button("Quit br0") { NSApp.terminate(nil) }
    }
}

struct SaytuckMainWindow: View {
    @ObservedObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @StateObject private var navigation = WorkspaceNavigation()
    @StateObject private var assistantPresentation = AssistantView.Presentation()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @MainActor
    private final class WorkspaceNavigation: ObservableObject {
        @Published var section: Section = .today
        @Published var selection: URL?
        @Published var query = ""
        @Published var followUpFilter = FollowUpListView.Filter.needsReview
        @Published var followUpSelection: String?
        @Published var pendingFollowUp: ActionRecord?
    }

    private enum Section: String, CaseIterable, Identifiable {
        case today = "Today", meetings = "Meetings", dictionary = "Dictionary"
        case assistant = "Talk", dictation = "Dictation", followUps = "Follow-ups", library = "History"
        var id: Self { self }
        var icon: String {
            switch self {
            case .today: "calendar"
            case .dictionary: "text.book.closed"
            case .assistant: "bubble.left"
            case .dictation: "waveform"
            case .meetings: "person.2"
            case .followUps: "checklist"
            case .library: "clock.arrow.circlepath"
            }
        }
    }

    var body: some View {
        Group {
            if state.compactWorkspace {
                CompactControlView(state: state)
                    .frame(minWidth: 380, idealWidth: 460, maxWidth: 600,
                           minHeight: 420, idealHeight: 510, maxHeight: 620)
                    .background(SaytuckTheme.companionCanvas)
            } else {
                workspace.frame(minWidth: 660, minHeight: 480)
            }
        }
        .background(WorkspaceWindowSizing(compact: state.compactWorkspace))
        .sheet(isPresented: $state.showingSetup) { CompanionSetupView(state: state) }
        .sheet(isPresented: $state.showingRecall) {
            RecallView(state: state, assistant: state.assistant)
        }
        .onAppear {
            let open = openWindow
            state.openWorkspace = { open(id: "workspace") }
            Br0AppDelegate.reopenWorkspace = { open(id: "workspace") }
            let settings = openSettings
            state.openSettingsWindow = { settings() }
            state.refreshPermissions()
            state.refreshHistory()
            if state.companionAction != nil { navigation.section = .assistant }
            DispatchQueue.main.async { Br0AppDelegate.hideInitialWorkspaceIfNeeded() }
        }
        .onChange(of: state.askSelectionRequest) { _, _ in navigation.section = .assistant }
        .onChange(of: state.assistant.dataResetID) { _, _ in
            assistantPresentation.reset()
            state.yapMode = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { state.refreshPermissions(); state.refreshHistory() }
        }
    }

    private var workspace: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().interpolation(.high).frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                    Text("br0").font(SaytuckTheme.heading(27))
                }
                    .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 24)
                Button { state.openRecall() } label: {
                    Label("Find saved work", systemImage: "magnifyingglass")
                        .font(SaytuckTheme.choice(selected: true)).padding(.horizontal, 12)
                        .frame(minHeight: 32)
                }.buttonStyle(.plain).keyboardShortcut("k", modifiers: .command)
                ForEach([Section.today, .assistant, .meetings, .followUps, .dictionary, .dictation, .library]) { item in
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { navigation.section = item }
                    } label: {
                        HStack {
                            Label(item.rawValue, systemImage: item.icon)
                            Spacer(minLength: 0)
                        }
                            .font(SaytuckTheme.choice(selected: navigation.section == item))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 11)
                            .foregroundStyle(navigation.section == item ? SaytuckTheme.accent : SaytuckTheme.ink)
                            .background(navigation.section == item ? SaytuckTheme.accent.opacity(0.10) : .clear, in: RoundedRectangle(cornerRadius: SaytuckTheme.radiusControl))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(navigation.section == item ? .isSelected : [])
                }
                Menu {
                    Button("Guide me") { state.requestCompanion(.teach) }
                    Button("Today’s brief") { state.showMorningBrief() }
                    Button("Voice and call setup…") { state.showingSetup = true }
                    Button("Dictation") { navigation.section = .dictation }
                    Button("History") { navigation.section = .library }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                        .font(SaytuckTheme.choice())
                        .foregroundStyle(SaytuckTheme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 11)
                }
                .menuStyle(.borderlessButton)
                Spacer()
                Button { state.compactWorkspace = true } label: {
                    Label("Compact view", systemImage: "rectangle.compress.vertical")
                        .font(SaytuckTheme.choice())
                }.buttonStyle(.plain).padding(.horizontal, 12)
                SettingsLink { Label("Settings", systemImage: "gearshape").font(SaytuckTheme.choice()) }
                    .buttonStyle(.plain)
                    .padding(12)
            }
            .padding(14)
            .background(SaytuckTheme.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 205, max: 240)
        } detail: {
            Group {
                if navigation.section == .today {
                    TodayDashboardView(state: state,
                                       openMeetings: { navigation.section = .meetings },
                                       openTalk: { navigation.section = .assistant })
                } else if navigation.section == .assistant {
                    AssistantView(state: state, assistant: state.assistant, presentation: assistantPresentation)
                } else if navigation.section == .dictionary {
                    SpeechDictionaryView(state: state)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                        Text(navigation.section.rawValue).font(SaytuckTheme.heading(32))
                            .accessibilityAddTraits(.isHeader)
                    switch navigation.section {
                    case .assistant: EmptyView()
                    case .today: EmptyView()
                    case .dictionary: EmptyView()
                    case .dictation: dictation
                    case .meetings: meetings
                    case .followUps: followUps
                    case .library: history
                    }
                        }
                        .padding(28)
                        .frame(maxWidth: 820, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .background(SaytuckTheme.canvas)
            .safeAreaInset(edge: .bottom) {
                if navigation.section != .today {
                    HStack {
                        Image(systemName: state.isRecording || state.meetingActive || state.systemAudioActive ? "record.circle.fill" : "info.circle")
                        Text(state.status).lineLimit(2).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true).help(state.status)
                        Spacer()
                        if state.isProcessing || state.systemAudioChanging { ProgressView().controlSize(.small) }
                    }
                    .font(.callout)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(SaytuckTheme.surface)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .foregroundStyle(SaytuckTheme.ink)
        .confirmationDialog("Replace your unfinished question?", isPresented: Binding(
            get: { navigation.pendingFollowUp != nil },
            set: { if !$0 { navigation.pendingFollowUp = nil } }
        ), titleVisibility: .visible) {
            if let record = navigation.pendingFollowUp {
                Button("Replace with follow-up draft") { stageFollowUp(record) }
            }
            Button("Cancel", role: .cancel) { navigation.pendingFollowUp = nil }
        } message: {
            Text("The follow-up and its source will be prepared in Talk for you to review.")
        }
    }

    private var followUps: some View {
        FollowUpListView(state: state, assistant: state.assistant,
                         filter: $navigation.followUpFilter, selection: $navigation.followUpSelection,
                         draft: requestFollowUpDraft) { source in
            navigation.query = ""
            navigation.selection = source
            navigation.section = .library
        }
    }

    private func requestFollowUpDraft(_ record: ActionRecord) {
        if state.voiceConversation.isActive { state.stopVoiceConversation("Voice stopped while you work on a follow-up.") }
        guard !state.assistant.isReplying, let evidence = record.evidence,
              !evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let unfinished = state.assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if state.assistant.attachedContext != nil || (!unfinished.isEmpty && unfinished != followUpPrompt(record)) {
            navigation.pendingFollowUp = record
        } else {
            stageFollowUp(record)
        }
    }

    private func stageFollowUp(_ record: ActionRecord) {
        if state.voiceConversation.isActive { state.stopVoiceConversation("Voice stopped while you work on a follow-up.") }
        navigation.pendingFollowUp = nil
        guard !state.assistant.isReplying, let evidence = record.evidence,
              !evidence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        state.assistant.attach(label: "Follow-up source", text: evidence)
        state.assistant.draft = followUpPrompt(record)
        navigation.section = .assistant
    }

    private func followUpPrompt(_ record: ActionRecord) -> String {
        "Write a short follow-up email with a subject and body in my voice. Topic: \(record.task)\nSeparate requests from commitments. Leave unconfirmed owners and dates open. Use only the attached evidence and my additions."
    }

    private var dictation: some View {
        Group {
            HStack(spacing: 16) {
                Image(systemName: state.isRecording ? "waveform.circle.fill" : "waveform.badge.mic")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(Color.saytuckAccent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your words, your way").font(SaytuckTheme.heading(23))
                    Text("Speak a message or idea. Review the original anytime.")
                        .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                }
                Spacer()
                if state.lastOutput.isEmpty && !state.captureBusy {
                    Button("Try a Sample") { state.showSampleDictation() }
                }
            }
            .padding(.vertical, 4)
            if !state.microphoneAuthorized || !state.speechAuthorized || !state.accessibilityAuthorized {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Set up dictation").font(SaytuckTheme.section())
                    permission("Microphone", granted: state.microphoneAuthorized) { Task { await state.requestMicrophonePermission() } }
                    HStack {
                        Label("Speech Model", systemImage: state.speechAuthorized ? "checkmark.circle" : "circle")
                        Spacer()
                        SpeechSetupControl(state: state)
                    }
                    permission("Accessibility (optional)", granted: state.accessibilityAuthorized) { state.requestAccessibilityPermission() }
                }
                .padding(12)
                .background(SaytuckTheme.source.opacity(0.5), in: RoundedRectangle(cornerRadius: SaytuckTheme.radiusCard))
            }
            Picker("Writing mode", selection: $state.mode) {
                ForEach(WritingMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(state.captureBusy)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    dictationRecordingActions
                    Button("Transcribe Audio File…") { state.transcribeFile() }.disabled(state.captureBusy).fixedSize()
                }
                VStack(alignment: .leading, spacing: 12) {
                    dictationRecordingActions
                    Button("Transcribe Audio File…") { state.transcribeFile() }.disabled(state.captureBusy)
                }
            }
            Text(state.voiceShortcutsEnabled
                 ? "Hold Right Control to dictate. Release to transcribe. Accessibility allows typing in other apps."
                 : "Use Start Dictation to capture a note. Voice shortcuts are off.")
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
            if state.isRecording { ProgressView(value: state.audioLevel).accessibilityLabel("Microphone level") }
            if !state.lastOutput.isEmpty {
                output("Output", text: state.lastOutput)
                if state.lastTranscript != state.lastOutput {
                    DisclosureGroup("Original transcript") { output("Transcript", text: state.lastTranscript) }
                }
                Button("Ask About This") {
                    askAbout("Latest dictation", text: state.lastTranscript.isEmpty ? state.lastOutput : state.lastTranscript)
                }.disabled(state.assistant.isReplying)
            }
        }
    }

    private var dictationRecordingActions: some View {
        HStack(spacing: 12) {
            Button { state.toggleRecording() } label: {
                Label(state.isRecording ? "Finish Dictation" : "Start Dictation", systemImage: state.isRecording ? "stop.fill" : "mic.fill")
            }
            .buttonStyle(SaytuckPrimaryButton()).fixedSize()
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(!state.isRecording && state.captureBusy)
            if state.isRecording { Button("Cancel") { state.cancelRecording() } }
        }
    }

    private var meetings: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Calls and meetings").font(SaytuckTheme.heading(22))
                CallLauncher()
                Text("Join first. With everyone’s permission, record calls routed through this Mac. Other apps’ audio may be included. Notes appear after you stop.")
                    .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                HStack {
                    Toggle("Keep audio after transcription", isOn: $state.keepCallAudio)
                        .disabled(state.captureBusy)
                    Spacer()
                    Button("Recordings") { state.showRecordings() }
                    Button("Permissions…") { state.showingSetup = true }
                }
                HStack(spacing: 8) {
                    meetingRecordingAction
                    Menu("Recording options") {
                        if state.canRecordBothSources {
                            Button("Record Mac audio only…") { state.toggleSystemAudio() }.disabled(state.captureBusy)
                        }
                        Button("Record microphone only…") { state.toggleMeeting() }.disabled(state.captureBusy)
                        Button("Make notes from an audio file…") { state.transcribeFile(asMeeting: true) }.disabled(state.captureBusy)
                    }
                    .fixedSize()
                    Spacer(minLength: 0)
                }
            }

            if state.meetingActive || state.systemAudioActive || state.isProcessing {
                HStack(spacing: 12) {
                    Image(systemName: "waveform")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(state.isProcessing ? SaytuckTheme.companionSignal : SaytuckTheme.accent)
                        .symbolEffect(.pulse, options: .repeating, isActive: state.meetingActive || state.systemAudioActive)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(state.isProcessing ? "Transcribing on this Mac" : "Recording locally")
                            .font(.system(size: 14, weight: .medium))
                        Text(state.isProcessing
                             ? "Your original audio is kept safe until processing finishes."
                             : (state.recordingBothSources ? "Microphone + Mac audio" : state.meetingActive ? "Microphone" : "Mac audio"))
                            .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    }
                    Spacer(minLength: 8)
                    if !state.isProcessing {
                        ProgressView(value: state.audioLevel)
                            .frame(width: 72)
                            .accessibilityLabel("Recording audio level")
                    }
                }
                .padding(16)
                .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .combine)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").accessibilityHidden(true)
                    Text(state.canRecordBothSources
                         ? "Record your mic and Mac audio together. br0 will ask before recording."
                         : "Record Mac audio or choose microphone-only capture in Recording options. br0 asks first.")
                }
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
            }

            if state.showSystemAudioPermissionHelp {
                Button("Open System Audio Settings") { state.openSystemAudioSettings() }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Coming up").font(SaytuckTheme.heading(18))
                    Spacer()
                    Button("Refresh") { state.checkMeetings() }
                        .buttonStyle(.plain).foregroundStyle(SaytuckTheme.companionSignal)
                }
                if state.calendarMeetings.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar").foregroundStyle(SaytuckTheme.companionSignal)
                        Text(state.calendarSnapshotReady
                             ? "No meetings in the next 24 hours."
                             : "Refresh to check Calendar and load upcoming meetings.")
                            .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                } else {
                    VStack(spacing: 0) {
                        ForEach(state.calendarMeetings.prefix(5)) { meeting in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(meeting.title).fontWeight(.medium).lineLimit(1).help(meeting.title)
                                    Text(meeting.start.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                                }
                                Spacer(minLength: 8)
                                if let joinURL = meeting.joinURL {
                                    Button("Join") { state.openMeeting(meeting) }
                                        .buttonStyle(.bordered).controlSize(.small)
                                        .help("Open meeting link: \(joinURL.host ?? meeting.title)")
                                }
                                Menu {
                                    if state.scheduledMeetingID == meeting.id {
                                        Button("Stop scheduled recording") { state.cancelArmedMeeting(meeting) }
                                    } else if state.armedMeetingIDs.contains(meeting.id) {
                                        Button("Cancel armed recording") { state.cancelArmedMeeting(meeting) }
                                    } else {
                                        Button("Ask before recording this event…") { state.armMeeting(meeting) }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .menuStyle(.borderlessButton)
                                .accessibilityLabel("Meeting options for \(meeting.title)")
                                .help("Recording reminder options")
                                if state.armedMeetingIDs.contains(meeting.id) {
                                    Image(systemName: "bell.badge.fill")
                                        .foregroundStyle(SaytuckTheme.companionSignal)
                                        .accessibilityLabel("Recording reminder armed")
                                }
                            }
                            .padding(.vertical, 12)
                            .overlay(alignment: .bottom) { SaytuckTheme.line.frame(height: 1) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                    if !state.armedMeetingIDs.isEmpty || state.scheduledMeetingTitle != nil {
                        Toggle("Meeting reminders are on", isOn: $state.meetingAssistEnabled)
                            .toggleStyle(.checkbox)
                        Text("br0 asks again before each recording. Keep br0 open for reminders.")
                            .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Meeting copilot", isOn: $state.meetingCopilotEnabled)
                            .toggleStyle(.checkbox)
                        Text("During a Mac audio recording, suggests a reply on the notch from the call on this Mac only. Nothing is spoken or sent. Microphone-only meetings stay unaffected.")
                            .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                        TextField("Your name in meetings (optional)", text: $state.copilotUserName)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Your name in meetings")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Your notes").font(SaytuckTheme.heading(18))
                TextEditor(text: $state.meetingScratchpad)
                    .font(.body)
                    .frame(height: 84)
                    .padding(8)
                    .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Your meeting notes")
                    .disabled(state.isProcessing)
                if state.meetingScratchpad.count > 16_000 {
                    Text("The first 16,000 characters stay between launches. Save the full note to History before closing.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
                HStack {
                    Button("Ask about these notes") {
                        askAbout("My meeting notes", text: state.meetingScratchpad,
                                 prompt: "Suggest a useful next question based on these notes. Keep it short and point to the detail that prompted it.")
                    }
                    .disabled(state.assistant.isReplying || state.meetingScratchpad.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Spacer(minLength: 8)
                    Button("Save note") { state.savePersonalMeetingNote() }
                        .disabled(state.isProcessing || state.meetingScratchpad.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.font(.callout)
            }

            if !state.meetingNotes.isEmpty {
                output("Meeting notes + source transcript", text: state.meetingNotes)
                Button("Draft a follow-up") {
                    askAbout("Meeting notes", text: state.meetingNotes, prompt: "Draft a short follow-up I can send. Use these notes to distinguish requests from agreed commitments.")
                }
                .disabled(state.assistant.isReplying)
            }
            if !state.pendingActions.isEmpty {
                let candidateIDs = Set(state.pendingActions.map { $0.id.uuidString })
                let saved = state.followUps.filter { candidateIDs.contains($0.id) }
                if let first = saved.first {
                    HStack {
                        Text("\(saved.count) follow-ups from this meeting")
                            .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                        Spacer(minLength: 10)
                        Button("Review follow-ups") {
                            switch first.state {
                            case .identified: navigation.followUpFilter = .needsReview
                            case .tracked: navigation.followUpFilter = .tracked
                            case .done: navigation.followUpFilter = .completed
                            }
                            navigation.followUpSelection = first.id
                            navigation.section = .followUps
                        }
                    }
                } else {
                    Text("Follow-up candidates appear after this meeting is saved.")
                        .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16),
                   value: state.meetingActive || state.systemAudioActive || state.isProcessing)
    }

    private var meetingRecordingAction: some View {
        Button(meetingRecordLabel) {
            if state.meetingActive { state.toggleMeeting() }
            else { state.toggleSystemAudio(includeMicrophone: state.canRecordBothSources) }
        }
        .buttonStyle(SaytuckPrimaryButton()).fixedSize()
        .disabled(state.systemAudioChanging || (!state.systemAudioActive && !state.meetingActive && state.captureBusy))
    }

    private var meetingRecordLabel: String {
        if state.meetingActive { return "Finish microphone recording" }
        if state.systemAudioActive { return state.recordingBothSources ? "Finish meeting recording" : "Finish Mac audio" }
        return state.canRecordBothSources ? "Record meeting…" : "Record Mac audio…"
    }

    private var history: some View {
        Group {
            TextField("Search saved transcripts and notes", text: $navigation.query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Search History")
            let files = state.history.filter { state.historyMatches($0, query: navigation.query) }
            if files.isEmpty { Text(navigation.query.isEmpty ? "Saved conversations, dictation and meeting notes appear here." : "No matching entries. Try a different word or clear the search.").foregroundStyle(SaytuckTheme.secondary) }
            ForEach(files, id: \.self) { url in
                Button {
                    navigation.selection = navigation.selection == url ? nil : url
                } label: {
                    HStack {
                        Label(state.historyLabel(url), systemImage: "doc.text")
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: navigation.selection == url ? "chevron.down" : "chevron.right")
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                    .accessibilityValue(navigation.selection == url ? "Expanded" : "Collapsed")
                    .help(state.historyLabel(url))
                    .padding(12)
                    .background(navigation.selection == url ? SaytuckTheme.source : SaytuckTheme.surface,
                                in: RoundedRectangle(cornerRadius: 10))
                if navigation.selection == url, let text = state.historyText(url) {
                    output("Saved entry", text: text)
                    Button("Ask About This") { askAbout(state.historyLabel(url), text: text) }
                        .disabled(state.assistant.isReplying)
                }
            }
            if !state.recoveryFiles.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Recordings available to retry").font(SaytuckTheme.section())
                    ForEach(state.recoveryFiles, id: \.self) { url in
                        HStack {
                            Text(state.historyLabel(url))
                                .lineLimit(2).help(state.historyLabel(url))
                            Spacer()
                            Button("Retry Transcription") { state.retryRecording(url) }.disabled(state.captureBusy).fixedSize()
                        }
                    }
                }
                .padding(12)
                .background(SaytuckTheme.source.opacity(0.5), in: RoundedRectangle(cornerRadius: SaytuckTheme.radiusCard))
            }
        }
    }

    private func permission(_ name: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Label(name, systemImage: granted ? "checkmark.circle" : "circle")
            Spacer()
            if !granted { Button("Enable", action: action).accessibilityLabel("Enable \(name)") }
        }
    }

    private func askAbout(_ source: String, text: String, prompt: String = "") {
        if state.voiceConversation.isActive { state.stopVoiceConversation("Voice stopped while you choose another source.") }
        guard !state.assistant.isReplying else { return }
        guard state.assistant.attachedContext == nil else {
            state.status = "Your current source was kept. Remove it in Talk before choosing another."
            navigation.section = .assistant
            return
        }
        state.assistant.attach(label: source, text: text)
        if state.assistant.draft.isEmpty { state.assistant.draft = prompt }
        navigation.section = .assistant
    }

    private func output(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(SaytuckTheme.choice(selected: true))
                Spacer()
                Button("Copy") { state.copyText(text) }.accessibilityLabel("Copy \(title)")
            }
            Text(text).font(SaytuckTheme.reading()).lineSpacing(4).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(SaytuckTheme.source.opacity(0.5), in: RoundedRectangle(cornerRadius: SaytuckTheme.radiusCard))
        .overlay {
            RoundedRectangle(cornerRadius: SaytuckTheme.radiusCard)
                .strokeBorder(SaytuckTheme.line, lineWidth: 1).allowsHitTesting(false)
        }
    }
}

/// The first window is a small control surface for the two jobs br0 should do
/// fastest: dictate at the cursor or capture a meeting with a visible action.
private struct CompactControlView: View {
    @ObservedObject var state: AppState
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var recordingMeeting: Bool { state.meetingActive || state.systemAudioActive }

    private var needsVoice: Bool { !state.microphoneAuthorized || !state.speechAuthorized }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    voiceControl
                    meetingControl
                    recentWork
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
            }
            footer
        }
        .foregroundStyle(SaytuckTheme.ink)
        .background(SaytuckTheme.companionCanvas)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: state.isRecording || recordingMeeting || state.isProcessing)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high).frame(width: 27, height: 27)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("br0").font(SaytuckTheme.heading(21))
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(SaytuckTheme.secondary)
            }
            Spacer()
            Button { state.openRecall() } label: {
                Image(systemName: "magnifyingglass").frame(width: 40, height: 40)
            }.buttonStyle(CompanionIconStyle()).accessibilityLabel("Find saved work")
                .help("Find saved work").keyboardShortcut("k", modifiers: .command)
            Button { state.showingSetup = true } label: {
                Image(systemName: "checklist").frame(width: 40, height: 40)
            }.buttonStyle(CompanionIconStyle()).accessibilityLabel("Voice and call setup")
                .help("Voice and call setup")
            Button { openSettings() } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CompanionIconStyle())
            .accessibilityLabel("Settings")
            .help("Settings")
            Button {
                state.compactWorkspace = false
            } label: {
                Image(systemName: "rectangle.expand.vertical")
                    .font(.system(size: 15, weight: .regular))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CompanionIconStyle())
            .accessibilityLabel("Open full workspace")
            .help("Open full workspace")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(SaytuckTheme.companionHeader)
    }

    private var voiceControl: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.isRecording ? "Listening" : "Voice typing")
                    .font(SaytuckTheme.heading(19))
                Spacer()
                if state.isRecording {
                    Label("On", systemImage: "waveform")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SaytuckTheme.accent)
                }
            }
            Text(state.isRecording ? "Finish to transcribe, or press Escape to cancel."
                 : needsVoice ? "Set up your microphone and local speech recognition."
                 : state.voiceShortcutsEnabled && state.accessibilityAuthorized
                    ? "Use the shortcut in another app to type there. Start here to capture a note."
                    : "Speak a note, then review or copy the transcript.")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(SaytuckTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                if !state.isRecording && needsVoice { state.showingSetup = true }
                else { state.toggleRecording() }
            } label: {
                Label(state.isRecording ? "Finish" : needsVoice ? "Set up voice" : "Start voice typing",
                      systemImage: state.isRecording ? "stop.fill" : "waveform")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SaytuckPrimaryButton())
            .disabled(!state.isRecording && state.captureBusy)
            HStack(spacing: 8) {
                if !state.voiceShortcutsEnabled {
                    Button("Voice shortcuts are off…") { state.showingSetup = true }.buttonStyle(.link)
                } else if state.accessibilityAuthorized {
                    Image(systemName: "keyboard")
                    Text(state.commandVoiceShortcut ? "Double-tap Command or hold Right Control" : "Hold Right Control to dictate")
                } else {
                    Button("Enable typing in other apps…") { state.showingSetup = true }.buttonStyle(.link)
                }
                Spacer()
                Picker("Style", selection: $state.mode) {
                    ForEach(WritingMode.allCases) { mode in Text(mode.label).tag(mode) }
                }.labelsHidden().fixedSize().disabled(state.captureBusy)
            }
            .font(.system(size: 11, weight: .regular))
            .foregroundStyle(SaytuckTheme.secondary)
        }
        .padding(16)
        .background(SaytuckTheme.companionInset, in: RoundedRectangle(cornerRadius: 14))
    }

    private var meetingControl: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .foregroundStyle(SaytuckTheme.companionSignal)
                Text("Next meeting").font(.system(size: 14, weight: .medium))
                Spacer()
                Button(state.calendarSnapshotReady ? "Refresh" : "Connect") { state.checkMeetings() }
                    .font(.system(size: 12, weight: .medium))
                    .buttonStyle(.plain).foregroundStyle(SaytuckTheme.companionSignal)
            }
            if let meeting = state.calendarMeetings.first {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(meeting.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Text(meeting.start.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 12, weight: .regular).monospacedDigit())
                            .foregroundStyle(SaytuckTheme.secondary)
                    }
                    Spacer(minLength: 4)
                    if meeting.joinURL != nil {
                        Button("Join") { state.openMeeting(meeting) }
                            .buttonStyle(SaytuckPrimaryButton())
                            .controlSize(.small)
                    }
                }
            } else {
                Text(state.calendarSnapshotReady ? "Nothing coming up" : "Calendar not connected")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(SaytuckTheme.secondary)
            }
            Button {
                if state.meetingActive { state.toggleMeeting() }
                else if state.systemAudioActive { state.toggleSystemAudio() }
                else { state.toggleSystemAudio(includeMicrophone: state.canRecordBothSources) }
            } label: {
                Label(recordingMeeting ? "Stop recording" : state.canRecordBothSources ? "Record a call or meeting…" : "Record Mac audio…",
                      systemImage: recordingMeeting ? "stop.fill" : "record.circle")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(recordingMeeting ? SaytuckTheme.accent : SaytuckTheme.ink)
            .frame(minHeight: 40)
            .disabled(!recordingMeeting && state.captureBusy)
            .accessibilityHint("Recording starts only when you choose this control and remains visible while active.")
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var recentWork: some View {
        if state.isProcessing && !state.partialTranscript.isEmpty {
            Text("Transcribing…").font(.callout).foregroundStyle(SaytuckTheme.secondary)
            Text(state.partialTranscript).lineLimit(4).truncationMode(.head)
        } else if let recent = state.recentCapture {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(recent.kind.rawValue)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Button { state.copyText(recent.copyText) } label: {
                        Image(systemName: "doc.on.doc")
                            .frame(width: 36, height: 36).contentShape(Rectangle())
                    }
                    .buttonStyle(CompanionIconStyle())
                    .accessibilityLabel("Copy \(recent.kind.rawValue)")
                }
                Text(recent.preview).font(.system(size: 13)).lineSpacing(3).lineLimit(4)
                    .textSelection(.enabled)
            }
            .padding(14)
            .background(SaytuckTheme.companionInset, in: RoundedRectangle(cornerRadius: 12))
        } else {
            HStack(spacing: 10) {
                Image(systemName: "text.alignleft")
                    .foregroundStyle(SaytuckTheme.companionSignal)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Recent transcript")
                        .font(.system(size: 13, weight: .medium))
                    Text("Your last capture will be ready here to reuse.")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(SaytuckTheme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: state.captureBusy ? "waveform" : "lock.fill")
                .foregroundStyle(state.captureBusy ? SaytuckTheme.accent : SaytuckTheme.companionSignal)
            Text(state.status == "Ready" ? "On this Mac" : state.status)
                .lineLimit(2).help(state.status).font(.system(size: 11, weight: .regular))
                .foregroundStyle(SaytuckTheme.secondary)
            Spacer(minLength: 4)
            Button("Today") { state.showMorningBrief() }.buttonStyle(.plain)
            Button("Guide") { state.requestCompanion(.teach) }.buttonStyle(.plain)
            Button("Talk") {
                state.compactWorkspace = false
                state.requestCompanion(.talk)
            }
            .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
            .foregroundStyle(SaytuckTheme.companionSignal)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(SaytuckTheme.companionHeader)
    }
}
