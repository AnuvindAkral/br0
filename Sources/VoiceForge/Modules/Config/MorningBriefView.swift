import SwiftUI

struct MorningBriefView: View {
    let summary: MorningBriefSummary
    let onOpen: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(summary.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                .font(SaytuckTheme.heading(23))
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    calendar
                    Divider()
                    reminders
                    Divider()
                    followUps
                    Divider()
                    projects
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }

            HStack {
                Button("Dismiss", role: .cancel, action: onDismiss)
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 8)
                Button("Show in br0", action: onOpen)
                    .buttonStyle(SaytuckPrimaryButton())
            }
            .padding(16)
            .background(SaytuckTheme.surface)
        }
        .background(SaytuckTheme.canvas)
        .foregroundStyle(SaytuckTheme.ink)
        .tint(SaytuckTheme.accent)
    }

    private var calendar: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Calendar")
            if let explanation = summary.calendarState.explanation {
                sourceMessage(explanation)
            } else if summary.events.isEmpty {
                sourceMessage("No upcoming events today.")
            } else {
                ForEach(summary.events.prefix(3)) { event in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Group {
                            if event.isAllDay {
                                Text("All day")
                            } else {
                                Text(event.start, style: .time)
                            }
                        }
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(SaytuckTheme.secondary)
                            .frame(width: 68, alignment: .leading)
                        Text(event.title).font(.system(size: 14)).lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                }
                if summary.events.count > 3 {
                    sourceMessage("\(summary.events.count - 3) more in Calendar")
                }
            }
        }
    }

    private var reminders: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("br0 reminders")
            if let explanation = summary.remindersState.explanation {
                sourceMessage(explanation)
            } else if summary.reminders.isEmpty {
                sourceMessage("No br0 reminders scheduled for today.")
            } else {
                ForEach(summary.reminders.prefix(20)) { reminder in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(reminder.due, style: .time)
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(SaytuckTheme.secondary)
                            .frame(width: 68, alignment: .leading)
                        Text(reminder.title).font(.system(size: 14)).lineLimit(2)
                    }
                    .accessibilityElement(children: .combine)
                }
                if summary.reminders.count > 20 {
                    sourceMessage("\(summary.reminders.count - 20) more scheduled")
                }
            }
        }
    }

    private var followUps: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Follow-ups")
            if let explanation = summary.followUpsState.explanation {
                sourceMessage(explanation)
            } else if summary.followUps.isEmpty {
                sourceMessage("No open follow-ups saved in br0.")
            } else {
                ForEach(summary.followUps.prefix(3)) { followUp in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(followUp.task).font(.system(size: 14)).lineLimit(2)
                        Text(followUp.status == .needsReview ? "Needs review" : "Tracked")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(followUp.status == .needsReview ? SaytuckTheme.accent : SaytuckTheme.secondary)
                        if !followUp.sourceLabel.isEmpty {
                            Text(followUp.sourceLabel).font(.caption).lineLimit(1)
                                .foregroundStyle(SaytuckTheme.secondary)
                        }
                        if let deadline = followUp.deadline, !deadline.isEmpty {
                            Text("Date mentioned · \(deadline)").font(.caption).lineLimit(1)
                                .foregroundStyle(SaytuckTheme.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                remaining(summary.followUps.count)
            }
        }
    }

    private var projects: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Project checkpoints")
            if let explanation = summary.projectsState.explanation {
                sourceMessage(explanation)
            } else if summary.projects.isEmpty {
                sourceMessage("No project checkpoints saved yet.")
            } else {
                ForEach(summary.projects.prefix(3)) { project in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Text(project.nextAction).font(.system(size: 14)).lineLimit(2)
                        Text("Saved \(project.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                remaining(summary.projects.count)
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 15, weight: .medium)).accessibilityAddTraits(.isHeader)
    }

    private func sourceMessage(_ message: String) -> some View {
        Text(message).font(.callout).foregroundStyle(SaytuckTheme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func remaining(_ count: Int) -> some View {
        if count > 3 {
            Text("\(count - 3) more in br0").font(.caption).foregroundStyle(SaytuckTheme.secondary)
        }
    }
}
