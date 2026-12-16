import SwiftUI

@MainActor
struct PersonalMemoryView: View {
    let onUse: @MainActor (PersonalMemory) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: PersonalMemoryEditor

    init(store: PersonalMemoryStore = PersonalMemoryStore(), onUse: @escaping @MainActor (PersonalMemory) -> Void) {
        self.onUse = onUse
        _model = StateObject(wrappedValue: PersonalMemoryEditor(store: store))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Personal memory").font(SaytuckTheme.heading(24))
                Spacer()
                Button("Done") {
                    if model.hasEdits { model.requestClose() } else { dismiss() }
                }
            }
            Text("Keep answers and details you want to reuse. They stay on this Mac until you choose to share them.")
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = model.error {
                Text(error).font(.callout).foregroundStyle(SaytuckTheme.accent).textSelection(.enabled)
            }
            if model.loaded {
                HStack {
                    TextField("Search personal memory", text: $model.query)
                        .accessibilityLabel("Search personal memory")
                    Button { model.requestSelection(nil) } label: {
                        Label("New", systemImage: "plus")
                    }.disabled(model.entries.count >= PersonalMemoryStore.limit)
                }
                memoryList
                editor
            } else {
                Button("Try again", action: model.load)
            }
        }
        .padding(22).frame(minWidth: 390, idealWidth: 510)
        .background(SaytuckTheme.canvas).foregroundStyle(SaytuckTheme.ink)
        .textFieldStyle(.roundedBorder)
        .onAppear { if !model.loaded { model.load() } }
        .interactiveDismissDisabled(model.hasEdits)
        .alert("Discard changes?", isPresented: $model.confirmDiscard) {
            Button("Keep editing", role: .cancel) { model.cancelPending() }
            Button("Discard changes", role: .destructive) {
                if model.discardAndContinue() { dismiss() }
            }
        } message: { Text("These edits haven’t been kept in personal memory.") }
        .confirmationDialog("Delete this memory?", isPresented: $model.confirmDelete, titleVisibility: .visible) {
            Button("Delete memory", role: .destructive, action: model.delete)
        } message: { Text("This saved memory will be removed from this Mac.") }
    }

    private var memoryList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(model.entries.count) of \(PersonalMemoryStore.limit) kept")
                .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    if model.matches.isEmpty {
                        Text(model.entries.isEmpty ? "No personal memories yet." : "No matching memories.")
                            .font(.callout).foregroundStyle(SaytuckTheme.secondary).padding(.vertical, 14)
                    }
                    ForEach(model.matches) { memory in
                        let selected = model.saved?.id == memory.id
                        Button { model.requestSelection(memory) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(memory.text).font(.system(size: 14)).lineLimit(2)
                                Text(memory.sourceLabel).font(.caption).foregroundStyle(SaytuckTheme.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                            .background(selected ? SaytuckTheme.source : SaytuckTheme.surface,
                                        in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }.frame(height: 150)
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.saved == nil ? "What should br0 remember?" : "Edit this memory")
                .font(.callout.weight(.medium))
            TextEditor(text: $model.text).font(.system(size: 15))
                .frame(height: 105).scrollContentBackground(.hidden)
                .padding(8).background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityLabel("Memory text")
            Text("\(model.text.count) / \(PersonalMemoryStore.textLimit) characters")
                .font(.caption).foregroundStyle(model.text.count > PersonalMemoryStore.textLimit ? SaytuckTheme.accent : SaytuckTheme.secondary)
            if let saved = model.saved {
                Text("Source: \(saved.sourceLabel)").font(.caption).textSelection(.enabled)
                Text("Kept \(saved.createdAt.formatted(date: .abbreviated, time: .shortened)) · Updated \(saved.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            } else {
                TextField("Source, such as Written by me", text: $model.sourceLabel)
                    .accessibilityLabel("Memory source")
                if model.sourceLabel.count > PersonalMemoryStore.sourceLabelLimit {
                    Text("Use a one-line source of up to 160 characters.").font(.caption).foregroundStyle(SaytuckTheme.accent)
                }
            }
            HStack(spacing: 10) {
                if model.saved != nil && !model.hasEdits {
                    Button("Copy text") { model.copySavedText() }
                        .buttonStyle(SaytuckPrimaryButton())
                        .help("Copy this saved text to this Mac’s clipboard")
                } else {
                    Button(model.saved == nil ? "Keep" : "Keep changes", action: model.keep)
                        .buttonStyle(SaytuckPrimaryButton()).disabled(!model.canKeep)
                }
                if let saved = model.saved {
                    Button("Use in Talk") { onUse(saved) }.buttonStyle(.bordered).disabled(model.hasEdits)
                    Spacer(minLength: 0)
                    Button { model.confirmDelete = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Delete memory").help("Delete memory").disabled(model.hasEdits)
                }
            }
            if model.saved != nil {
                Text(model.didCopy && !model.hasEdits ? "Copied. Paste it into the field you choose." : "Use in Talk attaches this memory to your next question.")
                    .font(.caption).foregroundStyle(SaytuckTheme.secondary)
            }
        }
    }
}

@MainActor
final class PersonalMemoryEditor: ObservableObject {
    @Published private(set) var entries: [PersonalMemory] = []
    @Published private(set) var saved: PersonalMemory?
    @Published private(set) var loaded = false
    @Published private(set) var error: String?
    @Published private(set) var didCopy = false
    @Published var text = ""
    @Published var sourceLabel = "Written by me"
    @Published var query = ""
    @Published var confirmDiscard = false
    @Published var confirmDelete = false
    private let store: PersonalMemoryStore
    private var pending: PersonalMemory?
    private var closeAfterDiscard = false

    init(store: PersonalMemoryStore) { self.store = store }

    var matches: [PersonalMemory] {
        let terms = query.prefix(1_000).split(whereSeparator: \.isWhitespace).map(String.init)
        return entries.filter { item in
            terms.allSatisfy { (item.text + " " + item.sourceLabel).range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    var hasEdits: Bool {
        if let saved { return text != saved.text }
        return !text.isEmpty || sourceLabel != "Written by me"
    }

    var canKeep: Bool {
        loaded && hasEdits && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.count <= PersonalMemoryStore.textLimit
            && !sourceLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && sourceLabel.count <= PersonalMemoryStore.sourceLabelLimit
            && sourceLabel.rangeOfCharacter(from: .newlines) == nil
            && (saved != nil || entries.count < PersonalMemoryStore.limit)
    }

    func load() {
        do {
            entries = try store.load()
            loaded = true
            select(nil)
        } catch {
            loaded = false
            self.error = "Personal memory couldn’t be opened. Your saved file hasn’t been changed."
        }
    }

    func requestSelection(_ memory: PersonalMemory?) {
        guard saved?.id != memory?.id || memory == nil else { return }
        if hasEdits {
            pending = memory
            closeAfterDiscard = false
            confirmDiscard = true
        } else { select(memory) }
    }

    func requestClose() { closeAfterDiscard = true; confirmDiscard = true }
    func cancelPending() { closeAfterDiscard = false; pending = nil }

    func discardAndContinue() -> Bool {
        let close = closeAfterDiscard
        select(pending)
        cancelPending()
        return close
    }

    private func select(_ memory: PersonalMemory?) {
        didCopy = false
        saved = memory
        text = memory?.text ?? ""
        sourceLabel = memory?.sourceLabel ?? "Written by me"
        error = nil
    }

    func copySavedText(to pasteboard: any TextClipboard = NSPasteboard.general) {
        didCopy = false
        guard loaded, let saved, !hasEdits else { return }
        let item = NSPasteboardItem()
        guard item.setString(saved.text, forType: .string),
              let snapshot = ClipboardSnapshot(pasteboard),
              loaded, self.saved == saved, !hasEdits,
              let result = snapshot.replace(with: item), result.written,
              let items = pasteboard.pasteboardItems, items.count == 1,
              items.first?.string(forType: .string) == saved.text,
              pasteboard.changeCount == result.revision else {
            error = "Couldn’t copy this memory. Try again."
            return
        }
        didCopy = true
        error = nil
    }

    func keep() {
        do {
            let memory = try store.save(text: text, sourceLabel: sourceLabel, replacing: saved)
            entries.removeAll { $0.id == memory.id }
            entries.insert(memory, at: 0)
            select(memory)
        } catch {
            self.error = (error as? PersonalMemoryStore.StoreError)?.localizedDescription
                ?? "This memory couldn’t be kept. Your edits are still here."
        }
    }

    func delete() {
        guard let saved else { return }
        do {
            try store.delete(saved)
            entries.removeAll { $0.id == saved.id }
            select(nil)
        } catch {
            self.error = (error as? PersonalMemoryStore.StoreError)?.localizedDescription
                ?? "This memory couldn’t be deleted. Try again."
        }
    }
}
