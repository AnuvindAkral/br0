import SwiftUI

struct CompanionSetupView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Voice and call setup").font(br0Theme.heading(25))
                Spacer()
                Button("Done") { dismiss() }
            }
            Text("For calls, allow Microphone and Screen & System Audio. Choose Record after everyone agrees. Only sound routed through this Mac can be captured.")
                .font(.callout).foregroundStyle(br0Theme.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Toggle("Keep br0 at the notch", isOn: $state.showIdleNotch)
                    setupRow("Microphone", symbol: "mic", detail: "For dictation and voice conversations. Recording starts when you ask.") {
                        if state.microphoneAuthorized { ready }
                        else { Button("Enable") { Task { await state.requestMicrophonePermission() } } }
                    }
                    setupRow("On-device speech", symbol: "waveform", detail: "Converts your voice to text on this Mac. An Apple speech model may need a download.") {
                        SpeechSetupControl(state: state)
                    }
                    setupRow("Screen & System Audio", symbol: "speaker.wave.2", detail: "For other people’s voices and windows you select. Call recordings contain audio only.") {
                        if state.screenCaptureAuthorized { ready }
                        else { Button("Enable") { state.requestMacAudioAccess() } }
                    }
                    if !state.screenCaptureAuthorized {
                        Text("If an older br0 entry is already on under Screen Recording, remove only that entry, add this exact copy (path below), then click Check again. macOS grants access per copy, so a stale entry can look enabled while this copy still fails.")
                            .font(.callout).foregroundStyle(br0Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    setupRow("Calendar", symbol: "calendar", detail: "Show your day and meeting links. Recording still needs your approval for each meeting.") {
                        if state.notchCalendarEnabled && state.notchCalendarAuthorized { ready }
                        else { Button("Connect") { state.connectNotchCalendar() } }
                    }
                    Toggle("Dynamic calendar during meetings", isOn: $state.dynamicCalendarVisibleDuringMeetings)
                        .help("Show BR0 interface during meetings — transcript, commitments, suggestions")
                    Toggle("Voice shortcuts", isOn: $state.voiceShortcutsEnabled)
                        .disabled(state.captureBusy)
                    Text(state.voiceShortcutsEnabled
                         ? "Hold Right Control to dictate. Choose Command gestures in Settings."
                         : "Use the voice button without listening for keyboard shortcuts in other apps.")
                        .font(.callout).foregroundStyle(br0Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    setupRow("Accessibility", symbol: "cursorarrow", detail: "For optional voice shortcuts, typing and reviewed navigation. Look for \(state.controlPaneName) in Privacy & Security.") {
                        if state.accessibilityAuthorized { ready }
                        else { Button("Enable") { state.requestAccessibilityPermission() } }
                    }
                    if !state.accessibilityAuthorized {
                        Text("If br0 is missing, click + in \(state.controlPaneName) and choose this app. If an older entry is already on, remove only that br0 entry and add this copy. Reopen br0 if requested.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Running copy · br0 \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        if let checked = state.desktopAccessCheckedAt {
                            Text("Permissions checked \(checked.formatted(date: .omitted, time: .standard)) · stale entries for older copies do not count for this copy.")
                                .font(.caption).foregroundStyle(br0Theme.secondary)
                        }
                        Text(Bundle.main.bundleURL.path).textSelection(.enabled).font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Reveal br0 in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                            Button("Open privacy settings") { state.openAccessibilitySettings() }
                        }
                    }
                }.padding(.vertical, 4)
            }.frame(maxHeight: 396)
            Text(state.status).font(.caption).foregroundStyle(br0Theme.secondary)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Button("Check again") { state.refreshPermissions() }.buttonStyle(.link)
        }
        .padding(24).frame(width: 440)
        .background(br0Theme.canvas).foregroundStyle(br0Theme.ink)
        .onAppear { state.refreshPermissions() }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                state.refreshDesktopAccess()
            }
        }
    }

    private var ready: some View {
        Label("Ready", systemImage: "checkmark.circle").foregroundStyle(br0Theme.secondary).font(.callout)
    }

    private func setupRow<Control: View>(_ title: String, symbol: String, detail: String,
                                        @ViewBuilder control: () -> Control) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 19)).frame(width: 24)
                .foregroundStyle(br0Theme.companionSignal).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 15, weight: .medium))
                Text(detail).font(.callout).foregroundStyle(br0Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            control().fixedSize()
        }
    }
}
