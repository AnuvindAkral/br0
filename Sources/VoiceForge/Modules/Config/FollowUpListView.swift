import SwiftUI

struct FollowUpListView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case needsReview = "Needs review", tracked = "Tracked", completed = "Completed"
        var id: Self { self }
        var state: ActionRecord.State {
            switch self {
            case .needsReview: .identified
            case .tracked: .tracked
            case .completed: .done
            }
        }
        var emptyTitle: String {
            switch self {
            case .needsReview: "No follow-ups to review"
            case .tracked: "No tracked follow-ups"
            case .completed: "No completed follow-ups"
            }
        }
        var emptyDetail: String {
            switch self {
            case .needsReview: "Candidates from saved meetings will appear here."
            case .tracked: "Compare a candidate with its source, then choose Track."
            case .completed: "Mark a tracked follow-up done to keep it here."
            }
        }
    }

    @ObservedObject var state: AppState
    @ObservedObject var assistant: AssistantWorkspace
    @StateObject private var entry = Entry()
    @MainActor final class Entry: ObservableObject {
        @Published var text = ""
        @Published var error: String?
    }
    @Binding var filter: Filter
    @Binding var selection: String?
    let draft: (ActionRecord) -> Void
    let openMeeting: (URL) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var records: [ActionRecord] { state.followUps.filter { $0.state == filter.state } }
    private var selected: ActionRecord? { records.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                TextField("Follow up with someone or add a task", text: $entry.text)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .onSubmit { addTask() }.onChange(of: entry.text) { _, _ in entry.error = nil }
                Button("Track") { addTask() }
                    .disabled(entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = entry.error { Text(error).font(.callout).foregroundStyle(SaytuckTheme.accent) }
            Picker("Follow-up status", selection: $filter) {
                ForEach(Filter.allCases) { item in
                    Text("\(item.rawValue) (\(state.followUps.filter { $0.state == item.state }.count))").tag(item)
                }
            }.pickerStyle(.segmented)

            if records.isEmpty {
                emptyState
            } else {
                ViewThatFits(in: .horizontal) {
                    GeometryReader { geometry in
                        HStack(alignment: .top, spacing: 22) {
                            followUpList
                                .frame(width: (geometry.size.width - 22) * 0.42)
                            ScrollView {
                                selectedInspector
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.trailing, 4)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            .accessibilityLabel("Follow-up review")
                        }
                    }
                    // The workspace scrolls vertically. A bounded split keeps
                    // GeometryReader from collapsing in that unbounded axis.
                    .frame(minWidth: 680, maxWidth: .infinity,
                           minHeight: 420, idealHeight: 460, maxHeight: 460)

                    VStack(alignment: .leading, spacing: 22) {
                        followUpList
                            .frame(height: min(244, max(112, CGFloat(records.count) * 62)))
                        selectedInspector
                    }
                }
            }
        }
        .tint(SaytuckTheme.accent)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection)
        .onAppear { reconcileSelection() }
        .onChange(of: assistant.dataResetID) { _, _ in entry.text = ""; entry.error = nil }
        .onChange(of: filter) { _, _ in reconcileSelection() }
        .onChange(of: state.followUps.map { "\($0.id)|\($0.status ?? "")" }) { _, _ in reconcileSelection() }
    }

    private func addTask() {
        guard !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            let id = try SQLiteStore.shared.trackPersonalTask(entry.text)
            entry.text = ""
            state.refreshHistory()
            filter = .tracked
            selection = id
        } catch { entry.error = entry.text.count > 500 ? "Keep this under 501 characters." : "Couldn’t save your task. Try again." }
    }

    private var emptyState: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: filter == .completed ? "checkmark.circle" : "checklist")
                .font(.system(size: 23, weight: .regular))
                .foregroundStyle(SaytuckTheme.companionSignal)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(filter.emptyTitle).font(.system(size: 16, weight: .medium))
                Text(filter.emptyDetail).font(.callout).foregroundStyle(SaytuckTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var followUpList: some View {
        List(selection: $selection) {
            ForEach(records) { record in
                VStack(alignment: .leading, spacing: 5) {
                    Text(record.task).font(.system(size: 14, weight: .medium)).lineLimit(2)
                    if let deadline = detail(record.deadline) {
                        Text("Mentioned deadline: \(deadline)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 7)
                .tag(record.id)
                .accessibilityElement(children: .combine)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .foregroundStyle(.primary)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("\(filter.rawValue) follow-ups")
    }

    @ViewBuilder private var selectedInspector: some View {
        if let selected {
            inspector(selected).id(selected.id).transition(.opacity)
        } else {
            Text("Select a follow-up to review its source.")
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                .padding(.vertical, 12)
        }
    }

    private func inspector(_ record: ActionRecord) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(record.task).font(.system(size: 18, weight: .medium))
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                if let owner = detail(record.owner) { LabeledContent("Mentioned owner", value: owner) }
                if let deadline = detail(record.deadline) { LabeledContent("Mentioned deadline", value: deadline) }
            }.font(.callout).foregroundStyle(SaytuckTheme.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Label(record.meetingId == nil ? "Your note" : "Source excerpt", systemImage: "text.quote").font(.callout.weight(.medium))
                if let evidence = sourceExcerpt(record) {
                    Text(evidence).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                } else {
                    Text("No source excerpt was saved for this candidate.")
                        .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                }
                if let source = meetingURL(for: record) {
                    Button { openMeeting(source) } label: {
                        Label("Open meeting notes", systemImage: "doc.text")
                    }.buttonStyle(.link)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(SaytuckTheme.source, in: RoundedRectangle(cornerRadius: 12))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { actions(record) }
                VStack(alignment: .leading, spacing: 12) { actions(record) }
            }
            if sourceExcerpt(record) != nil {
                Text("Draft in Talk with \(assistant.configuration.provider.label) · \(assistant.providerSummary)")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            } else {
                Text("A source excerpt is needed to prepare a draft.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
        }
    }

    @ViewBuilder private func actions(_ record: ActionRecord) -> some View {
        switch record.state {
        case .identified:
            Button { state.setFollowUp(record, status: .tracked) } label: {
                Label("Track", systemImage: "pin")
            }.buttonStyle(SaytuckPrimaryButton())
        case .tracked:
            Button { state.setFollowUp(record, status: .done) } label: {
                Label("Mark done", systemImage: "checkmark")
            }.buttonStyle(SaytuckPrimaryButton())
        case .done:
            Button { state.setFollowUp(record, status: .tracked) } label: {
                Label("Reopen", systemImage: "arrow.uturn.backward")
            }.buttonStyle(SaytuckPrimaryButton())
        }
        Button { draft(record) } label: { Label("Draft in Talk", systemImage: "square.and.pencil") }
            .controlSize(.large).disabled(assistant.isReplying || sourceExcerpt(record) == nil)
        if record.state != .done {
            Menu {
                Button("Remind me in an hour") {
                    state.scheduleReminder(for: ActionItem(id: UUID(uuidString: record.id) ?? UUID(),
                        task: record.task, owner: record.owner ?? "Not specified",
                        deadline: record.deadline ?? "Not specified", evidence: record.evidence ?? "",
                        status: record.status ?? "identified"))
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 20, height: 20)
            }.menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel("More follow-up actions")
        }
    }

    private func meetingURL(for record: ActionRecord) -> URL? {
        guard let id = record.meetingId else { return nil }
        return state.history.first { $0.lastPathComponent == "meeting-\(id).md" }
    }

    private func detail(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
              value.caseInsensitiveCompare("Not specified") != .orderedSame else { return nil }
        return value
    }

    private func sourceExcerpt(_ record: ActionRecord) -> String? {
        guard let text = record.evidence?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    private func reconcileSelection() {
        if !records.contains(where: { $0.id == selection }) { selection = records.first?.id }
    }
}
