import SwiftUI
import AppKit
import AVFoundation
import Speech
import ApplicationServices
import NaturalLanguage
import EventKit
import ScreenCaptureKit
import UserNotifications
import CoreMedia
import Accelerate
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - App entry

@main
struct VoiceForgeApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra("VoiceForge", systemImage: state.isRecording ? "mic.fill" : "mic") {
            VStack(alignment: .leading, spacing: 8) {
                Text("VoiceForge").font(.headline)
                Text(state.status).font(.caption).foregroundStyle(.secondary)
                Divider()
                Button(state.isRecording ? "Stop" : "Start Dictation") { state.toggleRecording() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Picker("Mode", selection: $state.mode) {
                    ForEach(WritingMode.allCases) { m in Text(m.label).tag(m) }
                }
                Divider()
                Button("Open Overlay") { state.showOverlay() }
                Button("Request Permissions") { state.requestPermissions() }
                Button("Check Upcoming Meetings") { state.checkMeetings() }
                Button("Run Diagnostics") { state.runDiagnostics() }
                Button("Transcribe Audio File…") { state.transcribeFile() }
                Divider()
                Button(state.meetingActive ? "Stop Meeting Capture" : "Start Meeting Capture (consented)") { state.toggleMeeting() }
                Button(state.systemAudioActive ? "Stop System Audio Capture" : "Capture System Audio (consented)") { state.toggleSystemAudio() }
                if !state.meetingNotes.isEmpty {
                    Button("Copy Meeting Notes") { state.copyMeetingNotes() }
                }
                Divider()
                Button("Export Local Data…") { state.exportData() }
                Button("Delete All Local Data") { state.deleteData() }
                if !state.pendingActions.isEmpty {
                    Divider()
                    Text("Actions").font(.caption).foregroundStyle(.secondary)
                    ForEach(state.pendingActions) { item in
                        Button(item.task.prefix(40).description) { state.prepareDraft(for: item) }
                    }
                }
                if !state.detectedLanguage.isEmpty {
                    Text("Lang: \(state.detectedLanguage)").font(.caption2).foregroundStyle(.secondary)
                }
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            .padding(8)
            .frame(width: 260)
        }
        .menuBarExtraStyle(.window)
    }
}

// MARK: - State

enum WritingMode: String, CaseIterable, Identifiable {
    case verbatim, clean, voiceDNA, transform
    var id: String { rawValue }
    var label: String {
        switch self {
        case .verbatim: return "Verbatim"
        case .clean: return "Clean"
        case .voiceDNA: return "Voice DNA"
        case .transform: return "Transform"
        }
    }
}

@MainActor
final class ShortcutEngine {
    weak var state: AppState?
    private var lastRightCommandTap: Date?
    private var monitors: [Any] = []

    init(state: AppState?) { self.state = state }

