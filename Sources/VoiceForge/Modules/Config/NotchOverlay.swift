import AppKit
import OSLog
import SwiftUI

@MainActor
final class NotchOverlay: NSObject {
    private static let log = Logger(subsystem: "com.speakez.app", category: "Notch")
    static let attachedLip: CGFloat = 26
    static let floatingLip: CGFloat = 34
    static let notificationHeight: CGFloat = 64
    static let shoulderHeight: CGFloat = 10
    static let hoverDelay: Duration = .milliseconds(180)
    enum Phase: Equatable {
        case idle, recording, processing, speaking, finished, attention, copilot

        fileprivate var title: String {
            switch self {
            case .idle: "br0"
            case .recording: "Recording"
            case .processing: "Working"
            case .speaking: "Speaking"
            case .finished: "Recording ready"
            case .attention: "Check br0"
            case .copilot: "For you"
            }
        }

        fileprivate var symbol: String {
            switch self {
            case .idle: "waveform"
            case .recording: "record.circle.fill"
            case .processing: "ellipsis"
            case .speaking: "speaker.wave.2"
            case .finished: "checkmark"
            case .attention: "exclamationmark"
            case .copilot: "text.bubble"
            }
        }

        @MainActor fileprivate var tint: Color {
            switch self {
            case .idle, .finished, .processing, .speaking, .copilot: NotchHubView.powder
            case .recording: SaytuckTheme.recordingRed
            case .attention: Color(red: 1, green: 0.77, blue: 0.45)
            }
        }
    }

    enum Placement: String, CaseIterable, Identifiable {
        case automatic, topCenter, bottomCenter

        var id: String { rawValue }
        var label: String {
            switch self {
            case .automatic: "Automatic"
            case .topCenter: "Top center"
            case .bottomCenter: "Bottom center"
            }
        }
    }

    private let model: NotchModel
    private var panel: NotchPanel?
    private var placement: Placement = .automatic
    private var opensOnHover = true
    private var active = false
    private var displaySleeping = false
    private var hoverTarget: CGRect?
    private var pointerWatch: Task<Void, Never>?
    private var pointerInside = false
    private var hoverReady = false
    private var pinned = false
    private var meetingPromptVisible = false
    private var hoverSuppressed = false
    private var pointerExit: Task<Void, Never>?
    private var pointerEntry: Task<Void, Never>?
    private var notificationDismissal: Task<Void, Never>?
    private var retractTask: Task<Void, Never>?
    private var positioningQueued = false
    private var lastReportedVisibility: Bool?
    var onHubExpansion: ((Bool) -> Void)?
    var isReaderOpen: Bool { model.showsReader }
    var currentPhase: Phase { model.presentation.phase }

    override convenience init() {
        self.init(reader: NotchReader())
    }

