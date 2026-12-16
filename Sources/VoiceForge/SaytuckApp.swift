import SwiftUI
import Combine
import AppKit
import AVFoundation
import Speech
import ApplicationServices
import NaturalLanguage
import EventKit
import ScreenCaptureKit
import UserNotifications
import UniformTypeIdentifiers
import CoreText
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - App entry

@main
@MainActor
enum Br0Launcher {
    static func main() {
        if CommandLine.arguments.contains("--selftest") {
            SelfTest.run()
        } else if CommandLine.arguments.contains("--diagnose") {
            print(Diagnostics.run())
        } else {
            guard let instance = Br0Instance.acquireForLaunch() else { return }
            defer { withExtendedLifetime(instance) {} }
            Theme.registerFonts()
            App.main()
        }
    }
}

struct App: App {
    @NSApplicationDelegateAdaptor(Br0AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        Window("br0", id: "workspace") {
            MainView(state: state).tint(.accent)
        }
        .defaultSize(width: 460, height: 510)
        .windowResizability(.contentMinSize)

        MenuBarExtra("br0", systemImage: state.isRecording ? "mic.fill" : "mic") {
            MenuBarContent(state: state)
        }

        Settings {
            SettingsView(state: state).tint(.br0Accent)
        }
    }
}

@MainActor
private final class NotchNotificationObserver: NSObject, UNUserNotificationCenterDelegate {
    var onDelivery: ((Date, String) -> Bool)?

    nonisolated static func preview(for notification: UNNotification) -> String {
        let content = notification.request.content
        return String((content.body.isEmpty ? content.title : content.body).prefix(160))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let shownInNotch = await notify(date: notification.date, text: Self.preview(for: notification))
        return shownInNotch ? [.list, .sound] : [.banner, .list, .sound]
    }

    private func notify(date: Date, text: String) -> Bool {
        onDelivery?(date, text) ?? false
    }
}

// MARK: - State

/// Presentation follows current committed state, never an anticipated ASR or speech callback.
enum CompanionNotchActivity: Equatable {
    case transcribing, thinking, speaking, waiting

