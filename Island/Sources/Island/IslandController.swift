import SwiftUI
import CoreText

@MainActor
final class IslandController: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var preferences: Preferences
    @Published private(set) var focus: FocusTimer
    @Published private(set) var expanded = false
    @Published private(set) var pinned = false
    @Published private(set) var track: Track?
    @Published private(set) var issue: PlaybackIssue?
    @Published private(set) var busy = false

    private let defaults = UserDefaults(suiteName: Preferences.domain)!
    private var reveal = RevealState()
    private var layout: IslandLayout?
    private var panel: IslandPanel?
    private var pointerWatch: Task<Void, Never>?
    private var ticks: Task<Void, Never>?
    private var refresh: Task<Void, Never>?
    private var playback: Task<Void, Never>?
    private var sleeping = false

    override init() {
        let saved = Preferences(values: defaults.dictionary(forKey: "options") ?? [:])
        preferences = saved
        focus = FocusTimer(minutes: saved.minutes)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let font = Bundle.main.url(forResource: "BricolageGrotesque", withExtension: "ttf", subdirectory: "Fonts") {
            CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        configurePanel()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { configurePanel() }

    @objc private func sleep() {
        sleeping = true
        configurePanel()
    }

    @objc private func wake() {
        sleeping = false
        focus.tick(at: .now)
        configurePanel()
    }

    private func save() { defaults.set(preferences.values, forKey: "options") }

    func toggleHidden() {
        preferences.hidden.toggle()
        save()
        reveal = RevealState()
        configurePanel()
    }

    func togglePin() {
        reveal.togglePin()
        present()
    }

    func dismiss() {
        reveal.dismiss()
        present()
    }

    private func configurePanel() {
        pointerWatch?.cancel()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        layout = nil
        expanded = false
        pinned = false
        stopRefresh()
        guard !preferences.hidden, !sleeping,
              let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first
        else { return }
        let geometry = IslandLayout(screen: screen.frame, inset: screen.safeAreaInsets.top,
                                    left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
        layout = geometry
        let window = IslandPanel(contentRect: geometry.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        window.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.hasShadow = false
        window.backgroundColor = .clear
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.onEscape = { [weak self] in self?.dismiss() }
        let host = IslandHost(rootView: IslandView(island: self, layout: geometry))
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = host
        window.setFrame(geometry.frame, display: false)
        panel = window
        present()
        // No event taps or input monitoring. The physical camera cannot deliver
        // tracking events, so sample the pointer only while the island is enabled.
        pointerWatch = Task { [weak self] in
            while !Task.isCancelled {
                self?.samplePointer()
                try? await Task.sleep(for: .milliseconds(90), tolerance: .milliseconds(10))
            }
        }
    }

    private func samplePointer() {
        guard let panel, let layout else { return }
        let point = NSEvent.mouseLocation
        let inside = layout.trigger.contains(point) || (expanded && layout.contains(point))
        // Let AppKit deliver a first click immediately on entry. Only pass
        // through when collapsed or over transparent pixels inside the frame.
        let ignore = !expanded || (layout.frame.contains(point) && !inside)
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
        reveal.sample(inside: inside, at: .now)
        if expanded != reveal.expanded { present() }
    }

    private func present() {
        guard let panel, let layout else { return }
        pinned = reveal.pinned
        panel.allowsFocus = pinned
        if !pinned { panel.resignKey() }
        let opening = reveal.expanded
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if opening || layout.cameraDepth == 0 { panel.orderFrontRegardless() }
        panel.ignoresMouseEvents = !opening
        guard expanded != opening else { return }
        let motion = Animation.timingCurve(0.22, 0.8, 0.26, 1, duration: opening ? 0.42 : 0.36)
        withAnimation(reduced ? nil : motion) {
            expanded = opening
        } completion: { [weak self, weak panel] in
            if self?.expanded == false && layout.cameraDepth > 0 { panel?.orderOut(nil) }
        }
        if opening { startRefresh() } else { stopRefresh() }
    }

    func selectMinutes(_ minutes: Int) {
        guard Preferences.intervals.contains(minutes), focus.phase == .ready || focus.phase == .finished else { return }
        preferences.minutes = minutes
        save()
        resetFocus()
    }

    func resetFocus() {
        ticks?.cancel()
        focus = FocusTimer(minutes: preferences.minutes)
    }

    func toggleFocus() {
        ticks?.cancel()
        focus.toggle(at: .now)
        guard focus.phase == .running else { return }
        ticks = Task { [weak self] in
            while self?.focus.phase == .running {
                do { try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(50)) }
                catch { return }
                self?.focus.tick(at: .now)
            }
        }
    }

    func selectPlayer(_ player: Player?) {
        stopRefresh()
        playback?.cancel()
        busy = false
        track = nil
        issue = nil
        preferences.player = player
        save()
        guard player != nil else { return }
        request(.connect)
        if expanded { startRefresh() }
    }

    func command(_ action: Transport) { request(.command(action)) }

    private func startRefresh() {
        guard preferences.player != nil else { return }
        refresh?.cancel()
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                self?.request(.refresh)
                try? await Task.sleep(for: .seconds(3), tolerance: .milliseconds(300))
            }
        }
    }

    private func stopRefresh() {
        refresh?.cancel()
        if !busy { playback?.cancel() }
    }

    private func request(_ intent: PlaybackRequest.Intent) {
        guard !busy, let request = PlaybackRequest(intent, selected: preferences.player, expanded: expanded) else { return }
        if intent == .refresh {
            guard issue != .denied, issue != .connect, playback == nil || playback?.isCancelled == true else { return }
        } else {
            playback?.cancel()
            busy = true
            issue = nil
        }
        playback = Task { [weak self] in
            let result: Result<Track, PlaybackIssue>
            do { result = .success(try await request.perform()) }
            catch { result = .failure(error as? PlaybackIssue ?? .unavailable) }
            guard let self, !Task.isCancelled else { return }
            playback = nil
            busy = false
            switch result {
            case .success(let value):
                track = value
                issue = nil
            case .failure(let error):
                track = nil
                issue = error
            }
        }
    }
}

private final class IslandPanel: NSPanel {
    var allowsFocus = false
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { allowsFocus }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class IslandHost: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