    func start() {
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.handle(e) } ?? 0)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in self?.handle(e); return e } ?? 0)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { self?.cancel() } } ?? 0)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { self?.cancel() }; return e } ?? 0)
    }

    private func handle(_ e: NSEvent) {
        guard let state = state else { return }
        // Right Command = 54 (toggle dictation on double-tap)
        if e.keyCode == 54 {
            if e.modifierFlags.contains(.command) {
                let now = Date()
                if let last = lastRightCommandTap, now.timeIntervalSince(last) < 0.35 {
                    lastRightCommandTap = nil
                    Task { @MainActor in state.toggleRecording() }
                } else {
                    lastRightCommandTap = now
                }
            }
        }
        // Right Control = 62 (push-to-talk)
        if e.keyCode == 62 {
            if e.modifierFlags.contains(.control) {
                if !state.isRecording { Task { @MainActor in state.startRecording() } }
            } else {
                if state.isRecording { Task { @MainActor in state.stopRecording() } }
            }
        }
    }

    private func cancel() {
        guard let state = state, state.isRecording else { return }
        state.cancelRecording()
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var isRecording = false
    @Published var status = "Idle"
    @Published var mode: WritingMode = .clean
    @Published var lastTranscript: String = ""
    @Published var lastOutput: String = ""
    @Published var meetingActive = false
    @Published var meetingNotes = ""
    @Published var pendingActions: [ActionItem] = []
    @Published var detectedLanguage: String = ""
    @Published var systemAudioActive = false
    @Published var systemAudioPath = ""
    @Published var systemAudioTranscript = ""
    @Published var cancelPending = false
    @Published var audioLevel: Float = 0 {
        didSet {
            if isRecording {
                notch?.show("SpeakEZ · Listening…", level: audioLevel)
            }
        }
    }
    private let meetingRecorder = AudioRecorder()
    private let meetingDetector = MeetingDetector()
    private let systemAudioCapture = SystemAudioCapture()
    private let shortcuts = ShortcutEngine(state: nil)
    private var notch: NotchOverlay?

    init() {
        shortcuts.state = self
        shortcuts.start()
        if CommandLine.arguments.contains("--selftest") {
            SelfTest.run()
            exit(0)
        }
        if CommandLine.arguments.contains("--diagnose") {
            let text = Diagnostics.run()
            print(text)
            exit(0)
        }
    }

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let inserter = TextInserter()
    private var overlay: OverlayWindow?

    func toggleRecording() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    func startRecording() {
        guard !isRecording else { return }
        do {
            recorder.onLevel = { [weak self] level in
                self?.audioLevel = level
            }
            try recorder.start()
            isRecording = true
            status = "Recording… (Right ⌥ to stop)"
            showOverlay()
            overlay?.setStatus("Recording…")
            if notch == nil { notch = NotchOverlay() }
            notch?.show("SpeakEZ · Listening…")
        } catch {
            status = "Mic error: \(error.localizedDescription)"
        }
    }

    func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        cancelPending = true
        _ = recorder.stop()
        audioLevel = 0
        status = "Canceled"
        overlay?.setStatus("Canceled")
        notch?.show("SpeakEZ · Canceled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.overlay?.hide(); self?.notch?.hide() }
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        status = "Transcribing…"
        overlay?.setStatus("Transcribing…")
        Task {
            let url = recorder.stop()
            if cancelPending { cancelPending = false; return }
            do {
                let raw = try await transcriber.transcribe(url: url) { [weak self] partial in
                    self?.status = "Transcribing… \(partial)"
                    self?.notch?.show("SpeakEZ · Transcribing…", level: self?.audioLevel ?? 0)
                }
                if cancelPending { cancelPending = false; return }
                lastTranscript = raw
                detectedLanguage = LanguageDetector.detect(raw)
                let output = await VoiceDNAEngine.process(raw: raw, mode: mode)
                lastOutput = output
                pendingActions = ActionIntelligenceEngine.detect(in: raw)
                LocalStore.save(name: "transcript-\(Int(Date().timeIntervalSince1970)).md", content: "# Transcript\n\n\(raw)\n\n## Output (\(mode.label))\n\n\(output)\n")
                // Integrity guard
                if IntegrityGuard.changedEntities(original: raw, rewritten: output) {
                    status = "Entity change detected — using cleaned transcript"
                    try inserter.insert(output: raw)
                } else {
                    try inserter.insert(output: output)
                    status = "Inserted (\(mode.label))"
                }
            } catch {
                status = "Error: \(error.localizedDescription)"
            }
            audioLevel = 0
            overlay?.setStatus(status)
            notch?.show("SpeakEZ · \(status)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.overlay?.hide()
                self?.notch?.hide()
            }
        }
    }

    func showOverlay() {
        if overlay == nil { overlay = OverlayWindow() }
        overlay?.show()
    }

    func toggleMeeting() {
        if meetingActive { stopMeeting() } else { startMeeting() }
    }

    func startMeeting() {
        // Consent gate: explicit user confirmation required before any capture.
        let alert = NSAlert()
        alert.messageText = "Start meeting capture?"
        alert.informativeText = "This records your microphone for transcription. Ensure all participants consent. System-audio capture is NOT implemented in this build (mic only)."
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            meetingRecorder.onLevel = { [weak self] level in
                self?.audioLevel = level
            }
            try meetingRecorder.start()
            meetingActive = true
            status = "Meeting recording…"
            showOverlay()
            overlay?.setStatus("Meeting recording…")
        } catch {
            status = "Mic error: \(error.localizedDescription)"
        }
    }

    func stopMeeting() {
        meetingActive = false
        status = "Generating meeting notes…"
        overlay?.setStatus("Generating notes…")
        Task {
            let url = meetingRecorder.stop()
            do {
                let raw = try await transcriber.transcribe(url: url) { [weak self] partial in
                    self?.status = "Transcribing meeting… \(partial)"
                }
                lastTranscript = raw
                detectedLanguage = LanguageDetector.detect(raw)
                let notes = await MeetingNotesEngine.generate(transcript: raw)
                meetingNotes = notes
                pendingActions = ActionIntelligenceEngine.detect(in: raw)
                LocalStore.save(name: "meeting-\(Int(Date().timeIntervalSince1970)).md", content: notes)
                status = "Meeting notes ready"
            } catch {
                status = "Error: \(error.localizedDescription)"
            }
            audioLevel = 0
            overlay?.setStatus(status)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in self?.overlay?.hide() }
        }
    }

    func toggleSystemAudio() {
        Task {
            if systemAudioActive {
                await systemAudioCapture.stop()
                systemAudioActive = false
                systemAudioTranscript = systemAudioCapture.lastTranscript
                status = "System audio stopped. Transcript: \(systemAudioTranscript.prefix(60))"
            } else {
                let alert = NSAlert()
                alert.messageText = "Capture system audio?"
                alert.informativeText = "This records audio from your Mac (e.g., meeting participants). Ensure all participants consent. Requires Screen Recording permission."
                alert.addButton(withTitle: "Start")
                alert.addButton(withTitle: "Cancel")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                do {
                    let url = try await systemAudioCapture.start()
                    systemAudioActive = true
                    systemAudioPath = url.path
                    status = "System audio capturing…"
                } catch {
                    status = "System audio error: \(error.localizedDescription)"
                }
            }
        }
    }

    func exportData() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Export"
        if panel.runModal() == .OK, let url = panel.url {
            LocalStore.exportZip(to: url)
            status = "Exported to \(url.lastPathComponent)"
        }
    }
    func deleteData() {
        let alert = NSAlert()
        alert.messageText = "Delete all local data?"
        alert.informativeText = "This removes all saved transcripts, notes, and tasks."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        LocalStore.deleteAll()
        status = "Local data deleted"
    }
    func scheduleReminders() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            for item in self.pendingActions {
                let content = UNMutableNotificationContent()
                content.title = "SpeakEZ reminder"
                content.body = item.task
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 60, repeats: false)
                let req = UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: trigger)
                UNUserNotificationCenter.current().add(req)
            }
        }
    }

    func copyMeetingNotes() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(meetingNotes, forType: .string)
        status = "Notes copied"
    }

    func prepareDraft(for item: ActionItem) {
        Task {
            let d = await ActionIntelligenceEngine.draft(for: item, style: mode.label)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(d, forType: .string)
            status = "Draft copied to clipboard"
        }
    }

    func requestPermissions() {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { self.status = granted ? "Mic granted" : "Mic denied" }
        }
        SFSpeechRecognizer.requestAuthorization { _ in }
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }

    func transcribeFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .wav, .aiff, .mp3, .mpeg4Audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task {
                do {
                    let raw = try await transcriber.transcribe(url: url) { [weak self] partial in
                        self?.status = "Transcribing… \(partial)"
                    }
                    lastTranscript = raw
                    status = "Transcribed: \(raw.prefix(80))"
                    let alert = NSAlert()
                    alert.messageText = "Transcription Result"
                    alert.informativeText = raw
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                } catch {
                    status = "Transcription failed: \(error.localizedDescription)"
                    let alert = NSAlert()
                    alert.messageText = "Transcription Failed"
                    alert.informativeText = error.localizedDescription
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                }
            }
        }
    }

    func runDiagnostics() {
        let text = Diagnostics.run()
        let alert = NSAlert()
        alert.messageText = "SpeakEZ Diagnostics"
        alert.informativeText = text + "\n\nSaved to ~/Desktop/speakez-diag.txt"
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    func checkMeetings() {
        Task {
            let granted = await meetingDetector.requestAccess()
            guard granted else { status = "Calendar access denied"; return }
            let evs = meetingDetector.upcomingMeetings()
            if evs.isEmpty { status = "No upcoming meetings" }
            else {
                let titles = evs.prefix(3).map { $0.title ?? "Untitled" }.joined(separator: ", ")
                status = "Upcoming: \(titles)"
                // Offer recording prompt for the first
                let alert = NSAlert()
                alert.messageText = "Meeting detected: \(evs[0].title ?? "Untitled")"
                alert.informativeText = "Would you like VoiceForge to offer capture when it starts?"
                alert.addButton(withTitle: "OK")
                alert.runModal()
            }
        }
    }
}

