import AppKit
import SwiftUI
import Testing
@testable import VoiceForge

@Suite @MainActor struct NotchReaderTests {
    @Test func validatesWithoutReplacingAnExistingSession() {
        let reader = NotchReader(automaticallyTicks: false)
        let original = "First paragraph.\n\nSecond paragraph, with its own line."
        #expect(reader.load(original))
        #expect(reader.script == original)
        #expect(!reader.isPlaying)
        reader.setPresented(true)
        reader.seek(lines: 1)
        reader.play()
        let position = reader.position
        #expect(!reader.load(" \t\n\r\n"))
        #expect(!reader.load(String(repeating: "a", count: 16_001)))
        #expect(reader.script == original)
        #expect(reader.position == position)
        #expect(reader.isPlaying)
        #expect(reader.validationMessage != nil)
        #expect(reader.load(String(repeating: "a", count: 16_000)))
        #expect(reader.script.count == 16_000)
        #expect(reader.position == 0)
        #expect(!reader.isPlaying)
        #expect(reader.validationMessage == nil)
    }

    @Test func keepsParagraphsAndUnicodeWhileWrappingForTheAvailableWidth() {
        let reader = NotchReader(automaticallyTicks: false)
        let first = "A small greeting 👩🏽‍💻 to everyone reading near the camera."
        #expect(reader.load(first + "\r\n\r\n" + "Second paragraph.\n"))
        reader.updateLayout(width: 180)
        #expect(reader.lines.filter { $0.text.isEmpty }.count == 2)
        #expect(reader.lines.map(\.text).joined() == first + "Second paragraph.")
        #expect(reader.lines.contains { $0.text.contains("👩🏽‍💻") })
        #expect(reader.lines.count > 4)
        #expect(Set(reader.lines.map(\.id)).count == reader.lines.count)
        #expect(reader.lines.map(\.number) == Array(reader.lines.indices))
        let narrowLines = reader.lines.count
        reader.updateLayout(width: 484)
        #expect(reader.lines.count < narrowLines)
        #expect(reader.script.contains("\r\n\r\n"))
    }

    @Test func elapsedTimeIsIndependentOfFrameRateAndSleepDoesNotSkipText() {
        let slow = makeReader()
        let fast = makeReader()
        slow.speed = 40
        fast.speed = 40
        slow.play()
        fast.play()
        slow.tick(at: 100)
        fast.tick(at: 100)
        for frame in 1...4 { slow.tick(at: 100 + Double(frame) * 0.2) }
        for frame in 1...16 { fast.tick(at: 100 + Double(frame) * 0.05) }
        #expect(abs(slow.position - 32) < 0.001)
        #expect(abs(slow.position - fast.position) < 0.001)
        let beforeSleep = fast.position
        fast.tick(at: 5_000)
        #expect(fast.position == beforeSleep)
        fast.tick(at: 5_000.1)
        #expect(abs(fast.position - beforeSleep - 4) < 0.001)
        let beforeInvalidTick = fast.position
        fast.tick(at: .nan)
        fast.tick(at: 4_000)
        #expect(fast.position == beforeInvalidTick)
    }

    @Test func hoverTemporarilySuspendsButHiddenPresentationRequiresPlayAgain() {
        let reader = makeReader()
        reader.play()
        reader.tick(at: 1)
        reader.tick(at: 1.1)
        let position = reader.position
        reader.setHovered(true)
        reader.tick(at: 1.2)
        #expect(reader.isPlaying)
        #expect(!reader.isAutoScrolling)
        #expect(reader.position == position)
        reader.setHovered(false)
        reader.tick(at: 1.3)
        reader.tick(at: 1.4)
        #expect(reader.position > position)
        reader.setHovered(true)
        reader.pause()
        reader.setHovered(false)
        #expect(!reader.isAutoScrolling)
        reader.play()
        reader.setPresented(false)
        #expect(!reader.isPlaying)
        #expect(!reader.isAutoScrolling)
        let hiddenPosition = reader.position
        reader.setPresented(true)
        reader.tick(at: 10)
        reader.tick(at: 10.1)
        #expect(reader.position == hiddenPosition)
    }

    @Test func reduceMotionLeavesManualReadingAndBoundariesUsable() {
        let reader = makeReader()
        reader.play()
        reader.setReducedMotion(true)
        reader.tick(at: 1)
        reader.tick(at: 1.1)
        #expect(reader.position == 0)
        #expect(!reader.isAutoScrolling)
        reader.seek(lines: 2)
        #expect(reader.position == reader.lineHeight * 2)
        reader.seek(lines: Int.max)
        #expect(reader.isAtEnd)
        #expect(reader.progress == 1)
        #expect(!reader.isPlaying)
        reader.seek(lines: Int.min)
        #expect(reader.position == 0)
        #expect(reader.progress == 0)
        reader.seek(lines: 3)
        reader.restart()
        #expect(reader.position == 0)
        #expect(!reader.isPlaying)
    }