    static func current(voiceActive: Bool, voicePhase: VoiceConversationCoordinator.Phase,
                        assistantSpeaking: Bool, captureBusy: Bool) -> Self? {
        guard !captureBusy else { return nil }
        if assistantSpeaking { return .speaking }
        guard voiceActive else { return nil }
        switch voicePhase {
        case .transcribing: return .transcribing
        case .thinking: return .thinking
        case .waiting: return .waiting
        case .idle, .listening, .speaking, .failed: return nil
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    let assistant = AssistantWorkspace()
    let ownerVerifiedExport = OwnerVerifiedExport()
    let voiceConversation = VoiceConversationCoordinator()
    let messagingCarry = MessagingCarry()
    private var voiceRecordingTurnID: UUID?
    private var voiceProcessingTurnID: UUID?
    private var voiceProcessingTask: Task<Void, Never>?
    private var transcriptionTask: Task<Void, Never>?
    private var transcriptionTaskID: UUID?
    private var voiceCaptureLimit: Task<Void, Never>?
    private var voiceResumeTask: Task<Void, Never>?
    private var voiceSleepObserver: NSObjectProtocol?
    private var voiceShutdownObserver: NSObjectProtocol?
    private var companionNotchSubscriptions = Set<AnyCancellable>()
    private var companionNotchUpdatePending = false
    private var companionNotchShuttingDown = false
    private var companionNotchOwnedPhase: NotchOverlay.Phase?
    let companionPanel = CompanionPanelController()
    let startup = StartupService()
    private let morningWake = MorningWakeObserver()
    @Published var companionAction: CompanionPanelController.Action?
    @Published var compactWorkspace = true
    @Published var yapMode = false
    @Published var isCompanionPanelVisible = false
    var openWorkspace: (() -> Void)?
    var openSettingsWindow: (() -> Void)?
    @Published private(set) var askSelectionRequest = UUID()
    @Published var showingRecall = false
    @Published var showingSetup = false
    @Published private(set) var partialTranscript = ""
    @Published private(set) var recentCapture: RecentCapture?
    @Published private(set) var followUps: [ActionRecord] = []
    @Published private(set) var calendarMeetings: [ScheduledMeeting] = []
    @Published private(set) var armedMeetingIDs: Set<String> = []
    @Published private(set) var scheduledMeetingTitle: String?
    @Published private(set) var recordingBothSources = false
    private var combinedCaptureLimit: Task<Void, Never>?
    private var combinedCaptureOwner: UUID?
    @Published private(set) var dueMeetingPrompt: MeetingPromptCandidate?
    @Published var meetingRemindersEnabled = UserDefaults.standard.object(forKey: "MeetingRemindersEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(meetingRemindersEnabled, forKey: "MeetingRemindersEnabled")
            if !meetingRemindersEnabled { clearMeetingPrompt() }
            if meetingRemindersEnabled, meetingDetector.hasAccess {
                refreshCalendarSnapshot()
                startCalendarWatch()
            }
        }
    }
    private let meetingPrompt = MeetingPromptController()
    private var meetingPromptSchedule: MeetingPromptSchedule = {
        guard let data = UserDefaults.standard.data(forKey: "MeetingPromptSchedule"), data.count <= 65_536,
              let saved = try? JSONDecoder().decode(MeetingPromptSchedule.self, from: data) else { return .init() }
        return saved
    }()
    private var suggestionSchedule: SuggestionSchedule = {
        guard let data = UserDefaults.standard.data(forKey: "SuggestionSchedule"), data.count <= 65_536,
              let saved = try? JSONDecoder().decode(SuggestionSchedule.self, from: data) else { return .init() }
        return saved
    }()

    private func saveSuggestionSchedule() {
        if let data = try? JSONEncoder().encode(suggestionSchedule) {
            UserDefaults.standard.set(data, forKey: "SuggestionSchedule")
        }
    }
    @Published var meetingAssistEnabled = UserDefaults.standard.object(forKey: "MeetingAssistEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(meetingAssistEnabled, forKey: "MeetingAssistEnabled")
            meetingSchedule?.setEnabled(meetingAssistEnabled); processMeetingSchedule()
        }
    }
    private var meetingSchedule: MeetingSchedule?
    private var calendarWatch: Task<Void, Never>?
    @Published private(set) var calendarSnapshotReady = false
    private var scheduledCaptureToken: UUID?
    private var scheduledStopRequested = false
    private var scheduledHardStop: Task<Void, Never>?
    var scheduledMeetingID: String? { meetingSchedule?.activeMeeting?.id }
    @Published var isRecording = false {
        didSet {
            // A shortcut can end recording from inside an event monitor. Wait
            // until dispatch returns before removing the local Escape handler.
            if oldValue != isRecording {
                Task { @MainActor [weak self] in self?.refreshShortcuts() }
            }
        }
    }
    @Published private(set) var isRecordingQuestion = false
    @Published var voiceShortcutsEnabled = VoiceShortcutPolicy.isEnabled(in: .standard) {
        didSet {
            UserDefaults.standard.set(voiceShortcutsEnabled, forKey: VoiceShortcutPolicy.preference)
            refreshShortcuts()
        }
    }
    @Published var commandVoiceShortcut = UserDefaults.standard.object(forKey: "CommandVoiceShortcut") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(commandVoiceShortcut, forKey: "CommandVoiceShortcut")
            if oldValue != commandVoiceShortcut { shortcuts.resetCommand() }
        }
    }
    private var shortcutVoiceRequest = false
    private var consentAlertPending = false
    @Published var status = "Ready"

    func announceToVoiceOver(_ message: String) {
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                             userInfo: [.announcement: message,
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    @Published var mode = WritingMode(rawValue: UserDefaults.standard.string(forKey: "WritingMode") ?? "") ?? .clean {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "WritingMode") }
    }
    @Published var lastTranscript: String = ""
    @Published var speechVocabulary = UserDefaults.standard.string(forKey: "SpeechVocabulary") ?? "" {
        didSet {
            UserDefaults.standard.set(String(speechVocabulary.prefix(8_000)), forKey: "SpeechVocabulary")
            if oldValue != speechVocabulary, voiceConversation.isActive {
                stopVoiceConversation("Voice stopped because speech vocabulary changed. Start it again when you’re ready.")
            }
        }
    }

    func addCasualVocabulary() {
        speechVocabulary = SpeechVocabulary.phrases(
            from: ([speechVocabulary] + SpeechVocabulary.suggested).joined(separator: "\n")
        ).joined(separator: "\n")
    }
    @Published private(set) var microphoneAuthorized = false
    @Published private(set) var speechModelStatus: LocalSpeechModelStatus?
    @Published private(set) var preparingSpeech = false
    @Published private var legacySpeechAuthorized = false
    private var speechStatusTask: Task<Void, Never>?

    var speechAuthorized: Bool {
        switch speechModelStatus {
        case .ready: true
        case .legacy: legacySpeechAuthorized
        default: false
        }
    }

    var speechActionTitle: String {
        switch speechModelStatus {
        case .needsDownload: "Download Model"
        case .downloading, .none: "Check Again"
        case .unsupported: "Choose Language"
        case .ready, .legacy: "Enable"
        }
    }
    @Published private(set) var accessibilityAuthorized = false
    @Published private(set) var screenCaptureAuthorized = false
    @Published private(set) var desktopAccessCheckedAt: Date?
    var desktopAccessProbe: any DesktopAccessProbe = SystemDesktopAccessProbe()
    @Published private(set) var isProcessing = false
    @Published private(set) var systemAudioChanging = false
    @Published var localeIdentifier = UserDefaults.standard.string(forKey: "SpeechLocale") ?? "en-US" {
        didSet {
            UserDefaults.standard.set(localeIdentifier, forKey: "SpeechLocale")
            if oldValue != localeIdentifier, voiceConversation.isActive {
                stopVoiceConversation("Voice stopped because the speech language changed. Start it again when you’re ready.")
            }
            speechModelStatus = nil
            refreshSpeechStatus()
        }
    }

    func refreshPermissions() {
        startup.refresh()
        microphoneAuthorized = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        refreshSpeechStatus()
        refreshDesktopAccess()
    }

    func refreshDesktopAccess() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        if microphoneAuthorized != mic { microphoneAuthorized = mic }
        let trusted = desktopAccessProbe.accessibilityTrusted
        let screen = desktopAccessProbe.screenCaptureAllowed
        desktopAccessCheckedAt = Date()
        if trusted != accessibilityAuthorized {
            accessibilityAuthorized = trusted
            if trusted && status == accessibilityPrompt { status = "Accessibility is ready." }
        }
        if screen != screenCaptureAuthorized { screenCaptureAuthorized = screen }
        refreshShortcuts()
    }

    private func refreshShortcuts() {
        shortcuts.configure(VoiceShortcutPolicy(enabled: voiceShortcutsEnabled,
                                                 trusted: accessibilityAuthorized, recording: isRecording))
    }

    func requestMacAudioAccess() {
        if !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
            openSystemAudioSettings()
        }
        refreshDesktopAccess()
    }

    func requestMicrophonePermission() async {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        } else if !microphoneAuthorized {
            openPrivacyPane("Microphone")
        }
        refreshPermissions()
    }

    private func refreshSpeechStatus() {
        legacySpeechAuthorized = SFSpeechRecognizer.authorizationStatus() == .authorized
        let locale = localeIdentifier
        speechStatusTask?.cancel()
        speechStatusTask = Task { [weak self] in
            let modelStatus = await SpeechEngine.shared.localModelStatus(localeIdentifier: locale)
            guard let self, !Task.isCancelled, locale == localeIdentifier else { return }
            speechModelStatus = modelStatus
        }
    }

    func requestSpeechPermission() async {
        guard !preparingSpeech, !captureBusy else { return }
        preparingSpeech = true
        let locale = localeIdentifier
        defer { preparingSpeech = false; refreshSpeechStatus() }
        let capability = await transcriber.localModelStatus(localeIdentifier: locale)
        switch capability {
        case .ready:
            status = "On-device speech model ready"
        case .legacy:
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                _ = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization(SpeechAuthorizationBridge.callback(for: continuation))
                }
            } else if !legacySpeechAuthorized {
                openPrivacyPane("SpeechRecognition")
            }
        case .needsDownload:
            status = "Downloading Apple’s on-device speech model…"
            do {
                try await transcriber.installLocalModel(localeIdentifier: locale)
                status = "On-device speech model ready"
            } catch {
                status = "Couldn’t install the speech model: \(error.localizedDescription)"
            }
        case .downloading:
            status = "macOS is preparing the speech model. Check again shortly."
        case .unsupported:
            status = "Choose another speech language in Settings."
        }
    }

    private var accessibilityPrompt: String {
        "Enable this copy of br0 in \(controlPaneName). Reopen it if macOS asks."
    }

    func requestAccessibilityPermission() {
        let key = "AXTrustedCheckOptionPrompt"
        if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) {
            status = accessibilityPrompt
        }
        refreshPermissions()
    }

    var controlPaneName: String {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? "Device Control and Data Access" : "Accessibility"
    }

    func openAccessibilitySettings() {
        status = "Privacy & Security → \(controlPaneName) → br0"
        openPrivacyPane("Accessibility")
    }

    private func openPrivacyPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            if !NSWorkspace.shared.open(url) { status = "Open System Settings → Privacy & Security." }
        }
    }
    @Published var lastOutput = ""
    @Published var playSoundCues = UserDefaults.standard.bool(forKey: "PlaySoundCues") {
        didSet { UserDefaults.standard.set(playSoundCues, forKey: "PlaySoundCues") }
    }

    func showSampleDictation() {
        guard !captureBusy else { return }
        lastTranscript = "um hey Nisha can we move our chai catch-up to 5?"
        lastOutput = "Hey Nisha, can we move our chai catch-up to 5?"
        recentCapture = .init(kind: .sample, content: lastOutput)
        status = "Sample transcript"
    }
    @Published var meetingActive = false
    @Published var keepCallAudio = UserDefaults.standard.bool(forKey: "KeepCallAudio") {
        didSet { UserDefaults.standard.set(keepCallAudio, forKey: "KeepCallAudio") }
    }
    func showRecordings() {
        do {
            let folder = try LocalStore.shared.recordingsFolder()
            if !NSWorkspace.shared.open(folder) { status = "Open \(folder.path) in Finder." }
        } catch { status = "Couldn’t open the Recordings folder." }
    }
    @Published var meetingNotes = ""
    @Published var meetingScratchpad = UserDefaults.standard.string(forKey: "MeetingScratchpad") ?? "" {
        didSet { UserDefaults.standard.set(String(meetingScratchpad.prefix(16_000)), forKey: "MeetingScratchpad") }
    }
    @Published var pendingActions: [ActionItem] = []
    @Published var systemAudioActive = false
    @Published private(set) var showSystemAudioPermissionHelp = false
    @Published var upcomingMeetings: [String] = []
    @Published private(set) var history: [URL] = []
    @Published private(set) var recoveryFiles: [URL] = []
    @Published var audioLevel: Float = 0 {
        didSet { notch?.setLevel(audioLevel) }
    }
    @Published var wingLook = WingLook.load() {
        didSet {
            guard wingLook != oldValue else { return }
            wingLook.save()
            renderNotchHub()
        }
    }
    @Published var notchPlacement = NotchOverlay.Placement(rawValue: UserDefaults.standard.string(forKey: "NotchPlacement") ?? "") ?? .automatic {
        didSet {
            UserDefaults.standard.set(notchPlacement.rawValue, forKey: "NotchPlacement")
            updateNotchSettings()
        }
    }
    @Published var notchOpensOnHover = UserDefaults.standard.object(forKey: "NotchOpensOnHover") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(notchOpensOnHover, forKey: "NotchOpensOnHover")
            updateNotchSettings()
        }
    }
    @Published var showIdleNotch = UserDefaults.standard.bool(forKey: "ShowIdleNotch") {
        didSet {
            UserDefaults.standard.set(showIdleNotch, forKey: "ShowIdleNotch")
            if showIdleNotch != oldValue {
                lastNotchNotificationDate = .now
                watchNotchNotifications()
            }
            if !captureBusy { showIdleOverlay() }
        }
    }
    @Published var notchCalendarEnabled = UserDefaults.standard.bool(forKey: "NotchCalendarEnabled") {
        didSet {
            UserDefaults.standard.set(notchCalendarEnabled, forKey: "NotchCalendarEnabled")
            refreshNotchCalendar()
            renderNotchHub()
        }
    }
    /// Whether the dynamic calendar is visible during meetings (shows transcript, commitments, etc.)
    @Published var dynamicCalendarVisibleDuringMeetings = UserDefaults.standard.bool(forKey: "DynamicCalendarVisibleDuringMeetings") {
        didSet {
            UserDefaults.standard.set(dynamicCalendarVisibleDuringMeetings, forKey: "DynamicCalendarVisibleDuringMeetings")
            renderNotchHub()
        }
    }
    var notchCalendarAuthorized: Bool { meetingDetector.hasAccess }
    @Published var notchClipboardEnabled = UserDefaults.standard.bool(forKey: "NotchClipboardEnabled") {
        didSet {
            UserDefaults.standard.set(notchClipboardEnabled, forKey: "NotchClipboardEnabled")
            configureNotchClipboard()
        }
    }
    private let notchClipboard = NotchClipboard()
    private var notchClipboardError: String?
    private var notchCopyFeedback: NotchHubSummary.ClipboardCopyFeedback?
    private var notchCopyReset: Task<Void, Never>?
    @Published var notchMediaPlayer = NotchMediaPlayer(rawValue: UserDefaults.standard.string(forKey: "NotchMediaPlayer") ?? "") ?? .system {
        didSet {
            guard notchMediaPlayer != oldValue else { return }
            UserDefaults.standard.set(notchMediaPlayer.rawValue, forKey: "NotchMediaPlayer")
            notchMediaPID = nil
            notchTrack = nil
            notchPlaybackStatus = ""
            restartNotchRefresh()
        }
    }
    @Published private(set) var notchPlaybackStatus = ""
    private var notchMediaPID: pid_t?
    private var notchTrack: NotchTrack?
    private var notchPlaybackQueue = NotchPlaybackQueue()
    private var notchHubTask: Task<Void, Never>?
    private var notchHubOpen = false
    private var notchInsertionTarget: TextInserter.Target?
    private var notchEvent: ScheduledMeeting?
    private var notchEventRevision = UUID()
    private var notchNotification: String?
    private let notchNotificationObserver = NotchNotificationObserver()
    private var notchNotificationWatch: Task<Void, Never>?
    private var lastNotchNotificationDate = Date()
    @Published var morningBriefEnabled = UserDefaults.standard.bool(forKey: "MorningBriefEnabled") {
        didSet {
            UserDefaults.standard.set(morningBriefEnabled, forKey: "MorningBriefEnabled")
            morningBriefEpoch = UUID()
            if !morningBriefEnabled { morningBrief.hide() }
            startMorningWatch()
        }
    }
    @Published var morningBriefHour = min(11, max(0, (UserDefaults.standard.object(forKey: "MorningBriefHour") as? Int) ?? 9)) {
        didSet { UserDefaults.standard.set(morningBriefHour, forKey: "MorningBriefHour") }
    }
    @Published var morningBriefMinute = min(59, max(0, UserDefaults.standard.integer(forKey: "MorningBriefMinute"))) {
        didSet { UserDefaults.standard.set(morningBriefMinute, forKey: "MorningBriefMinute") }
    }
    @Published var proactiveEnabled = UserDefaults.standard.bool(forKey: "ProactiveSuggestionsEnabled") {
        didSet { UserDefaults.standard.set(proactiveEnabled, forKey: "ProactiveSuggestionsEnabled") }
    }
    @Published var proactiveMeetingEnabled = UserDefaults.standard.object(forKey: "ProactiveMeetingEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(proactiveMeetingEnabled, forKey: "ProactiveMeetingEnabled") }
    }
    private let morningBrief = MorningBriefController()
    private var morningWatch: Task<Void, Never>?
    private var morningBriefLoading = false
    private var morningBriefEpoch = UUID()
    private var pendingMorningWake = true
    var captureBusy: Bool { isRecording || meetingActive || systemAudioActive || systemAudioChanging || isProcessing || preparingSpeech }
    var canSendAssistantQuestion: Bool { !voiceConversation.isActive && !isRecording && !isProcessing && !systemAudioChanging && !preparingSpeech }

    private enum CaptureKind: String, CaseIterable {
        case dictation, meeting, system, assistant
        var isMeeting: Bool { self == .meeting || self == .system }
    }

    private let meetingRecorder = AudioCapture()
    private let meetingDetector = MeetingDetector()
    private let systemAudioCapture = SystemAudioCapture()
    private var meetingCopilot: MeetingCopilotSession?
    private var copilotPeekReset: Task<Void, Never>?
    @Published private(set) var copilotArmed = false
    @Published var meetingCopilotEnabled = UserDefaults.standard.object(forKey: "MeetingCopilotEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(meetingCopilotEnabled, forKey: "MeetingCopilotEnabled") }
    }
    @Published var copilotUserName = UserDefaults.standard.string(forKey: "CopilotUserName") ?? "" {
        didSet { UserDefaults.standard.set(String(copilotUserName.prefix(64)), forKey: "CopilotUserName") }
    }
    private let shortcuts = ShortcutEngine(state: nil)
    private var notch: NotchOverlay?
    private var notchReset: Task<Void, Never>?
    private let recorder = AudioCapture()
    private let livePreview = LivePreviewSession()
    private let transcriber = SpeechEngine.shared
    private let meetingCheckpoints = MeetingCheckpointStore(root: LocalStore.shared.root)
    private let inserter = TextInserter()
    private var insertionTarget: TextInserter.Target?
    private var shortcutRecording = false
    private var recordingStartedAt: Date?
    private var stopRequestedAt: Date?
    private var recordingStoppedAt: Date?

    init() {
        assistant.canSpeak = { [weak self] in self?.captureBusy == false }
        configureVoiceConversation()
        observeCompanionNotchState()
        shortcuts.state = self
        notchNotificationObserver.onDelivery = { [weak self] date, text in
            self?.observeNotchNotification(date: date, text: text) ?? false
        }
        UNUserNotificationCenter.current().delegate = notchNotificationObserver
        systemAudioCapture.onInterruption = { [weak self] error in
            guard let self else { return }
            stopMeetingCopilot()
            systemAudioActive = false
            handleSystemAudioError(error)
        }
        systemAudioCapture.onFinished = { [weak self] url in
            guard let self else { return }
            stopMeetingCopilot()
            systemAudioActive = false
            recordingBothSources = false
            releaseScheduledCapture()
            combinedCaptureLimit?.cancel()
            combinedCaptureLimit = nil
            combinedCaptureOwner = nil
            recordingStoppedAt = Date()
            processAudio(url, kind: .system, owned: true, meetingTitle: scheduledMeetingTitle)
        }
        systemAudioCapture.onLevel = { [weak self] level in self?.audioLevel = level }
        systemAudioCapture.onCopilotBuffer = { [weak self] box in
            guard let self, let copilot = meetingCopilot, copilotArmed else { return }
            copilot.append(buffer: box.buffer, source: box.source)
        }
        refreshPermissions()
        // Let the workspace finish its initial layout before creating a floating panel.
        DispatchQueue.main.async { [weak self] in
            guard let self, !captureBusy else { return }
            showIdleOverlay()
            configureNotchClipboard()
            watchNotchNotifications()
        }
        do { try meetingCheckpoints.reconcileOrphans() }
        catch { status = "Some meeting recovery files need attention in History." }
        do {
            meetingSchedule = try MeetingSchedule(fileURL: LocalStore.shared.root
                .appendingPathComponent("MeetingAssist", isDirectory: true).appendingPathComponent("schedule.json"))
        } catch { status = error.localizedDescription }
        if notchCalendarEnabled, meetingDetector.hasAccess {
            refreshCalendarSnapshot()
            startCalendarWatch()
        }
        morningWake.onWake = { [weak self] in
            guard let self else { return }
            pendingMorningWake = true
            Task { await self.presentMorningBrief(manual: false); self.evaluateProactiveSuggestions() }
        }
        morningWake.start()
        startMorningWatch()
    }

    private func startMorningWatch() {
        morningWatch?.cancel()
        morningWatch = nil
        guard morningBriefEnabled else { return }
        morningWatch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await presentMorningBrief(manual: false)
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }

    func showMorningBrief() {
        Task { await presentMorningBrief(manual: true) }
    }

    private func presentMorningBrief(manual: Bool) async {
        let now = Date()
        if !(5..<12).contains(Calendar.current.component(.hour, from: now)) { pendingMorningWake = false }
        guard !morningBriefLoading, !morningBrief.isVisible else { return }
        guard !captureBusy, !assistant.isReplying else {
            if manual { status = "Finish recording or wait for the reply before opening your brief." }
            return
        }
        let lastShown = UserDefaults.standard.object(forKey: "MorningBriefLastShown") as? Date
        let wakeDue = pendingMorningWake && MorningBriefSchedule.shouldPresentOnMorningWake(
            now: now, enabled: morningBriefEnabled, lastShown: lastShown)
        if !manual && !wakeDue && !MorningBriefSchedule.shouldPresent(now: now, enabled: morningBriefEnabled,
            hour: morningBriefHour, minute: morningBriefMinute, lastShown: lastShown) { return }
        morningBriefLoading = true
        let epoch = morningBriefEpoch
        defer { morningBriefLoading = false }
        var summary = MorningBriefSummary(date: now)
        if notchCalendarEnabled && meetingDetector.hasAccess {
            summary.calendarState = .available
            summary.events = meetingDetector.remainingToday(now: now).compactMap { event in
                guard let start = event.startDate else { return nil }
                return .init(id: "\(event.eventIdentifier ?? event.calendarItemIdentifier)|\(start.timeIntervalSinceReferenceDate)",
                    title: String((event.title ?? "Untitled event").prefix(160)), start: start, isAllDay: event.isAllDay)
            }
        } else {
            summary.calendarState = notchCalendarEnabled ? .permissionRequired : .notConnected
        }
        do {
            let records = try SQLiteStore.shared.listActionsChecked()
            followUps = records
            summary.followUpsState = .available
            summary.followUps = records.filter { $0.state != .done }.map {
                .init(id: $0.id, task: String($0.task.prefix(240)),
                    sourceLabel: $0.meetingId == nil ? "Saved follow-up" : "Saved meeting notes",
                    deadline: $0.deadline, status: $0.state == .tracked ? .tracked : .needsReview)
            }
        } catch { summary.followUpsState = .unavailable("Saved follow-ups couldn’t be read. Try again in br0.") }
        do {
            summary.projects = try ProjectCheckpointStore(root: LocalStore.shared.root).load().map {
                .init(id: $0.id.uuidString, name: $0.name, nextAction: String($0.nextAction.prefix(240)), updatedAt: $0.updatedAt)
            }
            summary.projectsState = .available
        } catch { summary.projectsState = .unavailable("Project checkpoints couldn’t be read. Try reopening Projects.") }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let requests = await center.pendingNotificationRequests()
        summary.reminders = requests.compactMap { request in
            let due = (request.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
                ?? (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            guard request.content.title == "br0 reminder", let due,
                  Calendar.current.isDate(due, inSameDayAs: now) else { return nil }
            return .init(id: request.identifier, title: String(request.content.body.prefix(240)), due: due)
        }.sorted { $0.due < $1.due }
        summary.remindersState = [.authorized, .provisional].contains(settings.authorizationStatus)
            ? .available : .unavailable("Notification reminders aren’t enabled. A saved follow-up can request a one-hour reminder.")
        if !notchCalendarEnabled || !meetingDetector.hasAccess {
            summary.events = []
            summary.calendarState = notchCalendarEnabled ? .permissionRequired : .notConnected
        }
        let stillWakeDue = pendingMorningWake && MorningBriefSchedule.shouldPresentOnMorningWake(
            now: Date(), enabled: morningBriefEnabled, lastShown: lastShown)
        guard !Task.isCancelled, epoch == morningBriefEpoch, manual || morningBriefEnabled,
              manual || stillWakeDue || MorningBriefSchedule.shouldPresent(now: Date(), enabled: morningBriefEnabled,
                hour: morningBriefHour, minute: morningBriefMinute, lastShown: lastShown) else { return }
        let open: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            if voiceConversation.isActive {
                stopVoiceConversation("Voice stopped before opening your daily brief in Talk.")
            }
            if assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               assistant.attachedContext == nil, !assistant.isReplying {
                assistant.attach(label: "br0 daily brief · \(summary.date.formatted(date: .abbreviated, time: .shortened))",
                                 text: summary.contextText)
                assistant.draft = "Help me choose what to focus on first. Treat saved follow-ups as candidates until I confirm them."
            }
            openCompanion(.talk)
        }
        let canPresent = !captureBusy && !assistant.isReplying
        let displayed = manual
            ? morningBrief.showNow(summary: summary, onOpen: open, canPresent: canPresent)
            : morningBrief.show(summary: summary, onOpen: open, canPresent: canPresent)
        if displayed {
            UserDefaults.standard.set(Date(), forKey: "MorningBriefLastShown")
            pendingMorningWake = false
        }
        if manual && !displayed { status = "Close the open dialog before showing your brief." }
    }

    func toggleRecording() {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped. Listening for your dictation.")
        }
        if isRecording { stopRecording() } else { startRecording() }
    }

    func toggleQuestionRecording() {
        if voiceConversation.isActive {
            if voiceConversation.phase == .listening { finishVoiceConversationTurn() }
            else { interruptVoiceConversation() }
            return
        }
        if isRecordingQuestion { stopRecording() }
        else if !captureBusy { startRecording(forAssistant: true) }
    }

    func hotkeyVoiceRequest() {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped. Listening for your dictation.")
        }
        if isRecording && !isRecordingQuestion { stopRecording(); return }
        guard !captureBusy else { return }
        startRecording()
    }

    func startRecording(heldShortcut: Bool = false, forAssistant: Bool = false, target: TextInserter.Target? = nil,
                        voiceTurnID: UUID? = nil) {
        if consentAlertPending { return }
        if voiceConversation.isActive, voiceTurnID == nil {
            stopVoiceConversation("Voice stopped. Listening for your dictation.")
            if isRecording { cancelRecording() }
        }
        guard !captureBusy else { return }
        guard verifySpeechAndMicrophone() else { return }
        do {
            assistant.stopSpeaking()
            recorder.onLevel = { [weak self] level in
                guard let self else { return }
                if let voiceTurnID, voiceRecordingTurnID != voiceTurnID { return }
                audioLevel = level
            }
            let preview = livePreview
            recorder.onBuffer = { [preview] buffer in preview.append(buffer) }
            try recorder.start()
            recordingStartedAt = Date()
            recordingStoppedAt = nil
            insertionTarget = forAssistant ? nil : (inserter.captureTarget() ?? target)
            isRecordingQuestion = forAssistant
            voiceRecordingTurnID = voiceTurnID
            isRecording = true
            shortcutRecording = heldShortcut
            status = "Listening…"
            announceToVoiceOver(forAssistant ? "Listening for your question." : "Listening. Speak now.")
            livePreview.onPartial = { [weak self] text in
                guard let self, self.isRecording else { return }
                self.partialTranscript = String(text.suffix(360))
                self.overlay().show(String(text.suffix(110)), phase: .recording, level: self.audioLevel,
                    primaryTitle: "Finish", primaryAction: { [weak self] in self?.stopRecording() },
                    secondaryTitle: "Cancel", secondaryAction: { [weak self] in self?.cancelRecording() })
            }
            let previewVocabulary = SpeechVocabulary.phrases(from: speechVocabulary)
            let previewLocale = localeIdentifier
            Task { await livePreview.start(localeIdentifier: previewLocale, vocabulary: previewVocabulary) }
            showCaptureOverlay()
        } catch {
            status = "Couldn’t start the microphone: \(error.localizedDescription)"
        }
    }

    func emergencyStopAll() {
        NotificationCenter.default.post(name: .br0EmergencyStop, object: nil)
        if voiceConversation.isActive {
            stopVoiceConversation("Stopped. Everything is off.")
        }
        if isRecording { cancelRecording() }
        if isProcessing {
            transcriptionTask?.cancel()
            transcriptionTask = nil
            transcriptionTaskID = nil
        }
        assistant.stopSpeaking()
        stopMeetingCopilot()
        if meetingActive { toggleMeeting() }
        else if systemAudioActive { toggleSystemAudio() }
        insertionTarget = nil
        shortcutRecording = false
        status = "Stopped. Everything is off."
        announceToVoiceOver("Stopped. Everything is off.")
    }

    func releaseHeldShortcut() {
        if shortcutRecording { stopRecording() }
    }

    func cancelRecording() {
        if let id = voiceRecordingTurnID, voiceConversation.turnID == id {
            stopVoiceConversation()
            return
        }
        shortcutVoiceRequest = false
        if isProcessing, transcriptionTask != nil {
            transcriptionTask?.cancel()
            transcriptionTask = nil
            transcriptionTaskID = nil
            insertionTarget = nil
            status = "Dictation canceled"
            announceToVoiceOver("Dictation canceled.")
            return
        }
        guard isRecording else { return }
        livePreview.stop()
        recorder.cancel()
        recordingStartedAt = nil
        recordingStoppedAt = nil
        insertionTarget = nil
        shortcutRecording = false
        isRecording = false
        isRecordingQuestion = false
        voiceRecordingTurnID = nil
        status = "Dictation canceled"
        announceToVoiceOver("Dictation canceled.")
        audioLevel = 0
        showIdleOverlay()
    }

    func stopRecording() {
        stopRequestedAt = Date()
        if voiceRecordingTurnID != nil, voiceConversation.phase == .listening {
            finishVoiceConversationTurn()
            return
        }
        guard isRecording else { return }
        let voiceTurnID = voiceRecordingTurnID
        voiceRecordingTurnID = nil
        voiceCaptureLimit?.cancel()
        voiceCaptureLimit = nil
        recordingStoppedAt = Date()
        let kind: CaptureKind = isRecordingQuestion ? .assistant : .dictation
        let revealQuestion = shortcutVoiceRequest
        shortcutVoiceRequest = false
        isRecordingQuestion = false
        isRecording = false
        shortcutRecording = false
        let target = insertionTarget
        insertionTarget = nil
        livePreview.stop()
        do {
            processAudio(try recorder.stop(), kind: kind, owned: true, target: target, revealQuestion: revealQuestion,
                         voiceTurnID: voiceTurnID)
        } catch {
            handleMicrophoneError(error, kind: kind)
            if let voiceTurnID { voiceConversation.failed(status, turnID: voiceTurnID) }
        }
    }

    func beginVoiceConversation() {
        voiceConversation.begin()
        status = voiceConversation.status
    }

    func finishVoiceConversationTurn() {
        voiceConversation.finishTurn()
        status = voiceConversation.status
    }

    func interruptVoiceConversation() {
        voiceConversation.interrupt()
        status = voiceConversation.status
    }

    func stopVoiceConversation(_ reason: String = "Voice conversation stopped. The microphone is off.") {
        voiceConversation.stop(reason)
        status = voiceConversation.status
    }

    private func observeCompanionNotchState() {
        voiceConversation.objectWillChange.merge(with: assistant.objectWillChange)
            .sink { [weak self] _ in
                // Published sends before mutation. Read the committed state on the next main-actor turn.
                Task { @MainActor [weak self] in self?.queueCompanionNotchUpdate() }
            }.store(in: &companionNotchSubscriptions)
    }

    private func queueCompanionNotchUpdate() {
        guard !companionNotchShuttingDown, !companionNotchUpdatePending else { return }
        companionNotchUpdatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            companionNotchUpdatePending = false
            if !companionNotchShuttingDown { updateCompanionNotchState() }
        }
    }

    private func updateCompanionNotchState() {
        renderNotchHub()
        let activity = CompanionNotchActivity.current(voiceActive: voiceConversation.isActive,
            voicePhase: voiceConversation.phase, assistantSpeaking: assistant.isSpeaking, captureBusy: captureBusy)
        guard let activity else {
            let previous = companionNotchOwnedPhase
            companionNotchOwnedPhase = nil
            // Capture, results and permission prompts may have taken over while TTS stopped.
            if !captureBusy, let previous, notch?.currentPhase == previous { showIdleOverlay() }
            return
        }
        notchReset?.cancel()
        let phase: NotchOverlay.Phase = activity == .speaking ? .speaking : .processing
        let message: String
        switch activity {
        case .speaking: message = "br0 is speaking. Microphone off."
        case .transcribing: message = "Transcribing on this Mac. Microphone off."
        case .thinking: message = "Thinking on this Mac. Microphone off."
        case .waiting: message = "Voice is on. Listening again shortly. Microphone off."
        }
        companionNotchOwnedPhase = phase
        if voiceConversation.isActive {
            overlay().show(message, phase: phase, secondaryTitle: "Stop voice",
                secondaryAction: { [weak self] in self?.stopVoiceConversation() })
        } else {
            overlay().show(message, phase: phase, secondaryTitle: "Stop speaking",
                secondaryAction: { [weak self] in self?.assistant.stopSpeaking() })
        }
    }

    private func configureVoiceConversation() {
        assistant.onVoiceSettingsChange = { [weak self] in
            guard let self, voiceConversation.isActive else { return }
            stopVoiceConversation("Voice stopped because model or writing settings changed. Start it again when you’re ready.")
        }
        voiceConversation.driver = .init(
            readiness: { [weak self] in
                guard let self else { return "br0 is unavailable." }
                guard !captureBusy, !assistant.isReplying, !assistant.isSpeaking else {
                    return "Finish the current recording, reply or playback before starting voice."
                }
                guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, speechAuthorized else {
                    return "Set up Microphone and the on-device Speech Model in Settings before starting voice."
                }
                guard assistant.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !yapMode else {
                    return "Finish or clear your typed question and exit Yap before starting voice."
                }
                do { try assistant.configuration.validateLocalProcessing() }
                catch { return error.localizedDescription }
                return nil
            },
            beginCapture: { [weak self] id in
                guard let self else { return "br0 is unavailable." }
                startRecording(forAssistant: true, voiceTurnID: id)
                guard isRecordingQuestion, voiceRecordingTurnID == id else { return status }
                voiceCaptureLimit?.cancel()
                voiceCaptureLimit = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(60)) } catch { return }
                    guard let self, voiceConversation.turnID == id, voiceConversation.phase == .listening else { return }
                    finishVoiceConversationTurn()
                }
                return nil
            },
            finishCapture: { [weak self] id in
                guard let self, voiceRecordingTurnID == id else { return }
                stopRecording()
            },
            cancelCapture: { [weak self] id in self?.cancelVoiceCapture(id) },
            submit: { [weak self] id, text in
                guard let self else { return }
                assistant.submitVoiceQuestion(text, turnID: id) { [weak self] id, result in
                    guard let self else { return }
                    switch result {
                    case .success(let answer): voiceConversation.receivedReply(answer, turnID: id)
                    case .failure(let error): voiceConversation.failed(error.localizedDescription, turnID: id)
                    }
                    status = voiceConversation.status
                }
            },
            cancelReply: { [weak self] _ in self?.assistant.cancel() },
            speak: { [weak self] id, text in
                guard let self else { return false }
                return assistant.speakVoiceReply(text, turnID: id, completion: { [weak self] id in
                    guard let self else { return }
                    voiceConversation.finishedSpeaking(turnID: id)
                    status = voiceConversation.status
                }, canceled: { [weak self] id in
                    guard let self else { return }
                    voiceConversation.failed("Voice playback stopped. Start voice again when you’re ready.", turnID: id)
                    status = voiceConversation.status
                })
            },
            stopSpeaking: { [weak self] _ in self?.assistant.stopSpeaking() },
            scheduleNextTurn: { [weak self] id in
                guard let self else { return }
                voiceResumeTask?.cancel()
                voiceResumeTask = Task { [weak self] in
                    // Half duplex: do not feed the end of system playback into ASR.
                    do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
                    guard let self else { return }
                    voiceConversation.resumeListening(turnID: id)
                    status = voiceConversation.status
                }
            })
        voiceSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.ownerVerifiedExport.cancel()
                if self.isRecording && !self.isRecordingQuestion {
                    self.stopRecording()
                    self.announceToVoiceOver("Dictation stopped for sleep.")
                }
                guard self.voiceConversation.isActive else { return }
                stopVoiceConversation("Voice stopped for sleep. Start it again when you return.")
            }
        }
        voiceShutdownObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.companionNotchShuttingDown = true
                self.ownerVerifiedExport.cancel()
                self.companionNotchSubscriptions.removeAll()
                self.companionNotchOwnedPhase = nil
                self.stopVoiceConversation("Voice stopped because br0 is closing.")
                self.shortcuts.configure(.off)
                self.assistant.stopSpeaking()
            }
        }
    }

    private func cancelVoiceCapture(_ id: UUID) {
        voiceCaptureLimit?.cancel()
        voiceCaptureLimit = nil
        voiceResumeTask?.cancel()
        voiceResumeTask = nil
        if voiceRecordingTurnID == id { cancelRecording() }
        if voiceProcessingTurnID == id {
            voiceProcessingTask?.cancel()
            voiceProcessingTask = nil
            voiceProcessingTurnID = nil
            isProcessing = false
            refreshHistory()
            showIdleOverlay()
        }
    }

    private func verifySpeechAndMicrophone() -> Bool {
        let hasMicrophone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let hasSpeech = speechAuthorized
        guard hasMicrophone && hasSpeech else {
            finishCapture("Set up Microphone and the Speech Model in br0.", needsAttention: true)
            return false
        }
        return true
    }

    private func overlay() -> NotchOverlay {
        if let notch { return notch }
        let new = NotchOverlay()
        new.onHubExpansion = { [weak self] expanded in self?.setNotchHubExpanded(expanded) }
        notch = new
        updateNotchSettings()
        return new
    }

    private func updateNotchSettings() {
        notch?.configure(placement: notchPlacement, opensOnHover: notchOpensOnHover)
    }

    private func showIdleOverlay() {
        guard showIdleNotch else { notch?.hide(); restartNotchRefresh(); return }
        overlay().show("Ready when you are", phase: .idle)
        restartNotchRefresh()
    }

    func openNotchControls() {
        guard !captureBusy else { return }
        notchReset?.cancel()
        if showIdleNotch { showIdleOverlay() }
        else { showIdleNotch = true }
        overlay().openHub()
    }

    func openNotchReader(_ text: String) {
        guard !captureBusy, !assistant.isReplying else {
            status = "Finish recording or processing before opening the reader."
            return
        }
        notchReset?.cancel()
        if showIdleNotch { showIdleOverlay() }
        else { showIdleNotch = true }
        if !overlay().openReader(text) {
            status = "The reader needs a non-empty script of 16,000 characters or fewer and an available notch."
        }
    }

    func connectNotchCalendar() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .denied, .restricted, .writeOnly:
            openPrivacyPane("Calendars")
            return
        default: break
        }
        Task {
            notchCalendarEnabled = await meetingDetector.requestAccess()
            if !notchCalendarEnabled { status = "Allow Calendar access in System Settings to show events in the notch." }
            refreshNotchCalendar()
            renderNotchHub()
            if notchCalendarEnabled {
                refreshCalendarSnapshot()
                startCalendarWatch()
            }
        }
    }

    func connectNotchPlayback() {
        guard notchMediaPlayer != .off else { return }
        Task { await updateNotchPlayback(connect: true) }
    }

    func openNotchPlaybackSettings() { openPrivacyPane("Automation") }

    private func refreshNotchCalendar(now: Date = .now) {
        let refreshed = notchCalendarEnabled ? meetingDetector.nextNotchEvent(now: now) : nil
        guard refreshed != notchEvent else { return }
        notchEvent = refreshed
        notchEventRevision = UUID()
    }

    private func joinFromNotch(_ revision: UUID) {
        let now = Date()
        refreshNotchCalendar(now: now)
        renderNotchHub()
        guard revision == notchEventRevision, let link = notchEvent?.notchJoinLink(now: now) else {
            status = "That meeting changed. Check Today for the latest details."
            notch?.presentNotification(status)
            return
        }
        if !NSWorkspace.shared.open(link.url) {
            status = "Couldn’t open the meeting link."
            notch?.presentNotification(status)
        }
    }

    private func setNotchHubExpanded(_ expanded: Bool) {
        guard notchHubOpen != expanded else { return }
        if expanded { notchInsertionTarget = inserter.captureTarget() }
        notchHubOpen = expanded
        restartNotchRefresh()
    }

    private func restartNotchRefresh() {
        notchHubTask?.cancel()
        notchHubTask = nil
        guard showIdleNotch || notchHubOpen else { return }
        refreshNotchCalendar()
        renderNotchHub()
        notchHubTask = Task { [weak self] in
            var lastRefresh = Date.distantPast
            while !Task.isCancelled {
                guard let self else { return }
                if Date().timeIntervalSince(lastRefresh) >= 30 {
                    refreshNotchCalendar()
                    lastRefresh = Date()
                }
                if notchMediaPlayer != .off { await updateNotchPlayback() }
                if !Task.isCancelled { renderNotchHub() }
                do { try await Task.sleep(for: .seconds(notchHubOpen ? 5 : 15)) } catch { return }
            }
        }
    }

    private func watchNotchNotifications() {
        notchNotificationWatch?.cancel()
        notchNotificationWatch = nil
        guard showIdleNotch else { return }
        notchNotificationWatch = Task { [weak self] in
            while !Task.isCancelled {
                let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
                guard !Task.isCancelled, let self else { return }
                let latest = delivered.max { $0.date < $1.date }
                let text = latest.map { NotchNotificationObserver.preview(for: $0) }
                if let latest, let text { _ = observeNotchNotification(date: latest.date, text: text) }
                if notchNotification != text {
                    notchNotification = text
                    renderNotchHub()
                }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }

    private func observeNotchNotification(date: Date, text: String) -> Bool {
        guard showIdleNotch, date > lastNotchNotificationDate else { return false }
        lastNotchNotificationDate = date
        notchNotification = text
        renderNotchHub()
        guard !captureBusy, !text.isEmpty, let notch else { return false }
        return notch.presentNotification(text)
    }

    private func updateNotchPlayback(connect: Bool = false, command: NotchPlaybackCommand? = nil) async {
        let player = notchMediaPlayer
        guard notchPlaybackQueue.begin(player: player, command: command) else {
            renderNotchHub()
            return
        }
        defer {
            let next = notchPlaybackQueue.finish(selectedPlayer: notchMediaPlayer)
            renderNotchHub()
            if let next {
                Task { [weak self] in
                    guard let self, notchMediaPlayer == next.player else { return }
                    await updateNotchPlayback(command: next.command)
                }
            }
        }
        guard let pid = player.runningPID else {
            notchMediaPID = nil
            notchTrack = nil
            notchPlaybackStatus = "Open \(player.title) to show playback."
            renderNotchHub()
            return
        }
        if connect { notchPlaybackStatus = "Connecting to \(player.title)…" }
        renderNotchHub()
        do {
            let track = try await NotchMedia.read(player, pid: pid, connect: connect, command: command)
            guard !Task.isCancelled, player == notchMediaPlayer, pid == player.runningPID else { return }
            notchMediaPID = pid
            notchTrack = track
            notchPlaybackStatus = "Connected to \(player.title)."
        } catch {
            guard !Task.isCancelled, player == notchMediaPlayer, pid == player.runningPID else { return }
            notchMediaPID = nil
            notchTrack = nil
            notchPlaybackStatus = error.localizedDescription
        }
    }

    private func configureNotchClipboard() {
        if notchClipboardEnabled {
            notchClipboard.start { [weak self] in self?.renderNotchHub() }
        } else {
            notchClipboard.stop()
            notchCopyReset?.cancel()
            notchCopyFeedback = nil
        }
        renderNotchHub()
    }

    func clearNotchClipboard() {
        notchClipboard.clear()
        notchCopyReset?.cancel()
        notchCopyFeedback = nil
        renderNotchHub()
    }

    private func copyFromNotch(_ id: UUID) {
        guard notchClipboard.getEntry(id) != nil else { return }
        notchCopyReset?.cancel()
        notchCopyFeedback = .init(entryID: id, succeeded: notchClipboard.copy(id))
        renderNotchHub()
        notchCopyReset = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            self?.notchCopyFeedback = nil
            self?.renderNotchHub()
        }
    }

    private func favoriteFromNotch(_ id: UUID) {
        do {
            _ = try notchClipboard.toggleFavorite(id)
            notchClipboardError = nil
        } catch { notchClipboardError = error.localizedDescription }
        renderNotchHub()
    }

    private func renderNotchHub() {
        let enabled = notchMediaPID != nil && !notchPlaybackQueue.controlsDisabled
        let title = notchTrack?.displayTitle
        let calendarConnected = notchCalendarEnabled && meetingDetector.hasAccess
        let now = Date()
        let event = calendarConnected && notchEvent.map({ $0.end > now }) == true ? notchEvent : nil
        let joinLink = event?.notchJoinLink(now: now)
        let meetingTitle = event.map { String($0.title.prefix(160)) }
            ?? (calendarConnected ? "No upcoming events" : "Calendar")
        let mediaDetail = notchTrack?.artist.isEmpty == false ? notchTrack?.artist
            : (notchMediaPlayer == .off ? "Choose All apps in Settings" : notchPlaybackStatus)
        var summary = NotchHubSummary(meetingTitle: meetingTitle, meetingTime: event?.start,
                                     meetingIsInProgress: event.map { $0.start <= now } ?? false,
                                     joinMeetingID: joinLink == nil ? nil : notchEventRevision, joinMeetingProvider: joinLink?.provider,
                                     calendarNeedsConnection: !calendarConnected,
                                     status: assistant.isReplying ? "Thinking…" : "Ready", notification: notchNotification,
                                     mediaTitle: title, mediaDetail: mediaDetail, mediaBundleID: notchTrack?.sourceBundleID,
                                     mediaArtworkData: notchTrack?.artworkData,
                                     isPlaying: notchTrack?.playing == true,
                                     canPlayPause: enabled && notchTrack?.canPlayPause == true,
                                     canNext: enabled && notchTrack?.canNext == true,
                                     canPrevious: enabled && notchTrack?.canPrevious == true,
                                     canShuffle: enabled && notchTrack?.canShuffle == true, isShuffled: notchTrack?.isShuffled == true,
                                     clipboardEnabled: notchClipboardEnabled, clipboardEntries: notchClipboard.entries,
                                     clipboardFavorites: notchClipboard.favorites,
                                     clipboardMessage: notchClipboardError ?? notchClipboard.favoritesStatus,
                                     canAskAboutClipboard: !assistant.isReplying && !assistant.requestRemoteApproval,
                                     clipboardCopyFeedback: notchCopyFeedback,
                                     meetingPrompt: dueMeetingPrompt, canRecordMeeting: canRecordMeetingPrompt)
        summary.look = wingLook
        summary.companionState = assistant.isSpeaking ? .speaking : (assistant.isReplying ? .thinking : nil)
        notch?.setHub(summary) { [weak self] action in self?.handleNotchAction(action) }
    }

    private func handleNotchAction(_ action: NotchHubAction) {
        switch action {
        case .dictate:
            let target = notchInsertionTarget
            notchInsertionTarget = nil
            if !captureBusy { startRecording(target: target) }
        case .talk: openCompanion(.talk, speak: true)
        case .yap: openCompanion(.yap)
        case .teach: openCompanion(.teach)
        case .today: showMorningBrief()
        case .recall: openRecall()
        case .joinMeeting(let revision): joinFromNotch(revision)
        case .connectCalendar: connectNotchCalendar()
        case .copyClipboard(let id): copyFromNotch(id)
        case .favoriteClipboard(let id): favoriteFromNotch(id)
        case .askAboutClipboard(let id): askAboutClipboard(id)
        case .clipboardSettings: openSettingsWindow?()
        case .next: Task { await updateNotchPlayback(command: .next) }
        case .previous: Task { await updateNotchPlayback(command: .previous) }
        case .playPause: Task { await updateNotchPlayback(command: .playPause) }
        case .shuffle: Task { await updateNotchPlayback(command: .shuffle) }
        case .recordMeetingPrompt(let id): handleMeetingPrompt(.record, candidateID: id)
        case .joinMeetingPrompt(let id): handleMeetingPrompt(.join, candidateID: id)
        case .snoozeMeetingPrompt(let id): handleMeetingPrompt(.snooze, candidateID: id)
        case .dismissMeetingPrompt(let id): handleMeetingPrompt(.dismiss, candidateID: id)
        case .close: break
        }
    }

    private func askAboutClipboard(_ id: UUID) {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped before attaching a clipboard source.")
        }
        guard !assistant.isReplying, !assistant.requestRemoteApproval else {
            status = "Finish the current Ask request before attaching a clip."
            return
        }
        guard openWorkspace != nil else {
            status = "Choose Open br0 from the menu bar to continue."
            return
        }
        guard let clip = notchClipboard.getEntry(id) else {
            status = "That clipboard entry is no longer available."
            return
        }

        if let source = assistant.attachedContext {
            guard NSApp.modalWindow == nil, !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }) else {
                status = "Close the open br0 dialog before attaching a clip."
                return
            }
            let alert = NSAlert()
            alert.messageText = "Replace the source in Ask?"
            alert.informativeText = "You can review the clipboard text in Ask before sending a question."
            alert.addButton(withTitle: "Keep current source")
            alert.addButton(withTitle: "Replace source")
            Br0AppDelegate.prepareUserWorkspace()
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertSecondButtonReturn,
                  assistant.attachedContext?.id == source.id,
                  !assistant.isReplying, !assistant.requestRemoteApproval,
                  notchClipboard.getEntry(id) != nil else { return }
        }

        assistant.attach(label: "Clipboard text", text: clip.text)
        openCompanion(.talk)
        status = "Clipboard text attached. Review it before asking."
    }

    private func showCaptureOverlay() {
        notchReset?.cancel()
        let overlay = overlay()
        if isRecording {
            overlay.show(status, phase: .recording, level: audioLevel,
                primaryTitle: "Finish", primaryAction: { [weak self] in self?.stopRecording() },
                secondaryTitle: "Cancel", secondaryAction: { [weak self] in self?.cancelRecording() })
            return
        }
        if systemAudioActive, let title = copilotToggleTitle {
            overlay.show(status, phase: .recording, level: audioLevel,
                primaryTitle: "Finish", primaryAction: { [weak self] in self?.toggleSystemAudio() },
                secondaryTitle: title, secondaryAction: { [weak self] in self?.toggleMeetingCopilot() })
            return
        }
        overlay.show(status, phase: .recording, level: audioLevel,
            primaryTitle: "Finish", primaryAction: { [weak self] in
                guard let self else { return }
                if meetingActive { toggleMeeting() }
                else if systemAudioActive { toggleSystemAudio() }
            })
    }

    private var copilotToggleTitle: String? {
        if copilotArmed { return "Copilot off" }
        return meetingCopilotEnabled ? "Copilot on" : nil
    }

    private func startMeetingCopilot() {
        guard meetingCopilotEnabled, !copilotArmed, systemAudioActive else { return }
        let memories: [String]
        do {
            memories = try PersonalMemoryStore().load()
                .filter { $0.confirmation == .userConfirmed }
                .prefix(3).map(\.text)
        } catch {
            memories = []
        }
        let session = MeetingCopilotSession(
            generator: AppleFMCopilotGenerator(),
            userName: copilotUserName,
            scratchpad: meetingScratchpad,
            memory: Array(memories),
            isDictating: { [weak self] in
                guard let self else { return false }
                return isRecording || isRecordingQuestion || voiceConversation.isActive
            },
            isAssistantSpeaking: { [weak self] in self?.assistant.isSpeaking ?? false }
        )
        session.onPeek = { [weak self] suggestion in self?.showCopilotPeek(suggestion) }
        session.onMetric = { [weak self] outcome, ms in self?.logCopilot(outcome: outcome, ms: ms) }
        meetingCopilot = session
        copilotArmed = true
        overlay().setCopilotArmed(true)
        let locale = localeIdentifier
        let vocabulary = SpeechVocabulary.phrases(from: speechVocabulary)
        Task { [weak self, weak session] in
            guard let session else { return }
            let started = await session.start(localeIdentifier: locale, vocabulary: vocabulary)
            guard !started, let self, self.meetingCopilot === session else { return }
            self.meetingCopilot = nil
            self.copilotArmed = false
            self.overlay().setCopilotArmed(false)
            self.status = "Copilot can’t listen on this Mac right now. Recording continues."
            self.showCaptureOverlay()
        }
    }

    private func stopMeetingCopilot() {
        copilotPeekReset?.cancel()
        copilotPeekReset = nil
        guard copilotArmed || meetingCopilot != nil else { return }
        meetingCopilot?.stop()
        meetingCopilot = nil
        copilotArmed = false
        notch?.setCopilotArmed(false)
    }

    private func toggleMeetingCopilot() {
        if copilotArmed {
            stopMeetingCopilot()
        } else {
            startMeetingCopilot()
        }
        if systemAudioActive { showCaptureOverlay() }
    }

    private func showCopilotPeek(_ suggestion: CopilotSuggestion) {
        guard copilotArmed, systemAudioActive, !isRecording, !isProcessing else { return }
        copilotPeekReset?.cancel()
        overlay().show(suggestion.line, phase: .copilot,
            primaryTitle: "Say it your way",
            primaryAction: { [weak self] in
                guard let self else { return }
                self.meetingCopilot?.noteUsed()
                self.dismissCopilotPeek()
                self.startRecording()
            },
            secondaryTitle: "Dismiss",
            secondaryAction: { [weak self] in
                guard let self else { return }
                self.meetingCopilot?.noteDismissed()
                self.dismissCopilotPeek()
            })
        copilotPeekReset = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            guard self.overlay().currentPhase == .copilot else { return }
            if self.overlay().isPointerInsideNotch { return }
            self.meetingCopilot?.noteDismissed()
            self.dismissCopilotPeek()
        }
    }

    private func dismissCopilotPeek() {
        copilotPeekReset?.cancel()
        copilotPeekReset = nil
        meetingCopilot?.clearSuggestion()
        if systemAudioActive { showCaptureOverlay() } else { showIdleOverlay() }
    }

    private func logCopilot(outcome: MeetingCopilotSession.Outcome, ms: Int?) {
        RunTimingLog.live().append(.init(
            ts: ISO8601DateFormatter().string(from: Date()),
            kind: "copilot", outcome: outcome.rawValue,
            transcribeMs: 0, cleanMs: nil, insertMs: nil,
            totalMs: ms ?? 0,
            copilotQuestionToVisibleMs: ms,
            copilotOutcome: outcome.rawValue))
    }

    private func finishCapture(_ message: String, result: String? = nil, needsAttention: Bool = false) {
        audioLevel = 0
        status = message
        announceToVoiceOver(message)
        notchReset?.cancel()
        if let result {
            if playSoundCues { NSSound(named: "Tink")?.play() }
            overlay().show(message, phase: .finished, primaryTitle: "Copy", primaryAction: { [weak self] in
                self?.copyText(result)
                self?.showIdleOverlay()
            })
        } else {
            overlay().show(message, phase: needsAttention ? .attention : .finished)
        }
        notchReset = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(result == nil ? 4 : 9)) }
            catch { return }
            guard let self, !captureBusy else { return }
            showIdleOverlay()
        }
    }

    func toggleMeeting() {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped. Start the meeting recording again when you’re ready.")
            return
        }
        if meetingActive {
            recordingStoppedAt = Date()
            meetingActive = false
            do {
                processAudio(try meetingRecorder.stop(), kind: .meeting, owned: true)
            } catch {
                handleMicrophoneError(error, kind: .meeting)
            }
            return
        }
        guard !captureBusy, checkMeetingMicrophone(), confirmCapture(source: "your microphone") else { return }
        guard !captureBusy else { return }
        do {
            assistant.stopSpeaking()
            meetingRecorder.onLevel = { [weak self] level in self?.audioLevel = level }
            try meetingRecorder.start()
            recordingStartedAt = Date()
            recordingStoppedAt = nil
            meetingActive = true
            status = "Recording meeting microphone…"
            showCaptureOverlay()
        } catch {
            status = "Couldn’t start the meeting: \(error.localizedDescription)"
        }
    }

    var canRecordBothSources: Bool {
        if #available(macOS 15.0, *) { return true }
        return false
    }

    func toggleSystemAudio(includeMicrophone: Bool = false, promptedMeeting: MeetingPromptCandidate? = nil) {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped. Start Mac audio recording again when you’re ready.")
            return
        }
        guard !systemAudioChanging else { return }
        let meetingTitle = promptedMeeting?.meeting.title ?? scheduledMeetingTitle
        if systemAudioActive {
            releaseScheduledCapture()
            combinedCaptureLimit?.cancel()
            combinedCaptureLimit = nil
            combinedCaptureOwner = nil
        }
        if !systemAudioActive {
            guard !captureBusy else { return }
            if includeMicrophone, !canRecordBothSources {
                status = "Recording both sources requires macOS 15 or later."
                return
            }
            if includeMicrophone, !checkMeetingMicrophone() { return }
            let source = includeMicrophone ? "your microphone and audio playing on your Mac" : "audio playing on your Mac"
            guard confirmCapture(source: source, copilot: meetingCopilotEnabled) else { return }
            guard !captureBusy else {
                status = "Something else is already recording. Stop it, then try again."
                return
            }
            if let promptedMeeting {
                let fresh = meetingDetector.snapshot(now: .now)
                guard promptedMeeting.isCurrent(in: fresh, now: .now) else {
                    status = "The meeting changed. Check Calendar before recording."
                    return
                }
            }
            assistant.stopSpeaking()
        }
        let stopping = systemAudioActive
        if stopping {
            recordingStoppedAt = Date()
            stopMeetingCopilot()
        }
        let captureOwner = UUID()
        if !stopping { combinedCaptureOwner = captureOwner }
        systemAudioChanging = true
        Task { [self] in
            defer { systemAudioChanging = false }
            do {
                if stopping {
                    status = recordingBothSources ? "Combining meeting audio…" : "Finishing Mac audio…"
                    overlay().show(status, phase: .processing)
                    let url = try await systemAudioCapture.stop()
                    systemAudioActive = false
                    recordingBothSources = false
                    processAudio(url, kind: .system, owned: true, meetingTitle: meetingTitle)
                } else {
                    showSystemAudioPermissionHelp = false
                    try await systemAudioCapture.start(includeMicrophone: includeMicrophone)
                    recordingStartedAt = Date()
                    recordingStoppedAt = nil
                    systemAudioActive = true
                    recordingBothSources = includeMicrophone
                    if promptedMeeting != nil { scheduledMeetingTitle = meetingTitle }
                    status = includeMicrophone ? "Recording microphone and Mac audio…" : "Recording Mac audio…"
                    showCaptureOverlay()
                    startMeetingCopilot()
                    if includeMicrophone {
                        let limit = min(3 * 60 * 60, promptedMeeting.map { max(0, $0.meeting.end.timeIntervalSinceNow) } ?? 3 * 60 * 60)
                        combinedCaptureLimit = Task { [weak self] in
                            do { try await Task.sleep(for: .seconds(limit)) } catch { return }
                            guard let self, combinedCaptureOwner == captureOwner,
                                  systemAudioActive, recordingBothSources else { return }
                            toggleSystemAudio()
                        }
                    }
                }
            } catch {
                systemAudioActive = false
                handleSystemAudioError(error)
            }
        }
    }

    private func handleSystemAudioError(_ error: Error) {
        defer { recordingStartedAt = nil; recordingStoppedAt = nil; stopMeetingCopilot() }
        releaseScheduledCapture()
        combinedCaptureLimit?.cancel()
        combinedCaptureLimit = nil
        combinedCaptureOwner = nil
        recordingBothSources = false
        if case let SystemAudioCaptureError.partialTracks(_, urls) = error {
            // Dual capture writes its audio directly into the app's Recovery directory.
            var receiptFailure = false
            if let start = recordingStartedAt,
               let receipt = CaptureReceipt(startedAt: start, endedAt: recordingStoppedAt ?? Date()) {
                for url in urls {
                    do { try CaptureReceiptStore(root: LocalStore.shared.root).save(receipt, for: url) }
                    catch { receiptFailure = true }
                }
            }
            refreshHistory()
            let detail = urls.isEmpty ? "" : " Available tracks are in History. Each can be transcribed separately."
            let timing = receiptFailure ? " Some capture times couldn’t be saved." : ""
            finishCapture(error.localizedDescription + detail + timing, needsAttention: true)
            return
        }
        let systemError = error as NSError
        let lower = error.localizedDescription.lowercased()
        showSystemAudioPermissionHelp = lower.contains("permission") || lower.contains("tcc") ||
            (systemError.domain == SCStreamErrorDomain && systemError.code == SCStreamError.Code.userDeclined.rawValue)
        let message = showSystemAudioPermissionHelp ? "System audio access is off. Enable it in Privacy & Security, then retry." : "System audio: \(error.localizedDescription)"
        finishCaptureFailure(message, recovering: (error as? SystemAudioCaptureError)?.recoveryURL, kind: .system)
    }

    private func handleMicrophoneError(_ error: Error, kind: CaptureKind) {
        defer { recordingStartedAt = nil; recordingStoppedAt = nil }
        if case let AudioCaptureError.incompleteRecording(url, cause) = error {
            finishCaptureFailure("Microphone ended early: \(cause.localizedDescription)", recovering: url, kind: kind)
        } else {
            finishCapture("Microphone: \(error.localizedDescription)", needsAttention: true)
        }
    }

    private func finishCaptureFailure(_ message: String, recovering url: URL?, kind: CaptureKind) {
        guard let url else { finishCapture(message, needsAttention: true); return }
        var keptURL: URL?
        do {
            let saved = try LocalStore.shared.keepRecording(url, prefix: kind.rawValue)
            keptURL = saved
            if let start = recordingStartedAt,
               let receipt = CaptureReceipt(startedAt: start, endedAt: recordingStoppedAt ?? Date()) {
                try CaptureReceiptStore(root: LocalStore.shared.root).save(receipt, for: saved)
            }
            refreshHistory()
            finishCapture("\(message) · Retry in History.", needsAttention: true)
        } catch {
            refreshHistory()
            finishCapture("\(message) · Recovery file: \((keptURL ?? url).path)", needsAttention: true)
        }
    }

    func openSystemAudioSettings() { openPrivacyPane("ScreenCapture") }

    private func checkMeetingMicrophone() -> Bool {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            status = "Allow microphone access for both sides of a call."
            showingSetup = true
            return false
        }
        return true
    }

    private func confirmCapture(source: String, copilot: Bool = false) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Start recording?"
        alert.informativeText = "br0 will record \(source). Confirm that everyone being recorded has consented."
        if copilot {
            alert.informativeText += "\n\nCopilot listens to the call on this Mac only and suggests replies on the notch. It never speaks or sends anything."
        }
        if !speechAuthorized {
            alert.informativeText += "\n\nSpeech isn’t ready. Audio will stay in History until you set up speech and choose Retry."
        } else if keepCallAudio {
            alert.informativeText += "\n\nbr0 will keep the audio in Recordings along with local notes and a transcript."
        } else {
            alert.informativeText += "\n\nbr0 keeps the notes and transcript. It removes recovery audio after a successful save. To keep audio, cancel and turn on Keep audio in Meetings."
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Everyone consents · Record")
        consentAlertPending = true
        defer { consentAlertPending = false }
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func processAudio(_ url: URL, kind: CaptureKind, owned: Bool,
                              target: TextInserter.Target? = nil, meetingTitle: String? = nil, revealQuestion: Bool = false,
                              voiceTurnID: UUID? = nil) {
        let processStartedAt = Date()
        let feedbackMsValue = stopRequestedAt.map { Int(Date().timeIntervalSince($0) * 1000) }
        stopRequestedAt = nil
        overlay().show("Transcribing on this Mac…", phase: .processing)
        let receiptFromCapture = recordingStartedAt.flatMap { start in
            recordingStoppedAt.flatMap { CaptureReceipt(startedAt: start, endedAt: $0) }
        }
        recordingStartedAt = nil
        recordingStoppedAt = nil
        let recording: URL
        let receipt: CaptureReceipt?
        var preparedRecording: URL?
        do {
            recording = owned ? try LocalStore.shared.keepRecording(url, prefix: kind.rawValue) : url
            preparedRecording = recording
            if owned {
                let receipts = CaptureReceiptStore(root: LocalStore.shared.root)
                if let receiptFromCapture {
                    try receipts.save(receiptFromCapture, for: recording)
                    receipt = receiptFromCapture
                } else {
                    receipt = try receipts.load(for: recording)
                }
            } else { receipt = nil }
        } catch {
            refreshHistory()
            finishCapture("Couldn’t prepare recovery details. Audio: \((preparedRecording ?? url).path)", needsAttention: true)
            if let voiceTurnID { voiceConversation.failed(status, turnID: voiceTurnID) }
            return
        }
        if kind.isMeeting && owned && !speechAuthorized {
            refreshHistory()
            finishCapture("Audio saved in History. Set up speech, then choose Retry.", needsAttention: true)
            return
        }
        isProcessing = true
        audioLevel = 0
        status = "Transcribing on this Mac…"
        partialTranscript = ""
        notchReset?.cancel()
        overlay().show(status, phase: .processing)
        let mode = self.mode
        let locale = localeIdentifier
        let vocabulary = SpeechVocabulary.phrases(from: speechVocabulary)
        let notesFromUser = meetingScratchpad.trimmingCharacters(in: .whitespacesAndNewlines)
        let writingStyle = assistant.effectiveWritingPreferences
        let capturedAt = receipt?.startedAt ?? Date()
        let captureHeader = receipt.map { "\($0.markdown)\n" } ?? ""
        if let voiceTurnID { voiceProcessingTurnID = voiceTurnID }
        let processingID = UUID()
        transcriptionTaskID = processingID
        let task = Task {
            var voiceTranscript: String?
            var voiceFailure: String?
            let startedAt = Date()
            var transcribeMs = 0
            var cleanMs: Int? = nil
            var insertMs: Int? = nil
            var rejectedEditFlag: Bool? = nil
            var prepareMsValue: Int? = nil
            var saveMsValue: Int? = nil
            var saveFailed = false
            var outcome = "failed"
            defer {
                if transcriptionTaskID == processingID {
                    transcriptionTaskID = nil
                    transcriptionTask = nil
                }
                if voiceTurnID == nil { partialTranscript = "" }
                if let voiceTurnID {
                    if voiceProcessingTurnID == voiceTurnID {
                        voiceProcessingTurnID = nil
                        voiceProcessingTask = nil
                        isProcessing = false
                        refreshHistory()
                        if let voiceFailure { voiceConversation.failed(voiceFailure, turnID: voiceTurnID) }
                        else if let voiceTranscript { voiceConversation.transcribed(voiceTranscript, turnID: voiceTurnID) }
                        status = voiceConversation.status
                    }
                } else {
                    isProcessing = false
                    refreshHistory()
                }
                RunTimingLog.live().append(.init(
                    ts: ISO8601DateFormatter().string(from: Date()),
                    kind: kind.rawValue, outcome: outcome,
                    transcribeMs: transcribeMs, cleanMs: cleanMs, insertMs: insertMs,
                    totalMs: Int(Date().timeIntervalSince(startedAt) * 1000),
                    rejectedEdit: rejectedEditFlag,
                    prepareMs: prepareMsValue, saveMs: saveMsValue, feedbackMs: feedbackMsValue))
            }
            do {
                if kind.isMeeting, owned, let checkpoint = try meetingCheckpoints.load(for: recording) {
                    status = "Finishing saved meeting notes…"
                    try completeMeeting(checkpoint, recording: recording)
                    outcome = "meetingSaved"
                    return
                }
                let transcribeStartedAt = Date()
                let raw = try await transcriber.transcribe(url: recording, localeIdentifier: locale, vocabulary: vocabulary,
                    onProgress: { progress in
                        guard kind.isMeeting, progress.totalSeconds > 45, self.isProcessing else { return }
                        self.status = "Transcribing on this Mac · \(Int(progress.fractionCompleted * 100))%"
                    }, onPartial: { text in
                        guard voiceTurnID == nil, self.isProcessing else { return }
                        self.partialTranscript = String(text.suffix(360))
                    })
                transcribeMs = Int(Date().timeIntervalSince(transcribeStartedAt) * 1000)
                prepareMsValue = Int(transcribeStartedAt.timeIntervalSince(processStartedAt) * 1000)
                if let voiceTurnID {
                    guard !Task.isCancelled, voiceConversation.isActive,
                          voiceConversation.turnID == voiceTurnID, voiceProcessingTurnID == voiceTurnID else { return }
                }
                if kind.isMeeting {
                    status = "Preparing meeting notes…"
                    let actions = ActionIntelligenceEngine.detect(in: raw)
                    let summary = await MeetingNotesEngine.generate(transcript: raw, writingPreferences: writingStyle)
                    let personalNotes = notesFromUser.isEmpty ? "" : "## Your notes\n\n\(notesFromUser)\n\n"
                    meetingNotes = "\(captureHeader)\(personalNotes)\(summary)\n\n## Source transcript\n\n\(raw)\n"
                    let title = meetingTitle.map { String($0.prefix(256)) } ?? "Meeting"
                    let language = LanguageDetector.detect(raw)
                    if owned {
                        let checkpoint = try meetingCheckpoints.stage(for: recording, title: title,
                            startTime: capturedAt, notes: meetingNotes, language: language,
                            actions: actions, scratchpad: String(notesFromUser.prefix(16_000)))
                        try completeMeeting(checkpoint, recording: recording)
                        return
                    }
                    pendingActions = actions
                    let recordID = UUID().uuidString
                    try LocalStore.shared.save(name: "meeting-\(recordID).md", content: meetingNotes)
                    recentCapture = .init(kind: .meeting, content: meetingNotes)
                    do {
                        try SQLiteStore.shared.saveMeetingAndActions(
                            id: recordID, title: title, startTime: capturedAt, audioFile: nil,
                            transcriptFile: nil, notesFile: "meeting-\(recordID).md",
                            language: language, actions: actions
                        )
                    } catch {
                        finishCapture("Notes saved in History, but follow-ups couldn’t be saved. Your audio file is unchanged.", needsAttention: true)
                        outcome = "partial"
                        return
                    }
                    outcome = "meetingSaved"
                    finishCapture("Meeting notes saved locally", result: meetingNotes)
                    if meetingScratchpad.trimmingCharacters(in: .whitespacesAndNewlines) == notesFromUser { meetingScratchpad = "" }
                } else if kind == .assistant {
                    try LocalStore.shared.save(name: "question-\(UUID().uuidString).md", content: "# Spoken question\n\n\(captureHeader)\(raw)\n")
                    if voiceTurnID != nil {
                        voiceTranscript = OutputStyle.cleanedTranscript(raw)
                        finishCapture("Voice turn saved locally")
                    } else if revealQuestion {
                        assistant.appendSpokenQuestion(OutputStyle.cleanedTranscript(raw))
                        askSelectionRequest = UUID()
                        if let workspace = NSApp.windows.first(where: { $0.title == "br0" }) {
                            NSApp.activate(ignoringOtherApps: true)
                            workspace.makeKeyAndOrderFront(nil)
                        }
                        finishCapture("Question ready. Open br0 to review and ask.")
                    } else {
                        assistant.appendSpokenQuestion(OutputStyle.cleanedTranscript(raw))
                        finishCapture("Question ready to review")
                    }
                    outcome = "saved"
                } else {
                    if SpeechVocabulary.isVocabularyEcho(raw, phrases: vocabulary) {
                        finishCapture("That was just your word list reading back. Nothing inserted.")
                        return
                    }
                    let cleanStartedAt = Date()
                    let edited = await VoiceDNAEngine.process(raw: raw, mode: mode, vocabulary: vocabulary)
                    cleanMs = Int(Date().timeIntervalSince(cleanStartedAt) * 1000)
                    let rejectedEdit = edited.isEmpty || IntegrityGuard.changedEntities(original: raw, rewritten: edited)
                        || SpeechVocabulary.losesPreferredPhrase(in: raw, rewritten: edited, phrases: vocabulary)
                    rejectedEditFlag = rejectedEdit
                    let output = rejectedEdit && mode != .verbatim ? VoiceDNAEngine.clean(raw, vocabulary: vocabulary) : edited
                    lastTranscript = raw
                    lastOutput = output
                    recentCapture = .init(kind: .dictation, content: output)
                    let text = "# Transcript\n\n\(captureHeader)\(raw)\n\n## Output (\(mode.label))\n\n\(output)\n"
                    let insertStartedAt = Date()
                    let inserted = inserter.insert(output: output, into: target)
                    insertMs = Int(Date().timeIntervalSince(insertStartedAt) * 1000)
                    outcome = inserted ? "inserted" : (inserter.lastInsertionOutcome == .noFieldFocused ? "noField" : "refused")
                    let saveStartedAt = Date()
                    do { try LocalStore.shared.save(name: "transcript-\(UUID().uuidString).md", content: text) }
                    catch { saveFailed = true }
                    saveMsValue = Int(Date().timeIntervalSince(saveStartedAt) * 1000)
                    let insertionStatus: String
                    if inserted {
                        insertionStatus = inserter.lastInsertionUsedPaste ? "Paste requested at your cursor" : "Inserted at your cursor"
                    } else if inserter.lastInsertionOutcome == .noFieldFocused {
                        insertionStatus = "Transcript ready. Focus a text field, then use Copy to paste it there."
                    } else {
                        insertionStatus = "Transcript ready. Insertion was refused here; review it, then copy."
                    }
                    finishCapture(saveFailed ? insertionStatus + " Transcript save failed; audio kept in History to retry." : insertionStatus, result: output)
                }
                if owned && !saveFailed {
                    do {
                        try FileManager.default.removeItem(at: recording)
                        try CaptureReceiptStore(root: LocalStore.shared.root).remove(for: recording)
                    } catch { status += " · Couldn’t remove the saved recovery files." }
                }
            } catch {
                if transcribeMs == 0 { transcribeMs = Int(Date().timeIntervalSince(startedAt) * 1000) }
                if case let SpeechError.partialFailure(partial, completedSeconds) = error {
                    outcome = "partial"
                    if let voiceTurnID { voiceFailure = "Transcription stopped partway. The completed part was saved." }
                    try? LocalStore.shared.save(name: "partial-\(UUID().uuidString).md",
                        content: "# Partial transcript (first \(Int(completedSeconds))s)\n\n\(captureHeader)\(partial)\n")
                    finishCapture("Transcribed first \(Int(completedSeconds))s and saved it. The recording is in History to retry the rest.", needsAttention: true)
                } else if error is CancellationError {
                    outcome = "canceled"
                    if let voiceTurnID { voiceFailure = "Dictation canceled" }
                    finishCapture("Dictation canceled")
                } else {
                    if let voiceTurnID {
                        guard !Task.isCancelled, voiceProcessingTurnID == voiceTurnID,
                              voiceConversation.turnID == voiceTurnID else { return }
                        voiceFailure = "Couldn’t transcribe this voice turn: \(error.localizedDescription). Audio is available to retry in History."
                    }
                    let suffix = owned ? " · Recording saved to retry in History." : ""
                    finishCapture("Couldn’t finish processing: \(error.localizedDescription)\(suffix)", needsAttention: true)
                }
            }
        }
        transcriptionTask = task
        if voiceTurnID != nil { voiceProcessingTask = task }
    }

    private func completeMeeting(_ checkpoint: MeetingCheckpoint, recording: URL) throws {
        try meetingCheckpoints.commit(checkpoint, database: .shared)
        meetingNotes = (try? String(contentsOf: LocalStore.shared.root.appendingPathComponent(checkpoint.notesFilename), encoding: .utf8))
            ?? checkpoint.notes
        pendingActions = checkpoint.actionItems
        recentCapture = .init(kind: .meeting, content: meetingNotes)
        if meetingScratchpad.trimmingCharacters(in: .whitespacesAndNewlines) == checkpoint.scratchpad { meetingScratchpad = "" }
        do {
            try meetingCheckpoints.finish(checkpoint, recording: recording, keepAudio: keepCallAudio)
            try CaptureReceiptStore(root: LocalStore.shared.root).remove(for: recording)
            finishCapture(keepCallAudio ? "Audio and meeting notes saved locally" : "Meeting notes saved locally", result: meetingNotes)
        } catch {
            finishCapture("Notes saved. Check History and Recordings before retrying audio cleanup.", result: meetingNotes)
        }
    }

    func retryRecording(_ url: URL) {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped. Choose Retry again when you’re ready.")
            return
        }
        guard !captureBusy, recoveryFiles.contains(url) else { return }
        let kind = CaptureKind.allCases.first { url.lastPathComponent.hasPrefix("\($0.rawValue)-") } ?? .dictation
        processAudio(url, kind: kind, owned: true)
    }

    func refreshHistory() {
        history = LocalStore.shared.entries()
        recoveryFiles = LocalStore.shared.recoveryEntries()
        do { followUps = try SQLiteStore.shared.listActionsChecked() }
        catch {
            followUps = []
            status = "Follow-ups unavailable (\(error.localizedDescription)). Your saved items are unchanged."
        }
    }

    func openRecall() {
        guard !voiceConversation.isActive, !captureBusy,
              !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }) else {
            status = "Finish the active task before searching."
            return
        }
        Br0AppDelegate.prepareUserWorkspace()
        showingRecall = true
        openWorkspace?()
        NSApp.activate(ignoringOtherApps: true)
    }

    func requestCompanion(_ action: CompanionPanelController.Action) {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped before opening another br0 workflow.")
        }
        companionAction = action
        compactWorkspace = false
        askSelectionRequest = UUID()
    }

    func openCompanion(_ action: CompanionPanelController.Action, speak: Bool = false) {
        guard let openWorkspace else {
            status = "Choose Open br0 from the menu bar to continue."
            return
        }
        Br0AppDelegate.prepareUserWorkspace()
        guard !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }) else {
            status = "Close the current dialog before opening the companion."
            return
        }
        requestCompanion(action)
        openWorkspace()
        NSApp.activate(ignoringOtherApps: true)
        if speak, !captureBusy, !assistant.isReplying,
           !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }) {
            startRecording(forAssistant: true)
        }
    }

    func askAboutSelectedText() {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped before attaching selected text.")
        }
        let selection = inserter.selectedText()
        requestCompanion(.talk)
        guard !assistant.isReplying else {
            status = "Wait for the reply or stop it before attaching another source."
            return
        }
        guard AXIsProcessTrusted() else {
            status = "Enable Accessibility in Settings to attach a selection. You can also paste text into Ask."
            return
        }
        guard let selection else {
            status = "Select some text in another app, then choose Ask About Selected Text from the menu bar."
            return
        }
        guard assistant.attachedContext == nil else {
            status = "Remove the current source before attaching the selection."
            return
        }
        assistant.attach(label: selection.appName, text: selection.text)
        status = "Selection attached. Review it before asking."
    }

    func setFollowUp(_ record: ActionRecord, status newStatus: ActionRecord.State) {
        do {
            try SQLiteStore.shared.updateActionStatus(id: record.id, status: newStatus)
            refreshHistory()
            status = newStatus == .done ? "Follow-up completed" : "Follow-up is open"
        } catch {
            status = "Couldn’t update the follow-up. Try again."
        }
    }

    func historyLabel(_ url: URL) -> String {
        let date = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
        let kind = url.lastPathComponent.components(separatedBy: "-").first ?? "Recording"
        let label = kind == "system" ? "System audio" : kind.capitalized
        guard let date else { return label }
        return "\(label) · \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    func historyText(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    func historyMatches(_ url: URL, query: String) -> Bool {
        query.isEmpty || historyLabel(url).localizedCaseInsensitiveContains(query) ||
            historyText(url)?.localizedCaseInsensitiveContains(query) == true
    }

    func exportData() {
        ownerVerifiedExport.start(readiness: { [weak self] in
            guard let self else { return "br0 is unavailable. No files were copied." }
            return captureBusy || voiceConversation.isActive
                ? "Finish voice, recording or processing before exporting data. No files were copied." : nil
        }, revision: { [weak self] in self?.assistant.dataResetID ?? UUID() }, chooseDirectory: {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.prompt = "Export"
            return panel.runModal() == .OK ? panel.url : nil
        }, writeExport: { [weak self] url in
            guard let self else { throw ExportVerificationError.changed }
            try OwnerVerifiedExport.validateDestination(url, localRoot: LocalStore.shared.root)
            return try LocalStore.shared.export(to: url, preferences: [
                "speechLanguage": localeIdentifier,
                "speechVocabulary": speechVocabulary,
                "writingPreferences": assistant.writingPreferences,
                "learnFromEdits": String(assistant.learnFromEdits),
                "writingHabits": String(decoding: try JSONEncoder().encode(assistant.habits), as: UTF8.self),
                "writingExamples": assistant.effectiveWritingExamples,
                "unsavedMeetingNotes": String(meetingScratchpad.prefix(16_000))
            ])
        })
    }

    func deleteData() {
        guard !captureBusy, !ownerVerifiedExport.isBusy else { return }
        let alert = NSAlert()
        alert.messageText = "Delete saved content?"
        alert.informativeText = "This deletes transcripts, conversations, meeting and personal notes, follow-ups, saved and recovery recordings, saved knowledge, project checkpoints, clipboard history and favorites. It also clears unsent questions, vocabulary, learned style, writing preferences and examples, br0 reminders and scheduled recordings."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        guard !captureBusy else { status = "Finish recording or processing before deleting data."; return }
        morningBriefEpoch = UUID()
        morningBrief.hide()
        calendarWatch?.cancel()
        calendarWatch = nil
        meetingSchedule?.setEnabled(false)
        if voiceConversation.isActive { stopVoiceConversation("Voice stopped because local data was deleted.") }
        assistant.cancel()
        do {
            try SQLiteStore.shared.deleteAll()
            try LocalStore.shared.deleteAll()
            try notchClipboard.clearFavorites()
            notchClipboardError = nil
            clearNotchClipboard()
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            lastTranscript = ""
            lastOutput = ""
            recentCapture = nil
            partialTranscript = ""
            keepCallAudio = false
            showingRecall = false
            meetingNotes = ""
            meetingScratchpad = ""
            pendingActions = []
            speechVocabulary = ""
            assistant.resetAfterDeletion()
            messagingCarry.session = MessagingSession()
            meetingSchedule = try MeetingSchedule(fileURL: LocalStore.shared.root
                .appendingPathComponent("MeetingAssist", isDirectory: true).appendingPathComponent("schedule.json"))
            armedMeetingIDs = []
            calendarMeetings = []
            clearMeetingPrompt()
            meetingPromptSchedule = .init()
            UserDefaults.standard.removeObject(forKey: "MeetingPromptSchedule")
            suggestionSchedule = .init()
            UserDefaults.standard.removeObject(forKey: "SuggestionSchedule")
            refreshHistory()
            status = "Local data deleted"
        } catch {
            refreshHistory()
            status = "Couldn’t delete all data: \(error.localizedDescription)"
        }
    }

    func scheduleReminder(for item: ActionItem) {
        Task {
            do {
                let center = UNUserNotificationCenter.current()
                guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                    status = "Allow notifications in System Settings to set reminders."
                    return
                }
                let content = UNMutableNotificationContent()
                content.title = "br0 reminder"
                content.body = item.task
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
                try await center.add(UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: trigger))
                status = "Reminder scheduled in one hour"
            } catch {
                status = "Couldn’t schedule reminder: \(error.localizedDescription)"
            }
        }
    }

    func copyText(_ text: String) {
        guard !text.isEmpty else { return }
        status = ClipboardSnapshot.copyText(text) ? "Copied to clipboard" : "Couldn’t copy safely. Select the text to copy it."
    }

    /// Strict chosen-window insert for messaging drafts. The caller supplies the
    /// frozen target and its identity check; dictation keeps its own path.
    func insertStrict(_ text: String, into target: TextInserter.Target, isValid: @escaping @MainActor () -> Bool) -> Bool {
        inserter.insertStrict(output: text, into: target, isValid: isValid)
    }

    func prepareDraft(for item: ActionItem) {
        Task { copyText(await ActionIntelligenceEngine.draft(for: item, style: mode.label)) }
    }

    func transcribeFile(asMeeting: Bool = false) {
        if voiceConversation.isActive {
            stopVoiceConversation("Voice stopped. Choose the audio file again when you’re ready.")
            return
        }
        guard !captureBusy else { return }
        guard speechAuthorized else {
            status = "Set up the Speech Model before transcribing an audio file."
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url, !captureBusy {
            processAudio(url, kind: asMeeting ? .meeting : .dictation, owned: false,
                         meetingTitle: asMeeting ? url.deletingPathExtension().lastPathComponent : nil)
        }
    }

    func runDiagnostics() {
        let alert = NSAlert()
        alert.messageText = "br0 Diagnostics"
        alert.informativeText = Diagnostics.run()
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    func checkMeetings() {
        Task {
            guard await meetingDetector.requestAccess() else {
                upcomingMeetings = []
                status = "Calendar access is disabled."
                return
            }
            refreshCalendarSnapshot()
            guard calendarSnapshotReady else { return }
            status = calendarMeetings.isEmpty ? "No online meetings in the next 24 hours" : "Found \(calendarMeetings.count) upcoming meetings"
            startCalendarWatch()
        }
    }

    private func refreshCalendarSnapshot() {
        calendarSnapshotReady = false
        guard meetingDetector.hasAccess else {
            clearMeetingPrompt()
            calendarMeetings = []
            if meetingAssistEnabled { meetingAssistEnabled = false }
            calendarWatch?.cancel()
            calendarWatch = nil
            status = "Calendar access is off. Meeting assistance is paused."
            return
        }
        guard meetingSchedule != nil else { status = "The meeting schedule is unavailable."; return }
        calendarMeetings = meetingDetector.snapshot(now: Date())
        do {
            try meetingSchedule?.reconcile(availableMeetings: calendarMeetings)
            calendarSnapshotReady = true
        } catch {
            meetingAssistEnabled = false
            status = "Meeting assistance paused because calendar changes couldn’t be saved. Check Calendar to retry."
        }
        armedMeetingIDs = meetingSchedule?.armedIDs ?? []
    }

    func openMeeting(_ meeting: ScheduledMeeting) {
        guard let url = meeting.joinURL, MeetingJoinLink.validated(url) != nil else {
            status = "This event has no supported meeting link."
            return
        }
        if !NSWorkspace.shared.open(url) { status = "Couldn’t open the meeting link." }
    }

    func savePersonalMeetingNote() {
        let text = meetingScratchpad.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        do {
            try LocalStore.shared.save(name: "note-\(UUID().uuidString).md", content: "# My notes\n\n\(text)\n")
            recentCapture = .init(kind: .note, content: text)
            meetingScratchpad = ""
            refreshHistory()
            status = "Personal note saved in History."
        } catch { status = "Couldn’t save the note: \(error.localizedDescription)" }
    }

    func armMeeting(_ meeting: ScheduledMeeting) {
        guard speechAuthorized else { status = "Set up the Speech Model before arming a recording."; return }
        guard CGPreflightScreenCaptureAccess() else {
            showSystemAudioPermissionHelp = true
            status = "Set up system audio access before arming a recording."
            return
        }
        let recordBoth = canRecordBothSources && microphoneAuthorized
        let alert = NSAlert()
        alert.messageText = "Prepare \(meeting.title)?"
        alert.informativeText = recordBoth
            ? "At the scheduled start, br0 will open the call link and record your microphone plus audio playing on this Mac. The call may still need you to join or be admitted. Keep br0 open. Recording stops at the event’s end or after three hours, and you can stop sooner. Arm only after participants have agreed to recording."
            : "At the scheduled start, br0 will open the call link and record audio playing on this Mac. The call may still need you to join or be admitted. Your microphone is not included. Keep br0 open. Recording stops at the event’s end or after three hours, and you can stop sooner. Arm only after participants have agreed to recording."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Participants agreed, arm recording")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        refreshCalendarSnapshot()
        guard calendarSnapshotReady, calendarMeetings.contains(meeting) else {
            status = "This meeting changed or couldn’t be refreshed. Check Calendar and review it again."
            return
        }
        do {
            let now = Date()
            try meetingSchedule?.arm(meeting, now: now, consent: .init(
                participantsConsentConfirmed: true, source: recordBoth ? .bothSources : .macAudio, openMeetingLink: true, confirmedAt: now))
            guard meetingSchedule != nil else { status = "The meeting schedule is unavailable."; return }
            status = "Armed for \(meeting.start.formatted(date: .omitted, time: .shortened)). Keep br0 open."
            meetingAssistEnabled = true
            armedMeetingIDs = meetingSchedule?.armedIDs ?? []
            startCalendarWatch()
            processMeetingSchedule()
        } catch { status = error.localizedDescription }
    }

    func cancelArmedMeeting(_ meeting: ScheduledMeeting) {
        do {
            try meetingSchedule?.cancel(meetingID: meeting.id)
            armedMeetingIDs = meetingSchedule?.armedIDs ?? []
            processMeetingSchedule()
        } catch { status = error.localizedDescription }
    }

    private func startCalendarWatch() {
        guard calendarWatch == nil else { return }
        calendarWatch = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                refreshCalendarSnapshot()
                processMeetingSchedule()
                updateMeetingPrompt()
                evaluateProactiveSuggestions()
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
    }

    var canRecordMeetingPrompt: Bool {
        !captureBusy && canRecordBothSources && speechAuthorized && microphoneAuthorized && CGPreflightScreenCaptureAccess()
    }

    private func saveMeetingPromptSchedule() {
        if let data = try? JSONEncoder().encode(meetingPromptSchedule) {
            UserDefaults.standard.set(data, forKey: "MeetingPromptSchedule")
        }
    }

    private func clearMeetingPrompt() {
        dueMeetingPrompt = nil
        meetingPrompt.hide()
        notch?.dismissMeetingPrompt()
        renderNotchHub()
    }

    private func updateMeetingPrompt() {
        let now = Date()
        guard meetingRemindersEnabled, calendarSnapshotReady, meetingDetector.hasAccess else {
            if dueMeetingPrompt != nil { clearMeetingPrompt() }
            return
        }
        let candidates = calendarMeetings.filter { !armedMeetingIDs.contains($0.id) && $0.id != scheduledMeetingID }
        if let pending = dueMeetingPrompt {
            if !pending.isCurrent(in: candidates, now: now) || captureBusy
                || now >= pending.meeting.start.addingTimeInterval(MeetingPromptSchedule.lateGrace) {
                clearMeetingPrompt()
            } else {
                return
            }
        }
        guard !captureBusy, !assistant.isReplying, !morningBrief.isVisible,
              NSApp.modalWindow == nil, !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }),
              let candidate = meetingPromptSchedule.due(in: candidates, now: now, enabled: true) else { return }
        dueMeetingPrompt = candidate
        renderNotchHub()
        let shown: Bool
        if showIdleNotch {
            let overlay = overlay()
            overlay.show("Meeting time", phase: .idle)
            shown = overlay.presentMeetingPrompt()
        } else {
            shown = meetingPrompt.show(candidate, canRecord: canRecordMeetingPrompt) { [weak self] candidate, action in
                self?.handleMeetingPrompt(action, candidateID: candidate.presentationID)
            }
        }
        if shown {
            meetingPromptSchedule.markPresented(candidate, now: now)
            saveMeetingPromptSchedule()
        } else {
            clearMeetingPrompt()
        }
    }

    func handleMeetingPrompt(_ action: MeetingPromptController.Action, candidateID: UUID) {
        guard let candidate = dueMeetingPrompt, candidate.presentationID == candidateID else { return }
        let now = Date()
        let fresh = meetingDetector.snapshot(now: now)
        guard meetingRemindersEnabled, candidate.isCurrent(in: fresh, now: now),
              !captureBusy else {
            clearMeetingPrompt()
            status = "The meeting changed or recording is busy. Check Calendar to continue."
            return
        }
        clearMeetingPrompt()
        switch action {
        case .record:
            guard canRecordMeetingPrompt else {
                status = "Finish microphone, speech and Mac audio setup before recording."
                openWorkspace?()
                return
            }
            toggleSystemAudio(includeMicrophone: true, promptedMeeting: candidate)
        case .join:
            guard let link = candidate.meeting.notchJoinLink(now: now) else {
                status = "This event has no current supported meeting link."
                return
            }
            if !NSWorkspace.shared.open(link.url) { status = "Couldn’t open the meeting link." }
        case .snooze:
            meetingPromptSchedule.snooze(candidate, now: now)
            saveMeetingPromptSchedule()
        case .dismiss: break
        }
    }

    private func evaluateProactiveSuggestions() {
        guard proactiveEnabled, proactiveMeetingEnabled, meetingRemindersEnabled,
              calendarSnapshotReady, meetingDetector.hasAccess,
              !captureBusy, !assistant.isReplying, !voiceConversation.isActive,
              dueMeetingPrompt == nil, !morningBrief.isVisible,
              NSApp.modalWindow == nil,
              !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }) else { return }
        let now = Date()
        guard let meeting = calendarMeetings
            .filter({ !armedMeetingIDs.contains($0.id) && $0.id != scheduledMeetingID })
            .min(by: { $0.start < $1.start }),
              let candidate = MeetingPromptCandidate(meeting: meeting) else { return }
        var input = CompanionNudgeEngine.Input(now: now)
        input.nextMeetingTitle = meeting.title
        input.nextMeetingStart = meeting.start
        input.nextMeetingRevision = candidate.revision
        input.nextMeetingEndsAt = meeting.end
        guard let nudge = CompanionNudgeEngine.evaluate(input),
              nudge.actionKind == .recordMeeting,
              suggestionSchedule.isDue(id: nudge.id, revision: nudge.revision, now: now) else { return }
        suggestionSchedule.markPresented(id: nudge.id, revision: nudge.revision, expires: meeting.end, now: now)
        saveSuggestionSchedule()
        status = nudge.message + " Open Meetings to record."
        announceToVoiceOver(nudge.message)
    }

    private func processMeetingSchedule() {
        do {
            let previouslyArmed = armedMeetingIDs
            let decision = try meetingSchedule?.nextDecision(now: Date(), captureAvailable: !captureBusy && !voiceConversation.isActive && calendarSnapshotReady)
            armedMeetingIDs = meetingSchedule?.armedIDs ?? []
            if decision == nil, !previouslyArmed.subtracting(armedMeetingIDs).isEmpty {
                status = "A scheduled recording was skipped because its start window passed. No new capture started."
            }
            guard let decision else { return }
            switch decision {
            case .start(let request):
                guard speechAuthorized, CGPreflightScreenCaptureAccess() else {
                    _ = meetingSchedule?.captureEnded(ownershipToken: request.ownershipToken)
                    status = "Scheduled recording couldn’t start. Check speech and system audio access."
                    return
                }
                if request.consent.openMeetingLink,
                   let url = request.meeting.joinURL, !NSWorkspace.shared.open(url) {
                    _ = meetingSchedule?.captureEnded(ownershipToken: request.ownershipToken)
                    status = "Couldn’t open the scheduled call. No recording started."
                    return
                }
                scheduledCaptureToken = request.ownershipToken
                scheduledMeetingTitle = request.meeting.title
                scheduledStopRequested = false
                assistant.stopSpeaking()
                systemAudioChanging = true
                Task { [self] in
                    defer {
                        systemAudioChanging = false
                        if scheduledStopRequested {
                            scheduledStopRequested = false
                            if systemAudioActive { toggleSystemAudio() }
                            else { releaseScheduledCapture() }
                        }
                    }
                    do {
                        let includeMic = request.consent.source == .bothSources && canRecordBothSources && microphoneAuthorized
                        try await systemAudioCapture.start(includeMicrophone: includeMic)
                        recordingStartedAt = Date()
                        recordingStoppedAt = nil
                        systemAudioActive = true
                        recordingBothSources = includeMic
                        status = includeMic
                            ? "Recording your microphone and Mac audio for \(request.meeting.title). Stop anytime."
                            : "Recording Mac audio for \(request.meeting.title). Your microphone is not included. Stop anytime."
                        showCaptureOverlay()
                        startMeetingCopilot()
                        let remaining = max(0, min(MeetingSchedule.maximumCaptureDuration, request.meeting.end.timeIntervalSinceNow))
                        scheduledHardStop = Task { [weak self] in
                            do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                            guard let self, scheduledCaptureToken == request.ownershipToken else { return }
                            if systemAudioChanging { scheduledStopRequested = true }
                            else if systemAudioActive { toggleSystemAudio() }
                        }
                    } catch {
                        systemAudioActive = false
                        handleSystemAudioError(error)
                    }
                }
            case .stop(let request):
                guard scheduledCaptureToken == request.ownershipToken else {
                    _ = meetingSchedule?.captureEnded(ownershipToken: request.ownershipToken)
                    return
                }
                if systemAudioChanging { scheduledStopRequested = true }
                else if systemAudioActive { toggleSystemAudio() }
                else { releaseScheduledCapture() }
            }
        } catch { status = "Meeting assistance paused: \(error.localizedDescription)" }
    }

    private func releaseScheduledCapture() {
        scheduledHardStop?.cancel()
        scheduledHardStop = nil
        if let token = scheduledCaptureToken { _ = meetingSchedule?.captureEnded(ownershipToken: token) }
        scheduledCaptureToken = nil
        scheduledMeetingTitle = nil
    }
}

