import AppKit
import SwiftUI

@MainActor
final class CompanionPanelController: NSObject, NSWindowDelegate {
    enum Action {
        case talk
        case yap
        case teach
    }

    private var panel: CompanionPanel?
    private var onAction: (@MainActor (Action) -> Void)?
    private var onClose: (@MainActor () -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    func show(
        onAction: @escaping @MainActor (Action) -> Void,
        onClose: @escaping @MainActor () -> Void = {}
    ) {
        guard NSApp.modalWindow == nil else { return }
        self.onAction = onAction
        self.onClose = onClose

        let panel = self.panel ?? makePanel()
        let initial = self.panel == nil
        self.panel = panel
        position(panel, initial: initial)
        panel.makeKeyAndOrderFront(nil)
    }

    func hide() {
        panel?.orderOut(nil)
        onAction = nil
        onClose = nil
    }

    func windowWillClose(_ notification: Notification) {
        let dismiss = onClose
        onAction = nil
        onClose = nil
        dismiss?()
    }

    private func makePanel() -> CompanionPanel {
        let panel = CompanionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 66),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "br0 Companion"
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.worksWhenModal = false
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenNone, .ignoresCycle]
        panel.sharingType = .none
        panel.animationBehavior = .none

        let content = CompanionHostingView(rootView: CompanionPanelContent { [weak self] action in
            self?.onAction?(action)
        })
        content.sizingOptions = []
        content.safeAreaRegions = []
        installPanelContent(content, in: panel)
        return panel
    }

    private func position(_ panel: NSPanel, initial: Bool) {
        let pointerScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        guard let screen = (initial ? nil : panel.screen) ?? pointerScreen ?? NSScreen.main else { return }
        let available = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        let frame = panel.frame
        let right = max(available.minX, available.maxX - frame.width)
        let top = max(available.minY, available.maxY - frame.height)
        let x = initial ? right : min(max(available.minX, frame.minX), right)
        let y = initial ? available.minY : min(max(available.minY, frame.minY), top)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private final class CompanionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

private final class CompanionHostingView: NSHostingView<CompanionPanelContent> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct CompanionPanelContent: View {
    let onAction: @MainActor (CompanionPanelController.Action) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button {
                onAction(.talk)
            } label: {
                Label("Talk", systemImage: "mic").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(SaytuckTheme.accent)
            .help("Open a voice question")

            Button {
                onAction(.yap)
            } label: {
                Label("Yap", systemImage: "bubble.left.and.bubble.right").frame(maxWidth: .infinity)
            }
            .help("Think through an idea")

            Button {
                onAction(.teach)
            } label: {
                Label("Teach me", systemImage: "macwindow").frame(maxWidth: .infinity)
            }
            .help("Choose a window to learn from")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
        .background(SaytuckTheme.canvas)
    }
}
