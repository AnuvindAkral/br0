import AppKit
import SwiftUI

struct WorkspaceWindowSizing: NSViewRepresentable {
    let compact: Bool

    func makeNSView(context: Context) -> Sizer { Sizer(compact: compact) }
    func updateNSView(_ view: Sizer, context: Context) { view.setCompact(compact) }

    final class Sizer: NSView {
        private var compact: Bool
        private var lastApplied: Bool?
        private var receivedUpdate = false
        private var handledRestoration = false
        private var resizeQueued = false
        private var initialResizeRetryStarted = false

        init(compact: Bool) {
            self.compact = compact
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            lastApplied = nil
            receivedUpdate = false
            handledRestoration = false
            if let window {
                for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                             NSWindow.didUpdateNotification, NSWindow.didExitFullScreenNotification] {
                    NotificationCenter.default.addObserver(
                        self, selector: #selector(windowReady(_:)), name: name, object: window
                    )
                }
                NotificationCenter.default.addObserver(
                    self, selector: #selector(restorationFinished(_:)),
                    name: NSApplication.didFinishRestoringWindowsNotification, object: NSApp
                )
            }
            scheduleResize()
            retryInitialResizeIfNeeded()
        }

        @objc private func restorationFinished(_ notification: Notification) {
            guard !handledRestoration else { return }
            handledRestoration = true
            // A restored frame may arrive after an initial visible update.
            // Retry once at AppKit's restoration boundary, never on activation.
            lastApplied = nil
            scheduleResize()
        }

        @objc private func windowReady(_ notification: Notification) {
            // NSWindow sends update before presentation. Queue the attempt even
            // while hidden, then check visibility after that event has finished.
            if notification.name == NSWindow.didUpdateNotification { receivedUpdate = true }
            guard lastApplied != compact else { return }
            scheduleResize()
        }

        func setCompact(_ value: Bool) {
            guard value != compact else { return }
            compact = value
            scheduleResize()
        }

        private func scheduleResize() {
            guard !resizeQueued else { return }
            resizeQueued = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.resizeQueued = false
                self.resize()
            }
        }

        private func retryInitialResizeIfNeeded() {
            guard !initialResizeRetryStarted else { return }
            initialResizeRetryStarted = true
            retryInitialResize(attempt: 0)
        }

        private func retryInitialResize(attempt: Int) {
            guard lastApplied == nil, attempt < 8 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, self.lastApplied == nil else { return }
                if self.window?.isVisible == true {
                    self.receivedUpdate = true
                    self.resize()
                }
                if self.lastApplied == nil { self.retryInitialResize(attempt: attempt + 1) }
            }
        }

        private func resize() {
            guard let window, let screen = window.screen ?? NSScreen.main,
                  window.isVisible, receivedUpdate,
                  !window.styleMask.contains(.fullScreen), lastApplied != compact else { return }
            // Initial restoration can replace the frame after this view is attached.
            // Wait for an update and presentation, including background windows; later
            // updates and activations preserve user sizing after this mode is applied.
            // The scene follows only content minimums. Own the compact maximum
            // here so SwiftUI content changes cannot expand its initial ideal size.
            // Release this limit before applying the expanded workspace frame.
            window.contentMaxSize = compact
                ? NSSize(width: 600, height: 720)
                : NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            let available = screen.visibleFrame.insetBy(dx: 12, dy: 12)
            let target = compact ? NSSize(width: 460, height: 510) : NSSize(width: 940, height: 700)
            var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: target))
            frame.size.width = min(frame.width, available.width)
            frame.size.height = min(frame.height, available.height)
            frame.origin.x = min(max(window.frame.midX - frame.width / 2, available.minX), available.maxX - frame.width)
            frame.origin.y = min(max(window.frame.maxY - frame.height, available.minY), available.maxY - frame.height)
            if frame != window.frame { window.setFrame(frame, display: false, animate: false) }
            lastApplied = compact
        }
    }
}
