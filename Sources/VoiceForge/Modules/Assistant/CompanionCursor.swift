import AppKit
import Combine
import SwiftUI

/// Pure flight math for the teach cursor. Display points, top-left origin.
enum CursorMotion {
    static func easeInOutCubic(_ t: Double) -> Double {
        let t = min(1, max(0, t))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    static func duration(distance: CGFloat) -> TimeInterval {
        if distance < 8 { return 0 }
        return min(0.90, max(0.35, 0.35 + Double(distance) * 0.0009))
    }

    static func position(from: CGPoint, to: CGPoint, elapsed: TimeInterval, duration: TimeInterval) -> CGPoint {
        guard duration > 0 else { return to }
        let t = easeInOutCubic(min(1, elapsed / duration))
        return CGPoint(x: from.x + (to.x - from.x) * CGFloat(t),
                       y: from.y + (to.y - from.y) * CGFloat(t))
    }

    /// Flights start just above the target rect's top edge, never at the
    /// real mouse position.
    static func entryPoint(for rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: max(8, rect.minY - 32))
    }

    static func ringDiameter(for rect: CGRect) -> CGFloat {
        min(160, max(44, max(rect.width, rect.height) + 16))
    }
}

final class CursorModel: ObservableObject {
    @Published var position: CGPoint = .zero
    @Published var rect: CGRect = .zero
    @Published var dwelling = false
    @Published var label = ""
    @Published var visible = false
}

/// Teach-only pointer overlay. Flies to a validated control rect, dwells
/// with ring and corner brackets, and hides on its own 3s clock, on window
/// change (via TeachingDesktop), or on Esc. It never moves the real cursor
/// and never clicks.
@MainActor
final class CompanionCursorController: ObservableObject {
    let model = CursorModel()
    private var panel: NSPanel?
    private var panelScreenFrame: CGRect?
    private var flight: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var escMonitor: Any?

    func show(rect: CGRect, label: String, screenFrame: CGRect) {
        flight?.cancel()
        expiry?.cancel()
        model.label = label
        model.rect = rect
        model.visible = true
        model.dwelling = false
        ensurePanel(screenFrame: screenFrame)
        panel?.orderFrontRegardless()
        installEscMonitor()
        let target = CGPoint(x: rect.midX, y: rect.midY)
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.hide()
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            model.position = target
            model.dwelling = true
            return
        }
        let from = CursorMotion.entryPoint(for: rect)
        let dx = target.x - from.x
        let dy = target.y - from.y
        let duration = CursorMotion.duration(distance: sqrt(dx * dx + dy * dy))
        if duration == 0 {
            model.position = target
            model.dwelling = true
            return
        }
        model.position = from
        flight = Task { [weak self] in
            let start = Date()
            while !Task.isCancelled {
                guard let self else { return }
                let elapsed = Date().timeIntervalSince(start)
                if elapsed >= duration {
                    self.model.position = target
                    self.model.dwelling = true
                    return
                }
                self.model.position = CursorMotion.position(from: from, to: target, elapsed: elapsed, duration: duration)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func hide() {
        flight?.cancel()
        flight = nil
        expiry?.cancel()
        expiry = nil
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
        model.visible = false
        model.dwelling = false
        panel?.orderOut(nil)
    }

    private func installEscMonitor() {
        guard escMonitor == nil else { return }
        escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            Task { @MainActor in self?.hide() }
        }
    }

    private func ensurePanel(screenFrame: CGRect) {
        if panel != nil, panelScreenFrame == screenFrame { return }
        panel?.close()
        panel = nil
        let newPanel = NSPanel(contentRect: screenFrame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        newPanel.isReleasedWhenClosed = false
        newPanel.isFloatingPanel = true
        newPanel.hidesOnDeactivate = false
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.ignoresMouseEvents = true
        newPanel.level = .floating
        newPanel.sharingType = .none
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        newPanel.contentView = NSHostingView(rootView: CompanionCursorView(model: model))
        panel = newPanel
        panelScreenFrame = screenFrame
    }
}

private struct CompanionCursorView: View {
    @ObservedObject var model: CursorModel

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                if model.visible {
                    if model.dwelling {
                        let diameter = CursorMotion.ringDiameter(for: model.rect)
                        Circle()
                            .strokeBorder(SaytuckTheme.accent, lineWidth: 2)
                            .frame(width: diameter, height: diameter)
                            .offset(x: model.rect.midX - diameter / 2, y: model.rect.midY - diameter / 2)
                        CursorBrackets(rect: model.rect)
                            .stroke(SaytuckTheme.accent, lineWidth: 2.5)
                    }
                    CursorArrowShape()
                        .fill(SaytuckTheme.accent)
                        .overlay { CursorArrowShape().stroke(Color.white, lineWidth: 1.5) }
                        .frame(width: 22, height: 24)
                        .offset(x: model.position.x - 11, y: model.position.y)
                    if !model.label.isEmpty {
                        let chipX = min(model.position.x + 16, max(0, geometry.size.width - 170))
                        Text(model.label)
                            .font(SaytuckTheme.notchCaption())
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(SaytuckTheme.accent, in: Capsule())
                            .offset(x: chipX, y: model.rect.maxY + 6)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

private struct CursorBrackets: Shape {
    let rect: CGRect

    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 4
        let arm: CGFloat = 12
        let r = self.rect.insetBy(dx: -inset, dy: -inset)
        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY + arm))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY))
        path.addLine(to: CGPoint(x: r.minX + arm, y: r.minY))
        path.move(to: CGPoint(x: r.maxX - arm, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + arm))
        path.move(to: CGPoint(x: r.maxX, y: r.maxY - arm))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.maxX - arm, y: r.maxY))
        path.move(to: CGPoint(x: r.minX + arm, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY - arm))
        return path
    }
}

private struct CursorArrowShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 11, y: 0))
        path.addLine(to: CGPoint(x: 21, y: 22))
        path.addLine(to: CGPoint(x: 13, y: 17.5))
        path.addLine(to: CGPoint(x: 9.5, y: 23))
        path.closeSubpath()
        return path
    }
}
