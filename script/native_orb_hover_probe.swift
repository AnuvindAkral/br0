import AppKit
import Foundation
import SwiftUI

@MainActor enum HoverEvidence {
    static var phases: [String] = []
    static var offsets: [[Double]] = []
    static var active: [Bool] = []
    static var clicks = 0
    static var systemReduceMotion: Bool?
    static func reset() { phases = []; offsets = []; active = []; clicks = 0 }
    static func snapshot(_ stage: String) -> [String: Any] {
        ["stage": stage, "hoverPhases": phases, "pointerOffsets": offsets,
         "orbAnimationEligibility": active, "talkActions": clicks]
    }
}

@MainActor final class ProbeHostingView<Content: View>: NSHostingView<Content> {
    // Matches the production NotchHostingView's public first-mouse behavior.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// The real occlusion guard remains in the pointer router. Expose each outcome
// without putting a window over the user's apps or moving the system pointer.
@MainActor final class ProbePanel: NotchPanel {
    var syntheticVisibility = false
    override var occlusionState: NSWindow.OcclusionState {
        syntheticVisibility ? [.visible] : super.occlusionState
    }
}

@main struct NativeOrbHoverProbe {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        var scenarios: [[String: Any]] = []
        for compact in [false, true] {
            for (allowsMotion, syntheticVisibility) in [(true, false), (true, true), (false, true)] {
                HoverEvidence.reset()
                let view = NotchTalkControl(state: nil, compact: compact, allowsMotion: allowsMotion,
                                           style: .dots, motion: .hover, short: false, large: false) { HoverEvidence.clicks += 1 }
                    .environment(\.colorScheme, .dark)
                    .frame(width: 200, height: 180).background(.black)
                let host = ProbeHostingView(rootView: view)
                host.sizingOptions = []
                host.safeAreaRegions = []
                let window = ProbePanel(contentRect: NSRect(x: -10_000, y: -10_000, width: 200, height: 180),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                window.syntheticVisibility = syntheticVisibility
                window.isReleasedWhenClosed = false
                window.hidesOnDeactivate = false
                window.acceptsMouseMovedEvents = true
                window.contentView = host
                host.frame = NSRect(x: 0, y: 0, width: 200, height: 180)
                window.orderFrontRegardless()
                window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
                guard window.frame.maxX < -1_000 else { throw ProbeFailure.visibleWindow }
                settle(host)
                host.updateTrackingAreas()
                let target = allViews(host).compactMap { $0 as? NotchPointerHoverView }.first
                let registered = window.pointerRouter.hasTargets
                var paint: [String: [String: Int]] = [:]
                if syntheticVisibility && allowsMotion {
                    paint["rest"] = try sampleOrb(host, compact: compact)
                }
                var stages = [HoverEvidence.snapshot("rest")]
                for (stage, point) in [("enter", NSPoint(x: 100, y: 90)),
                    ("move", NSPoint(x: compact ? 120 : 128, y: 100)),
                    ("exit", NSPoint(x: 5, y: 5))] {
                    if let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { NSApp.sendEvent(event) }
                    window.pointerRouter.sample(screenPoint: window.convertPoint(toScreen: point))
                    settle(host)
                    if syntheticVisibility && allowsMotion && stage != "move" {
                        paint[stage] = try sampleOrb(host, compact: compact)
                    }
                    stages.append(HoverEvidence.snapshot(stage))
                }
                let hoverTriggeredTalk = HoverEvidence.clicks != 0
                let down = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 100, y: 90), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
                let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 100, y: 90), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime + 0.01, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 2, clickCount: 1, pressure: 0)
                if let down, let up {
                    NSApp.postEvent(up, atStart: false)
                    NSApp.sendEvent(down)
                    while let event = NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) {
                        NSApp.sendEvent(event)
                    }
                }
                settle(host)
                stages.append(HoverEvidence.snapshot("local-pointer-click"))
                let pointerClickActions = HoverEvidence.clicks
                var accessibilityPressInvoked = false
                if pointerClickActions == 0, let button = accessibilityButton(in: host, label: compact ? "Talk" : "Talk with br0") {
                    let selector = NSSelectorFromString("accessibilityPerformPress")
                    if button.responds(to: selector) { _ = button.perform(selector); accessibilityPressInvoked = true }
                    settle(host)
                    stages.append(HoverEvidence.snapshot("accessibility-press-fallback"))
                }
                scenarios.append(["compact": compact, "allowsMotion": allowsMotion, "stages": stages,
                    "registered": registered, "syntheticVisibility": syntheticVisibility, "orbCrop": paint,
                    "boundsWidth": target?.bounds.width ?? 0, "boundsHeight": target?.bounds.height ?? 0,
                    "systemReduceMotion": HoverEvidence.systemReduceMotion.map { $0 as Any } ?? NSNull(),
                    "trackingAreaCount": allViews(host).reduce(0) { $0 + $1.trackingAreas.count },
                    "hoverCallbacksObserved": !HoverEvidence.phases.isEmpty,
                    "hoverTriggeredTalk": hoverTriggeredTalk, "localPointerClickActions": pointerClickActions,
                    "accessibilityPressInvoked": accessibilityPressInvoked,
                    "finalTalkActions": HoverEvidence.clicks,
                    "windowStayedOffscreen": window.frame.maxX < -1_000])
                window.orderOut(nil)
                window.contentView = nil
                window.close()
                RunLoop.current.run(until: Date().addingTimeInterval(0.03))
            }
        }
        let report: [String: Any] = ["method": "Public NSEvent inputs dispatched only inside this process to nonactivating offscreen native hosts; no global pointer event or cursor movement",
            "scenarios": scenarios,
            "coverageLimit": "Synthetic local events may not exercise WindowServer tracking or first-mouse behavior. Only observed callbacks/actions count as coverage; physical pointer, focus and screen behavior remain separate. The OS Reduce Motion preference was read, never changed; a test-only panel overrides occlusion for the simulated visible scenarios, with real offscreen occlusion as a separate control."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            .write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
    private enum ProbeFailure: Error { case visibleWindow, noBitmap }
    @MainActor private static func sampleOrb(_ host: NSView, compact: Bool) throws -> [String: Int] {
        // Top-origin crop omits the caption. Sample at one pixel per logical point
        // to compare 1× and 2× hosts without counting interpolation as motion.
        func crop() throws -> [Int] {
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw ProbeFailure.noBitmap }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let rect = compact ? CGRect(x: 73, y: 79, width: 22, height: 22) : CGRect(x: 74, y: 54, width: 52, height: 52)
            return (Int(rect.minY)..<Int(rect.maxY)).flatMap { y in
                (Int(rect.minX)..<Int(rect.maxX)).map { x in
                    let ink = bitmap.colorAt(x: x * bitmap.pixelsWide / 200, y: y * bitmap.pixelsHigh / 180)?.usingColorSpace(.sRGB)
                    return Int(((ink?.redComponent ?? 0) * 255).rounded())
                }
            }
        }
        let first = try crop()
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        host.displayIfNeeded()
        let second = try crop()
        return ["changed": zip(first, second).filter { abs($0 - $1) > 8 }.count,
                "lit": first.filter { $0 > 40 }.count, "sampled": first.count]
    }
    @MainActor private static func settle(_ host: NSView) {
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.18))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
    }
    @MainActor private static func allViews(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allViews) }
    @MainActor private static func accessibilityButton(in value: Any, label: String, depth: Int = 0) -> NSObject? {
        guard depth < 20, let object = value as? NSObject else { return nil }
        let labelSelector = NSSelectorFromString("accessibilityLabel")
        if object.responds(to: labelSelector), object.value(forKey: "accessibilityLabel") as? String == label { return object }
        let childSelector = NSSelectorFromString("accessibilityChildren")
        guard object.responds(to: childSelector), let children = object.value(forKey: "accessibilityChildren") as? [Any] else { return nil }
        return children.lazy.compactMap { accessibilityButton(in: $0, label: label, depth: depth + 1) }.first
    }
}
