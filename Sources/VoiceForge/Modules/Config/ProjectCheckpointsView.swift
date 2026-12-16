import SwiftUI

struct ProjectCheckpointsView: View {
    let onAsk: @MainActor (String, String) -> Void

    @StateObject private var model = ProjectCheckpointsModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Save where you left off and what you’ll do next.")
                .foregroundStyle(SaytuckTheme.secondary)

            if let error = model.error {
                Text(error).font(.callout).foregroundStyle(SaytuckTheme.accent)
                    .textSelection(.enabled)
            }

            if model.loaded {
                if model.checkpoints.isEmpty && model.saved == nil {
                    Text("No saved checkpoints yet.").font(.callout).foregroundStyle(SaytuckTheme.secondary)
                }

                HStack(alignment: .top, spacing: 16) {
                    if !model.checkpoints.isEmpty { projectList }
                    editor
                }
            } else if model.error != nil {
                Button("Try again", action: model.load).buttonStyle(.bordered)
            }
        }
        .onAppear(perform: model.load)
        .alert("Discard edits?", isPresented: $model.discardEdits) {
            Button("Keep editing", role: .cancel) {}
            Button("Discard edits", role: .destructive, action: model.discardAndSwitch)
        } message: {
            Text("The changes to this checkpoint haven’t been saved.")
        }
        .confirmationDialog("Delete this checkpoint?", isPresented: $model.confirmDelete, titleVisibility: .visible) {
            Button("Delete checkpoint", role: .destructive, action: model.delete)
        } message: {
            Text("The saved checkpoint for this project will be removed from this Mac.")
        }
    }

    private var projectList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                model.requestSelection(nil)
            } label: {
                Label("New project", systemImage: "plus")
            }
            .buttonStyle(.bordered)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(model.checkpoints) { item in
                        let selected = item.id == model.saved?.id
                        Button {
                            if !selected { model.requestSelection(item) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name).font(.callout.weight(.medium)).lineLimit(2)
                                Text(item.updatedAt, format: .dateTime.month(.abbreviated).day())
                                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .foregroundStyle(selected ? SaytuckTheme.accent : SaytuckTheme.ink)
                            .background(selected ? SaytuckTheme.surface : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .frame(height: min(280, CGFloat(model.checkpoints.count) * 69))
        }
        .frame(width: 136)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Saved projects")
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let saved = model.saved {
                Text("Saved \(saved.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
            Text("Project name").font(.callout.weight(.medium)).accessibilityHidden(true)
            TextField("Project name", text: $model.draft.name)

            Text("Where I left off").font(.callout.weight(.medium)).accessibilityHidden(true)
            TextField("Where I left off", text: $model.draft.leftOff, axis: .vertical)
                .lineLimit(3...6)

            Text("Next action").font(.callout.weight(.medium)).accessibilityHidden(true)
            TextField("Next action", text: $model.draft.nextAction, axis: .vertical)
                .lineLimit(2...5)

            if model.exceedsLimits {
                Text("Use up to 100 characters for the name and 2,500 for each note.")
                    .font(.caption).foregroundStyle(SaytuckTheme.accent)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    saveButton
                    askButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    saveButton
                    askButton
                }
            }
            if model.saved != nil {
                Button("Delete checkpoint", role: .destructive) { model.confirmDelete = true }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .disabled(model.hasEdits)
            }
        }
        .textFieldStyle(.roundedBorder)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private var saveButton: some View {
        Button("Save checkpoint", action: model.save)
            .buttonStyle(SaytuckPrimaryButton())
            .disabled(!model.canSave)
            .keyboardShortcut("s", modifiers: .command)
    }

    @ViewBuilder private var askButton: some View {
        if let saved = model.saved {
            Button("Use in Ask") {
                onAsk(saved.name, saved.sourceText)
            }
            .buttonStyle(.bordered)
            .disabled(model.hasEdits)
            .help("Attach the saved checkpoint to a question")
        }
    }

}

@MainActor
private final class ProjectCheckpointsModel: ObservableObject {
    @Published private(set) var checkpoints: [ProjectCheckpoint] = []
    @Published private(set) var saved: ProjectCheckpoint?
    @Published private(set) var loaded = false
    @Published private(set) var error: String?
    @Published var draft = ProjectCheckpointsModel.blankCheckpoint()
    @Published var discardEdits = false
    @Published var confirmDelete = false

    private let store = ProjectCheckpointStore(root: LocalStore.shared.root)
    private var pendingSelection: ProjectCheckpoint?

    var hasEdits: Bool {
        if let saved { return saved != draft }
        return !draft.name.isEmpty || !draft.leftOff.isEmpty || !draft.nextAction.isEmpty
    }

    var exceedsLimits: Bool {
        draft.name.count > ProjectCheckpointStore.nameLimit ||
        draft.leftOff.count > ProjectCheckpointStore.noteLimit ||
        draft.nextAction.count > ProjectCheckpointStore.noteLimit
    }

    var canSave: Bool {
        hasEdits && !exceedsLimits && [draft.name, draft.leftOff, draft.nextAction]
            .allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    func load() {
        do {
            checkpoints = try store.load()
            loaded = true
            select(checkpoints.first)
        } catch {
            loaded = false
            self.error = "Projects couldn’t be opened. Try again."
        }
    }

    func requestSelection(_ checkpoint: ProjectCheckpoint?) {
        if hasEdits {
            pendingSelection = checkpoint
            discardEdits = true
        } else {
            select(checkpoint)
        }
    }

    func discardAndSwitch() {
        select(pendingSelection)
        pendingSelection = nil
    }

    private func select(_ checkpoint: ProjectCheckpoint?) {
        saved = checkpoint
        draft = checkpoint ?? Self.blankCheckpoint()
        error = nil
    }

    func save() {
        let id = draft.id
        do {
            checkpoints = try store.save(draft, replacing: saved)
            select(checkpoints.first(where: { $0.id == id }))
        } catch let error as ProjectCheckpointStore.StoreError {
            self.error = error.localizedDescription
        } catch {
            self.error = "The checkpoint couldn’t be saved. Your edits are still here."
        }
    }

    func delete() {
        guard let saved else { return }
        do {
            checkpoints = try store.delete(saved)
            select(checkpoints.first)
        } catch let error as ProjectCheckpointStore.StoreError {
            self.error = error.localizedDescription
        } catch {
            self.error = "The checkpoint couldn’t be deleted. Try again."
        }
    }

    private static func blankCheckpoint() -> ProjectCheckpoint {
        ProjectCheckpoint(id: UUID(), name: "", leftOff: "", nextAction: "", updatedAt: .distantPast)
    }
}