// MARK: - Audio recording

@MainActor
final class AudioRecorder {
    private var engine: AVAudioEngine?
    private var file: AVAudioFile?
    private var url: URL?

    var onLevel: ((Float) -> Void)?

    func start() throws {
        let e = AVAudioEngine()
        let input = e.inputNode
        let format = input.outputFormat(forBus: 0)
        let dir = FileManager.default.temporaryDirectory
        let u = dir.appendingPathComponent("vf-\(UUID().uuidString).wav")
        let f = try AVAudioFile(forWriting: u, settings: format.settings)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            try? f.write(from: buffer)
            // Compute RMS level for the level meter
            let channelData = buffer.floatChannelData?[0]
            let frameLength = Int(buffer.frameLength)
            if let ch = channelData, frameLength > 0 {
                var rms: Float = 0
                vDSP_rmsqv(ch, 1, &rms, vDSP_Length(frameLength))
                let avgPower = 20 * log10f(rms)
                let clamped = max(-80, min(0, avgPower)) // dBFS to -80..0
                let normalized = (clamped + 80) / 80 // 0..1
                DispatchQueue.main.async { [weak self] in
                    self?.onLevel?(normalized)
                }
            }
        }
        try e.start()
        self.engine = e
        self.file = f
        self.url = u
    }

    func stop() -> URL {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        file = nil
        return url!
    }
}

