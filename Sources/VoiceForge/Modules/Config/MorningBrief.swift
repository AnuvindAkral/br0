import AppKit
import Foundation
import SwiftUI

enum MorningBriefSchedule {
    static func shouldPresentOnMorningWake(
        now: Date, enabled: Bool, lastShown: Date?, canPresent: Bool = true, calendar: Calendar = .current
    ) -> Bool {
        guard enabled, canPresent, now.timeIntervalSinceReferenceDate.isFinite,
              lastShown.map({ !calendar.isDate($0, inSameDayAs: now) }) ?? true else { return false }
        return (5..<12).contains(calendar.component(.hour, from: now))
    }

    static func shouldPresent(
        now: Date, enabled: Bool, hour: Int = 9, minute: Int = 0,
        lastShown: Date?, canPresent: Bool = true, calendar: Calendar = .current
    ) -> Bool {
        guard enabled, canPresent, (0..<12).contains(hour), (0..<60).contains(minute),
              now.timeIntervalSinceReferenceDate.isFinite else { return false }
        if let lastShown, calendar.isDate(lastShown, inSameDayAs: now) { return false }
        guard let scheduled = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now),
              let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) else { return false }
        return now >= scheduled && now < noon
    }
}

struct MorningBriefSummary: Equatable {
    enum SourceState: Equatable {
        case available
        case notConnected
        case permissionRequired
        case unavailable(String)

        var explanation: String? {
            switch self {
            case .available: nil
            case .notConnected: "Not connected. Open br0 to choose this source."
            case .permissionRequired: "Permission is needed to read this source."
            case .unavailable(let reason): reason.isEmpty ? "This source couldn’t be read." : reason
            }
        }
    }

    struct Event: Equatable, Identifiable {
        var id: String
        var title: String
        var start: Date
        var url: URL? = nil
        var isAllDay = false
    }

    struct FollowUp: Equatable, Identifiable {
        enum Status: Equatable {
            case needsReview, tracked
        }

        var id: String
        var task: String
        var sourceLabel: String
        var deadline: String? = nil
        var status: Status = .needsReview
    }

    struct Project: Equatable, Identifiable {
        var id: String
        var name: String
        var nextAction: String
        var updatedAt: Date
    }

    struct Reminder: Equatable, Identifiable {
        var id: String
        var title: String
        var due: Date
    }

    var date: Date = .now
    var calendarState: SourceState = .notConnected
    var events: [Event] = []
    var followUpsState: SourceState = .unavailable("Follow-ups haven’t been read yet.")
    var followUps: [FollowUp] = []
    var projectsState: SourceState = .unavailable("Project checkpoints haven’t been read yet.")
    var projects: [Project] = []
    var remindersState: SourceState = .unavailable("Reminders haven’t been read yet.")
    var reminders: [Reminder] = []

    var contextText: String {
        func state(_ value: SourceState, empty: Bool, emptyText: String) -> String {
            value.explanation ?? (empty ? emptyText : "")
        }
        let calendar = state(calendarState, empty: events.isEmpty, emptyText: "No remaining events today.")
        let eventLines = events.map { "- \($0.isAllDay ? "All day" : $0.start.formatted(date: .omitted, time: .shortened)): \($0.title)" }
        let reminders = state(remindersState, empty: self.reminders.isEmpty, emptyText: "No br0 reminders scheduled today.")
        let reminderLines = self.reminders.map { "- \($0.due.formatted(date: .omitted, time: .shortened)): \($0.title)" }
        let followUps = state(followUpsState, empty: self.followUps.isEmpty, emptyText: "No open follow-ups saved.")
        let followUpLines = self.followUps.map { "- [\($0.status == .tracked ? "Tracked by user" : "Needs review")] \($0.task)\($0.deadline.map { "; date mentioned: \($0)" } ?? "")" }
        let projects = state(projectsState, empty: self.projects.isEmpty, emptyText: "No saved project checkpoints.")
        let projectLines = self.projects.map { "- \($0.name): \($0.nextAction) (saved \($0.updatedAt.formatted(date: .abbreviated, time: .omitted)))" }
        return "Snapshot: \(date.formatted())\nOnly the connected sources below were checked. Email inbox and contacts were not read.\n\nCalendar\n\(calendar)\n\(eventLines.joined(separator: "\n"))\n\nRequested br0 reminders\n\(reminders)\n\(reminderLines.joined(separator: "\n"))\n\nSaved follow-ups, not a dated task schedule\n\(followUps)\n\(followUpLines.joined(separator: "\n"))\n\nSaved project next steps, not tasks promised for today\n\(projects)\n\(projectLines.joined(separator: "\n"))"
    }
}

@MainActor
final class MorningBriefController: NSObject, NSWindowDelegate {
    private var panel: MorningBriefPanel?
    private var onOpen: (@MainActor () -> Void)?
    private var onDismiss: (@MainActor () -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    @discardableResult
    func show(
        summary: MorningBriefSummary, onOpen: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void = {}, canPresent: Bool = true
    ) -> Bool {
        guard canPresent, !isVisible, NSApp.modalWindow == nil,
              !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }),
              let screen = NSScreen.main ?? NSScreen.screens.first else { return false }

        let panel = self.panel ?? makePanel()
        self.panel = panel
        self.onOpen = onOpen
        self.onDismiss = onDismiss
        let content = MorningBriefHostingView(rootView: MorningBriefView(
            summary: summary,
            onOpen: { [weak self] in self?.open() },
            onDismiss: { [weak self] in self?.dismiss() }
        ))
        content.sizingOptions = []
        content.safeAreaRegions = []
        installPanelContent(content, in: panel)

        let visible = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        let size = NSSize(width: max(1, min(390, visible.width)), height: max(1, min(470, visible.height - 28)))
        panel.setContentSize(size)
        panel.setFrameOrigin(NSPoint(x: max(visible.minX, visible.maxX - panel.frame.width),
                                     y: max(visible.minY, visible.maxY - panel.frame.height)))
        panel.orderFront(nil)
        return panel.isVisible
    }

    @discardableResult
    func showNow(
        summary: MorningBriefSummary, onOpen: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void = {}, canPresent: Bool = true
    ) -> Bool {
        let shown = show(summary: summary, onOpen: onOpen, onDismiss: onDismiss, canPresent: canPresent)
        if shown { panel?.makeKeyAndOrderFront(nil) }
        return shown
    }

    func hide() {
        panel?.orderOut(nil)
        onOpen = nil
        onDismiss = nil
    }

    func windowWillClose(_ notification: Notification) {
        let callback = onDismiss
        onOpen = nil
        onDismiss = nil
        callback?()
    }

    private func open() {
        let callback = onOpen
        hide()
        callback?()
    }

    private func dismiss() {
        let callback = onDismiss
        hide()
        callback?()
    }

    private func makePanel() -> MorningBriefPanel {
        let panel = MorningBriefPanel(
            contentRect: NSRect(x: 0, y: 0, width: 390, height: 470),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.title = "Morning, bro"
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.worksWhenModal = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenNone, .ignoresCycle]
        panel.sharingType = .none
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        return panel
    }
}

private final class MorningBriefPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

private final class MorningBriefHostingView: NSHostingView<MorningBriefView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
