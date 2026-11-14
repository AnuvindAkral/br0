import SwiftUI
import AppKit
import AVFoundation
import Speech
import ApplicationServices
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
                Divider()
                Button(state.meetingActive ? "Stop Meeting Capture" : "Start Meeting Capture (consented)") { state.toggleMeeting() }
                if !state.meetingNotes.isEmpty {
                    Button("Copy Meeting Notes") { state.copyMeetingNotes() }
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
final class AppState: ObservableObject {
    @Published var isRecording = false
    @Published var status = "Idle"
    @Published var mode: WritingMode = .clean
    @Published var lastTranscript: String = ""
    @Published var lastOutput: String = ""
    @Published var meetingActive = false
    @Published var meetingNotes = ""
    private let meetingRecorder = AudioRecorder()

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
            try recorder.start()
            isRecording = true
            status = "Recording… (Right ⌥ to stop)"
            showOverlay()
            overlay?.setStatus("Recording…")
        } catch {
            status = "Mic error: \(error.localizedDescription)"
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        status = "Transcribing…"
        overlay?.setStatus("Transcribing…")
        Task {
            let url = recorder.stop()
            do {
                let raw = try await transcriber.transcribe(url: url)
                lastTranscript = raw
                let output = await VoiceDNAEngine.process(raw: raw, mode: mode)
                lastOutput = output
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
            overlay?.setStatus(status)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.overlay?.hide()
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
                let raw = try await transcriber.transcribe(url: url)
                lastTranscript = raw
                let notes = await MeetingNotesEngine.generate(transcript: raw)
                meetingNotes = notes
                status = "Meeting notes ready"
            } catch {
                status = "Error: \(error.localizedDescription)"
            }
            overlay?.setStatus(status)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in self?.overlay?.hide() }
        }
    }

    func copyMeetingNotes() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(meetingNotes, forType: .string)
        status = "Notes copied"
    }

    func requestPermissions() {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { self.status = granted ? "Mic granted" : "Mic denied" }
        }
        SFSpeechRecognizer.requestAuthorization { _ in }
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }
}

// MARK: - Audio recording

@MainActor
final class AudioRecorder {
    private var engine: AVAudioEngine?
    private var file: AVAudioFile?
    private var url: URL?

    func start() throws {
        let e = AVAudioEngine()
        let input = e.inputNode
        let format = input.outputFormat(forBus: 0)
        let dir = FileManager.default.temporaryDirectory
        let u = dir.appendingPathComponent("vf-\(UUID().uuidString).wav")
        let f = try AVAudioFile(forWriting: u, settings: format.settings)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            try? f.write(from: buffer)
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
    func transcribe(url: URL) async throws -> String {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) else {
            throw NSError(domain: "VF", code: 1, userInfo: [NSLocalizedDescriptionKey: "No recognizer"])
        }
        recognizer.defaultTaskHint = .dictation
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.shouldReportPartialResults = false
        return try await withCheckedThrowingContinuation { cont in
            recognizer.recognitionTask(with: request) { result, error in
                if let error = error { cont.resume(throwing: error); return }
                guard let result = result, result.isFinal else { return }
                cont.resume(returning: result.bestTranscription.formattedString)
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