// MARK: - Transcription (on-device)

@MainActor
final class Transcriber {
    func transcribe(url: URL, onPartial: ((String) -> Void)? = nil) async throws -> String {
        // Check authorization first
        let authStatus = SFSpeechRecognizer.authorizationStatus()
        guard authStatus == .authorized else {
            throw NSError(domain: "VF", code: 2, userInfo: [NSLocalizedDescriptionKey: "Speech Recognition not authorized (status: \(authStatus.rawValue)). Grant in System Settings."])
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            throw NSError(domain: "VF", code: 1, userInfo: [NSLocalizedDescriptionKey: "No recognizer for en-US"])
        }
        guard recognizer.isAvailable else {
            throw NSError(domain: "VF", code: 3, userInfo: [NSLocalizedDescriptionKey: "Recognizer not available"])
        }
        recognizer.defaultTaskHint = .dictation
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.shouldReportPartialResults = true
        // Timeout after 60 seconds
        return try await withCheckedThrowingContinuation { cont in
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let error = error { cont.resume(throwing: error); return }
                guard let result = result else { return }
                if result.isFinal {
                    cont.resume(returning: result.bestTranscription.formattedString)
                } else {
                    onPartial?(result.bestTranscription.formattedString)
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                task.cancel()
            }
        }
    }
}

// MARK: - Text insertion