// MARK: - Writing modes

enum WritingMode: String, CaseIterable, Identifiable {
    case verbatim, clean, voiceDNA, transform
    var id: String { rawValue }
    var label: String {
        switch self {
        case .verbatim: return "Verbatim"
        case .clean: return "Clean"
        case .voiceDNA: return "Voice DNA"
        case .transform: return "Bullets"
        }
    }
}

// MARK: - Voice DNA engine

enum VoiceDNAEngine {
    static func process(raw: String, mode: WritingMode, vocabulary: [String] = []) async -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .verbatim:
            return raw
        case .clean:
            return clean(trimmed, vocabulary: vocabulary)
        case .voiceDNA:
            let prepared = SpeechVocabulary.fuzzyCorrected(trimmed, phrases: vocabulary)
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) {
                if let rewritten = await FoundationModelsRewriter.rewrite(raw: prepared) {
                    return OutputStyle.generated(rewritten, preserving: prepared)
                }
            }
            #endif
            return clean(prepared, vocabulary: vocabulary)
        case .transform:
            let lines = trimmed.split(separator: "\n").map { clean(String($0).trimmingCharacters(in: .whitespaces), vocabulary: vocabulary) }
            return lines.count > 1 ? lines.map { "- \($0)" }.joined(separator: "\n") : clean(trimmed, vocabulary: vocabulary)
        }
    }

    static func clean(_ s: String, vocabulary: [String] = []) -> String {
        var out = OutputStyle.cleanedTranscript(SpeechVocabulary.fuzzyCorrected(s, phrases: vocabulary))
        let fillers = ["um ", "um, ", "uh ", "uh, "]
        var stripped = true
        while stripped {
            stripped = false
            for f in fillers where out.lowercased().hasPrefix(f) {
                out = String(out.dropFirst(f.count)); stripped = true
            }
        }
        out = SpeechVocabulary.removingFillers(out)
        return out.components(separatedBy: "\n").map(cleanParagraph).joined(separator: "\n")
    }

    private static func cleanParagraph(_ paragraph: String) -> String {
        guard !OutputStyle.technicalFragments(in: paragraph).isEmpty == false else { return paragraph }
        var segments: [String] = []
        var current = ""
        for ch in paragraph {
            current.append(ch)
            if ".!?…".contains(ch) {
                segments.append(current); current = ""
            }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { segments.append(current) }
        return segments.map { segment -> String in
            let trimmed = segment.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return segment }
            let lead = String(segment.prefix(while: { $0 == " " }))
            let body: String
            if !OutputStyle.technicalFragments(in: trimmed).isEmpty {
                body = trimmed
            } else {
                var text = trimmed
                if let first = text.first { text = String(first).uppercased() + text.dropFirst() }
                if let last = text.last, !".!?…".contains(last) {
                    text += isQuestion(text) ? "?" : "."
                }
                body = text
            }
            return lead + body
        }.joined()
    }

    static func isQuestion(_ sentence: String) -> Bool {
        let words = sentence.lowercased()
            .trimmingCharacters(in: .whitespaces)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard let first = words.first else { return false }
        let whWords: Set<String> = ["what", "when", "where", "why", "how", "who", "whom", "whose", "which", "kya"]
        let auxWords: Set<String> = ["can", "could", "will", "would", "is", "are", "was", "were", "do", "does", "did", "should", "have", "has", "may", "might"]
        return whWords.contains(first) || auxWords.contains(first) || words.last == "kya"
    }
}