    init(reader: NotchReader) {
        model = NotchModel(reader: reader)
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screenParametersChanged(_:)),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(workspaceWillSleep(_:)),
            name: NSWorkspace.willSleepNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(workspaceWillSleep(_:)),
            name: NSWorkspace.screensDidSleepNotification, object: nil
        )
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(workspaceDidWake(_:)), name: name, object: nil
            )
        }
        model.closeReader = { [weak self] in self?.closeReader() }
    }

    func configure(placement: Placement, opensOnHover: Bool) {
        let moved = self.placement != placement
        self.placement = placement
        self.opensOnHover = opensOnHover
        if moved || !opensOnHover { resetHover() }
        updateExpansion(animated: !moved)
        queuePosition()
    }

    func setCopilotArmed(_ armed: Bool) {
        if model.copilotArmed != armed { model.copilotArmed = armed }
        queuePosition()
    }

    var isPointerInsideNotch: Bool { pointerInside }

    func show(_ text: String, level: Float = 0) {
        show(text, phase: .recording, level: level)
    }

    func show(
        _ text: String, phase: Phase, level: Float = 0,
        primaryTitle: String? = nil, primaryAction: (@MainActor () -> Void)? = nil,
        secondaryTitle: String? = nil, secondaryAction: (@MainActor () -> Void)? = nil
    ) {
        if phase != .idle { hideReader() }
        let wasHub = model.expanded && model.presentation.phase == .idle
        model.presentation = NotchPresentation(
            text: text.hasPrefix("br0 · ") ? String(text.dropFirst("br0 · ".count)) : text,
            phase: phase,
            primary: NotchAction(title: primaryTitle, perform: primaryAction),
            secondary: NotchAction(title: secondaryTitle, perform: secondaryAction)
        )
        let isHub = model.expanded && phase == .idle
        if wasHub != isHub { onHubExpansion?(isHub) }
        if phase != .idle { clearNotification() }
        setLevel(phase == .recording ? level : 0)

        if panel == nil { panel = makePanel() }
        panel?.allowsKeyboardFocus = pinned && phase == .idle
        if phase != .idle { panel?.resignKey() }
        let wasActive = active
        active = true
        if wasActive { queuePosition() }
        else { position() }
    }

    @discardableResult
    func presentNotification(_ text: String) -> Bool {
        let message = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        guard active, model.presentation.phase == .idle, !model.expanded, !message.isEmpty,
              preferredScreen() != nil else { return false }
        notificationDismissal?.cancel()
        model.notification = message
        queuePosition()
        if !pointerInside || !opensOnHover { scheduleNotificationDismissal(after: .seconds(5)) }
        return true
    }

    private func scheduleNotificationDismissal(after duration: Duration) {
        notificationDismissal?.cancel()
        notificationDismissal = Task { [weak self] in
            do { try await Task.sleep(for: duration) } catch { return }
            self?.clearNotification()
            self?.queuePosition()
        }
    }

    private func clearNotification() {
        notificationDismissal?.cancel()
        notificationDismissal = nil
        if model.notification != nil { model.notification = nil }
    }

    func setHub(_ summary: NotchHubSummary, action: @escaping @MainActor (NotchHubAction) -> Void) {
        if summary.meetingPrompt != nil { hideReader() }
        if model.hub != summary { model.hub = summary }
        model.hubAction = { [weak self] option in
            switch option {
            case .close:
                if let prompt = self?.model.hub.meetingPrompt { action(.dismissMeetingPrompt(prompt.presentationID)) }
                self?.collapseHub()
            case .today, .dictate, .talk, .yap, .teach, .recall, .clipboardSettings, .askAboutClipboard, .joinMeeting, .connectCalendar:
                self?.collapseHub()
                action(option)
            case .playPause, .next, .previous, .shuffle, .copyClipboard, .favoriteClipboard,
                 .recordMeetingPrompt, .joinMeetingPrompt, .snoozeMeetingPrompt, .dismissMeetingPrompt:
                action(option)
            }
        }
    }

    @discardableResult
    func presentMeetingPrompt() -> Bool {
        guard active, model.presentation.phase == .idle, preferredScreen() != nil else { return false }
        hideReader()
        clearNotification()
        meetingPromptVisible = true
        updateExpansion(animated: true)
        position()
        return panel?.isVisible == true
    }

    func dismissMeetingPrompt() {
        guard meetingPromptVisible else { return }
        meetingPromptVisible = false
        updateExpansion(animated: true)
    }

    private func collapseHub() {
        hideReader()
        clearNotification()
        pinned = false
        model.pinned = false
        hoverSuppressed = pointerInside
        updateExpansion(animated: true)
        panel?.allowsKeyboardFocus = false
        panel?.resignKey()
    }

    func openHub() {
        guard model.presentation.phase == .idle, !pinned else { return }
        togglePin()
    }

    /// Opens only from an explicit script action. Reading never starts capture,
    /// asks for a model or changes an outstanding meeting prompt.
    @discardableResult
    func openReader(_ text: String) -> Bool {
        guard active, model.presentation.phase == .idle, !meetingPromptVisible,
              model.hub.meetingPrompt == nil, preferredScreen() != nil,
              model.reader.load(text) else { return false }
        clearNotification()
        model.showsReader = true
        model.reader.setReducedMotion(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        pinned = true
        model.pinned = true
        hoverSuppressed = false
        updateExpansion(animated: true)
        position()
        panel?.allowsKeyboardFocus = true
        panel?.makeKeyAndOrderFront(nil)
        updateReaderVisibility()
        return panel?.isVisible == true
    }

    private func closeReader() {
        hideReader()
        updatePointerWatch()
        queuePosition()
    }

    private func hideReader() {
        model.reader.pause()
        model.reader.setPresented(false)
        if model.showsReader { model.showsReader = false }
    }

    private func updateReaderVisibility() {
        model.reader.setPresented(active && model.showsReader && model.expanded
            && model.presentation.phase == .idle && model.hub.meetingPrompt == nil
            && panel?.isVisible == true)
    }

    func setLevel(_ level: Float) {
        let normalized = level.isFinite ? max(0, min(level, 1)) : 0
        if model.level != normalized { model.level = normalized }
    }

    func hide() {
        hideReader()
        active = false
        model.artworkMotionAllowed = false
        meetingPromptVisible = false
        hoverTarget = nil
        pointerWatch?.cancel()
        pointerWatch = nil
        clearNotification()
        resetHover()
        retractTask?.cancel()
        retractTask = nil
        model.reveal = 1
        pinned = false
        model.expanded = false
        model.pinned = false
        model.presentation = NotchPresentation(text: "", phase: .idle, primary: nil, secondary: nil)
        setLevel(0)
        panel?.allowsKeyboardFocus = false
        panel?.resignKey()
        panel?.orderOut(nil)
        lastReportedVisibility = nil
        onHubExpansion?(false)
    }

    private func makePanel() -> NotchPanel {
        let panel = NotchPanel(
            contentRect: NSRect(x: 0, y: 0, width: 206, height: 34),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.sharingType = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.isExcludedFromWindowsMenu = true
        panel.pointerRouter.onTargetsChanged = { [weak self] in self?.updatePointerWatch() }

        let content = NotchHostingView(rootView: NotchContent(model: model) { [weak self] in
            self?.togglePin()
        })
        content.sizingOptions = []
        content.pointerEntered = { [weak self] in
            if self?.hoverTarget == nil { self?.pointerEntered() }
        }
        content.pointerExited = { [weak self] in
            if self?.hoverTarget == nil { self?.pointerExited() }
        }
        installPanelContent(content, in: panel)
        return panel
    }

    private func pointerEntered() {
        pointerExit?.cancel()
        pointerExit = nil
        pointerInside = true
        if model.notification != nil {
            notificationDismissal?.cancel()
            notificationDismissal = nil
        }
        guard opensOnHover, !pinned, !hoverSuppressed, !hoverReady, pointerEntry == nil else { return }
        if model.presentation.phase != .idle {
            hoverReady = true
            updateExpansion(animated: true)
            return
        }
        pointerEntry = Task { [weak self] in
            do { try await Task.sleep(for: Self.hoverDelay) } catch { return }
            guard let self else { return }
            pointerEntry = nil
            guard active, opensOnHover, pointerInside, !hoverSuppressed, pointerIsOverNotch() else { return }
            hoverReady = true
            updateExpansion(animated: true)
        }
    }

    private func pointerExited() {
        pointerEntry?.cancel()
        pointerEntry = nil
        guard pointerExit == nil else { return }
        pointerExit = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
            guard let self else { return }
            self.pointerExit = nil
            guard active, !pointerIsOverNotch() else { return }
            self.pointerInside = false
            self.hoverReady = false
            self.hoverSuppressed = false
            if model.notification != nil { scheduleNotificationDismissal(after: .seconds(2)) }
            self.updateExpansion(animated: true)
        }
    }

    private func resetHover() {
        pointerEntry?.cancel()
        pointerEntry = nil
        pointerExit?.cancel()
        pointerExit = nil
        pointerInside = false
        hoverReady = false
        hoverSuppressed = false
        if model.notification != nil { scheduleNotificationDismissal(after: .seconds(2)) }
    }

    private func togglePin() {
        if model.notification != nil {
            clearNotification()
            queuePosition()
        }
        pinned.toggle()
        hoverSuppressed = !pinned && pointerInside
        model.pinned = pinned
        updateExpansion(animated: true)
        panel?.allowsKeyboardFocus = pinned && model.presentation.phase == .idle
        if pinned && model.presentation.phase == .idle {
            position()
            panel?.makeKeyAndOrderFront(nil)
        } else { panel?.resignKey() }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func updateExpansion(animated: Bool) {
        let expanded = meetingPromptVisible || pinned || (opensOnHover && hoverReady && !hoverSuppressed)
        if !expanded { hideReader() }
        guard model.expanded != expanded else { return }
        let animate = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(animate ? (expanded ? NotchMotion.open : NotchMotion.close) : nil) { model.expanded = expanded }
        queuePosition()
        onHubExpansion?(expanded && model.presentation.phase == .idle)
    }

    @objc private func screenParametersChanged(_ notification: Notification) {
        resetHover()
        updateExpansion(animated: false)
        queuePosition()
    }

    @objc private func workspaceWillSleep(_ notification: Notification) {
        model.reader.pause()
        displaySleeping = true
        model.artworkMotionAllowed = false
        panel?.pointerRouter.clear()
    }

    @objc private func workspaceDidWake(_ notification: Notification) {
        displaySleeping = false
        queuePosition()
    }

    private func preferredScreen() -> NSScreen? {
        if placement != .bottomCenter, let notched = NSScreen.screens.first(where: {
            $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil && $0.auxiliaryTopRightArea != nil
        }) { return notched }
        return NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    private func queuePosition() {
        guard active, !positioningQueued else { return }
        positioningQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            positioningQueued = false
            if active { position() }
        }
    }

    private func pointerIsOverNotch() -> Bool {
        let location = NSEvent.mouseLocation
        if hoverTarget?.contains(location) == true { return true }
        guard let panel, panel.isVisible else { return false }
        guard panel.frame.contains(location) else { return false }
        if hoverTarget != nil {
            let frame = panel.frame
            let local = CGPoint(x: location.x - frame.minX, y: frame.maxY - location.y)
            let shape = NotchSilhouette(depth: model.topInset, neckWidth: model.neckWidth,
                                        leftBayLift: model.wingLift(for: frame.width),
                                        wing: model.hub.look.contour == .wing)
            return shape.path(in: CGRect(origin: .zero, size: frame.size)).contains(local)
        }
        return true
    }

    private func updatePointerWatch() {
        guard active, (opensOnHover && hoverTarget != nil) || model.showsReader || panel?.pointerRouter.hasTargets == true else {
            pointerWatch?.cancel()
            pointerWatch = nil
            panel?.pointerRouter.clear()
            return
        }
        guard pointerWatch == nil else { return }
        // The hidden panel receives no tracking events through the hardware cutout.
        // Read only the current cursor position. This works without Accessibility access.
        pointerWatch = Task { [weak self] in
            while !Task.isCancelled, let self {
                samplePointer()
                do { try await Task.sleep(for: .milliseconds(85), tolerance: .milliseconds(20)) } catch { return }
            }
        }
    }

    private func samplePointer() {
        guard !displaySleeping else { panel?.pointerRouter.clear(); return }
        let canHoverControl = active && model.expanded && model.presentation.phase == .idle
            && !model.showsReader && !model.hubShowsClipboard
        panel?.pointerRouter.sample(screenPoint: canHoverControl ? NSEvent.mouseLocation : nil)
        let inside = pointerIsOverNotch()
        if model.showsReader { model.reader.setHovered(inside) }
        if inside {
            if !pointerInside || pointerExit != nil { pointerEntered() }
        } else if pointerInside {
            pointerExited()
        }
    }

    private func position() {
        guard active, let panel else { return }
        guard let screen = preferredScreen() else {
            model.artworkMotionAllowed = false
            hideReader()
            resetHover()
            updateExpansion(animated: false)
            hoverTarget = nil
            updatePointerWatch()
            retractTask?.cancel()
            retractTask = nil
            panel.orderOut(nil)
            return
        }
        let phase = model.presentation.phase
        let showsNotification = phase == .idle && model.notification != nil
        let geometry = Self.layout(
            frame: screen.frame, visibleFrame: screen.visibleFrame,
            left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea,
            topInset: screen.safeAreaInsets.top, placement: placement, expanded: model.expanded,
            hub: phase == .idle, notification: showsNotification,
            activeVoice: phase == .recording || phase == .processing || phase == .speaking || phase == .copilot
        )
        hoverTarget = geometry.hoverTarget
        updatePointerWatch()
        let visible = Self.shouldShowPanel(attached: geometry.attached, phase: phase, expanded: model.expanded, notification: showsNotification)
        defer {
            updateReaderVisibility()
            reportVisibility(panel.isVisible, attached: geometry.attached, notification: showsNotification)
        }
        let animates = geometry.attached && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard visible else {
            if panel.isVisible, animates {
                if retractTask == nil {
                    withAnimation(NotchMotion.close) { model.reveal = 0 }
                    retractTask = Task { [weak self, weak panel] in
                        do { try await Task.sleep(for: .seconds(NotchMotion.closeDuration + 0.01)) } catch { return }
                        guard let self, let panel else { return }
                        retractTask = nil
                        panel.orderOut(nil)
                        reportVisibility(panel.isVisible, attached: true, notification: false)
                    }
                }
            } else {
                retractTask?.cancel()
                retractTask = nil
                if panel.isVisible { panel.orderOut(nil) }
            }
            return
        }
        let reopening = retractTask != nil
        retractTask?.cancel()
        retractTask = nil
        let emerging = animates && !panel.isVisible
        if emerging { model.reveal = 0 }
        if !animates && model.reveal != 1 { model.reveal = 1 }
        let inset = geometry.attached ? screen.safeAreaInsets.top : 0
        if model.topInset != inset { model.topInset = inset }
        if model.neckWidth != geometry.neckWidth { model.neckWidth = geometry.neckWidth }
        let opensUpward = placement == .bottomCenter
        if model.opensUpward != opensUpward { model.opensUpward = opensUpward }
        panel.attachesToDisplayTop = geometry.attached
        let level: NSWindow.Level = geometry.attached ? .init(rawValue: NSWindow.Level.statusBar.rawValue + 1) : .statusBar
        if panel.level != level { panel.level = level }
        if panel.frame != geometry.frame {
            panel.setFrame(geometry.frame, display: true, animate: false)
            let actualTop = panel.frame.maxY
            let displayTop = screen.frame.maxY
            Self.log.notice("Notch frame applied, attached=\(geometry.attached, privacy: .public), requestedTop=\(geometry.frame.maxY, privacy: .public), actualTop=\(actualTop, privacy: .public), displayTop=\(displayTop, privacy: .public), pointSize=\(panel.frame.width, privacy: .public)x\(panel.frame.height, privacy: .public), cameraWidth=\(geometry.hoverTarget?.width ?? 0, privacy: .public), cameraDepth=\(inset, privacy: .public)")
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if emerging || (animates && reopening) {
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self, active, panel?.isVisible == true, retractTask == nil else { return }
                let animation: Animation? = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : NotchMotion.open
                withAnimation(animation) { model.reveal = 1 }
            }
        }
    }

    private func reportVisibility(_ visible: Bool, attached: Bool, notification: Bool) {
        let motionAllowed = visible && active && !displaySleeping
        if model.artworkMotionAllowed != motionAllowed { model.artworkMotionAllowed = motionAllowed }
        guard visible != lastReportedVisibility else { return }
        lastReportedVisibility = visible
        Self.log.notice("Notch visibility, visible=\(visible, privacy: .public), attached=\(attached, privacy: .public), expanded=\(self.model.expanded, privacy: .public), notification=\(notification, privacy: .public)")
    }

    static func shouldShowPanel(attached: Bool, phase: Phase, expanded: Bool, notification: Bool) -> Bool {
        !attached || phase != .idle || expanded || notification
    }

    static func layout(
        frame: CGRect, visibleFrame: CGRect, left: CGRect?, right: CGRect?, topInset: CGFloat,
        placement: Placement, expanded: Bool, hub: Bool = false, notification: Bool = false,
        activeVoice: Bool = false
    ) -> (frame: CGRect, attached: Bool, neckWidth: CGFloat, hoverTarget: CGRect?) {
        let notchCenter: CGFloat?
        let cameraWidth: CGFloat
        if placement != .bottomCenter, topInset > 0, let left, let right, left.maxX < right.minX {
            notchCenter = (left.maxX + right.minX) / 2
            cameraWidth = right.minX - left.maxX
        } else {
            notchCenter = nil
            cameraWidth = 0
        }
        let attached = notchCenter != nil
        let horizontalBounds = attached ? frame : visibleFrame
        let center = notchCenter ?? visibleFrame.midX
        let radiusLimit = min(center - horizontalBounds.minX, horizontalBounds.maxX - center)
        let hubWidth = min(620, max(NotchHubView.width, visibleFrame.width * 0.35))
        let preferredWidth: CGFloat = activeVoice ? 400 : (expanded ? (hub ? hubWidth : 310) : (notification ? 300 : 206))
        let availableWidth = max(1, (2 * radiusLimit - min(16, radiusLimit)).rounded(.down))
        let width = min(max(cameraWidth + 2, preferredWidth).rounded(.up), availableWidth)
        let lip = attached ? attachedLip : floatingLip
        // The hub header is at least 32 points, including on displays with a shorter camera band.
        let hubHeight = NotchHubView.contentHeight(for: width) + max(0, 32 - (attached ? topInset : 0))
        let idealHeight: CGFloat = activeVoice ? 70 : (expanded ? (hub ? hubHeight : 82 + lip) : (notification ? notificationHeight : lip))
        let contentHeight = min(idealHeight + (attached && !(expanded && hub) ? shoulderHeight : 0), max(1, visibleFrame.height - 18))
        let height = contentHeight + (attached ? topInset : 0)
        let x = center - width / 2
        let y: CGFloat
        if placement == .bottomCenter {
            y = visibleFrame.minY + 10
        } else if notchCenter != nil {
            y = frame.maxY - height
        } else {
            y = visibleFrame.maxY - height - 3
        }
        let hoverTarget = notchCenter.map {
            CGRect(x: $0 - cameraWidth / 2, y: frame.maxY - topInset - 7,
                   width: cameraWidth, height: topInset + 8)
        }
        return (CGRect(x: x, y: y, width: width, height: height), attached,
                attached ? min(width, cameraWidth + 2) : 0, hoverTarget)
    }
}

struct NotchSilhouette: Shape {
    let depth: CGFloat
    let neckWidth: CGFloat
    var reveal: CGFloat = 1
    var leftBayLift: CGFloat = 0
    var wing = false

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(reveal, leftBayLift) }
        set { reveal = newValue.first; leftBayLift = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let halfWidth = rect.width / 2
        let neck = min(halfWidth, max(0, neckWidth / 2))
        let center = rect.midX
        let band = min(rect.height, max(0, depth))
        let progress = min(1, max(0, reveal))
        let bodyHeight = (rect.height - band) * progress
        let bodyHalfWidth = neck + (halfWidth - neck) * progress
        let left = center - bodyHalfWidth
        let right = center + bodyHalfWidth
        let bottom = rect.minY + band + bodyHeight
        let shoulder = min(16 * progress, bodyHeight * 0.4)
        let bottomRadius = min(wing ? 48 : 34, bodyHalfWidth, max(0, bodyHeight + band - shoulder))
        let requestedLift = leftBayLift.isFinite ? max(0, leftBayLift) : 0
        let lift = min(requestedLift * progress, max(0, bodyHeight * 0.3))
        let leftBottom = bottom - lift
        let leftRadius = min(wing ? 32 : bottomRadius, bodyHalfWidth,
                             max(0, leftBottom - rect.minY - shoulder))
        // The right wing eases more broadly than the left while sharing the
        // same lower baseline. Existing reader/consent contours keep their radii.
        let tangent: CGFloat = wing ? 1 - 0.5522847498307936 : 0.448
        return Path { path in
            path.move(to: CGPoint(x: left, y: rect.minY))
            path.addLine(to: CGPoint(x: right, y: rect.minY))
            path.addCurve(to: CGPoint(x: right - shoulder, y: rect.minY + shoulder),
                          control1: CGPoint(x: right - shoulder * 0.68, y: rect.minY),
                          control2: CGPoint(x: right - shoulder, y: rect.minY + shoulder * 0.32))
            let right = right - shoulder
            let left = left + shoulder
            path.addLine(to: CGPoint(x: right, y: bottom - bottomRadius))
            path.addCurve(to: CGPoint(x: right - bottomRadius, y: bottom),
                          control1: CGPoint(x: right, y: bottom - bottomRadius * tangent),
                          control2: CGPoint(x: right - bottomRadius * tangent, y: bottom))
            if lift > 0 {
                let transition = min(26 * progress, max(0, (right - left - 2 * bottomRadius) / 4))
                let split = min(right - bottomRadius - transition,
                                max(left + leftRadius + transition, rect.minX + rect.width * 0.55))
                path.addLine(to: CGPoint(x: split + transition, y: bottom))
                path.addCurve(to: CGPoint(x: split - transition, y: leftBottom),
                              control1: CGPoint(x: split, y: bottom),
                              control2: CGPoint(x: split, y: leftBottom))
            }
            path.addLine(to: CGPoint(x: left + leftRadius, y: leftBottom))
            path.addCurve(to: CGPoint(x: left, y: leftBottom - leftRadius),
                          control1: CGPoint(x: left + leftRadius * tangent, y: leftBottom),
                          control2: CGPoint(x: left, y: leftBottom - leftRadius * tangent))
            path.addLine(to: CGPoint(x: left, y: rect.minY + shoulder))
            path.addCurve(to: CGPoint(x: left - shoulder, y: rect.minY),
                          control1: CGPoint(x: left, y: rect.minY + shoulder * 0.32),
                          control2: CGPoint(x: left - shoulder * 0.32, y: rect.minY))
            path.closeSubpath()
        }
    }
}

