import SwiftUI
import Speech
import AppKit

struct SettingsView: View {
    @ObservedObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            AssistantSettingsView(assistant: state.assistant)
            WritingStyleSettings(assistant: state.assistant)
            WritingExamplesSettings(assistant: state.assistant)
            Section("Dictation") {
                Picker("Writing mode", selection: $state.mode) {
                    ForEach(WritingMode.allCases) { Text($0.label).tag($0) }
                }
                let locales = Set(SFSpeechRecognizer.supportedLocales().map(\.identifier))
                    .union([state.localeIdentifier]).sorted()
                Picker("Speech language", selection: $state.localeIdentifier) {
                    ForEach(locales, id: \.self) { identifier in
                        Text(Locale.current.localizedString(forIdentifier: identifier) ?? identifier).tag(identifier)
                    }
                }
                .disabled(state.captureBusy)
                Text("Recognition uses the selected language model on this Mac.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                Toggle("Voice shortcuts", isOn: $state.voiceShortcutsEnabled)
                    .disabled(state.captureBusy)
                if state.voiceShortcutsEnabled {
                    Toggle("Also use Command for dictation", isOn: $state.commandVoiceShortcut)
                        .disabled(state.captureBusy)
                    Text(state.commandVoiceShortcut
                         ? "Hold Right Control or double-tap the same Command key to dictate. Tap Command once to finish, or hold it for two seconds and release to finish."
                         : "Hold Right Control to dictate. Release to finish.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    Text("Escape cancels. Accessibility allows shortcuts and insertion in other apps.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                } else {
                    Text("br0 ignores Command and Right Control. Use the voice button to dictate.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
            }
            Section("Permissions") {
                permission("Microphone", granted: state.microphoneAuthorized) { Task { await state.requestMicrophonePermission() } }
                LabeledContent("Speech Model") { SpeechSetupControl(state: state) }
                permission("Accessibility", granted: state.accessibilityAuthorized) { state.requestAccessibilityPermission() }
                permission("Screen & System Audio", granted: state.screenCaptureAuthorized) { state.requestMacAudioAccess() }
                if !state.accessibilityAuthorized {
                    Button("Open \(state.controlPaneName)") { state.openAccessibilitySettings() }
                    Button("Reveal this copy of br0") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                }
            }
            Section("Words you say") {
                TextEditor(text: $state.speechVocabulary)
                    .frame(minHeight: 88)
                    .accessibilityLabel("Speech vocabulary, one phrase per line")
                HStack {
                    Text("\(SpeechVocabulary.phrases(from: state.speechVocabulary).count) of \(SpeechVocabulary.limit) phrases")
                        .monospacedDigit()
                    Spacer()
                    Button("Add casual examples") { state.addCasualVocabulary() }
                }.font(.caption)
                Text("Add names, slang or short phrases, one per line. macOS gives these words more weight during on-device transcription.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            Section("Notch") {
                Toggle("Enable br0 at the notch", isOn: $state.showIdleNotch)
                Toggle("Show on hover", isOn: $state.notchOpensOnHover)
                Text("On Macs with a camera cutout, br0 stays hidden until you hover or a br0 notification arrives.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                Toggle("Play a sound when text is ready", isOn: $state.playSoundCues)
                Picker("Position", selection: $state.notchPlacement) {
                    ForEach(NotchOverlay.Placement.allCases) { Text($0.label).tag($0) }
                }
                if state.notchCalendarEnabled && state.notchCalendarAuthorized {
                    Toggle("Show upcoming Calendar events", isOn: $state.notchCalendarEnabled)
                } else {
                    Button("Connect Calendar") { state.connectNotchCalendar() }
                }
                Picker("Media player", selection: $state.notchMediaPlayer) {
                    ForEach(NotchMediaPlayer.allCases) { Text($0.title).tag($0) }
                }
                if state.notchMediaPlayer != .off {
                    Button(state.notchMediaPlayer == .system ? "Refresh playback" : "Connect playback") { state.connectNotchPlayback() }
                    if state.notchMediaPlayer != .system {
                        Button("Open Automation settings") { state.openNotchPlaybackSettings() }
                    }
                    Text(state.notchPlaybackStatus.isEmpty ? (state.notchMediaPlayer == .system ? "Follows the active macOS Now Playing app. Some players do not provide metadata or shuffle." : "Open the player, then connect with macOS Automation.") : state.notchPlaybackStatus)
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
                Toggle("Keep the last 10 copied texts", isOn: $state.notchClipboardEnabled)
                Text("Starts with your next copy. Recent history stays in memory. Star up to 10 clips to save them on this Mac. Favorites stay available when recent capture is off. Copies marked private by their app are skipped.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                if state.notchClipboardEnabled {
                    Button("Clear clipboard history") { state.clearNotchClipboard() }
                }
                Toggle("Ask to record when a meeting starts", isOn: $state.meetingRemindersEnabled)
                Text("Uses your connected Calendar. br0 asks before recording microphone and Mac audio. It does not add a bot to the call.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                Toggle("Proactive suggestions", isOn: $state.proactiveEnabled)
                Text("Off by default. When on, br0 may speak up once shortly before a meeting. It never records, sends, or reads other apps by itself.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                if state.proactiveEnabled {
                    Toggle("Meeting starting soon", isOn: $state.proactiveMeetingEnabled)
                }
            }
            WingLookSettings(look: $state.wingLook)
            Section("Morning, bro") {
                StartupSettings(service: state.startup)
                Toggle("Show my morning check-in", isOn: $state.morningBriefEnabled)
                HStack {
                    Picker("Hour", selection: $state.morningBriefHour) {
                        ForEach(0..<12, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }
                    Picker("Minute", selection: $state.morningBriefMinute) {
                        ForEach(0..<60, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }
                    Text("AM")
                }
                Button("Show today’s brief") { state.showMorningBrief() }
                Text("Checks on your first login or wake from 5 AM until noon, with the chosen time as a backup. Enable startup so you don’t need to open br0 yourself. Closing its window keeps it available; Quit stops checks until the next launch. Calendar needs Connect Calendar above. The brief makes no AI request.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            Section("Local data") {
                KnowledgeStorageSummary(assistant: state.assistant)
                Button("Run Diagnostics") { state.runDiagnostics() }
                LocalDataExportControls(state: state, verification: state.ownerVerifiedExport)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 620)
        .onAppear { state.refreshPermissions() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { state.refreshPermissions() } }
    }

    private func permission(_ title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        LabeledContent(title) {
            if granted { Label("Enabled", systemImage: "checkmark.circle") }
            else { Button("Enable", action: action).accessibilityLabel("Enable \(title)") }
        }
    }
}

/// Uses a synthetic orb only; changing appearance never arms capture or calls a model.
struct WingLookSettings: View {
    @Binding var look: WingLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var preview = PreviewInteraction()
    @MainActor private final class PreviewInteraction: ObservableObject {
        @Published var hovered = false
    }

    var body: some View {
        Section("Notch appearance") {
            Picker("Layout", selection: $look.layout) {
                ForEach(WingLook.Layout.allCases) { Text($0.label).tag($0) }
            }
            Picker("Orb style", selection: $look.orbStyle) {
                ForEach(Br0Orb.Style.allCases) { Text($0.label).tag($0) }
            }
            Picker("Orb motion", selection: $look.orbMotion) {
                ForEach(WingLook.OrbMotion.allCases) { Text($0.label).tag($0) }
            }
            Picker("Artwork", selection: $look.artwork) {
                ForEach(WingLook.Artwork.allCases) { Text($0.label).tag($0) }
            }
            Picker("Shape", selection: $look.contour) {
                ForEach(WingLook.Contour.allCases) { Text($0.label).tag($0) }
            }
            HStack(spacing: 14) {
                Br0Orb(state: .listening, size: 52,
                       isAnimating: preview.hovered && !reduceMotion && look.orbMotion != .still,
                       style: look.orbStyle)
                    .frame(width: 72, height: 72)
                    .background(.black, in: RoundedRectangle(cornerRadius: 12))
                    .environment(\.colorScheme, .dark).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Orb preview").font(.system(size: 14, weight: .medium))
                    Text(reduceMotion || look.orbMotion == .still ? "A still sample. No recording or model use." : "Hover to preview. No recording or model use.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onHover { preview.hovered = $0 }
            .onDisappear { preview.hovered = false }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Orb preview, \(look.orbStyle.label), \(look.orbMotion.label)")
            Text("Appearance choices stay on this Mac. Reduce Motion still applies. Album colors stay inside the music area.")
                .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            Button("Restore defaults") { look = .default }
                .disabled(look == .default)
        }
    }
}

private struct LocalDataExportControls: View {
    @ObservedObject var state: AppState
    @ObservedObject var verification: OwnerVerifiedExport

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button("Export Local Data…") { state.exportData() }
                    .disabled(state.captureBusy || verification.isBusy)
                if verification.isBusy {
                    ProgressView().controlSize(.small).accessibilityLabel("Export verification in progress")
                    Button("Cancel export") { verification.cancel() }
                }
            }
            Text("macOS verifies it’s you before copying all local br0 data. Your Mac password stays with macOS.")
                .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !verification.message.isEmpty {
                Text(verification.message).font(.callout).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Delete saved content…", role: .destructive) { state.deleteData() }
                .disabled(state.captureBusy || verification.isBusy)
        }
    }
}

private struct StartupSettings: View {
    @ObservedObject var service: StartupService

    var body: some View {
        Toggle("Start br0 when I log in", isOn: Binding(
            get: { service.enabled || service.needsApproval }, set: { service.setEnabled($0) }
        ))
        Text(service.explanation).font(.caption).foregroundStyle(SaytuckTheme.secondary)
        if service.needsApproval {
            Button("Open Login Items") { service.openLoginSettings() }
        }
    }
}

private struct KnowledgeStorageSummary: View {
    @ObservedObject var assistant: AssistantWorkspace
    var body: some View {
        LabeledContent("Knowledge library", value: assistant.librarySummary)
            .onAppear { assistant.refreshLibrarySummary() }
    }
}

private struct WritingStyleSettings: View {
    @ObservedObject var assistant: AssistantWorkspace
    @StateObject private var entry = Entry()
    @MainActor private final class Entry: ObservableObject {
        @Published var wasShortened = false
    }
    var body: some View {
            Section("My writing style") {
                TextEditor(text: $assistant.writingPreferences)
                    .font(.body).frame(minHeight: 70)
                    .accessibilityLabel("Personal writing preferences")
                    .onChange(of: assistant.writingPreferences) { _, value in
                        if value.count > 800 {
                            assistant.writingPreferences = String(value.prefix(800))
                            entry.wasShortened = true
                            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                                                 userInfo: [.announcement: "Writing preferences were shortened to 800 characters.",
                                                            .priority: NSAccessibilityPriorityLevel.medium.rawValue])
                        } else if value.count < 800 { entry.wasShortened = false }
                    }
                Text("\(assistant.writingPreferences.count) / 800 characters").monospacedDigit().font(.caption)
                    .foregroundStyle(SaytuckTheme.secondary)
                if entry.wasShortened {
                    Text("Kept the first 800 characters. Shorten your text before adding more.")
                        .font(.caption).foregroundStyle(SaytuckTheme.accent)
                }
                Text("Optional. For example: keep my lowercase, use short sentences, preserve yaar. These preferences accompany Ask, Teach me and file-reading requests to your chosen model, and local meeting summaries.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                Button("Clear writing preferences") { assistant.writingPreferences = "" }
                Toggle("Learn from edited drafts I save", isOn: $assistant.learnFromEdits)
                Text("After two edits, br0 uses length, greetings and lists from up to eight saved edits for local writing. Pause here or forget the pattern. Existing drafts stay in History.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                if assistant.habits.count > 0 {
                    Text(assistant.habits.guidance.isEmpty ? "One edit learned" : assistant.habits.guidance)
                    Button("Forget learned style") { assistant.forgetHabits() }
                }
            }
    }
}

private struct WritingExamplesSettings: View {
    @ObservedObject var assistant: AssistantWorkspace

    var body: some View {
        Section("My writing examples") {
            TextEditor(text: Binding(
                get: { assistant.writingExamples },
                set: { assistant.writingExamples = String($0.prefix(2_400)) }
            ))
            .font(.body).frame(minHeight: 90)
            .accessibilityLabel("Optional writing examples pasted by you")
            HStack {
                Text("\(assistant.writingExamples.count) / 2,400 characters").monospacedDigit()
                Spacer()
                Button("Clear writing examples") { assistant.writingExamples = "" }
                    .disabled(assistant.writingExamples.isEmpty)
            }.font(.caption)
            Text("Optional. Paste a short sample you wrote. br0 keeps it on this Mac and includes it in Ask, Teach me and file-reading requests to your selected model as a guide to tone and wording.")
                .font(.caption).foregroundStyle(SaytuckTheme.secondary)
        }
    }
}

private struct AssistantSettingsView: View {
    @ObservedObject var assistant: AssistantWorkspace
    @StateObject private var keyEntry = KeyEntry()

    @MainActor private final class KeyEntry: ObservableObject {
        @Published var value = ""
    }

    var body: some View {
        Section("AI model") {
            Text("This model runs on your Mac. To review a single question for an external provider, choose Ask another AI in Talk.")
                .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            Picker("Provider", selection: Binding(
                get: { assistant.configuration.provider },
                set: { assistant.chooseProvider($0); keyEntry.value = "" }
            )) {
                ForEach([AssistantProvider.apple, .ollama, .compatible]) { Text($0.label).tag($0) }
            }
            if assistant.configuration.provider == .apple {
                Text("Uses Apple’s on-device model when Apple Intelligence is available.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            } else {
                TextField("Local server URL", text: $assistant.configuration.baseURL)
                TextField("Model name", text: $assistant.configuration.model)
                if assistant.configuration.provider == .ollama {
                    Text("Start Ollama and select a model you have already downloaded.")
                        .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
                Text(assistant.localProvider ? "Requests go to a service on this Mac. Use a downloaded local model." : "Use localhost, 127.0.0.1 or ::1. br0 blocks external model addresses.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                SecureField("Local server key (if required)",
                            text: $keyEntry.value)
                HStack {
                    Button("Save Key") { assistant.saveKey(keyEntry.value); keyEntry.value = "" }.disabled(keyEntry.value.isEmpty)
                    Button("Remove Saved Key") { assistant.removeKey(); keyEntry.value = "" }
                }
                if !assistant.credentialStatus.isEmpty {
                    Text(assistant.credentialStatus).font(.caption).foregroundStyle(SaytuckTheme.secondary)
                }
            }
        }
        .disabled(assistant.isReplying)
    }
}

struct SpeechSetupControl: View {
    @ObservedObject var state: AppState

    var body: some View {
        if state.preparingSpeech {
            ProgressView().controlSize(.small).accessibilityLabel("Preparing speech model")
        } else if state.speechAuthorized {
            Text("Ready").foregroundStyle(SaytuckTheme.secondary)
        } else if case .unsupported = state.speechModelStatus {
            SettingsLink { Text("Choose Language") }
        } else {
            Button(state.speechActionTitle) { Task { await state.requestSpeechPermission() } }
                .accessibilityLabel("\(state.speechActionTitle) for Speech Recognition")
                .disabled(state.captureBusy)
        }
    }
}