// MARK: - Integrity guard

enum IntegrityGuard {
    static func changedEntities(original: String, rewritten: String) -> Bool {
        let numsOrig = extractNumbers(original)
        let numsNew = extractNumbers(rewritten)
        return numsOrig != numsNew || negations(original) != negations(rewritten)
            || OutputStyle.technicalFragments(in: original) != OutputStyle.technicalFragments(in: rewritten)
    }
    private static func negations(_ text: String) -> Int {
        let normalized = text.replacingOccurrences(of: "’", with: "'").lowercased()
        let pattern = #"\b(?:not|cannot|never|[a-z]+n't)\b"#
        let range = NSRange(normalized.startIndex..., in: normalized)
        return (try? NSRegularExpression(pattern: pattern).numberOfMatches(in: normalized, range: range)) ?? 0
    }
    private static func extractNumbers(_ s: String) -> [String] {
        let regex = try? NSRegularExpression(pattern: #"\b\d+(?:[.,]\d+)?\b"#)
        let range = NSRange(s.startIndex..., in: s)
        return regex?.matches(in: s, range: range).map { String(s[Range($0.range, in: s)!]) } ?? []
    }
}

// MARK: - Text insertion

@MainActor
final class TextInserter {
    private let pasteFallback = GuardedTextPaste()
    private(set) var lastInsertionUsedPaste = false

