import SwiftUI

struct RecentCapture: Equatable {
    enum Kind: String {
        case dictation = "Latest dictation", meeting = "Latest meeting notes"
        case note = "Personal note", sample = "Sample dictation"
    }
    let kind: Kind
    let content: String
    var copyText: String {
        if kind == .meeting, let boundary = content.range(of: "\n## Source transcript\n\n", options: .backwards) {
            return content[..<boundary.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return content
    }
    var preview: String { String(copyText.prefix(260)) }
}

struct RecallView: View {
    @ObservedObject var state: AppState
    @ObservedObject var assistant: AssistantWorkspace
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @StateObject private var box = Fields()
    @MainActor final class Fields: ObservableObject {
        @Published var query = ""
        @Published var results = Recall.Results()
        @Published var searching = false
        @Published var error: String?
        @Published var feedback: String?
    }
    private var input: String { String(box.query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Recall.inputLimit)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Find it again").font(SaytuckTheme.heading(26))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField("Search memories, notes, transcripts and saved sources", text: $box.query)
                .focused($focused).textFieldStyle(.roundedBorder).controlSize(.large)
                .accessibilityLabel("Search saved work")
            if let feedback = box.feedback { Text(feedback).foregroundStyle(SaytuckTheme.companionSignal) }
            if let error = box.error { Text(error).foregroundStyle(SaytuckTheme.accent) }
            if input.isEmpty {
                Text("Try a name, a deadline or a phrase you remember. Search stays on this Mac.")
            } else if box.searching {
                ProgressView("Searching on this Mac…").controlSize(.small)
            } else if box.results.matches.isEmpty {
                Text("No matching passages. Try fewer words or open History.")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(box.results.matches) { match in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(match.citation).font(.system(size: 13, weight: .medium))
                                .foregroundStyle(SaytuckTheme.companionSignal)
                            Text(match.passage).font(.system(size: 15)).lineSpacing(3).textSelection(.enabled)
                            HStack {
                                Button("Copy") { state.copyText(match.passage); box.feedback = state.status }
                                if assistant.attachedContext == nil {
                                    Button("Use in Talk") {
                                        guard !assistant.isReplying, assistant.attachedContext == nil else { return }
                                        assistant.attach(label: match.citation, text: match.passage)
                                        dismiss()
                                        state.requestCompanion(.talk)
                                    }.disabled(assistant.isReplying)
                                } else if assistant.attachedContext?.comparison == nil {
                                    Button("Compare with selected source") {
                                        if assistant.compareSource(label: match.citation, text: match.passage) {
                                            dismiss()
                                            state.requestCompanion(.talk)
                                        } else { box.feedback = assistant.error }
                                    }.disabled(assistant.isReplying)
                                } else { Text("Two sources already attached").font(.caption) }
                            }
                            Divider()
                        }
                    }
                }
            }
            if box.results.incomplete { Text("Some history was too large or unavailable. Open History for older files.").font(.caption) }
        }
        .frame(width: 484, height: 436, alignment: .topLeading)
        .padding(24).background(SaytuckTheme.canvas).foregroundStyle(SaytuckTheme.ink)
        .onAppear { focused = true }
        .task(id: input) {
            let term = input
            box.error = nil
            box.feedback = nil
            box.results = .init()
            box.searching = !term.isEmpty
            guard box.searching else { return }
            do {
                try await Task.sleep(for: .milliseconds(220))
                let memories = try? PersonalMemoryStore().load()
                let search = Recall(root: LocalStore.shared.root)
                let worker = Task.detached(priority: .userInitiated) {
                    try search.search(term, memories: memories ?? [])
                }
                let matches = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                box.results = matches
                if memories == nil { box.error = "Couldn’t read personal memory." }
            } catch is CancellationError { return }
            catch { if !Task.isCancelled { box.error = "Couldn’t search your saved work." } }
            if !Task.isCancelled { box.searching = false }
        }
    }
}