private final class NotchPanel: NSPanel {
    var allowsKeyboardFocus = false
    var attachesToDisplayTop = false
    let pointerRouter = NotchPointerRouter()
    override var canBecomeKey: Bool { allowsKeyboardFocus }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if attachesToDisplayTop { return frameRect }
        return super.constrainFrameRect(frameRect, to: screen)
    }

    override func orderOut(_ sender: Any?) {
        pointerRouter.clear()
        super.orderOut(sender)
    }
}

/// Weak local geometry targets reuse the notch's existing 85ms cursor sample.
/// This avoids relying on SwiftUI hover delivery to a non-key panel or cursor warp.
@MainActor final class NotchPointerRouter {
    private let targets = NSHashTable<NotchPointerHoverView>.weakObjects()
    var onTargetsChanged: (() -> Void)?
    var hasTargets: Bool { !targets.allObjects.isEmpty }

    func register(_ target: NotchPointerHoverView) {
        targets.add(target)
        onTargetsChanged?()
    }

    func unregister(_ target: NotchPointerHoverView) {
        target.clear()
        targets.remove(target)
        onTargetsChanged?()
    }

    func sample(screenPoint: NSPoint?) {
        for target in targets.allObjects { target.sample(screenPoint: screenPoint) }
    }

    func clear() { sample(screenPoint: nil) }
}

