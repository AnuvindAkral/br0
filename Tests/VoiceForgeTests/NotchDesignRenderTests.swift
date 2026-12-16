import AppKit
import SwiftUI
import Testing
@testable import VoiceForge

/// Opt-in, synthetic, offscreen rendering. This never activates a window or writes to the pasteboard.
@Suite(.serialized) @MainActor struct NotchDesignRenderTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_RENDER_DESIGN"] == "1"))
    func renderMusicArtworkStaysInsideItsCardAcrossPlaybackAndAccessibilityStates() async throws {
        _ = NSApplication.shared
        SaytuckTheme.registerFonts()
        guard let directory = ProcessInfo.processInfo.environment["BR0_RENDER_OUTPUT"] else { return }
        let output = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer {
            for window in Self.retainedWindows { window.contentView = nil }
            Self.retainedWindows.removeAll()
        }
        for kind in ["bright", "dark", "multicolor"] {
            let art = NSImage(size: NSSize(width: 96, height: 96), flipped: false) { rect in
                (kind == "bright" ? NSColor.white : .black).setFill()
                rect.fill()
                if kind == "multicolor" {
                    NSColor.systemBlue.setFill()
                    NSRect(x: 0, y: 0, width: 48, height: 96).fill()
                    NSColor.systemOrange.setFill()
                    NSRect(x: 48, y: 0, width: 48, height: 96).fill()
                }
                return true
            }
            let bitmap = try #require(art.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            for state in ["playing", "paused", "motion-disabled"] {
                var summary = fixture()
                summary.mediaTitle = "Synthetic artwork review"
                summary.mediaArtworkData = png
                summary.isPlaying = state != "paused"
                let host = makeHost(summary: summary, width: 620, reducedMotion: state == "motion-disabled")
                try await settle(host)
                let destination = output.appending(path: "artwork-\(kind)-\(state).png")
                try capture(host, to: destination, expectedWingLift: NotchHubView.sidekickStep(for: 620))
                let pixels = try #require(NSBitmapImageRep(data: Data(contentsOf: destination)))
                func color(_ x: CGFloat, _ y: CGFloat) throws -> NSColor {
                    try #require(pixels.colorAt(x: Int(x / 620 * CGFloat(pixels.pixelsWide)),
                                                y: Int(y / 210 * CGFloat(pixels.pixelsHigh)))?.usingColorSpace(.sRGB))
                }
                // Quiet interior patches avoid cover, metadata and transport.
                // The artwork belongs to the music card, not the whole notch.
                for point in [CGPoint(x: 40, y: 50), CGPoint(x: 300, y: 150)] {
                    let sample = try color(point.x, point.y)
                    #expect(max(sample.redComponent, sample.greenComponent, sample.blueComponent) > 0.015)
                    #expect(sample.alphaComponent > 0.95)
                }
                // Physical camera reserve, empty Calendar floor, header and
                // footer margins must stay opaque black with every cover.
                for point in [CGPoint(x: 310, y: 14), CGPoint(x: 560, y: 176),
                              CGPoint(x: 465, y: 38), CGPoint(x: 330, y: 168),
                              CGPoint(x: 335, y: 80)] {
                    let sample = try color(point.x, point.y)
                    #expect(sample.redComponent < 0.01 && sample.greenComponent < 0.01 && sample.blueComponent < 0.01)
                    #expect(sample.alphaComponent > 0.95)
                }
                host.window?.contentView = nil
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_RENDER_DESIGN"] == "1"))
    func renderNotchAtShippingAndCompactWidths() async throws {
        _ = NSApplication.shared
        SaytuckTheme.registerFonts()
        defer {
            for window in Self.retainedWindows { window.contentView = nil }
            Self.retainedWindows.removeAll()
        }
        let defaultOutput = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: ".build/design-review", directoryHint: .isDirectory)
        let output = ProcessInfo.processInfo.environment["BR0_RENDER_OUTPUT"].map { URL(fileURLWithPath: $0) } ?? defaultOutput
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        for width: CGFloat in [368, 460, 560, 580, 600, 620] {
            let host = makeHost(summary: fixture(), width: width)
            try await settle(host)
            let dashboardElements = elements(in: host)
            if dashboardElements.contains(where: { $0.label == "Guide" }) {
                let bounds = try #require(host.window).convertToScreen(host.convert(host.bounds, to: nil))
                for title in ["Type", width >= NotchHubView.compactWidth ? "Talk with br0" : "Talk", "Guide", "Pause", "Previous track", "Next track"] {
                    let action = try #require(dashboardElements.first { $0.label == title })
                    #expect(bounds.insetBy(dx: -1, dy: -1).contains(action.frame))
                    #expect(action.frame.height >= 28)
                }
                #expect(!dashboardElements.contains { $0.label == "Teach me" })
            }
            try capture(host, to: output.appending(path: "notch-dashboard-\(Int(width)).png"),
                        expectedWingLift: NotchHubView.sidekickStep(for: width))
            #if BR0_RENDER_HARNESS
            let clipboardHost = makeHost(summary: fixture(), width: width, showsClipboard: true)
            try await settle(clipboardHost)
            try capture(clipboardHost, to: output.appending(path: "notch-clipboard-\(Int(width)).png"))
            clipboardHost.window?.contentView = nil
            #else
            if let clipboard = elements(in: host).first(where: { $0.label == "Clipboard" }) {
                clipboard.press()
                try await settle(host)
                #expect(elements(in: host).contains { $0.label?.hasPrefix("Copy Synthetic clip") == true })
                try capture(host, to: output.appending(path: "notch-clipboard-\(Int(width)).png"))
            } else {
                print("Offscreen accessibility unavailable at \(Int(width))pt; Clipboard needs the source fixture harness or native GUI verification.")
            }
            #endif
            host.window?.contentView = nil

            var promptSummary = fixture()
            let candidate = MeetingPromptCandidate(meeting: ScheduledMeeting(
                eventID: "synthetic-design-review", title: "Synthetic design review with a deliberately long meeting title",
                start: promptSummary.time.addingTimeInterval(60), end: promptSummary.time.addingTimeInterval(3_600),
                joinURL: URL(string: "https://meet.google.com/abc-defg-hij"), provider: .googleMeet
            ))
            promptSummary.meetingPrompt = candidate
            promptSummary.canRecordMeeting = true
            let promptHost = makeHost(summary: promptSummary, width: width)
            try await settle(promptHost)
            let promptElements = elements(in: promptHost)
            #expect(!promptElements.contains { $0.label == "Clipboard" })
            if promptElements.count > 1 {
                for title in ["Start recording…", "Join", "Remind me in a minute", "Not now"] {
                    let action = try #require(promptElements.first { $0.label == title })
                    let bounds = try #require(promptHost.window).convertToScreen(promptHost.convert(promptHost.bounds, to: nil))
                    #expect(bounds.insetBy(dx: -1, dy: -1).contains(action.frame))
                }
            }
            try capture(promptHost, to: output.appending(path: "notch-meeting-prompt-\(Int(width)).png"))
            promptHost.window?.contentView = nil
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_RENDER_DESIGN"] == "1"))
    func calendarConnectionFitsWideAndNarrowNotchWithoutPaintingItsBackground() async throws {
        _ = NSApplication.shared
        SaytuckTheme.registerFonts()
        let output = ProcessInfo.processInfo.environment["BR0_RENDER_OUTPUT"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appending(path: ".build/design-review", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer {
            for window in Self.retainedWindows { window.contentView = nil }
            Self.retainedWindows.removeAll()
        }
        for width: CGFloat in [368, 620] {
            var summary = fixture()
            summary.meetingTitle = nil
            summary.meetingTime = nil
            summary.joinMeetingID = nil
            summary.joinMeetingProvider = nil
            summary.calendarNeedsConnection = true
            let host = makeHost(summary: summary, width: width)
            try await settle(host)
            let candidates = elements(in: host)
            if candidates.count > 1 {
                let connect = try #require(candidates.first { $0.label == "Connect Calendar" })
                let bounds = try #require(host.window).convertToScreen(host.convert(host.bounds, to: nil))
                #expect(bounds.insetBy(dx: -1, dy: -1).contains(connect.frame))
                #expect(connect.frame.height >= 28)
            }
            try capture(host, to: output.appending(path: "notch-calendar-connect-\(Int(width)).png"),
                        expectedWingLift: NotchHubView.sidekickStep(for: width))
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let point = width == 620 ? CGPoint(x: 560, y: 176) : CGPoint(x: 300, y: 236)
            let sample = try #require(bitmap.colorAt(
                x: Int(point.x / width * CGFloat(bitmap.pixelsWide)),
                y: Int(point.y / host.bounds.height * CGFloat(bitmap.pixelsHigh)))?.usingColorSpace(.sRGB))
            #expect(sample.redComponent < 0.01 && sample.greenComponent < 0.01 && sample.blueComponent < 0.01)
            #expect(sample.alphaComponent > 0.95)
            host.window?.contentView = nil
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["BR0_RENDER_DESIGN"] == "1"))
    func personalizedLayoutsKeepTheOrbAndCameraInTheirOwnLanes() async throws {
        _ = NSApplication.shared
        guard let path = ProcessInfo.processInfo.environment["BR0_RENDER_OUTPUT"] else { return }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer {
            for window in Self.retainedWindows { window.contentView = nil }
            Self.retainedWindows.removeAll()
        }
        for layout in WingLook.Layout.allCases {
            for width: CGFloat in [580, 620] {
                var item = fixture()
                item.mediaTitle = "Soft Signal"
                item.mediaDetail = "Lena Vale"
                item.meetingTitle = "Design review"
                item.look.layout = layout
                item.look.orbStyle = layout == .eclipse ? .ascii : .dots
                item.look.orbMotion = .still
                let host = makeHost(summary: item, width: width, reducedMotion: true)
                try await settle(host)
                let file = output.appending(path: "wing-\(layout.rawValue)-\(Int(width)).png")
                try capture(host, to: file, expectedWingLift: NotchHubView.sidekickStep(for: width))
                let pixels = try #require(NSBitmapImageRep(data: Data(contentsOf: file)))
                let scale = CGFloat(pixels.pixelsWide) / width
                func lit(_ x: CGFloat, _ y: CGFloat) -> Bool {
                    let ink = pixels.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)
                    return (ink?.redComponent ?? 0) > 0.16
                }
                let center: CGFloat
                switch layout {
                case .fold: center = 24 + (width - 48 - 32 - 72) * 0.64 + 16 + 36
                case .relay: center = width - 24 - 36
                case .eclipse: center = width - 24 - 42
                }
                var marks = 0
                for x in -18...18 {
                    for y in 62...96 where lit(center + CGFloat(x), CGFloat(y)) { marks += 1 }
                }
                #expect(marks > 8)
                #expect(!lit(width / 2, 15))
                host.window?.contentView = nil
            }
        }
    }

    private func fixture() -> NotchHubSummary {
        let clips = (1...10).map { index in
            NotchClipboard.Entry(text: "Synthetic clip \(index): keep the source available while reviewing this deliberately long sentence.")
        }
        var summary = NotchHubSummary()
        summary.time = Date(timeIntervalSince1970: 1_795_193_400)
        summary.mediaTitle = "A deliberately long synthetic track title"
        summary.mediaDetail = "Synthetic artist · Synthetic album"
        summary.isPlaying = true
        summary.canPlayPause = true
        summary.canPrevious = true
        summary.canNext = true
        summary.meetingTitle = "Synthetic design review with a long title"
        summary.meetingTime = summary.time.addingTimeInterval(60)
        summary.joinMeetingID = UUID()
        summary.joinMeetingProvider = .googleMeet
        summary.clipboardEnabled = true
        summary.clipboardEntries = clips
        summary.clipboardFavorites = Array(clips.prefix(3))
        summary.clipboardCopyFeedback = .init(entryID: clips[0].id, succeeded: true)
        summary.canAskAboutClipboard = true
        return summary
    }

    private func makeHost(summary: NotchHubSummary, width: CGFloat, showsClipboard: Bool = false, reducedMotion: Bool = false) -> NSHostingView<some View> {
        let height = 32 + NotchHubView.contentHeight(for: width)
        let contour = RenderContourState(showsClipboard: showsClipboard)
        #if BR0_RENDER_HARNESS
        var hub = NotchHubView(renderSummary: summary, showsClipboard: showsClipboard)
        #else
        var hub = NotchHubView(summary: summary, onAction: { _ in }, isPinned: true, cameraWidth: 202, cameraHeight: 32)
        #endif
        hub.onClipboardVisibilityChange = { contour.showsClipboard = $0 }
        hub.allowsArtworkMotion = !reducedMotion
        let view = hub
            .frame(width: width, height: height)
            .background(.black)
            .modifier(RenderContour(state: contour, width: width, isPrompt: summary.meetingPrompt != nil))
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: width, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        // Keep the invisible parent alive without ordering it onto any display.
        Self.retainedWindows.append(window)
        return host
    }

    private static var retainedWindows: [NSWindow] = []

    @MainActor private final class RenderContourState: ObservableObject {
        @Published var showsClipboard: Bool
        init(showsClipboard: Bool) { self.showsClipboard = showsClipboard }
    }

    private struct RenderContour: ViewModifier {
        @ObservedObject var state: RenderContourState
        let width: CGFloat
        let isPrompt: Bool
        func body(content: Content) -> some View {
            content.clipShape(NotchSilhouette(depth: 32, neckWidth: 202,
                leftBayLift: state.showsClipboard || isPrompt ? 0 : NotchHubView.sidekickStep(for: width),
                wing: !state.showsClipboard && !isPrompt))
        }
    }

    private func settle(_ host: NSView) async throws {
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
    }

    private func capture(_ host: NSView, to destination: URL, expectedWingLift: CGFloat = 0) throws {
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        #expect(bitmap.hasAlpha)
        func alpha(at point: CGPoint) throws -> CGFloat {
            let x = min(bitmap.pixelsWide - 1, max(0, Int(point.x / host.bounds.width * CGFloat(bitmap.pixelsWide))))
            let y = min(bitmap.pixelsHigh - 1, max(0, Int(point.y / host.bounds.height * CGFloat(bitmap.pixelsHigh))))
            return try #require(bitmap.colorAt(x: x, y: y)).alphaComponent
        }
        // The media floor lifts only in Wing dashboards; its context wing stays full-height.
        let leftFloor = try alpha(at: CGPoint(x: 50, y: host.bounds.height - expectedWingLift - 5))
        let leftBelowLift = try alpha(at: CGPoint(x: 50, y: host.bounds.height - 5))
        let rightFloor = try alpha(at: CGPoint(x: host.bounds.width - 50, y: host.bounds.height - 5))
        #expect(leftFloor > 0.95)
        if expectedWingLift > 0 { #expect(leftBelowLift < 0.05) }
        #expect(rightFloor > 0.95)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        #expect(png.count > 2_000)
        var visibleSamples = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 4) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 4) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   color.alphaComponent > 0.1, color.redComponent + color.greenComponent + color.blueComponent > 0.3 {
                    visibleSamples += 1
                }
            }
        }
        #expect(visibleSamples > 100)
        try png.write(to: destination, options: .atomic)
    }

    private func elements(in value: Any, depth: Int = 0) -> [RenderedAccessibilityElement] {
        guard depth < 20, let object = value as? NSObject else { return [] }
        let element = RenderedAccessibilityElement(object: object)
        return [element] + element.children.flatMap { elements(in: $0, depth: depth + 1) }
    }

    // SwiftUI nodes can implement the public selectors without declaring the complete AppKit protocol.
    private struct RenderedAccessibilityElement {
        let object: NSObject
        var label: String? { value("accessibilityLabel") as? String }
        var frame: NSRect { (value("accessibilityFrame") as? NSValue)?.rectValue ?? .zero }
        var children: [Any] { value("accessibilityChildren") as? [Any] ?? [] }

        func press() {
            let selector = NSSelectorFromString("accessibilityPerformPress")
            if object.responds(to: selector) { _ = object.perform(selector) }
        }

        private func value(_ key: String) -> Any? {
            guard object.responds(to: NSSelectorFromString(key)) else { return nil }
            return object.value(forKey: key)
        }
    }
}
