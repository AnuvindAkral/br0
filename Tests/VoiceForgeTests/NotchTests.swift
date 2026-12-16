import AppKit
import Testing
@testable import VoiceForge

@Suite @MainActor struct NotchTests {
    @Test func bothTopPositionsStayAttachedWhenExpanded() {
        let display = CGRect(x: 0, y: 0, width: 1_512, height: 982)
        let visible = CGRect(x: 0, y: 36, width: 1_512, height: 914)
        let left = CGRect(x: 0, y: 950, width: 656, height: 32)
        let right = CGRect(x: 856, y: 950, width: 656, height: 32)
        for placement in [NotchOverlay.Placement.automatic, .topCenter] {
            for expanded in [true, false] {
                let layout = NotchOverlay.layout(
                    frame: display, visibleFrame: visible, left: left, right: right,
                    topInset: 32, placement: placement, expanded: expanded, hub: true
                )
                #expect(layout.attached)
                #expect(layout.frame.maxY == display.maxY)
                #expect(layout.frame.midX == display.midX)
                #expect(layout.frame.height == 32
                    + (expanded ? NotchHubView.height : NotchOverlay.attachedLip + NotchOverlay.shoulderHeight))
                #expect(layout.neckWidth == 202)
                #expect(layout.hoverTarget?.contains(CGPoint(x: 756, y: 946)) == true)
                #expect(layout.hoverTarget?.contains(CGPoint(x: 756, y: 940)) == false)
                #expect(layout.hoverTarget?.contains(CGPoint(x: 649, y: 978)) == false)
            }
        }
    }

    @Test func hubScalesWithLogicalWidthAndStopsAtTheMaximum() {
        for (pointWidth, expectedWidth) in [(1_280.0, 620.0), (1_470.0, 620.0), (1_512.0, 620.0), (1_800.0, 620.0), (3_440.0, 620.0)] {
            let display = CGRect(x: 0, y: 0, width: pointWidth, height: 956)
            let layout = NotchOverlay.layout(frame: display, visibleFrame: display, left: nil, right: nil,
                topInset: 0, placement: .automatic, expanded: true, hub: true)
            #expect(layout.frame.width == CGFloat(expectedWidth))
            #expect(layout.frame.midX == display.midX)
        }
    }

    @Test func anchoredGeometryKeepsAsymmetricCameraAlignmentWithASideDock() {
        let display = CGRect(x: -1_800.5, y: 35.25, width: 1_800, height: 1_169.5)
        let visible = CGRect(x: -1_720.5, y: 35.25, width: 1_720, height: 1_131.5)
        let left = CGRect(x: -1_800.5, y: 1_166.75, width: 760, height: 38)
        let right = CGRect(x: -820.5, y: 1_166.75, width: 820, height: 38)
        let layout = NotchOverlay.layout(frame: display, visibleFrame: visible, left: left, right: right,
            topInset: 38, placement: .topCenter, expanded: true, hub: true)
        #expect(layout.frame.maxY == display.maxY)
        #expect(layout.frame.midX == (left.maxX + right.minX) / 2)
        #expect(layout.neckWidth == 222)
        #expect(layout.frame.width == 620)
    }

    @Test func narrowCameraHubKeepsTheCameraClearAndAddsBodyHeight() {
        let display = CGRect(x: 0, y: 0, width: 384, height: 800)
        let left = CGRect(x: 0, y: 768, width: 92, height: 32)
        let right = CGRect(x: 292, y: 768, width: 92, height: 32)
        let layout = NotchOverlay.layout(frame: display, visibleFrame: display, left: left, right: right,
            topInset: 32, placement: .automatic, expanded: true, hub: true)
        #expect(layout.attached)
        #expect(layout.frame.width == 368)
        #expect(layout.frame.height == 242)
        #expect(layout.frame.maxY == display.maxY)
        #expect(layout.frame.midX == (left.maxX + right.minX) / 2)
        #expect(!NotchHubView.headerHasRoomForClipboard(contentWidth: layout.frame.width - 36, cameraWidth: layout.neckWidth))
        #expect(layout.hoverTarget?.contains(CGPoint(x: 192, y: 796)) == true)
    }

    @Test func shortCameraBandStillLeavesAFullHeaderAndBody() {
        let display = CGRect(x: 0, y: 0, width: 1_280, height: 800)
        let left = CGRect(x: 0, y: 780, width: 540, height: 20)
        let right = CGRect(x: 740, y: 780, width: 540, height: 20)
        let layout = NotchOverlay.layout(frame: display, visibleFrame: display, left: left, right: right,
            topInset: 20, placement: .topCenter, expanded: true, hub: true)
        #expect(layout.frame.height == 32 + NotchHubView.height)
        #expect(layout.frame.maxY == display.maxY)
        #expect(NotchHubView.headerHasRoomForClipboard(contentWidth: layout.frame.width - 36, cameraWidth: layout.neckWidth))
    }

    @Test func compactBreakpointChangesBodyHeightWithoutMovingTheTopEdge() {
        for (displayWidth, expectedWidth, expectedHeight) in [(595.0, 579.0, 242.0), (596.0, 580.0, 210.0)] {
            let display = CGRect(x: -200, y: 75, width: displayWidth, height: 800)
            let layout = NotchOverlay.layout(frame: display, visibleFrame: display, left: nil, right: nil,
                topInset: 0, placement: .automatic, expanded: true, hub: true)
            #expect(layout.frame.width == CGFloat(expectedWidth))
            #expect(layout.frame.height == CGFloat(expectedHeight))
            #expect(layout.frame.maxY == display.maxY - 3)
            #expect(layout.frame.midX == display.midX)
        }
    }

    @Test func silhouetteFillsTopWingsOnlyWhileRevealed() {
        let bounds = CGRect(x: 0, y: 0, width: 368, height: 220)
        let rest = NotchSilhouette(depth: 32, neckWidth: 194, reveal: 0).path(in: bounds)
        let half = NotchSilhouette(depth: 32, neckWidth: 194, reveal: 0.5).path(in: bounds)
        let open = NotchSilhouette(depth: 32, neckWidth: 194).path(in: bounds)
        #expect(rest.boundingRect.height == 32)
        #expect(half.boundingRect.height == 126)
        #expect(open.boundingRect.height == bounds.height)
        #expect(open.contains(CGPoint(x: 184, y: 8)))
        #expect(!rest.contains(CGPoint(x: 10, y: 8)))
        // The curved shoulder now reserves a 16-point side inset. The control
        // gutter at 20 points must still fill when expanded, beyond the camera.
        #expect(open.contains(CGPoint(x: 20, y: 8)))
        #expect(open.contains(CGPoint(x: 20, y: 80)))
        #expect(!open.contains(CGPoint(x: 10, y: 80)))
    }

    @Test func sidekickLiftsOnlyTheMediaBayWithoutMovingTheCameraOrContextFloor() {
        let bounds = CGRect(x: 0, y: 0, width: 560, height: 210)
        let uniform = NotchSilhouette(depth: 32, neckWidth: 202).path(in: bounds)
        let sidekick = NotchSilhouette(depth: 32, neckWidth: 202, leftBayLift: 16).path(in: bounds)
        let leftFloor = CGPoint(x: 140, y: 202)
        let rightFloor = CGPoint(x: 448, y: 202)
        #expect(uniform.contains(leftFloor))
        #expect(uniform.contains(rightFloor))
        #expect(!sidekick.contains(leftFloor))
        #expect(sidekick.contains(rightFloor))
        #expect(sidekick.contains(CGPoint(x: 140, y: 185)))
        #expect(sidekick.boundingRect == uniform.boundingRect)
        for point in [CGPoint(x: 280, y: 8), CGPoint(x: 12, y: 8), CGPoint(x: 548, y: 8)] {
            #expect(sidekick.contains(point) == uniform.contains(point))
        }
    }

    @Test func sidekickRiseFollowsRevealAndStaysInsideShortBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 560, height: 210)
        let rest = NotchSilhouette(depth: 32, neckWidth: 202, reveal: 0, leftBayLift: 16).path(in: bounds)
        let half = NotchSilhouette(depth: 32, neckWidth: 202, reveal: 0.5, leftBayLift: 16).path(in: bounds)
        #expect(rest.boundingRect.height == 32)
        #expect(half.boundingRect.height == 121)
        #expect(!rest.contains(CGPoint(x: 12, y: 8)))
        #expect(!rest.contains(CGPoint(x: 280, y: 40)))
        let short = CGRect(x: -15, y: 20, width: 120, height: 42)
        let clamped = NotchSilhouette(depth: 32, neckWidth: 202, leftBayLift: 10_000).path(in: short)
        #expect(short.insetBy(dx: -0.001, dy: -0.001).contains(clamped.boundingRect))
        #expect(clamped.contains(CGPoint(x: short.midX, y: short.minY + 8)))
        #expect(NotchHubView.sidekickStep(for: 485) == 8)
        #expect(NotchHubView.sidekickStep(for: 579) == 8)
        #expect(NotchHubView.sidekickStep(for: 580) == 14)
        #expect(NotchHubView.sidekickStep(for: 600) == 14)
    }

    @Test func wingRaisesOnlyTheArtworkFloorAndKeepsTheContextWingFullHeight() {
        for width: CGFloat in [368, 460, 560, 579, 580, 600, 620] {
            let height = 32 + NotchHubView.contentHeight(for: width)
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            let lift = NotchHubView.sidekickStep(for: width)
            let shape = NotchSilhouette(depth: 32, neckWidth: 202, leftBayLift: lift, wing: true).path(in: bounds)
            #expect(shape.contains(CGPoint(x: 50, y: height - lift - 5)))
            #expect(!shape.contains(CGPoint(x: 50, y: height - 2)))
            #expect(shape.contains(CGPoint(x: width - 50, y: height - 5)))
            #expect(shape.contains(CGPoint(x: width / 2, y: 14)))
            #expect(!shape.contains(CGPoint(x: 4, y: height / 2)))
            #expect(bounds.insetBy(dx: -0.001, dy: -0.001).contains(shape.boundingRect))
        }
    }

    @Test func wingKeepsCameraAndBaselineWhileItsRightCornerSweepsMoreBroadly() {
        let bounds = CGRect(x: 0, y: 0, width: 620, height: 210)
        let wing = NotchSilhouette(depth: 32, neckWidth: 202, wing: true).path(in: bounds)
        let legacy = NotchSilhouette(depth: 32, neckWidth: 202).path(in: bounds)
        #expect(wing.boundingRect == bounds)
        #expect(wing.contains(CGPoint(x: 100, y: 205)))
        #expect(wing.contains(CGPoint(x: 520, y: 205)))
        // At matching distances from each side the 48pt right curve reserves
        // more corner space than the 32pt left, without raising either floor.
        #expect(wing.contains(CGPoint(x: 27, y: 200)))
        #expect(!wing.contains(CGPoint(x: 593, y: 200)))
        for point in [CGPoint(x: 310, y: 8), CGPoint(x: 24, y: 8), CGPoint(x: 596, y: 8)] {
            #expect(wing.contains(point) == legacy.contains(point))
        }
        #expect(!wing.contains(CGPoint(x: 8, y: 100)))
        #expect(!wing.contains(CGPoint(x: 612, y: 100)))
    }

    @Test func wingRevealCollapsesToCameraAndStaysInsideShortOffsetBounds() {
        let bounds = CGRect(x: -30, y: 18, width: 620, height: 210)
        let rest = NotchSilhouette(depth: 32, neckWidth: 202, reveal: 0, wing: true).path(in: bounds)
        let half = NotchSilhouette(depth: 32, neckWidth: 202, reveal: 0.5, wing: true).path(in: bounds)
        #expect(rest.boundingRect.height == 32)
        #expect(half.boundingRect.height == 121)
        #expect(!rest.contains(CGPoint(x: 0, y: 26)))
        #expect(rest.contains(CGPoint(x: bounds.midX, y: 26)))
        for rect in [CGRect(x: -15, y: 20, width: 120, height: 42),
                     CGRect(x: 5, y: -6, width: 70, height: 18)] {
            for reveal: CGFloat in [0, 0.5, 1] {
                let shape = NotchSilhouette(depth: 32, neckWidth: 202, reveal: reveal, wing: true).path(in: rect)
                #expect(rect.insetBy(dx: -0.001, dy: -0.001).contains(shape.boundingRect))
            }
        }
    }

    @Test func externalDisplayUsesItsVisibleTop() {
        let display = CGRect(x: -1_920, y: -98, width: 1_920, height: 1_080)
        let visible = CGRect(x: -1_920, y: -62, width: 1_920, height: 1_020)
        let layout = NotchOverlay.layout(
            frame: display, visibleFrame: visible, left: nil, right: nil,
            topInset: 0, placement: .automatic, expanded: false
        )
        #expect(!layout.attached)
        #expect(layout.hoverTarget == nil)
        #expect(layout.frame.maxY == visible.maxY - 3)
        #expect(layout.frame.midX == visible.midX)
    }

    @Test func attachedNotchShowsOnlyForARevealOrCaptureState() {
        #expect(!NotchOverlay.shouldShowPanel(attached: true, phase: .idle, expanded: false, notification: false))
        #expect(NotchOverlay.shouldShowPanel(attached: true, phase: .idle, expanded: true, notification: false))
        #expect(NotchOverlay.shouldShowPanel(attached: true, phase: .idle, expanded: false, notification: true))
        #expect(NotchOverlay.shouldShowPanel(attached: true, phase: .recording, expanded: false, notification: false))
        #expect(NotchOverlay.shouldShowPanel(attached: true, phase: .processing, expanded: false, notification: false))
        #expect(NotchOverlay.shouldShowPanel(attached: true, phase: .speaking, expanded: false, notification: false))
        #expect(NotchOverlay.shouldShowPanel(attached: false, phase: .idle, expanded: false, notification: false))
    }

    @Test func voiceActivityStaysAttachedInACompactSurfaceAndRestoresTheFullDashboard() {
        let display = CGRect(x: 0, y: 0, width: 1_512, height: 982)
        let visible = CGRect(x: 0, y: 36, width: 1_512, height: 914)
        let left = CGRect(x: 0, y: 950, width: 656, height: 32)
        let right = CGRect(x: 856, y: 950, width: 656, height: 32)
        for expanded in [false, true] {
            let voice = NotchOverlay.layout(frame: display, visibleFrame: visible,
                left: left, right: right, topInset: 32, placement: .automatic,
                expanded: expanded, activeVoice: true)
            #expect(voice.attached)
            #expect(voice.frame.size == CGSize(width: 400, height: 112))
            #expect(voice.frame.maxY == display.maxY)
            #expect(voice.frame.midX == display.midX)
            #expect(voice.neckWidth == 202)
            #expect(voice.hoverTarget?.contains(CGPoint(x: display.midX, y: 964)) == true)
            let shape = NotchSilhouette(depth: 32, neckWidth: voice.neckWidth, wing: true)
                .path(in: CGRect(origin: .zero, size: voice.frame.size))
            #expect(shape.contains(CGPoint(x: 200, y: 14)))
            #expect(shape.contains(CGPoint(x: 40, y: 72)))
            #expect(shape.contains(CGPoint(x: 360, y: 72)))
        }
        let dashboard = NotchOverlay.layout(frame: display, visibleFrame: visible,
            left: left, right: right, topInset: 32, placement: .automatic,
            expanded: true, hub: true)
        #expect(dashboard.frame.size == CGSize(width: 620, height: 210))
        #expect(dashboard.frame.maxY == display.maxY)
        #expect(dashboard.frame.midX == display.midX)
    }

    @Test func voiceActivityRespectsNarrowCameraScreensAndTheActualCameraBand() {
        for cameraDepth: CGFloat in [20, 32, 38] {
            let display = CGRect(x: -80, y: 25, width: 384, height: 800)
            let left = CGRect(x: -80, y: display.maxY - cameraDepth, width: 92, height: cameraDepth)
            let right = CGRect(x: 212, y: display.maxY - cameraDepth, width: 92, height: cameraDepth)
            let voice = NotchOverlay.layout(frame: display, visibleFrame: display,
                left: left, right: right, topInset: cameraDepth, placement: .topCenter,
                expanded: false, activeVoice: true)
            #expect(voice.frame.width == 368)
            #expect(voice.frame.height == cameraDepth + NotchOverlay.shoulderHeight + 70)
            #expect(voice.frame.maxY == display.maxY)
            #expect(voice.frame.midX == (left.maxX + right.minX) / 2)
            #expect(voice.neckWidth == 202)
            #expect(display.contains(voice.frame))
        }
    }

    @Test func voiceActivityWithoutACameraUsesTheAvailableScreenAndHonorsBottomPlacement() {
        let display = CGRect(x: 40, y: 20, width: 1_000, height: 700)
        let visible = CGRect(x: 100, y: 45, width: 940, height: 645)
        let top = NotchOverlay.layout(frame: display, visibleFrame: visible, left: nil, right: nil,
            topInset: 0, placement: .topCenter, expanded: true, activeVoice: true)
        #expect(!top.attached)
        #expect(top.frame.size == CGSize(width: 400, height: 70))
        #expect(top.frame.maxY == visible.maxY - 3)
        #expect(top.frame.midX == visible.midX)
        #expect(top.neckWidth == 0)
        #expect(top.hoverTarget == nil)
        let bottom = NotchOverlay.layout(frame: display, visibleFrame: visible, left: nil, right: nil,
            topInset: 0, placement: .bottomCenter, expanded: false, activeVoice: true)
        #expect(bottom.frame.size == top.frame.size)
        #expect(bottom.frame.minY == visible.minY + 10)
        #expect(bottom.frame.midX == visible.midX)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1"))
    func nativePanelHidesAndRevealsWithoutMovingOffTheCamera() async throws {
        let screen = try #require(NSScreen.screens.first {
            $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil
        })
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let previousWindows = Set(app.windows.map(ObjectIdentifier.init))
        let overlay = NotchOverlay()
        defer { overlay.hide() }
        overlay.configure(placement: .automatic, opensOnHover: false)
        overlay.show("Ready", phase: .idle)
        let panel = try #require(app.windows.first {
            $0 is NSPanel && !previousWindows.contains(ObjectIdentifier($0))
        })
        #expect(!panel.isVisible)
        #expect(overlay.presentNotification("Synthetic reminder for the notch check"))
        try await Task.sleep(for: .seconds(NotchMotion.openDuration + 0.08))
        #expect(panel.isVisible)
        #expect(panel.frame.maxY == screen.frame.maxY)
        overlay.openHub()
        try await Task.sleep(for: .seconds(NotchMotion.openDuration + 0.08))
        #expect(panel.isVisible)
        #expect(panel.frame.maxY == screen.frame.maxY)
        #expect(!overlay.presentNotification("The system notification stays available while the hub is open"))
        overlay.hide()
        #expect(!panel.isVisible)
    }

    @Test func clipboardKeepsTenAndPreservesOriginalText() throws {
        let history = NotchClipboard()
        for number in 1...12 {
            #expect(history.remember("copy \(number)\nsecond line"))
        }
        #expect(history.entries.map(\.preview) == (3...12).reversed().map { "copy \($0) second line" })
        let oldest = try #require(history.entries.last)
        #expect(oldest.text == "copy 3\nsecond line")
        #expect(history.remember(oldest.text))
        #expect(history.entries.first == oldest)
        #expect(history.entries.count == 10)
        #expect(!history.remember(oldest.text))
        history.stop()
        #expect(history.entries.isEmpty)
    }

    @Test func clipboardSkipsPrivateAndOversizedCopies() {
        let history = NotchClipboard()
        #expect(NotchClipboard.accepts([.string]))
        #expect(!NotchClipboard.accepts([.string, .init("org.nspasteboard.ConcealedType")]))
        #expect(!NotchClipboard.accepts([.string, .init("org.nspasteboard.TransientType")]))
        #expect(!NotchClipboard.accepts([.png]))
        #expect(!history.remember(String(repeating: "a", count: 65_537)))
        #expect(!history.remember("  \n"))
        #expect(history.entries.isEmpty)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1"))
    func selectedClipboardEntryCopiesItsOriginalTextOnTheMac() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let history = NotchClipboard()
        let original = "Synthetic clip\nKeep the second line."
        pasteboard.clearContents()
        #expect(pasteboard.setString(original, forType: .string))
        #expect(history.capture(from: pasteboard))
        let entry = try #require(history.entries.first)
        pasteboard.clearContents()
        #expect(pasteboard.setString("Another synthetic clip", forType: .string))
        #expect(history.capture(from: pasteboard))
        #expect(history.copy(entry.id, to: pasteboard))
        #expect(pasteboard.string(forType: .string) == original)
        #expect(!history.capture(from: pasteboard))
    }
}