struct NotchPointerHoverRegion: NSViewRepresentable {
    let isEnabled: Bool
    let onMove: @MainActor (CGPoint?) -> Void

    func makeNSView(context: Context) -> NotchPointerHoverView {
        let view = NotchPointerHoverView()
        view.onMove = onMove
        view.isEnabled = isEnabled
        return view
    }

    func updateNSView(_ view: NotchPointerHoverView, context: Context) {
        view.onMove = onMove
        view.isEnabled = isEnabled
    }

    static func dismantleNSView(_ view: NotchPointerHoverView, coordinator: ()) { view.detach() }
}

@MainActor final class NotchPointerHoverView: NSView {
    var onMove: @MainActor (CGPoint?) -> Void = { _ in }
    var isEnabled = false { didSet { if !isEnabled { clear() } } }
    private var delivered: CGPoint?
    private weak var router: NotchPointerRouter?
    private var tracking: NSTrackingArea?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        detach()
        super.viewDidMoveToWindow()
        if let panel = window as? NotchPanel {
            router = panel.pointerRouter
            router?.register(self)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) { receive(event) }
    override func mouseEntered(with event: NSEvent) { receive(event) }
    override func mouseExited(with event: NSEvent) { clear() }

    private func receive(_ event: NSEvent) {
        guard let window else { clear(); return }
        sample(screenPoint: window.convertPoint(toScreen: event.locationInWindow))
    }

