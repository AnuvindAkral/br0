import AppKit
import CryptoKit
import Foundation
import SwiftUI

struct MeetingPromptCandidate: Equatable, Identifiable, Sendable {
    let meeting: ScheduledMeeting
    let revision: String
    let presentationID = UUID()
    var id: String { meeting.id }

    init?(meeting: ScheduledMeeting) {
        guard !meeting.eventID.isEmpty, meeting.eventID.utf8.count <= 1_024,
              meeting.title.utf8.count <= 4_096,
              meeting.start.timeIntervalSinceReferenceDate.isFinite,
              meeting.end.timeIntervalSinceReferenceDate.isFinite,
              meeting.end > meeting.start else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(meeting) else { return nil }
        self.meeting = meeting
        revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func isCurrent(in meetings: [ScheduledMeeting], now: Date) -> Bool {
        guard now.timeIntervalSinceReferenceDate.isFinite, meeting.end > now else { return false }
        return meetings.contains { current in
            current.id == id && MeetingPromptCandidate(meeting: current)?.revision == revision
        }
    }
}

/// Presentation receipts authorize a prompt only. Recording always needs a new user action.
struct MeetingPromptSchedule: Codable {
    static let leadTime: TimeInterval = 60
    static let lateGrace: TimeInterval = 5 * 60

    private struct Receipt: Codable {
        let revision: String
        let expires: Date
        let retryAfter: Date?
    }

    private var receipts: [String: Receipt] = [:]

    func due(
        in meetings: [ScheduledMeeting], now: Date, enabled: Bool, canPresent: Bool = true
    ) -> MeetingPromptCandidate? {
        guard enabled, canPresent, now.timeIntervalSinceReferenceDate.isFinite else { return nil }
        return ScheduledMeeting.upcoming(meetings, now: now).lazy.compactMap { meeting in
            guard now >= meeting.start.addingTimeInterval(-Self.leadTime),
                  now < meeting.start.addingTimeInterval(Self.lateGrace),
                  let candidate = MeetingPromptCandidate(meeting: meeting) else { return nil }
            if let receipt = receipts[candidate.id], receipt.revision == candidate.revision {
                guard let retry = receipt.retryAfter, retry <= now else { return nil }
            }
            return candidate
        }.first
    }

    mutating func markPresented(_ candidate: MeetingPromptCandidate, now: Date) {
        store(candidate, now: now, retryAfter: nil)
    }

    mutating func snooze(_ candidate: MeetingPromptCandidate, now: Date) {
        store(candidate, now: now, retryAfter: now.addingTimeInterval(60))
    }

    private mutating func store(_ candidate: MeetingPromptCandidate, now: Date, retryAfter: Date?) {
        receipts = receipts.filter { $0.value.expires > now }
        receipts[candidate.id] = Receipt(revision: candidate.revision, expires: candidate.meeting.end,
                                          retryAfter: retryAfter)
        if receipts.count > 128 {
            let earliest = receipts.sorted { $0.value.expires < $1.value.expires }
                .prefix(receipts.count - 128).map(\.key)
            for id in earliest { receipts.removeValue(forKey: id) }
        }
    }
}

@MainActor
final class MeetingPromptController: NSObject, NSWindowDelegate {
    enum Action { case record, join, snooze, dismiss }

    private var panel: MeetingPromptPanel?
    private var candidate: MeetingPromptCandidate?
    private var onAction: (@MainActor (MeetingPromptCandidate, Action) -> Void)?
    var isVisible: Bool { panel?.isVisible == true }
    var currentCandidate: MeetingPromptCandidate? { candidate }

    @discardableResult
    func show(
        _ candidate: MeetingPromptCandidate, canRecord: Bool,
        onAction: @escaping @MainActor (MeetingPromptCandidate, Action) -> Void,
        canPresent: Bool = true
    ) -> Bool {
        guard canPresent, !isVisible, NSApp.modalWindow == nil,
              !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }),
              let screen = NSScreen.main ?? NSScreen.screens.first else { return false }
        let panel = panel ?? makePanel()
        self.panel = panel
        self.candidate = candidate
        self.onAction = onAction
        let content = NSHostingView(rootView: MeetingPromptView(
            meeting: candidate.meeting, canRecord: canRecord,
            canJoin: candidate.meeting.notchJoinLink(now: .now) != nil,
            onAction: { [weak self] in self?.respond($0) }
        ))
        content.sizingOptions = []
        content.safeAreaRegions = []
        installPanelContent(content, in: panel)
        let visible = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        panel.setContentSize(NSSize(width: max(1, min(380, visible.width)),
                                    height: max(1, min(300, visible.height - 28))))
        panel.setFrameOrigin(NSPoint(x: max(visible.minX, visible.maxX - panel.frame.width),
                                     y: max(visible.minY, visible.maxY - panel.frame.height)))
        panel.orderFront(nil)
        return panel.isVisible
    }

    func hide() {
        panel?.orderOut(nil)
        candidate = nil
        onAction = nil
    }

    func windowWillClose(_ notification: Notification) { respond(.dismiss) }

    private func respond(_ action: Action) {
        guard let candidate else { return }
        let callback = onAction
        hide()
        callback?(candidate, action)
    }

    private func makePanel() -> MeetingPromptPanel {
        let panel = MeetingPromptPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 300),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.title = "Meeting, bro"
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenNone, .ignoresCycle]
        panel.sharingType = .none
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        return panel
    }
}

private final class MeetingPromptPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct MeetingPromptView: View {
    let meeting: ScheduledMeeting
    let canRecord: Bool
    let canJoin: Bool
    let onAction: @MainActor (MeetingPromptController.Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Take notes for this meeting?").font(SaytuckTheme.heading(21))
            VStack(alignment: .leading, spacing: 5) {
                Text(meeting.title.isEmpty ? "Calendar meeting" : meeting.title)
                    .font(.system(size: 15, weight: .medium)).lineLimit(2)
                Text(meeting.start, format: .dateTime.hour().minute())
                    .font(.system(size: 13).monospacedDigit()).foregroundStyle(SaytuckTheme.secondary)
            }
            Text("Record your microphone and sound playing on this Mac. Let everyone know you’re recording.")
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !canRecord {
                Text("Open br0 to finish microphone and Mac audio setup.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Button("In 1 minute") { onAction(.snooze) }
                Spacer(minLength: 4)
                Button("Not now") { onAction(.dismiss) }.keyboardShortcut(.cancelAction)
            }
            HStack {
                if canJoin {
                    Button("Join \(meeting.provider.displayName)") { onAction(.join) }
                }
                Spacer(minLength: 4)
                Button("Record meeting") { onAction(.record) }
                    .buttonStyle(SaytuckPrimaryButton()).disabled(!canRecord)
            }
        }
        .padding(18)
        .background(SaytuckTheme.canvas)
        .foregroundStyle(SaytuckTheme.ink)
        .tint(SaytuckTheme.accent)
    }
}