    @Test func resizingAndTypeChangesRetainThePassageAndBoundSettings() {
        let reader = makeReader()
        reader.seek(lines: 6)
        let anchor = reader.lines[reader.currentLine].id
        reader.updateLayout(width: 190)
        #expect(reader.lines[reader.currentLine].id <= anchor)
        #expect(reader.lines[reader.currentLine + 1].id > anchor)
        let resizedAnchor = reader.lines[reader.currentLine].id
        reader.textSize = 28
        #expect(reader.lines[reader.currentLine].id <= resizedAnchor)
        #expect(reader.lines[reader.currentLine + 1].id > resizedAnchor)
        reader.speed = 100
        #expect(reader.speed == 60)
        reader.speed = -100
        #expect(reader.speed == 10)
        reader.speed = .nan
        #expect(reader.speed.isFinite)
        reader.textSize = 100
        #expect(reader.textSize == 28)
        reader.textSize = -100
        #expect(reader.textSize == 16)
        reader.textSize = .infinity
        #expect(reader.textSize.isFinite)
    }

    @Test func playbackStopsAtTheLastLineAndCanRestartExplicitly() {
        let reader = makeReader()
        reader.speed = 60
        reader.seek(lines: reader.lines.count - 2)
        reader.play()
        reader.tick(at: 1)
        for step in 1...20 { reader.tick(at: 1 + Double(step) * 0.1) }
        #expect(reader.isAtEnd)
        #expect(reader.position == reader.maximumPosition)
        #expect(!reader.isPlaying)
        reader.play()
        #expect(reader.position == 0)
        #expect(reader.isPlaying)
        reader.pause()
        let oneLine = NotchReader(automaticallyTicks: false)
        #expect(oneLine.load("One sentence."))
        oneLine.setPresented(true)
        oneLine.play()
        #expect(!oneLine.isPlaying)
        #expect(oneLine.isAtEnd)
    }

