import SwiftUI
import AVFoundation
import Speech
import ApplicationServices

// MARK: - Settings / Preferences

struct SettingsView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("SpeakEZ Settings").font(.title2).fontWeight(.semibold)
            Divider()

            Group {
                Text("Permissions").font(.headline)
                HStack {
                    Text("Microphone:")
                    Spacer()
                    Text(micStatusText).foregroundStyle(micStatusColor)
                }
                HStack {
                    Text("Speech Recognition:")
                    Spacer()
                    Text(speechStatusText).foregroundStyle(speechStatusColor)
                }
                HStack {
                    Text("Accessibility:")
                    Spacer()
                    Text(accessibilityStatusText).foregroundStyle(accessibilityStatusColor)
                }
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
                Divider()
            }

            Group {
                Text("Writing Mode").font(.headline)
                Picker("Default mode", selection: $state.mode) {
                    ForEach(WritingMode.allCases) { m in Text(m.label).tag(m) }
                }
                .pickerStyle(.segmented)
                Divider()
            }

            Group {
                Text("Shortcuts").font(.headline)
                Text("Right Option: Hold to talk").font(.caption).foregroundStyle(.secondary)
                Text("Double-tap Right Command: Toggle dictation").font(.caption).foregroundStyle(.secondary)
                Text("Right Control: Hold to talk (release to transcribe)").font(.caption).foregroundStyle(.secondary)
                Text("Escape: Cancel recording").font(.caption).foregroundStyle(.secondary)
                Divider()
            }

            Group {
                Text("Local Data").font(.headline)
                Button("Export Local Data…") { state.exportData() }
                Button("Delete All Local Data") { state.deleteData() }
                    .foregroundStyle(.red)
                Divider()
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420, height: 520)
    }

    private var micStatusText: String {
        let s = AVCaptureDevice.authorizationStatus(for: .audio)
        switch s {
        case .authorized: return "Authorized"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not determined"
        @unknown default: return "Unknown"
        }
    }
    private var micStatusColor: Color {
        let s = AVCaptureDevice.authorizationStatus(for: .audio)
        return s == .authorized ? .green : .red
    }
    private var speechStatusText: String {
        let s = SFSpeechRecognizer.authorizationStatus()
        switch s {
        case .authorized: return "Authorized"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not determined"
        @unknown default: return "Unknown"
        }
    }
    private var speechStatusColor: Color {
        let s = SFSpeechRecognizer.authorizationStatus()
        return s == .authorized ? .green : .red
    }
    private var accessibilityStatusText: String {
        AXIsProcessTrusted() ? "Authorized" : "Not authorized"
    }
    private var accessibilityStatusColor: Color {
        AXIsProcessTrusted() ? .green : .red
    }
}