    func sample(screenPoint: NSPoint?) {
        guard isEnabled, !isHiddenOrHasHiddenAncestor,
              let window, window.isVisible, window.occlusionState.contains(.visible),
              let screenPoint, screenPoint.x.isFinite, screenPoint.y.isFinite,
              bounds.width > 0, bounds.height > 0 else { clear(); return }
        let point = convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        guard bounds.contains(point) else { clear(); return }
        if point != delivered { delivered = point; onMove(point) }
    }

    func clear() {
        if delivered != nil { delivered = nil; onMove(nil) }
    }

    func detach() {
        router?.unregister(self)
        router = nil
        clear()
    }
}

private final class NotchHostingView: NSHostingView<NotchContent> {
    var pointerEntered: (() -> Void)?
    var pointerExited: (() -> Void)?
    private var pointerTracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking { removeTrackingArea(pointerTracking) }
        let tracking = NSTrackingArea(
            rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self, userInfo: nil
        )
        addTrackingArea(tracking)
        pointerTracking = tracking
    }

    override func mouseEntered(with event: NSEvent) { pointerEntered?() }
    override func mouseExited(with event: NSEvent) { pointerExited?() }
}

private struct NotchAction {
    let title: String
    let perform: @MainActor () -> Void

    init?(title: String?, perform: (@MainActor () -> Void)?) {
        guard let title, let perform else { return nil }
        self.title = title
        self.perform = perform
    }
}