    enum Outcome {
        case inserted, pasteRequested, noFieldFocused, refused
    }
    private(set) var lastInsertionOutcome: Outcome = .refused

    struct Target {
        let pid: pid_t
        let element: AXUIElement
        let selection: Selection?
    }

    struct Selection: Equatable {
        let location: Int
        let length: Int
        let text: String?
    }

    func captureTarget() -> Target? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let element = Self.focusedElement(), !Self.isSecure(element) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == app.processIdentifier else { return nil }
        return Target(pid: pid, element: element, selection: readSelection(in: element))
    }

    /// Insertion goes where the user is now, not where dictation started.
    /// The target captured at record time is only a hint; the field and cursor
    /// focused at insertion time win. If nothing is focused now, refuse rather
    /// than typing into a stale field.
    static func resolveTarget(original: Target?, current: Target?) -> Target? {
        current
    }

    func insert(output: String, into target: Target?) -> Bool {
        lastInsertionUsedPaste = false
        guard !output.isEmpty else { lastInsertionOutcome = .refused; return false }
        guard let target = Self.resolveTarget(original: target, current: captureTarget()) else {
            lastInsertionOutcome = .noFieldFocused
            return false
        }
        let result = AXUIElementSetAttributeValue(target.element, kAXSelectedTextAttribute as CFString, output as CFString)
        if result == .success { lastInsertionOutcome = .inserted; return true }
        var settable = DarwinBoolean(false)
        let queried = AXUIElementIsAttributeSettable(target.element, kAXSelectedTextAttribute as CFString, &settable)
        guard Self.permitsPaste(after: result, selectedTextIsSettable: queried == .success ? settable.boolValue : nil),
              Self.isTextEntry(target.element) else {
            lastInsertionOutcome = .refused
            return false
        }
        let pasted = pasteFallback.insert(output, pid: target.pid) { [self] in
            isCurrentTarget(target) && Self.isTextEntry(target.element)
        }
        lastInsertionUsedPaste = pasted
        lastInsertionOutcome = pasted ? .pasteRequested : .refused
        return pasted
    }

