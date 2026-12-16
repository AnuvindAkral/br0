import AppKit
import Combine
import CoreServices
import ServiceManagement

@MainActor
final class StartupService: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var needsApproval = false
    @Published private(set) var explanation = ""

    func refresh() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled
        needsApproval = status == .requiresApproval
        switch status {
        case .enabled: explanation = "br0 will start at login and stay available from the menu bar."
        case .requiresApproval: explanation = "Allow br0 in macOS Login Items to finish enabling startup."
        case .notRegistered: explanation = "Startup is off. You can still open br0 yourself."
        case .notFound: explanation = "Open the packaged br0 app from a stable folder, then try again."
        @unknown default: explanation = "macOS couldn’t report startup status."
        }
    }

    func setEnabled(_ wanted: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            explanation = "Open the packaged br0 app before setting startup."
            return
        }
        do {
            let status = SMAppService.mainApp.status
            if wanted, status != .enabled && status != .requiresApproval {
                try SMAppService.mainApp.register()
            } else if !wanted, status == .enabled || status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            refresh()
            explanation = "macOS couldn’t change startup: \(error.localizedDescription)"
        }
    }

    func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@MainActor
final class MorningWakeObserver: NSObject {
    private let center = NSWorkspace.shared.notificationCenter
    var onWake: (@MainActor () -> Void)?

    func start() {
        center.removeObserver(self)
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            center.addObserver(self, selector: #selector(woke(_:)), name: name, object: nil)
        }
    }

    @objc nonisolated private func woke(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.onWake?() }
    }

    deinit { center.removeObserver(self) }
}

@MainActor
final class Br0AppDelegate: NSObject, NSApplicationDelegate {
    static private(set) var launchedAtLogin = false
    private static var awaitingInitialHide = false
    static var reopenWorkspace: (@MainActor () -> Void)?

    static func prepareUserWorkspace() {
        awaitingInitialHide = false
        NSApp.setActivationPolicy(.regular)
    }

    static func hideInitialWorkspaceIfNeeded() {
        guard awaitingInitialHide, let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "workspace" }) else { return }
        awaitingInitialHide = false
        window.orderOut(nil)
    }

    static func isLoginEvent(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
            || event.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem)?.booleanValue == true
            || event.attributeDescriptor(forKeyword: keyAELaunchedAsLogInItem)?.booleanValue == true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.launchedAtLogin = Self.isLoginEvent(NSAppleEventManager.shared().currentAppleEvent)
        guard Self.launchedAtLogin else { return }
        Self.awaitingInitialHide = true
        NSApp.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            Self.hideInitialWorkspaceIfNeeded()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.prepareUserWorkspace()
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "workspace" }) {
            window.deminiaturize(nil)
            if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) { window.center() }
            window.makeKeyAndOrderFront(nil)
        } else {
            Self.reopenWorkspace?()
        }
        return true
    }
}