private struct NotchPresentation {
    let text: String
    let phase: NotchOverlay.Phase
    let primary: NotchAction?
    let secondary: NotchAction?
}

@MainActor
private final class NotchModel: ObservableObject {
    let reader: NotchReader
    init(reader: NotchReader) { self.reader = reader }
    @Published var presentation = NotchPresentation(text: "", phase: .idle, primary: nil, secondary: nil)
    @Published var copilotArmed = false
    @Published var level: Float = 0
    @Published var expanded = false
    @Published var pinned = false
    @Published var topInset: CGFloat = 0
    @Published var neckWidth: CGFloat = 0
    @Published var reveal: CGFloat = 1
    @Published var opensUpward = false
    @Published var hub = NotchHubSummary()
    @Published var notification: String?
    @Published var showsReader = false
    @Published var hubShowsClipboard = false
    @Published var artworkMotionAllowed = false
    func wingLift(for width: CGFloat) -> CGFloat {
        guard expanded, presentation.phase == .idle, !showsReader, !hubShowsClipboard,
              hub.meetingPrompt == nil, hub.look.contour == .wing else { return 0 }
        return NotchHubView.sidekickStep(for: width)
    }
    var closeReader: @MainActor () -> Void = {}
    var hubAction: @MainActor (NotchHubAction) -> Void = { _ in }
}

