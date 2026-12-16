import SwiftUI

@main
enum EntryPoint {
    @MainActor
    static func main() {
        // Check before constructing App, NSApplication, defaults, or any player.
        if CommandLine.arguments.dropFirst().contains("--self-check") {
            let start = ContinuousClock.now
            var timer = FocusTimer(minutes: 25)
            timer.toggle(at: start)
            timer.tick(at: start + .seconds(1500))
            let layout = IslandLayout(screen: CGRect(x: 0, y: 0, width: 1440, height: 900), inset: 32)
            let bundle = Bundle.main
            let packaged = bundle.bundleURL.pathExtension == "app"
            guard timer.phase == .finished, timer.remaining == 0, layout.headerHeight >= 64,
                  Preferences(values: [:]).player == nil,
                  PlaybackRequest(.refresh, selected: nil, expanded: true) == nil,
                  !packaged || (bundle.bundleIdentifier == Preferences.domain &&
                    bundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true &&
                    bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String == "14.0" &&
                    bundle.url(forResource: "BricolageGrotesque", withExtension: "ttf", subdirectory: "Fonts") != nil &&
                    bundle.url(forResource: "OFL", withExtension: "txt", subdirectory: "Fonts") != nil)
            else {
                print("br0 Island self-check failed")
                exit(EXIT_FAILURE)
            }
            print("br0 Island self-check passed (\(packaged ? Preferences.domain : "SwiftPM"))")
            return
        }
        IslandApp.main()
    }
}

private struct IslandApp: App {
    @NSApplicationDelegateAdaptor(IslandController.self) private var island

    var body: some Scene {
        MenuBarExtra {
            IslandMenu(island: island)
        } label: {
            Image(systemName: island.focus.phase == .finished ? "checkmark.circle.fill" : "menubar.rectangle")
                .accessibilityLabel("br0 Island")
            if island.focus.phase != .ready {
                Text(island.focus.phase == .finished ? "Done" : island.focus.time).monospacedDigit()
            }
        }
    }
}

private struct IslandMenu: View {
    @ObservedObject var island: IslandController

    var body: some View {
        Button(island.preferences.hidden ? "Show Island" : "Hide Island") { island.toggleHidden() }
        if !island.preferences.hidden {
            Button(island.pinned ? "Unpin Island" : "Pin Island Open") { island.togglePin() }
            if island.expanded {
                Button("Collapse Island") { island.dismiss() }
            }
        }
        Divider()
        let timer = island.focus
        Button("\(timer.action) Focus (\(timer.time))") { island.toggleFocus() }
        Button("Reset Focus") { island.resetFocus() }.disabled(timer.phase == .ready)
        Picker("Focus Duration", selection: Binding(
            get: { island.preferences.minutes }, set: { island.selectMinutes($0) }
        )) {
            ForEach(Preferences.intervals, id: \.self) { Text("\($0) minutes").tag($0) }
        }
        .pickerStyle(.menu)
        .disabled(timer.phase == .running || timer.phase == .paused)
        Divider()
        Menu("Playback") {
            Button("Disconnect") { island.selectPlayer(nil) }.disabled(island.preferences.player == nil)
            ForEach(Player.allCases, id: \.self) { player in
                Button(island.preferences.player == player ? "Reconnect \(player.rawValue)…" : "Connect \(player.rawValue)…") {
                    island.selectPlayer(player)
                }
            }
            if let player = island.preferences.player {
                Divider()
                Text(player.rawValue)
                if let issue = island.issue { Text(issue.message) }
                Group {
                    Button("Previous Track") { island.command(.previous) }
                    Button("Play/Pause") { island.command(.playPause) }
                    Button("Next Track") { island.command(.next) }
                }
                .disabled(island.busy)
            }
        }
        Divider()
        Button("Quit br0 Island") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    }
}