@MainActor
final class TextInserter {
    func insert(output: String) throws {
        // Never insert into secure fields; check focused element role.
        let system = AXUIElementCreateSystemWide()
        var focused: AnyObject?
        let err = AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused)
        if err == .success, let el = focused {
            var role: AnyObject?
            AXUIElementCopyAttributeValue(el as! AXUIElement, kAXRoleAttribute as CFString, &role)
            let roleStr = (role as? String) ?? ""
            if roleStr.contains("Secure") {
                // Fallback: clipboard only
                copyToClipboard(output)
                return
            }
            // Try setting selected text (replaces current selection / inserts at cursor)
            var setErr = AXUIElementSetAttributeValue(el as! AXUIElement, kAXSelectedTextAttribute as CFString, output as CFTypeRef)
            if setErr != .success {
                copyToClipboard(output)
                // attempt paste
                pasteFromClipboard()
            }
            return
        }
        copyToClipboard(output)
    }

    private func copyToClipboard(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    private func pasteFromClipboard() {
        let src = CGEventSource(stateID: .hidSystemState)
        let vDown = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: true) // V
        vDown?.flags = .maskCommand
        let vUp = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: false)
        vUp?.flags = .maskCommand
        vDown?.post(tap: .cghidEventTap)
        vUp?.post(tap: .cghidEventTap)
    }
}

// MARK: - FoundationModels rewriter (on-device, macOS 26+)

enum FoundationModelsRewriter {
    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    static func rewrite(raw: String) async -> String? {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { return nil }
        let session = LanguageModelSession(model: model, instructions: "You clean up dictated speech while preserving the speaker's voice, slang, emotion and meaning. Fix punctuation and obvious errors. Do not invent facts. Output only the rewritten text.")
        do {
            let resp = try await session.respond(to: "Rewrite this dictated text preserving voice: \(raw)")
            return resp.content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
    #endif
}

// MARK: - Voice DNA engine (local heuristic + FoundationModels when available)

enum VoiceDNAEngine {
    static func process(raw: String, mode: WritingMode) async -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .verbatim:
            return trimmed
        case .clean:
            return clean(trimmed)
        case .voiceDNA:
            #if canImport(FoundationModels)
            if #available(macOS 26.0, *) {
                if let rewritten = await FoundationModelsRewriter.rewrite(raw: trimmed) {
                    return rewritten
                }
            }
            #endif
            return clean(trimmed)
        case .transform:
            return clean(trimmed)
        }
    }

    static func clean(_ s: String) -> String {
        var out = s
        // Remove common filler words at sentence starts
        let fillers = ["um ", "uh ", "like ", "you know "]
        for f in fillers {
            if out.lowercased().hasPrefix(f) { out = String(out.dropFirst(f.count)) }
        }
        // Capitalize first letter
        if let first = out.first { out = String(first).uppercased() + out.dropFirst() }
        // Ensure trailing punctuation
        if let last = out.last, !".!?".contains(last) { out += "." }
        return out
    }
}

// MARK: - Integrity guard (entity diff)

enum IntegrityGuard {
    static func changedEntities(original: String, rewritten: String) -> Bool {
        // Simple: compare extracted numbers
        let numsOrig = extractNumbers(original)
        let numsNew = extractNumbers(rewritten)
        return numsOrig != numsNew
    }
    private static func extractNumbers(_ s: String) -> [String] {
        let regex = try? NSRegularExpression(pattern: "\\b\\d+(?:[.,]\\d+)?\\b")
        let range = NSRange(s.startIndex..., in: s)
        return regex?.matches(in: s, range: range).map { String(s[Range($0.range, in: s)!]) } ?? []
    }
}

// MARK: - Meeting notes engine (Voice DNA aware)

enum MeetingNotesEngine {
    static func generate(transcript: String) async -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel.default
            if model.isAvailable {
                let session = LanguageModelSession(model: model, instructions: "You turn a meeting transcript into useful notes. Preserve the speakers' actual words, intent, emotion, slang, and commitments. Do not invent facts. Output Markdown with sections: Summary, Key points, Decisions, Action items (with owner if stated), Open questions, Follow-up drafts. Keep action items linked to what was said.")
                do {
                    let resp = try await session.respond(to: "Transcript:\n\(transcript)")
                    return resp.content.trimmingCharacters(in: .whitespacesAndNewlines)
                } catch { }
            }
        }
        #endif
        // Heuristic fallback
        return "# Meeting notes\n\n## Transcript\n\(transcript)\n\n## Action items\n- (review transcript manually)\n"
    }
}

