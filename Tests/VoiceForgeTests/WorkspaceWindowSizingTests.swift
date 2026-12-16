import AppKit
import Testing
@testable import VoiceForge

/// Offscreen lifecycle fixtures; no window is ordered front or made key.
@Suite(.serialized) @MainActor struct WorkspaceWindowSizingTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_WINDOWS"] == "1"))
    func hiddenWindowWaitsForVisibleUpdateAndLaterActivationKeepsUserSizing() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.main)
        let window = PresentationWindow(contentRect: NSRect(x: 100, y: 100, width: 940, height: 700),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let sizer = WorkspaceWindowSizing.Sizer(compact: true)
        window.contentView = sizer
        defer { window.contentView = nil; window.close() }

        // Simulate a restored frame arriving after the sizing view attaches.
        await nextMainQueueTurn()
        let restored = NSRect(x: 0, y: 0, width: 1_470, height: 923)
        window.setFrame(restored, display: false)
        await nextMainQueueTurn()
        #expect(window.frame == restored)

        window.presented = true
        window.focused = true
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.frame == restored)
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        let expected = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 460, height: 510))
        let available = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        #expect(window.frame.width == min(expected.width, available.width))
        #expect(window.frame.height == min(expected.height, available.height))
        #expect(window.contentMaxSize == NSSize(width: 600, height: 720))

        let userFrame = NSRect(x: 50, y: 50, width: 640, height: 620)
        window.setFrame(userFrame, display: false)
        NotificationCenter.default.post(name: NSWindow.didBecomeMainNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.frame == userFrame)
        #expect(window.contentMaxSize == NSSize(width: 600, height: 720))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_WINDOWS"] == "1"))
    func preDisplayUpdateSchedulesSizingWhenPresentationFollows() async throws {
        _ = NSApplication.shared
        _ = try #require(NSScreen.main)
        let window = PresentationWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 700),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let sizer = WorkspaceWindowSizing.Sizer(compact: true)
        window.contentView = sizer
        defer { window.contentView = nil; window.close() }
        await nextMainQueueTurn()
        #expect(!window.isVisible)

        // Use AppKit's update method, which posts its notification before display.
        window.update()
        window.presented = true
        await nextMainQueueTurn()
        #expect(window.contentRect(forFrameRect: window.frame).size == NSSize(width: 460, height: 510))
        #expect(!window.isKeyWindow && !window.isMainWindow)

        let userFrame = NSRect(x: 50, y: 50, width: 580, height: 620)
        window.setFrame(userFrame, display: false)
        window.update()
        await nextMainQueueTurn()
        #expect(window.frame == userFrame)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_WINDOWS"] == "1"))
    func restorationCompletionRetriesOnceThenPreservesUserResizing() async throws {
        _ = NSApplication.shared
        _ = try #require(NSScreen.main)
        let window = PresentationWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 700),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.presented = true
        let sizer = WorkspaceWindowSizing.Sizer(compact: true)
        window.contentView = sizer
        defer { window.contentView = nil; window.close() }
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        let compactSize = window.frame.size

        // The system may finish restoring an older frame after the first draw.
        window.setFrame(NSRect(x: 0, y: 0, width: 1_470, height: 923), display: false)
        NotificationCenter.default.post(name: NSApplication.didFinishRestoringWindowsNotification, object: NSApp)
        await nextMainQueueTurn()
        #expect(window.frame.size == compactSize)

        let userFrame = NSRect(x: 50, y: 50, width: 580, height: 620)
        window.setFrame(userFrame, display: false)
        NotificationCenter.default.post(name: NSApplication.didFinishRestoringWindowsNotification, object: NSApp)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.frame == userFrame)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_WINDOWS"] == "1"))
    func visibleBackgroundWindowSizesAfterItsFirstUpdateWithoutTakingFocus() async throws {
        _ = NSApplication.shared
        _ = try #require(NSScreen.main)
        let window = PresentationWindow(contentRect: NSRect(x: 0, y: 0, width: 1_470, height: 923),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.presented = true
        let sizer = WorkspaceWindowSizing.Sizer(compact: true)
        window.contentView = sizer
        defer { window.contentView = nil; window.close() }
        let restored = window.frame
        await nextMainQueueTurn()
        #expect(window.frame == restored)
        #expect(!window.isKeyWindow && !window.isMainWindow)

        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.contentRect(forFrameRect: window.frame).size == NSSize(width: 460, height: 510))
        #expect(!window.isKeyWindow && !window.isMainWindow)

        let userFrame = NSRect(x: 50, y: 50, width: 640, height: 620)
        window.setFrame(userFrame, display: false)
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.frame == userFrame)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_WINDOWS"] == "1"))
    func modeChangeWaitsForFullScreenExit() async throws {
        _ = NSApplication.shared
        _ = try #require(NSScreen.main)
        let window = PresentationWindow(contentRect: NSRect(x: 100, y: 100, width: 940, height: 700),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.presented = true
        window.simulatedFullScreen = true
        let sizer = WorkspaceWindowSizing.Sizer(compact: false)
        window.contentView = sizer
        defer { window.contentView = nil; window.close() }
        let fullScreenFrame = window.frame
        sizer.setCompact(true)
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.frame == fullScreenFrame)

        window.simulatedFullScreen = false
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.contentRect(forFrameRect: window.frame).size == NSSize(width: 460, height: 510))
        #expect(window.contentMaxSize == NSSize(width: 600, height: 720))

        // Expanding must release the compact cap before the larger frame is set.
        let screen = try #require(window.screen ?? NSScreen.main)
        let available = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        let expected = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: 940, height: 700))
        sizer.setCompact(false)
        await nextMainQueueTurn()
        #expect(window.contentMaxSize == NSSize(width: CGFloat.greatestFiniteMagnitude,
                                               height: CGFloat.greatestFiniteMagnitude))
        #expect(window.frame.width == min(expected.width, available.width))
        #expect(window.frame.height == min(expected.height, available.height))

        let userFrame = NSRect(x: available.minX, y: available.minY,
                               width: min(1_000, available.width), height: min(760, available.height))
        window.setFrame(userFrame, display: false)
        NotificationCenter.default.post(name: NSWindow.didUpdateNotification, object: window)
        await nextMainQueueTurn()
        #expect(window.frame == userFrame)

        sizer.setCompact(true)
        await nextMainQueueTurn()
        #expect(window.contentMaxSize == NSSize(width: 600, height: 720))
        #expect(window.contentRect(forFrameRect: window.frame).size == NSSize(width: 460, height: 510))
    }

    private func nextMainQueueTurn() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    private final class PresentationWindow: NSWindow {
        var presented = false
        var focused = false
        var simulatedFullScreen = false
        override var isVisible: Bool { presented }
        override var isKeyWindow: Bool { focused }
        override var isMainWindow: Bool { focused }
        override var styleMask: NSWindow.StyleMask {
            get { simulatedFullScreen ? super.styleMask.union(.fullScreen) : super.styleMask }
            set { super.styleMask = newValue }
        }
    }
}
