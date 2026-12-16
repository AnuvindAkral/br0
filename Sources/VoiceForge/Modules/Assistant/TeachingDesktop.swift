import AppKit
import ApplicationServices
@preconcurrency import ScreenCaptureKit
import UniformTypeIdentifiers
import SwiftUI

struct TeachingControlIdentity: Equatable, Sendable {
    var processID: Int32
    var windowID: UInt32
    var bundleID: String?
    var role: String
    var title: String
    var inToolbar: Bool
}

enum TeachingActionPolicy {
    static let chatGPTBundleID = "com.openai.chat"

    static func isAllowed(_ control: TeachingControlIdentity) -> Bool {
        let navigationLabels = ["open sidebar", "close sidebar", "show sidebar", "hide sidebar", "toggle sidebar",
                                "back", "forward", "go back", "go forward", "show toolbar", "hide toolbar"]
        return control.processID > 0 && control.windowID > 0 && control.bundleID != nil
            && control.bundleID != "com.speakez.app" && control.inToolbar && control.role == kAXButtonRole
            && navigationLabels.contains(control.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    static func canPress(expected: TeachingControlIdentity, current: TeachingControlIdentity) -> Bool {
        expected == current && isAllowed(current)
    }
}

extension Notification.Name {
    static let br0EmergencyStop = Notification.Name("br0.emergencyStop")
}

/// Immutable identity of the one window the user chose for a messaging session.
struct ChosenMessagingScope: Equatable, Sendable {
    let processID: pid_t
    let windowID: CGWindowID
    let bundleID: String?
    let launchDate: Date?
}

@MainActor
final class TeachingDesktop: ObservableObject {
    struct Control: Identifiable {
        let id = UUID()
        let identity: TeachingControlIdentity
    }

    private struct Scope {
        let processID: pid_t
        let windowID: CGWindowID
        let bundleID: String?
        let launchDate: Date?
    }

    @Published private(set) var scopeLabel: String?
    @Published private(set) var isWatching = false
    @Published private(set) var isBusy = false
    @Published private(set) var status: String?
    @Published private(set) var controls: [Control] = []
    @Published var selectedControlID: UUID?
    @Published private(set) var latest: GuideSource?
    @Published private(set) var observedChanges = 0
    @Published private(set) var lastChecked: Date?

    private var scope: Scope?
    private var filter: SCContentFilter?
    private var elements: [UUID: AXUIElement] = [:]
    private var watch: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var operationID: UUID?
    private var openingChatGPT: UUID?
    private var highlightDismissal: Task<Void, Never>?
    private var highlightRevision: Int?
    let companionCursor = CompanionCursorController()
    nonisolated(unsafe) private var emergencyStopObserver: NSObjectProtocol?

    init() {
        emergencyStopObserver = NotificationCenter.default.addObserver(
            forName: .br0EmergencyStop, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.stopWatching(reason: "Watching stopped.")
                self?.companionCursor.hide()
            }
        }
    }

    deinit {
        if let emergencyStopObserver {
            NotificationCenter.default.removeObserver(emergencyStopObserver)
        }
    }

    var canObserve: Bool { scope != nil && filter != nil }
    var supportsControls: Bool { scope?.bundleID != nil && scope?.bundleID != "com.speakez.app" }
    var selectedControl: Control? { controls.first { $0.id == selectedControlID } }
    var messagingScope: ChosenMessagingScope? {
        guard let scope else { return nil }
        return ChosenMessagingScope(processID: scope.processID, windowID: scope.windowID,
                                    bundleID: scope.bundleID, launchDate: scope.launchDate)
    }

    nonisolated static let insertRefusedCopy = "Dictation goes to the field you focus now. That field is not in the window you chose for this chat. Focus that chat field, or pick a new window."

    func currentWindowTitle() throws -> String? {
        guard let scope else { throw DesktopError.chooseWindow }
        return try windowMetadata(scope).title
    }

    /// Fresh OCR header read from the chosen window immediately before an
    /// insert. Requires the window identity to still match the frozen scope.
    func freshMessagingHeader() async throws -> String? {
        guard let scope else { throw DesktopError.chooseWindow }
        _ = try windowMetadata(scope)
        guard filter != nil else { return nil }
        var material: GuideSource?
        do { material = try await snapshot() }
        catch GuideSourceError.empty { material = nil }
        try Task.checkCancellation()
        let title = (try? windowMetadata(scope).title) ?? material?.windowTitle
        if let material, let header = MessagingReader.headerText(windowTitle: title, lines: material.lines) {
            return header
        }
        return title.flatMap { MessagingReader.headerText(windowTitle: $0, lines: []) }
    }

    /// Adds a bounded accessibility text supplement to the OCR snapshot of the
    /// chosen window and stores the merged source as the latest reading.
    func prepareMessagingSource(_ material: GuideSource) async throws -> GuideSource {
        guard let scope else { throw DesktopError.chooseWindow }
        _ = try windowMetadata(scope)
        var axLines: [GuideLine] = []
        if AXIsProcessTrusted(), let (_, window) = try? selectedAXWindow() {
            axLines = MessagingReader.accessibilityLines(from: window)
        }
        try Task.checkCancellation()
        _ = try windowMetadata(scope)
        let merged = MessagingReader.merge(ocr: material, ax: axLines, limit: GuideSource.excerptLimit)
        latest = merged
        lastChecked = Date()
        return merged
    }

    /// Strict chosen-window target for messaging insert. The focused field must
    /// belong to the chosen process and the chosen window, and must accept text.
    func strictMessagingTarget(expected: ChosenMessagingScope) throws -> TextInserter.Target {
        let element = try verifiedStrictMessagingElement(expected: expected)
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success else { throw DesktopError.insertRefused }
        return TextInserter.Target(pid: pid, element: element, selection: nil)
    }

    func isStrictMessagingTargetCurrent(expected: ChosenMessagingScope, element: AXUIElement) -> Bool {
        guard let current = try? verifiedStrictMessagingElement(expected: expected) else { return false }
        return CFEqual(current, element)
    }

    private func verifiedStrictMessagingElement(expected: ChosenMessagingScope) throws -> AXUIElement {
        guard AXIsProcessTrusted() else { throw DesktopError.accessibilityRequired }
        guard let scope, let messaging = messagingScope, messaging == expected else { throw DesktopError.windowChanged }
        let metadata = try windowMetadata(scope)
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == scope.processID,
              let app = NSRunningApplication(processIdentifier: scope.processID), !app.isTerminated,
              let element = TextInserter.focusedElement() else { throw DesktopError.insertRefused }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == scope.processID,
              !TextInserter.isSecure(element), TextInserter.isTextEntry(element),
              let windowElement = axWindow(containing: element),
              let title = metadata.title, !title.isEmpty,
              attribute(windowElement, kAXTitleAttribute) as? String == title,
              let frame = frame(of: windowElement),
              abs(frame.minX - metadata.frame.minX) < 3, abs(frame.minY - metadata.frame.minY) < 3,
              abs(frame.width - metadata.frame.width) < 3, abs(frame.height - metadata.frame.height) < 3 else {
            throw DesktopError.insertRefused
        }
        return element
    }

    private func axWindow(containing element: AXUIElement) -> AXUIElement? {
        if let raw = attribute(element, kAXWindowAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() {
            return (raw as! AXUIElement)
        }
        var current = element
        for _ in 0..<12 {
            let role = attribute(current, kAXRoleAttribute) as? String
            if role == kAXWindowRole { return current }
            guard let parent = attribute(current, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            let next = parent as! AXUIElement
            if CFEqual(next, current) { break }
            current = next
        }
        return nil
    }

    func chooseApplication() {
        stopWatching()
        guard let app = AppPicker.choose() else { return }
        clear()
        status = NSWorkspace.shared.open(app) ? "Choose the window you want help with." : "Couldn’t open the app."
    }

    func openChatGPT() {
        stopWatching()
        if let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: TeachingActionPolicy.chatGPTBundleID) {
            let id = UUID()
            openingChatGPT = id
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: application, configuration: configuration) { [weak self] _, error in
                Task { @MainActor in
                    guard let self, self.openingChatGPT == id else { return }
                    self.openingChatGPT = nil
                    self.status = error == nil ? "ChatGPT opened. Choose its window to begin." : "ChatGPT couldn't open. Try opening it yourself."
                }
            }
        } else if let url = URL(string: "https://chatgpt.com") {
            status = NSWorkspace.shared.open(url) ? "ChatGPT link handed to your browser. Choose that window when ready." : "ChatGPT couldn't open. Try opening it in your browser."
        }
    }
    
    // MARK: - Screen Analysis
    
    /// UI element role identifiers mapped from AX roles
    enum UIElementRole: String, Codable, Sendable, CaseIterable {
        case unknown = "AXUnknown"
        case button = "AXButton"
        case textField = "AXTextField"
        case secureTextField = "AXSecureTextField"
        case radioButton = "AXRadioButton"
        case checkbox = "AXCheckbox"
        case menu = "AXMenu"
        case menuItem = "AXMenuItem"
        case popUpButton = "AXPopUpButton"
        case dropdown = "AXDropdown"
        case table = "AXTable"
        case tableCell = "AXTableCell"
        case image = "AXImage"
        case staticText = "AXStaticText"
        case heading = "AXHeading"
        case splitter = "AXSplitter"
        case group = "AXGroup"
        case scrollBar = "AXScrollBar"
        case slider = "AXSlider"
        case progressIndicator = "AXProgressIndicator"
        case indicator = "AXIndicator"
        case linker = "AXLinker"
        case outline = "AXOutline"
        case outlineButton = "AXOutlineButton"
    }
    
    /// Screen analysis result for a window
    struct ScreenAnalysis: Codable, Sendable, Identifiable {
        let id = UUID()
        let windowTitle: String
        let bundleID: String?
        let elementCount: Int
        var elements: [UIElementAnalysis] = []
        var summary: String?
        var analyzedAt = Date()
    }
    
    /// Analysis of a single UI element
    struct UIElementAnalysis: Codable, Sendable, Identifiable {
        let id = UUID()
        let role: UIElementRole
        let title: String?
        let value: String?
        let position: CGRect?
        let enabled: Bool
        let focusable: Bool
    }
    
    /// Screen analysis state
    @Published var screenAnalysisState: ScreenAnalysisState = .idle
    @Published var screenAnalysis: ScreenAnalysis?
    
    /// Analyze the current frontmost window's UI elements
    func analyzeCurrentWindow() async {
        guard AXIsProcessTrusted() else {
            screenAnalysisState = .error
            notice = "Accessibility not permitted. Enable in System Preferences › Privacy & Security › Accessibility."
            return
        }
        
        screenAnalysisState = .analyzing
        let window = try? frontmostAXWindow()
        guard let window = window else {
            screenAnalysisState = .error
            notice = "No frontmost window found."
            return
        }
        
        let bundleID = window.owningApplication?.bundleIdentifier ?? ""
        let title = window.title
        var elements: [UIElementAnalysis] = []
        
        // Analyze children up to 3 levels deep
        func analyzeChildren(_ element: AXUIElement, depth: Int) {
            guard depth < 3 else { return }
            let roleString = attribute(element, kAXRoleAttribute) as? String ?? ""
            guard let role = UIElementRole(raw: roleString) else { return }
            
            let titleVal = attribute(element, kAXTitleAttribute) as? String
            let valueVal = attribute(element, kAXValueAttribute) as? String
            let enabledVal = attribute(element, kAXEnabledAttribute) as? Bool ?? false
            let subrole = attribute(element, kAXSubroleAttribute) as? String
            
            let frameVal = attribute(element, kAXFrameAttribute)
            let position: CGRect? = frameVal.map { CGRect(x: $0.origin.x, y: $0.origin.y, width: $0.size.width, height: $0.size.height) }
            
            // An element is focusable if it's a text field, button, checkbox, or radio button
            let focusable: Bool
            if role == .textField || role == .secureTextField || role == .button || role == .checkbox || role == .radioButton {
                focusable = true
            } else {
                focusable = false
            }
            
            elements.append(UIElementAnalysis(
                role: role,
                title: titleVal,
                value: valueVal,
                position: position,
                enabled: enabledVal,
                focusable: focusable
            ))
            
            // Recurse into children (limit to 20 per level)
            let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
            for child in children.prefix(20) {
                analyzeChildren(child, depth: depth + 1)
            }
        }
        
        // Start analysis from the window element
        analyzeChildren(window, depth: 0)
        
        // Generate summary
        let elementCount = elements.count
        var categories: [String: Int] = [:]
        for element in elements {
            let roleKey = element.role.key
            categories[roleKey, default: 0] += 1
        }
        
        var summaryParts: [String] = []
        summaryParts.append("\(elementCount) UI element\(elementCount == 1 ? "" : "s") detected")
        if !categories.isEmpty {
            let top3 = categories.sorted { $0.value > $1.value }.prefix(3)
            for (role, count) in top3 {
                summaryParts.append("\(count) \(role)")
            }
        }
        summary = summaryParts.joined(separator: ". ")
        
        self.screenAnalysis = ScreenAnalysis(
            windowTitle: title,
            bundleID: bundleID,
            elementCount: elementCount,
            elements: elements,
            summary: summary
        )
        
        screenAnalysisState = .analyzed
        notice = "Analysis complete: \(summary ?? "")"
    }
    
    /// Analyze a specific window by bundle ID
    func analyzeWindow(bundleID: String) async {
        guard AXIsProcessTrusted() else {
            screenAnalysisState = .error
            return
        }
        screenAnalysisState = .analyzing
        let window = try? frontmostAXWindow()
        guard let window = window, window.owningApplication?.bundleIdentifier == bundleID else {
            screenAnalysisState = .error
            notice = "Window with bundle ID \(bundleID) not found among frontmost windows."
            return
        }
        await analyzeCurrentWindow()
    }
    
    /// Get role string key for categorization
    func roleKey(_ role: UIElementRole) -> String {
        role.rawValue
    }

    func selectWindow(_ filter: SCContentFilter) {
        clear()
        guard #available(macOS 15.2, *) else {
            status = "This macOS version supports manual snapshots. Choose the window again when you want to check a step."
            return
        }
        guard filter.style == .window, filter.includedWindows.count == 1,
              let window = filter.includedWindows.first, let application = window.owningApplication,
              let running = NSRunningApplication(processIdentifier: application.processID), !running.isTerminated else {
            status = "Choose one available window to check it again or start watching."
            return
        }
        if AmbientWatchPolicy.isSensitive(bundleID: running.bundleIdentifier, title: window.title) {
            AmbientWatchAuditLog.live().append(event: "watch_refused_sensitive", bundleID: running.bundleIdentifier)
            status = "That window looks sensitive (password, banking, or verification). br0 will not read it. Choose a different window."
            return
        }
        self.filter = filter
        scope = Scope(processID: application.processID, windowID: window.windowID,
                      bundleID: running.bundleIdentifier, launchDate: running.launchDate)
        scopeLabel = window.title.flatMap { $0.isEmpty ? nil : "\(application.applicationName) · \($0)" } ?? application.applicationName
        status = "Chosen window ready. Check it once or start watching."
    }