private struct NotchContent: View {
    @ObservedObject var model: NotchModel
    let togglePin: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var presentation: NotchPresentation { model.presentation }

    private var headerAction: String {
        if model.pinned { return "Collapse controls" }
        return model.expanded ? "Keep controls open" : "Show controls"
    }

    var body: some View {
        GeometryReader { geometry in
            if model.topInset > 0 {
                let lift = model.wingLift(for: geometry.size.width)
                let shape = NotchSilhouette(depth: model.topInset, neckWidth: model.neckWidth,
                                            reveal: reduceMotion ? 1 : model.reveal, leftBayLift: lift,
                                            wing: model.hub.look.contour == .wing)
                content
                    .padding(.top, model.expanded && presentation.phase == .idle ? 0 : model.topInset + NotchOverlay.shoulderHeight)
                    .opacity(reduceMotion ? 1 : model.reveal)
                    .blur(radius: reduceMotion ? 0 : (1 - model.reveal) * 3)
                    .background(.black)
                    .clipShape(shape)
                    .contentShape(shape)
            } else {
                let lift = model.wingLift(for: geometry.size.width)
                let shape = NotchSilhouette(depth: 0, neckWidth: 0, leftBayLift: lift,
                                            wing: model.hub.look.contour == .wing)
                content
                    .background(Color(red: 0.045, green: 0.06, blue: 0.075), in: shape)
                    .clipShape(shape)
                    .contentShape(shape)
            }
        }
        .animation(reduceMotion ? nil : NotchMotion.detail, value: model.hubShowsClipboard)
        .environment(\.colorScheme, .dark)
    }