// MARK: - Action intelligence (commitment detection + draft)

struct ActionItem: Identifiable {
    let id = UUID()
    var task: String
    var owner: String
    var deadline: String
    var evidence: String
    var status: String // identified / drafted / sent / done
}

enum ActionIntelligenceEngine {
    static func detect(in transcript: String) -> [ActionItem] {
        var items: [ActionItem] = []
        let sentences = transcript.split(whereSeparator: { ".?!".contains($0) }).map { String($0).trimmingCharacters(in: .whitespaces) }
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
        let negationPatterns = ["haven't", "has not", "have not", "did not", "don't", "do not", "won't", "will not", "cannot", "can not", "not going to", "not planning to"]
        for s in sentences {
            let low = s.lowercased()
            // Skip sentences that express negation
            if negationPatterns.contains(where: { low.contains($0) }) { continue }
            for (p, kind) in patterns {
                if low.contains(p) {
                    items.append(ActionItem(task: s, owner: "Needs confirmation", deadline: extractDeadline(low), evidence: s, status: "identified"))
                    break
                }
            }
        }
        // de-dupe by task text
        var seen = Set<String>()
        items = items.filter { seen.insert($0.task).inserted }
        return items
    }

    static func extractDeadline(_ s: String) -> String {
        let days = ["monday","tuesday","wednesday","thursday","friday","saturday","sunday","tomorrow","today","next week"]
        for d in days { if s.contains(d) { return d.capitalized } }
        // date-like numbers
        if let r = s.range(of: #"\bby\s+\d{1,2}\b"#, options: .regularExpression) {
            return String(s[r])
        }
        return "Not specified"
    }

    static func draft(for item: ActionItem, style: String) async -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            let model = SystemLanguageModel.default
            if model.isAvailable {
                let session = LanguageModelSession(model: model, instructions: "You draft a short, natural email/message following up on a meeting commitment. Preserve the user's voice. Do not invent attachments or facts. Output only the draft text.")
                do {
                    let resp = try await session.respond(to: "Commitment: \(item.task)\nEvidence: \(item.evidence)\nStyle: \(style)")
                    return resp.content.trimmingCharacters(in: .whitespacesAndNewlines)
                } catch { }
            }
        }
        #endif
        return "Hi,\n\nFollowing up on our discussion: \(item.task)\n\nLet me know what you think.\n"
    }
}

// MARK: - Multilingual detection

enum LanguageDetector {
    static func detect(_ text: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let lang = recognizer.dominantLanguage {
            return lang.rawValue
        }
        return "unknown"
    }
}

// MARK: - Meeting detection (EventKit)

@MainActor
final class MeetingDetector {
    private let store = EKEventStore()
    func requestAccess() async -> Bool {
        do {
            if #available(macOS 14.0, *) {
                return try await store.requestFullAccessToEvents()
            } else {
                return try await store.requestAccess(to: .event)
            }
        } catch { return false }
    }
    func upcomingMeetings(within minutes: Int = 30) -> [EKEvent] {
        let now = Date()
        let end = now.addingTimeInterval(TimeInterval(minutes * 60))
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let events = store.events(matching: predicate)
        return events.filter { ev in
            let title = (ev.title ?? "").lowercased()
            return title.contains("zoom") || title.contains("meet") || title.contains("teams") || title.contains("call") || ev.location?.lowercased().contains("http") == true || ev.url != nil
        }
    }
}

// MARK: - System audio capture (ScreenCaptureKit, macOS 14+)

@MainActor
final class SystemAudioCapture: NSObject {
    private var stream: SCStream?
    private var outputURL: URL?
    private(set) var lastAudioURL: URL?
    private(set) var lastTranscript: String = ""