    @Test func backgroundReadingContinuesAndWorkspaceSleepPausesAtTheSamePlace() {
        let reader = makeReader()
        let overlay = NotchOverlay(reader: reader)
        defer { overlay.hide() }
        reader.seek(lines: 2)
        reader.play()
        let beforeSwitchingApps = reader.position
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
        reader.tick(at: 100)
        reader.tick(at: 100.1)
        #expect(reader.isPlaying)
        #expect(reader.position > beforeSwitchingApps)

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for notification in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            reader.play()
            let beforeSleep = reader.position
            workspaceCenter.post(name: notification, object: nil)
            #expect(!reader.isPlaying)
            #expect(reader.position == beforeSleep)
            workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            workspaceCenter.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
            reader.tick(at: 5_000)
            reader.tick(at: 5_000.1)
            #expect(!reader.isPlaying)
            #expect(reader.position == beforeSleep)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_VERIFY_NATIVE_NOTCH"] == "1"))
    func nativeOverlayKeepsTheCameraHeaderAndYieldsToCapture() async throws {
        let screen = try #require(NSScreen.screens.first)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let existingWindows = Set(app.windows.map(ObjectIdentifier.init))
        let overlay = NotchOverlay()
        defer { overlay.hide() }
        overlay.configure(placement: .automatic, opensOnHover: false)
        overlay.show("Ready", phase: .idle)
        #expect(overlay.openReader("First line.\n\nThe next paragraph is ready to read."))
        #expect(overlay.isReaderOpen)
        let panel = try #require(app.windows.first { $0 is NSPanel && !existingWindows.contains(ObjectIdentifier($0)) })
        #expect(panel.isVisible)
        #expect(panel.frame.width <= NotchHubView.width)
        #expect(panel.frame.height >= NotchReader.bodyHeight + 32)
        if screen.safeAreaInsets.top > 0 { #expect(panel.frame.maxY == screen.frame.maxY) }
        overlay.show("Synthetic capture priority", phase: .recording, level: 0.35,
                     primaryTitle: "Finish", primaryAction: {},
                     secondaryTitle: "Cancel", secondaryAction: {})
        #expect(!overlay.isReaderOpen)
        #expect(!overlay.openReader("This must not replace recording controls."))
        try await Task.sleep(for: .seconds(NotchMotion.openDuration + 0.08))
        try captureVoiceFixture(panel, phase: .recording, name: "wing-voice-listening", actions: ["Finish", "Cancel"])
        overlay.show("Synthetic local transcription", phase: .processing,
                     primaryTitle: "Stop", primaryAction: {})
        try await Task.sleep(for: .milliseconds(20))
        try captureVoiceFixture(panel, phase: .processing, name: "wing-voice-processing", actions: ["Stop"])
        overlay.show("Synthetic spoken reply; no audio is playing", phase: .speaking,
                     primaryTitle: "Stop voice", primaryAction: {})
        try await Task.sleep(for: .milliseconds(20))
        try captureVoiceFixture(panel, phase: .speaking, name: "wing-voice-speaking", actions: ["Stop voice"])
        overlay.show("Ready", phase: .idle)
        #expect(!overlay.isReaderOpen)
        #expect(overlay.openReader("An explicit action can open the reader again."))
        overlay.hide()
        #expect(!overlay.isReaderOpen)
        #expect(!panel.isVisible)
        #expect(!overlay.openReader("The disabled overlay remains closed."))
    }

    /// Captures only the fixture's own view. No screen capture, microphone,
    /// model request, synthesis or production AppState is involved.
    private func captureVoiceFixture(_ panel: NSWindow, phase: NotchOverlay.Phase,
                                     name: String, actions: [String]) throws {
        let content = try #require(panel.contentView)
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        #expect(panel.isVisible)
        #expect(panel.frame.width == 400)
        let candidates = voiceAccessibilityElements(in: content)
        let actionElements = candidates.filter { element in
            guard let label = element.label else { return false }
            return actions.contains(label)
        }
        if !actionElements.isEmpty {
            for action in actions {
                let element = try #require(actionElements.first { $0.label == action })
                #expect(element.frame.height >= 26)
                #expect(panel.frame.insetBy(dx: -1, dy: -1).contains(element.frame))
                // Public AX frames are in screen coordinates. Match the view's
                // top-down mask to verify the complete action hit rectangle,
                // including Cancel near the broader lower-right corner.
                let path = NotchSilhouette(depth: max(0, panel.frame.height - 80),
                                          neckWidth: 202, wing: true)
                    .path(in: CGRect(origin: .zero, size: panel.frame.size))
                let inset = element.frame.insetBy(dx: 1, dy: 1)
                for point in [CGPoint(x: inset.minX, y: inset.minY), CGPoint(x: inset.maxX, y: inset.minY),
                              CGPoint(x: inset.minX, y: inset.maxY), CGPoint(x: inset.maxX, y: inset.maxY)] {
                    let local = CGPoint(x: point.x - panel.frame.minX, y: panel.frame.maxY - point.y)
                    #expect(path.contains(local))
                }
            }
        } else {
            print("Synthetic \(name): native accessibility action frames unavailable; bitmap capture does not establish button-bound coverage.")
        }
        guard let folder = ProcessInfo.processInfo.environment["BR0_RENDER_OUTPUT"] else { return }
        #if DEBUG
        let output = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let host = NSHostingView(rootView: NotchOverlay.voiceDesignFixture(phase: phase))
        host.sizingOptions = []
        host.safeAreaRegions = []
        let fixtureWindow = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: 400, height: 112),
                                     styleMask: .borderless, backing: .buffered, defer: false)
        fixtureWindow.isReleasedWhenClosed = false
        fixtureWindow.isOpaque = false
        fixtureWindow.backgroundColor = .clear
        fixtureWindow.contentView = host
        defer { fixtureWindow.contentView = nil; fixtureWindow.close() }
        host.frame = CGRect(x: 0, y: 0, width: 400, height: 112)
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: output.appendingPathComponent("\(name).png"), options: .atomic)
        var visibleSamples = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                   color.alphaComponent > 0.1,
                   color.redComponent + color.greenComponent + color.blueComponent > 0.3 {
                    visibleSamples += 1
                }
            }
        }
        #expect(visibleSamples > 40, "A blank cached panel does not establish voice-control visual coverage.")
        #endif
    }

    private func voiceAccessibilityElements(in value: Any, depth: Int = 0) -> [VoiceAccessibilityElement] {
        guard depth < 20, let object = value as? NSObject else { return [] }
        let element = VoiceAccessibilityElement(object: object)
        return [element] + element.children.flatMap { voiceAccessibilityElements(in: $0, depth: depth + 1) }
    }

    private struct VoiceAccessibilityElement {
        let object: NSObject
        var label: String? { (value("accessibilityLabel") as? String) ?? (value("accessibilityTitle") as? String) }
        var frame: NSRect { (value("accessibilityFrame") as? NSValue)?.rectValue ?? .zero }
        var children: [Any] { value("accessibilityChildren") as? [Any] ?? [] }
        private func value(_ key: String) -> Any? {
            guard object.responds(to: NSSelectorFromString(key)) else { return nil }
            return object.value(forKey: key)
        }
    }

    private func makeReader() -> NotchReader {
        let reader = NotchReader(automaticallyTicks: false)
        reader.load((1...30).map { "Paragraph \($0) has enough words to wrap naturally near the camera." }.joined(separator: "\n\n"))
        reader.setPresented(true)
        return reader
    }
}