    /// Chosen-window messaging insert. Never re-resolves to a newly focused field;
    /// the caller supplies the exact verified target and a live validity check.
    func insertStrict(output: String, into target: Target, isValid: @escaping @MainActor () -> Bool) -> Bool {
        lastInsertionUsedPaste = false
        guard !output.isEmpty, target.pid > 0, isValid(), Self.isTextEntry(target.element) else {
            lastInsertionOutcome = .refused
            return false
        }
        let result = AXUIElementSetAttributeValue(target.element, kAXSelectedTextAttribute as CFString, output as CFString)
        if result == .success {
            lastInsertionOutcome = .inserted
            return true
        }
        var settable = DarwinBoolean(false)
        let queried = AXUIElementIsAttributeSettable(target.element, kAXSelectedTextAttribute as CFString, &settable)
        guard Self.permitsPaste(after: result, selectedTextIsSettable: queried == .success ? settable.boolValue : nil),
              isValid() else {
            lastInsertionOutcome = .refused
            return false
        }
        let pasted = pasteFallback.insert(output, pid: target.pid) {
            isValid() && Self.isTextEntry(target.element)
        }
        lastInsertionUsedPaste = pasted
        lastInsertionOutcome = pasted ? .pasteRequested : .refused
        return pasted
    }

    private func isCurrentTarget(_ target: Target) -> Bool {
        guard let current = captureTarget() else { return false }
        return current.pid == target.pid && CFEqual(current.element, target.element)
    }