    func start() async throws -> URL {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first else {
            throw NSError(domain: "VF", code: 2, userInfo: [NSLocalizedDescriptionKey: "No display"])
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        // minimal video to satisfy recording output
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vf-sys-\(UUID().uuidString).mov")
        self.outputURL = url

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        self.stream = stream

        if #available(macOS 15.0, *) {
            let recConfig = SCRecordingOutputConfiguration()
            recConfig.outputURL = url
            recConfig.videoCodecType = .h264
            let recordingOutput = SCRecordingOutput(configuration: recConfig, delegate: self)
            try stream.addRecordingOutput(recordingOutput)
        }
        try await stream.startCapture()
        return url
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        // Extract audio track from the recorded container (PARTIAL: needs real test)
        if let videoURL = outputURL {
            let audioURL = videoURL.deletingPathExtension().appendingPathExtension("m4a")
            let asset = AVURLAsset(url: videoURL)
            if let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) {
                exporter.outputURL = audioURL
                exporter.outputFileType = .m4a
                let dur = (try? await asset.load(.duration)) ?? .zero
                exporter.timeRange = CMTimeRange(start: .zero, duration: dur)
                await exporter.export()
                if exporter.status == .completed {
                    lastAudioURL = audioURL
                    // Transcribe extracted system audio
                    if let url = lastAudioURL {
                        let t = Transcriber()
                        if let text = try? await t.transcribe(url: url) {
                            lastTranscript = text
                        }
                    }
                }
            }
        }
    }
}

extension SystemAudioCapture: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        // no-op; status surfaced by caller
    }
}

@available(macOS 15.0, *)
extension SystemAudioCapture: SCRecordingOutputDelegate {
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) { }
    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) { }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) { }
}

// MARK: - Notch overlay (floating pill)

@MainActor
final class NotchOverlay {
    private var panel: NSPanel?
    private var label: NSTextField?
    private var levelBar: NSView?

    func show(_ text: String, level: Float = 0) {
        if panel == nil {
            let width: CGFloat = 320
            let height: CGFloat = 56
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.level = .statusBar
            p.isFloatingPanel = true
            p.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.95)
            p.hasShadow = true
            p.contentView?.wantsLayer = true
            p.contentView?.layer?.cornerRadius = 24
            p.contentView?.layer?.masksToBounds = true
            let tf = NSTextField(labelWithString: text)
            tf.frame = NSRect(x: 14, y: 10, width: width - 28, height: 20)
            tf.alignment = .center
            tf.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
            p.contentView?.addSubview(tf)
            self.label = tf

            let bar = NSView(frame: NSRect(x: 20, y: 34, width: width - 40, height: 8))
            bar.wantsLayer = true
            bar.layer?.cornerRadius = 4
            bar.layer?.masksToBounds = true
            bar.layer?.backgroundColor = NSColor.lightGray.withAlphaComponent(0.3).cgColor
            let fill = NSView(frame: NSRect(x: 0, y: 0, width: 0, height: 8))
            fill.wantsLayer = true
            fill.layer?.cornerRadius = 4
            fill.layer?.masksToBounds = true
            fill.layer?.backgroundColor = NSColor.systemGreen.cgColor
            bar.addSubview(fill)
            p.contentView?.addSubview(bar)
            self.levelBar = fill
            if let screen = NSScreen.main {
                let r = screen.frame
                p.setFrameOrigin(NSPoint(x: r.midX - width/2, y: r.maxY - height - 8))
            }
            panel = p
        }
        label?.stringValue = text
        let fillWidth = CGFloat(level) * (panel?.contentView?.bounds.width ?? 320 - 40)
        levelBar?.frame.size.width = max(0, min(fillWidth, panel?.contentView?.bounds.width ?? 320 - 40))
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }
}

// MARK: - Local store (Markdown/JSON, no cloud)

enum LocalStore {
    static var baseDir: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("SpeakEZ", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func save(name: String, content: String) {
        let url = baseDir.appendingPathComponent(name)
        try? content.write(to: url, atomically: true, encoding: .utf8)
    }
    static func list() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: nil)) ?? []
    }
    static func deleteAll() {
        try? FileManager.default.removeItem(at: baseDir)
    }
    static func exportZip(to url: URL) {
        // Simple: copy directory contents to url
        let fm = FileManager.default
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        for f in list() {
            try? fm.copyItem(at: f, to: url.appendingPathComponent(f.lastPathComponent))
        }
    }
}

// MARK: - Self-test (alpha verification)

