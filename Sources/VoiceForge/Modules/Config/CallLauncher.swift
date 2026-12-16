import SwiftUI
import UniformTypeIdentifiers

@MainActor
enum AppPicker {
    static func choose() -> URL? {
        let picker = NSOpenPanel()
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowedContentTypes = [.applicationBundle]
        picker.canChooseDirectories = false
        picker.canChooseFiles = true
        picker.allowsMultipleSelection = false
        picker.prompt = "Open app"
        guard picker.runModal() == .OK, let app = picker.url, app.isFileURL,
              app.pathExtension == "app", Bundle(url: app)?.executableURL != nil else { return nil }
        return app
    }
}

struct CallLauncher: View {
    @StateObject private var entry = Entry()
    @MainActor private final class Entry: ObservableObject {
        @Published var link = ""
        @Published var feedback = ""
    }
    private var invite: MeetingJoinLink? {
        guard let url = URL(string: entry.link.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return MeetingJoinLink.validated(url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Paste a Meet, Teams, Zoom or WhatsApp link", text: $entry.link)
                    .textFieldStyle(.roundedBorder).onChange(of: entry.link) { _, _ in entry.feedback = "" }
                Button(invite.map { "Join \($0.provider.displayName)" } ?? "Join") {
                    guard let invite else { return }
                    if NSWorkspace.shared.open(invite.url) { entry.link = "" }
                    else { entry.feedback = "Couldn’t open this link. Try the meeting app." }
                }.disabled(invite == nil)
                Menu("Open app") {
                    ForEach(["WhatsApp", "FaceTime", "Phone", "zoom.us", "Microsoft Teams"], id: \.self) { name in
                        Button(name) {
                            let paths = ["/Applications/", "/System/Applications/", NSHomeDirectory() + "/Applications/"]
                            let apps = paths.map { URL(fileURLWithPath: $0 + name + ".app") }
                            guard let app = apps.first(where: { Bundle(url: $0)?.executableURL != nil }) else {
                                entry.feedback = "Can’t find \(name). Choose an installed app instead."
                                return
                            }
                            open(app)
                        }
                    }
                    Divider()
                    Button("Choose an app…") { if let app = AppPicker.choose() { open(app) } }
                }.fixedSize()
            }
            if !entry.feedback.isEmpty { Text(entry.feedback).font(.caption) }
            else if !entry.link.isEmpty {
                Text(invite?.url.host ?? "Check the invite or open the app directly.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
        }
    }

    private func open(_ app: URL) {
        entry.feedback = NSWorkspace.shared.open(app) ? "" : "Couldn’t open the app."
    }
}