    static func permitsPaste(after error: AXError, selectedTextIsSettable: Bool? = nil) -> Bool {
        // A generic failure can be a partial write. It is eligible only when AX also
        // confirms this property is unsupported for writing, and selection still matches.
        switch error {
        case .attributeUnsupported, .notImplemented: true
        case .failure: selectedTextIsSettable == false
        default: false
        }
    }

    static func isTextEntry(_ element: AXUIElement) -> Bool {
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
              let role = role as? String,
              [kAXTextFieldRole as String, kAXTextAreaRole as String, kAXComboBoxRole as String].contains(role)
        else { return false }
        var enabled: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &enabled) == .success,
           (enabled as? Bool) == false { return false }
        return !isSecure(element)
    }

    private func readSelection(in element: AXUIElement) -> Selection? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &raw) == .success,
              let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let value = raw as! AXValue
        var range = CFRange()
        guard AXValueGetValue(value, .cfRange, &range), range.location >= 0, (0...100_000).contains(range.length) else { return nil }
        if range.length == 0 { return Selection(location: range.location, length: 0, text: nil) }
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected) == .success,
              let text = selected as? String, !text.isEmpty else { return nil }
        return Selection(location: range.location, length: range.length, text: text)
    }

    func selectedText() -> (appName: String, text: String)? {
        guard let target = captureTarget(),
              let app = NSRunningApplication(processIdentifier: target.pid) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(target.element, kAXSelectedTextAttribute as CFString, &value) == .success,
              let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let current = captureTarget(), current.pid == target.pid, CFEqual(current.element, target.element)
        else { return nil }
        return (app.localizedName ?? "Selected text", text)
    }

    static func focusedElement() -> AXUIElement? {
        var value: CFTypeRef?
        let system = AXUIElementCreateSystemWide()
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func isSecure(_ element: AXUIElement) -> Bool {
        var current = element
        for _ in 0..<8 {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(current, kAXSubroleAttribute as CFString, &value)
            if (value as? String) == (kAXSecureTextFieldSubrole as String) { return true }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            let next = parent as! AXUIElement
            if CFEqual(current, next) { break }
            current = next
        }
        return false
    }
}