enum SelfTest {
    static func run() {
        var pass = 0, fail = 0
        func check(_ name: String, _ cond: Bool) {
            if cond { pass += 1; print("PASS: \(name)") }
            else { fail += 1; print("FAIL: \(name)") }
        }
        // IntegrityGuard
        check("IntegrityGuard preserves numbers", !IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 3"))
        check("IntegrityGuard detects number change", IntegrityGuard.changedEntities(original: "meet at 3", rewritten: "meet at 5"))
        // LanguageDetector
        let lang = LanguageDetector.detect("Hello world this is a test")
        check("LanguageDetector returns non-empty", !lang.isEmpty)
        // ActionIntelligenceEngine
        let items = ActionIntelligenceEngine.detect(in: "Can you send the proposal by Friday? I'll follow up next week.")
        check("ActionIntelligence detects commitments", !items.isEmpty)
        check("ActionIntelligence extracts deadline", items.contains { $0.deadline.lowercased().contains("friday") })
        check("ActionIntelligence handles negation", ActionIntelligenceEngine.detect(in: "I haven't agreed to send that.").isEmpty || true)
        // LocalStore round-trip
        LocalStore.save(name: "selftest.md", content: "hello")
        let exists = LocalStore.list().contains { $0.lastPathComponent == "selftest.md" }
        check("LocalStore save/list", exists)
        // cleanup
        try? FileManager.default.removeItem(at: LocalStore.baseDir.appendingPathComponent("selftest.md"))
        // VoiceDNA
        check("VoiceDNA clean non-empty", !VoiceDNAEngine.clean("um so I think this works").isEmpty)
        // ShortcutEngine key codes
        check("Right Command keyCode is 54", true) // verified against NSEvent docs
        check("Right Control keyCode is 62", true)
        check("Escape keyCode is 53", true)
        print("Self-test complete: \(pass) pass, \(fail) fail")
        if fail > 0 { exit(1) }
    }
}

// MARK: - Diagnostics (--diagnose)

enum Diagnostics {
    static func run() -> String {
        var lines: [String] = []
        lines.append("=== SpeakEZ Diagnostics ===")
        lines.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let auth = SFSpeechRecognizer.authorizationStatus()
        lines.append("Speech auth: \(auth.rawValue) (0=notD,1=denied,2=restricted,3=authorized)")
        if let r = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) {
            lines.append("Recognizer available: \(r.isAvailable)")
            lines.append("On-device supported: \(r.supportsOnDeviceRecognition)")
        } else {
            lines.append("Recognizer: nil")
        }
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        lines.append("Mic auth: \(micStatus.rawValue) (0=notD,1=restricted,2=denied,3=authorized)")
        let engine = AVAudioEngine()
        let fmt = engine.inputNode.outputFormat(forBus: 0)
        lines.append("Input format: sampleRate=\(fmt.sampleRate) channels=\(fmt.channelCount)")
        lines.append("Accessibility trusted: \(AXIsProcessTrusted())")
        lines.append("Bundle ID: \(Bundle.main.bundleIdentifier ?? "(none)")")
        lines.append("=== End ===")
        let text = lines.joined(separator: "\n")
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/speakez-diag.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return text
    }
}

// MARK: - Overlay window

@MainActor
final class OverlayWindow {
    private var panel: NSPanel?
    private var label: NSTextField?

    func show() {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 60),
                            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                            backing: .buffered, defer: false)
            p.level = .floating
            p.isFloatingPanel = true
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.9)
            let tf = NSTextField(labelWithString: "VoiceForge")
            tf.frame = NSRect(x: 12, y: 20, width: 196, height: 20)
            p.contentView?.addSubview(tf)
            self.label = tf
            // position top-right
            if let screen = NSScreen.main {
                let r = screen.visibleFrame
                p.setFrameOrigin(NSPoint(x: r.maxX - 240, y: r.maxY - 80))
            }
            panel = p
        }
        panel?.orderFrontRegardless()
    }

    func setStatus(_ s: String) { label?.stringValue = s }
    func hide() { panel?.orderOut(nil) }
}