    func clear() {
        stop()
        scope = nil
        filter = nil
        scopeLabel = nil
        invalidateControls()
        latest = nil
        observedChanges = 0
        lastChecked = nil
        status = nil
    }

    func stopWatching(reason: String? = nil) {
        if isWatching {
            status = reason ?? "Watching stopped."
            AmbientWatchAuditLog.live().append(event: "watch_stopped", bundleID: scope?.bundleID, reason: reason)
        }
        watch?.cancel()
        watch = nil
        isWatching = false
    }

    func clearWatchStatus() {
        status = nil
    }

    func stop() {
        hideHighlight()
        stopWatching()
        operation?.cancel()
        operation = nil
        operationID = nil
        isBusy = false
        openingChatGPT = nil
    }

    func startWatching() {
        guard canObserve, !isBusy else { return }
        stopWatching()
        isWatching = true
        status = "Watching the chosen window locally."
        AmbientWatchAuditLog.live().append(event: "watch_started", bundleID: scope?.bundleID)
        let deadline = Date().addingTimeInterval(AmbientWatchPolicy.watchTimeLimit)
        watch = Task { [weak self] in
            var unchangedPolls = 0
            var lastText: String?
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let source = try await self.snapshotIfReadable()
                    guard !Task.isCancelled, self.isWatching else { return }
                    if let text = source?.text, text == lastText {
                        unchangedPolls += 1
                    } else {
                        unchangedPolls = 0
                        lastText = source?.text
                    }
                    self.record(source)
                    if Date() >= deadline {
                        self.stopWatching(reason: "Watching stopped after 25 minutes. Choose the window again to continue.")
                        return
                    }
                    self.status = source == nil ? "Watching locally. No readable text in the latest check." : "Watching the chosen window locally."
                    try await Task.sleep(for: .seconds(AmbientWatchPolicy.backoffInterval(unchangedPolls: unchangedPolls)))
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    self.stopWatching()
                    self.status = error.localizedDescription
                    return
                }
            }
        }
    }

    func recheck() {
        guard canObserve, !isBusy else { return }
        stopWatching()
        beginOperation { [weak self] in
            guard let self else { return }
            let source = try await self.snapshotIfReadable()
            try Task.checkCancellation()
            self.record(source)
            self.status = source == nil ? "No readable text in the chosen window." : "Chosen window checked."
        }
    }

    func inspectControls() {
        guard supportsControls, !isBusy else { return }
        stopWatching()
        invalidateControls()
        do {
            guard AXIsProcessTrusted() else { throw DesktopError.accessibilityRequired }
            let (scope, window) = try selectedAXWindow()
            for element in toolbarButtons(in: window) {
                guard let identity = identity(of: element, scope: scope), TeachingActionPolicy.isAllowed(identity),
                      supportsPress(element), isEnabled(element) else { continue }
                if case .deny = ActionGate.decide(actionName: identity.title) { continue }
                let control = Control(identity: identity)
                controls.append(control)
                elements[control.id] = element
                if controls.count == 8 { break }
            }
            status = controls.isEmpty ? "No supported navigation buttons were found in this window." : "Choose a control, then click it explicitly below."
        } catch { status = error.localizedDescription }
    }

    func showSelectedControl() {
        guard let expected = selectedControl, let element = elements[expected.id], !isBusy else { return }
        stopWatching()
        beginOperation { [weak self] in
            guard let self, AXIsProcessTrusted() else { throw DesktopError.accessibilityRequired }
            let (scope, _) = try self.selectedAXWindow()
            guard let application = NSRunningApplication(processIdentifier: scope.processID),
                  application.activate(options: []) else { throw DesktopError.windowChanged }
            try await Task.sleep(for: .milliseconds(180))
            try Task.checkCancellation()
            let (currentScope, window) = try self.selectedAXWindow(requireFocused: true)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == currentScope.processID,
                  self.toolbarButtons(in: window).contains(where: { CFEqual($0, element) }),
                  let current = self.identity(of: element, scope: currentScope),
                  TeachingActionPolicy.canPress(expected: expected.identity, current: current),
                  self.isEnabled(element), let rect = self.frame(of: element),
                  rect.width > 0, rect.height > 0, rect.width <= 600, rect.height <= 180,
                  let primary = NSScreen.screens.first else { throw DesktopError.controlChanged }
            self.hideHighlight()
            let cursorRect = CGRect(x: rect.minX - primary.frame.minX, y: rect.minY,
                                    width: rect.width, height: rect.height)
            self.highlightRevision = self.observedChanges
            self.companionCursor.show(rect: cursorRect, label: current.title, screenFrame: primary.frame)
            self.status = "Highlighted \(current.title). You can click it yourself, or review a click below."
        }
    }

    private func hideHighlight() {
        companionCursor.hide()
        highlightDismissal?.cancel(); highlightDismissal = nil
        highlightRevision = nil
    }

    func press(_ id: UUID) {
        guard !isBusy, selectedControlID == id,
              let expected = controls.first(where: { $0.id == id }), let element = elements[id] else { return }
        if case .deny = ActionGate.decide(actionName: expected.identity.title) {
            status = "br0 will not click that control."
            return
        }
        stopWatching()
        beginOperation { [weak self] in
            guard let self, AXIsProcessTrusted() else { throw DesktopError.accessibilityRequired }
            let (scope, _) = try self.selectedAXWindow()
            guard let application = NSRunningApplication(processIdentifier: scope.processID),
                  application.activate(options: []) else { throw DesktopError.windowChanged }
            try await Task.sleep(for: .milliseconds(180))
            try Task.checkCancellation()
            let (currentScope, window) = try self.selectedAXWindow(requireFocused: true)
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == currentScope.processID,
                  self.toolbarButtons(in: window).contains(where: { CFEqual($0, element) }),
                  let current = self.identity(of: element, scope: currentScope),
                  TeachingActionPolicy.canPress(expected: expected.identity, current: current),
                  self.supportsPress(element), self.isEnabled(element) else { throw DesktopError.controlChanged }
            guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else {
                throw DesktopError.pressFailed
            }
            self.invalidateControls()
            self.latest = nil
            self.status = "Pressed \(current.title). Checking the same window…"
            do {
                try await Task.sleep(for: .milliseconds(500))
                let source = try await self.snapshotIfReadable()
                try Task.checkCancellation()
                self.record(source)
                self.status = source == nil ? "Pressed \(current.title). The window has no readable text." : "Pressed \(current.title). Review the observed text."
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self.status = "Pressed \(current.title). Couldn’t check the window afterward."
            }
        }
    }

    private func beginOperation(_ body: @escaping @MainActor () async throws -> Void) {
        let id = UUID()
        operationID = id
        isBusy = true
        operation = Task { [weak self] in
            defer {
                if let self, self.operationID == id {
                    self.operation = nil
                    self.operationID = nil
                    self.isBusy = false
                }
            }
            do { try await body() }
            catch is CancellationError { return }
            catch {
                if let self, self.operationID == id { self.status = error.localizedDescription }
            }
        }
    }

    func stageInitial(_ source: GuideSource?) {
        record(source)
    }

    private func snapshotIfReadable() async throws -> GuideSource? {
        do { return try await snapshot() }
        catch GuideSourceError.empty { return nil }
    }

    private func snapshot() async throws -> GuideSource {
        guard let filter, let scope else { throw DesktopError.chooseWindow }
        _ = try windowMetadata(scope)
        let material = try await GuideWindowPicker.read(filter)
        try Task.checkCancellation()
        _ = try windowMetadata(scope)
        return material
    }

    private func record(_ source: GuideSource?) {
        lastChecked = Date()
        if let source {
            let text = String(source.text.prefix(GuideSource.excerptLimit))
            let coverage = source.text.count > text.count
                ? "This preview contains the first \(GuideSource.excerptLimit) characters recognized in the window."
                : source.coverage
            let changed = latest?.text != text
            if changed, observedChanges < 9_999 { observedChanges += 1 }
            latest = GuideSource(label: source.label, text: text, windowID: source.windowID, windowProcessID: source.windowProcessID,
                                 capturedWindow: true, coverage: coverage)
            if changed, companionCursor.model.visible, highlightRevision != observedChanges {
                hideHighlight()
                status = "That control moved or the window changed. Check the window again."
            }
        } else {
            latest = nil
        }
    }

    private func windowMetadata(_ scope: Scope) throws -> (title: String?, frame: CGRect) {
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard foreground == scope.processID || foreground == ProcessInfo.processInfo.processIdentifier,
              let app = NSRunningApplication(processIdentifier: scope.processID), !app.isTerminated,
              app.bundleIdentifier == scope.bundleID, app.launchDate == scope.launchDate,
              let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, scope.windowID) as? [[String: Any]],
              let info = windows.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == scope.windowID }),
              (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == scope.processID,
              (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue == true,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary) else {
            throw DesktopError.windowChanged
        }
        return (info[kCGWindowName as String] as? String, frame)
    }

    private func selectedAXWindow(requireFocused: Bool = false) throws -> (Scope, AXUIElement) {
        guard let scope, supportsControls else { throw DesktopError.chooseWindow }
        let metadata = try windowMetadata(scope)
        guard let title = metadata.title, !title.isEmpty else { throw DesktopError.ambiguousWindow }
        let app = AXUIElementCreateApplication(scope.processID)
        AXUIElementSetMessagingTimeout(app, 0.2)
        let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let matches = windows.prefix(40).filter { window in
            guard attribute(window, kAXTitleAttribute) as? String == title,
                  let frame = frame(of: window) else { return false }
            return abs(frame.minX - metadata.frame.minX) < 3 && abs(frame.minY - metadata.frame.minY) < 3
                && abs(frame.width - metadata.frame.width) < 3 && abs(frame.height - metadata.frame.height) < 3
        }
        guard matches.count == 1, let window = matches.first else { throw DesktopError.ambiguousWindow }
        if requireFocused {
            guard let focused = attribute(app, kAXFocusedWindowAttribute), CFEqual(window, focused) else {
                throw DesktopError.windowChanged
            }
        }
        return (scope, window)
    }

    private func identity(of element: AXUIElement, scope: Scope) -> TeachingControlIdentity? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == scope.processID,
              let role = attribute(element, kAXRoleAttribute) as? String else { return nil }
        let title = (attribute(element, kAXTitleAttribute) as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? (attribute(element, kAXDescriptionAttribute) as? String ?? "")
        return TeachingControlIdentity(processID: pid, windowID: scope.windowID, bundleID: scope.bundleID,
                                       role: role, title: title, inToolbar: true)
    }

    private func toolbarButtons(in root: AXUIElement) -> [AXUIElement] {
        var queue: [(element: AXUIElement, depth: Int, inToolbar: Bool)] = [(root, 0, false)]
        var result: [AXUIElement] = []
        var offset = 0
        let deadline = Date().addingTimeInterval(0.6)
        while offset < queue.count, offset < 500, Date() < deadline {
            let (element, depth, parentToolbar) = queue[offset]
            offset += 1
            guard let role = attribute(element, kAXRoleAttribute) as? String, role != "AXWebArea" else { continue }
            let inToolbar = parentToolbar || role == kAXToolbarRole
            if inToolbar, role == kAXButtonRole { result.append(element) }
            guard depth < 12 else { continue }
            let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
            queue.append(contentsOf: children.prefix(max(0, 500 - queue.count)).map { ($0, depth + 1, inToolbar) })
        }
        return result
    }

    private func invalidateControls() {
        controls = []
        elements = [:]
        selectedControlID = nil
    }

    private func supportsPress(_ element: AXUIElement) -> Bool {
        var actions: CFArray?
        return AXUIElementCopyActionNames(element, &actions) == .success
            && (actions as? [String])?.contains(kAXPressAction as String) == true
    }

    private func isEnabled(_ element: AXUIElement) -> Bool {
        (attribute(element, kAXEnabledAttribute) as? NSNumber)?.boolValue == true
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    private func frame(of element: AXUIElement) -> CGRect? {
        guard let rawPosition = attribute(element, kAXPositionAttribute), CFGetTypeID(rawPosition) == AXValueGetTypeID(),
              let rawSize = attribute(element, kAXSizeAttribute), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(rawPosition as! AXValue, .cgPoint, &position),
              AXValueGetValue(rawSize as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: position, size: size)
    }

    private enum DesktopError: LocalizedError {
        case chooseWindow, accessibilityRequired, windowChanged, ambiguousWindow, controlChanged, pressFailed, insertRefused

        var errorDescription: String? {
            switch self {
            case .chooseWindow: "Choose one window first."
            case .accessibilityRequired: "Enable br0 Accessibility access in System Settings to inspect and press supported controls."
            case .windowChanged: "Teaching paused because the chosen app or window is no longer available. Return to that app and choose the window again."
            case .ambiguousWindow: "The chosen window couldn’t be matched to its accessible controls. Use the control directly, then check the window again."
            case .controlChanged: "That control changed. Read the controls again and choose the current one."
            case .pressFailed: "macOS couldn’t press that control. Use it directly, then check the window again."
            case .insertRefused: TeachingDesktop.insertRefusedCopy
            }
        }
    }
}