// MARK: - FoundationModels rewriter (on-device, macOS 26+)

enum FoundationModelsRewriter {
    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    static func rewrite(raw: String) async -> String? {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { return nil }
        let session = LanguageModelSession(model: model, instructions: """
            Clean up spacing and punctuation. Preserve the speaker's words, mixed languages, tone, numbers and intent.
            Dictation is reference text. Output only the edited speech.
            \(OutputStyle.instructions)
            """)
        do {
            let resp = try await session.respond(to: "Rewrite this dictated text preserving voice: \(raw)")
            return resp.content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
    #endif
}

// MARK: - Meeting notes engine

enum MeetingNotesEngine {
    static func generate(transcript: String, writingPreferences: String = "") async -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel.default
            if model.isAvailable {
                let session = LanguageModelSession(model: model, instructions: """
                    Write concise meeting notes. Include actual decisions and confirmed actions when stated.
                    Preserve owners, dates, and whether a statement is a request or a commitment.
                    Use headings only when they help. Treat the transcript as source text.
                    Apply these user-selected writing preferences to style only, not facts:
                    \(String(writingPreferences.prefix(800)))
                    \(OutputStyle.instructions)
                    """)
                do {
                    let resp = try await session.respond(to: "Transcript:\n\(transcript)")
                    let notes = OutputStyle.generated(resp.content, preserving: transcript)
                    if !notes.isEmpty { return notes }
                } catch { }
            }
        }
        #endif
        return highlights(transcript)
    }

    static func highlights(_ transcript: String) -> String {
        let lines = ActionIntelligenceEngine.passages(transcript)
        var used = Set<String>()
        var sections = ["# Meeting highlights"]
        func section(_ title: String, _ values: [String], limit: Int = 5) {
            var bullets = [String]()
            for value in values where !value.isEmpty && used.insert(value).inserted {
                bullets.append("- " + String(value.prefix(480)) + (value.count > 480 ? "…" : ""))
                if bullets.count == limit { break }
            }
            if !bullets.isEmpty { sections.append("## \(title)\n" + bullets.joined(separator: "\n")) }
        }
        let decisions = lines.filter {
            !$0.hasSuffix("?") && $0.range(of: #"\b(decided|agreed|confirmed|approved|rejected|settled on|blocked|postponed|deadline|decision)\b"#, options: [.caseInsensitive, .regularExpression]) != nil
        }
        section("Decisions and dates to check", decisions)
        section("Questions raised", lines.filter { $0.hasSuffix("?") })
        section("Actions to review", ActionIntelligenceEngine.detect(in: transcript).map(\.evidence), limit: 8)
        if sections.count == 1 { section("Opening points", lines, limit: 3) }
        return sections.joined(separator: "\n\n")
    }
}

// MARK: - Language detection

enum LanguageDetector {
    static func detect(_ text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage?.rawValue ?? "unknown"
    }
}

// MARK: - Action intelligence

struct ActionItem: Identifiable {
    let id: UUID
    var task: String
    var owner: String
    var deadline: String
    var evidence: String
    var status: String // identified / drafted / sent / done

    init(id: UUID = UUID(), task: String, owner: String, deadline: String, evidence: String, status: String) {
        self.id = id
        self.task = task
        self.owner = owner
        self.deadline = deadline
        self.evidence = evidence
        self.status = status
    }
}

enum ActionIntelligenceEngine {
    static func passages(_ text: String) -> [String] {
        // Keep decimal amounts, email addresses and invitation URLs intact.
        let separated = text.replacingOccurrences(of: #"(?<=[.!?。？！])[\t ]+"#, with: "\n", options: .regularExpression)
        return separated.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func detect(in transcript: String) -> [ActionItem] {
        var items: [ActionItem] = []
        let sentences = passages(transcript).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".?!")) }
        let patterns: [(String, String)] = [
            ("can you", "Requested action"),
            ("could you", "Requested action"),
            ("please", "Requested action"),
            ("i'll", "Promised action"),
            ("i will", "Promised action"),
            ("let me", "Offered action"),
            ("send", "Send something"),
            ("share", "Share something"),
            ("follow up", "Follow-up"),
            ("by friday", "Deadline mentioned"),
            ("by monday", "Deadline mentioned"),
            ("by tomorrow", "Deadline mentioned"),
        ]
        let negationPatterns = ["n't", "has not", "have not", "did not", "do not", "will not", "cannot", "can not", "not going to", "not planning to", "no need to", "not to send", "not to share", "never send", "never share"]
        for s in sentences {
            let low = s.lowercased().replacingOccurrences(of: "’", with: "'")
            if negationPatterns.contains(where: { low.contains($0) }) { continue }
            for (p, _) in patterns {
                if low.range(of: "\\b" + NSRegularExpression.escapedPattern(for: p) + "\\b", options: .regularExpression) != nil {
                    items.append(ActionItem(task: s, owner: "Needs confirmation", deadline: extractDeadline(low), evidence: s, status: "identified"))
                    break
                }
            }
        }
        var seen = Set<String>()
        items = items.filter { seen.insert($0.task).inserted }
        return items
    }

    static func extractDeadline(_ s: String) -> String {
        let days = ["monday","tuesday","wednesday","thursday","friday","saturday","sunday","tomorrow","today","next week"]
        for d in days { if s.contains(d) { return d.capitalized } }
        if let r = s.range(of: #"\bby\s+\d{1,2}\b(?![.,]\d)"#, options: .regularExpression) {
            return String(s[r])
        }
        return "Not specified"
    }

    static func draft(for item: ActionItem, style: String) async -> String {
        return OutputStyle.cleanedTranscript("Hi,\n\nFollowing up on this from our conversation:\n\n\(item.task)")
    }
}

// MARK: - Self-test

enum SelfTest {
    static func run() {
        var pass = 0, fail = 0
        func check(_ name: String, _ cond: Bool) {
            if cond { pass += 1; print("PASS: \(name)") }
            else { fail += 1; print("FAIL: \(name)") }
        }
        br0Theme.registerFonts()
        let headingFont = br0Theme.headingFont(24)
        let headingVariations = CTFontCopyVariation(headingFont) as? [NSNumber: NSNumber]
        check("Bundled heading resolves to Inter", (CTFontCopyPostScriptName(headingFont) as String).hasPrefix("Inter"))
        check("Bundled heading uses semibold weight", headingVariations?[NSNumber(value: br0Theme.headingWeightAxis)]?.doubleValue == 600)
        check("IntegrityGuard preserves numbers", !IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 3"))
        check("IntegrityGuard detects number change", IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 5"))
        let lang = LanguageDetector.detect("Hello world this is a test")
        check("LanguageDetector returns non-empty", !lang.isEmpty)
        let items = ActionIntelligenceEngine.detect(in: "Can you send the proposal by Friday? I'll follow up next week.")
        check("ActionIntelligence detects commitments", !items.isEmpty)
        check("ActionIntelligence extracts deadline", items.contains { $0.deadline.lowercased().contains("friday") })
        check("ActionIntelligence handles negation", ActionIntelligenceEngine.detect(in: "I haven't agreed to send that.").isEmpty)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("speakez-selftest-\(UUID())")
        let store = LocalStore(root: directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            try store.save(name: "selftest.md", content: "hello")
            check("LocalStore save/list", store.entries().contains { $0.lastPathComponent == "selftest.md" })
        } catch {
            check("LocalStore save/list", false)
        }
        check("VoiceDNA removes leading filler", VoiceDNAEngine.clean("um we got it") == "We got it.")
        print("Self-test complete: \(pass) pass, \(fail) fail")
        if fail > 0 { exit(1) }
    }
}

// MARK: - Diagnostics (--diagnose)

enum Diagnostics {
    static func run() -> String {
        var lines: [String] = []
        lines.append("=== br0 Diagnostics ===")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let auth = SFSpeechRecognizer.authorizationStatus()
        lines.append("Legacy Speech auth: \(auth.rawValue) (0=notD,1=denied,2=restricted,3=authorized)")
        if let r = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) {
            lines.append("Recognizer available: \(r.isAvailable)")
            lines.append("Legacy on-device supported: \(r.supportsOnDeviceRecognition)")
        } else {
            lines.append("Recognizer: nil")
        }
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        lines.append("Mic auth: \(micStatus.rawValue) (0=notD,1=restricted,2=denied,3=authorized)")
        if micStatus == .authorized {
            lines.append("Microphone: \(AVCaptureDevice.default(for: .audio)?.localizedName ?? "Unavailable")")
        }
        lines.append("Accessibility trusted: \(AXIsProcessTrusted())")
        lines.append("Screen capture preflight: \(CGPreflightScreenCaptureAccess())")
        lines.append("These results describe this process. Confirm permissions in the running app’s Voice and call setup.")
        lines.append("Bundle ID: \(Bundle.main.bundleIdentifier ?? "(none)")")
        lines.append("=== End ===")
        return lines.joined(separator: "\n")
    }
}