    private var content: some View {
        VStack(spacing: 0) { controls }
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: model.opensUpward ? .bottom : .top)
    }

    @ViewBuilder private var controls: some View {
        if presentation.phase == .recording || presentation.phase == .processing || presentation.phase == .speaking || presentation.phase == .copilot {
            voiceActivity
        } else if model.expanded && presentation.phase == .idle {
            if model.showsReader && model.hub.meetingPrompt == nil {
                VStack(spacing: 0) {
                    readerHeader
                    NotchReaderView(reader: model.reader, onClose: model.closeReader)
                }.frame(maxWidth: .infinity).transition(.opacity)
            } else {
                NotchHubView(summary: model.hub, onAction: model.hubAction,
                             isPinned: model.pinned, onTogglePin: togglePin,
                             cameraWidth: model.neckWidth, cameraHeight: model.topInset,
                             onClipboardVisibilityChange: { model.hubShowsClipboard = $0 },
                             allowsArtworkMotion: model.artworkMotionAllowed)
                    .transition(.opacity)
            }
        } else if let notification = model.notification, presentation.phase == .idle {
            Button(action: togglePin) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "bell.badge").foregroundStyle(NotchHubView.powder)
                        .accessibilityHidden(true)
                    Text(notification)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 14)
                .frame(height: NotchOverlay.notificationHeight)
                .foregroundStyle(.white)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Open br0 notch controls")
            .transition(.opacity)
        } else {
            if model.expanded && model.opensUpward { details }
            header
            if model.expanded && !model.opensUpward { details }
        }
    }

    private var voiceActivity: some View {
        HStack(spacing: 12) {
            Br0Orb(state: presentation.phase == .recording ? .listening : presentation.phase == .speaking ? .speaking : .thinking,
                   size: 52, level: Double(model.level),
                   isAnimating: model.artworkMotionAllowed && model.hub.look.orbMotion != .still,
                   style: model.hub.look.orbStyle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(presentation.phase == .recording ? "Listening" : presentation.phase.title)
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    if model.copilotArmed && presentation.phase == .recording {
                        Text("Copilot on")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(NotchHubView.powder)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(Capsule().stroke(NotchHubView.powder.opacity(0.35), lineWidth: 1))
                            .accessibilityLabel("Meeting copilot is on")
                    }
                }
                Text(presentation.text).font(.system(size: 11)).foregroundStyle(NotchHubView.powder)
                    .lineLimit(presentation.phase == .copilot ? 1 : 2).frame(maxWidth: .infinity, alignment: .leading)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                if let action = presentation.primary {
                    Button(action.title) { action.perform() }
                        .font(.system(size: 11, weight: .medium))
                        .buttonStyle(NotchPrimaryButtonStyle(tint: presentation.phase.tint))
                }
                if let action = presentation.secondary {
                    Button(action.title) { action.perform() }
                        .font(.system(size: 11, weight: .medium)).frame(minHeight: 28)
                        .buttonStyle(NotchQuietButtonStyle()).foregroundStyle(NotchHubView.powder)
                }
            }
        }.padding(.leading, 18).padding(.trailing, 44).frame(maxWidth: .infinity, minHeight: 66)
            .accessibilityElement(children: .contain).accessibilityLabel("br0 voice controls")
    }

    private var readerHeader: some View {
        HStack(spacing: 0) {
            HStack {
                Button(action: model.closeReader) {
                    Label("br0", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .medium)).frame(minHeight: 28)
                }.buttonStyle(.plain).accessibilityLabel("Back to notch controls")
                    .help("Back to notch controls")
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity)
            if model.neckWidth > 0 {
                Color.clear.frame(width: model.neckWidth + 12).accessibilityHidden(true)
            }
            HStack {
                Spacer(minLength: 0)
                Button(action: togglePin) {
                    Image(systemName: model.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 11)).frame(width: 28, height: 28)
                }.buttonStyle(.plain).accessibilityLabel(model.pinned ? "Unpin notch" : "Keep notch open")
                    .help(model.pinned ? "Unpin notch" : "Keep notch open")
            }.frame(maxWidth: .infinity)
        }.padding(.horizontal, 18).foregroundStyle(NotchHubView.powder)
            .frame(height: max(32, model.topInset))
    }

    private var header: some View {
        Button(action: togglePin) {
            HStack(spacing: 9) {
                Image(systemName: presentation.phase.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(presentation.phase.tint)
                    .frame(width: 19)
                    .accessibilityHidden(true)
                Text(presentation.phase.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if presentation.phase == .recording { meter }
                if presentation.phase == .idle { idleStatus }
                Image(systemName: model.pinned ? "pin.fill" : (model.expanded != model.opensUpward ? "chevron.up" : "chevron.down"))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(model.pinned ? 0.85 : 0.58))
                    .frame(width: 12)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 13)
            .frame(height: model.topInset > 0 ? NotchOverlay.attachedLip : NotchOverlay.floatingLip)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(model.pinned ? "Pinned" : (model.expanded ? "Expanded" : "Collapsed"))
        .accessibilityHint(headerAction)
        .help(headerAction)
    }

    private var idleStatus: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            HStack(spacing: 4) {
                if model.hub.isPlaying, let track = model.hub.mediaTitle,
                   context.date.timeIntervalSince(model.hub.time) < 25 {
                    Image(systemName: "music.note").accessibilityHidden(true)
                    Text(track).lineLimit(1).help(track)
                } else if let meeting = model.hub.meetingTitle, let start = model.hub.meetingTime,
                          start >= context.date, start.timeIntervalSince(context.date) < 3_600 {
                    Image(systemName: "calendar").accessibilityHidden(true)
                    Text(meeting).lineLimit(1).help(meeting)
                } else {
                    Text(context.date, style: .time).monospacedDigit()
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(NotchHubView.powder)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(presentation.text)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.81))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if presentation.primary != nil || presentation.secondary != nil {
                HStack(spacing: 8) {
                    if let primary = presentation.primary {
                        Button(primary.title) { primary.perform() }
                            .buttonStyle(NotchPrimaryButtonStyle(tint: presentation.phase.tint))
                    }
                    if let secondary = presentation.secondary {
                        Button(secondary.title) { secondary.perform() }
                            .buttonStyle(.bordered)
                    }
                }
                .controlSize(.regular)
                .font(.system(size: 12, weight: .medium))
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: model.opensUpward ? .bottom : .top) {
            Rectangle().fill(NotchHubView.powder.opacity(0.22)).frame(height: 1).padding(.horizontal, 14)
                .allowsHitTesting(false)
        }
    }

    private var meter: some View {
        HStack(spacing: 2) {
            ForEach(Array([0.38, 0.68, 1, 0.76, 0.48].enumerated()), id: \.offset) { _, weight in
                Capsule()
                    .fill(presentation.phase.tint)
                    .frame(width: 2, height: 3 + (reduceMotion ? 0 : CGFloat(model.level) * weight * 11))
            }
        }
        .frame(height: 16)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.level)
        .accessibilityHidden(true)
    }
}

#if DEBUG
extension NotchOverlay {
    /// Static synthetic fixture using the production voice body and mask. This
    /// does not create an overlay, start a service or register a global monitor.
    static func voiceDesignFixture(phase: Phase) -> some View {
        let model = NotchModel(reader: NotchReader(automaticallyTicks: false))
        model.topInset = 32
        model.neckWidth = 202
        model.reveal = 1
        model.level = 0.45
        model.artworkMotionAllowed = false
        let text: String
        let primary: String
        switch phase {
        case .recording:
            text = "Synthetic capture priority"
            primary = "Finish"
        case .copilot:
            text = "Synthetic suggested reply"
            primary = "Say it your way"
        case .speaking:
            text = "Synthetic spoken reply; no audio is playing"
            primary = "Stop voice"
        default:
            text = "Synthetic local transcription"
            primary = "Stop"
        }
        model.presentation = NotchPresentation(text: text, phase: phase,
            primary: NotchAction(title: primary, perform: {}),
            secondary: phase == .recording ? NotchAction(title: "Cancel", perform: {}) : nil)
        return NotchContent(model: model, togglePin: {})
            .frame(width: 400, height: 112)
            .background(.black)
            .environment(\.colorScheme, .dark)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
    }
}
#endif
