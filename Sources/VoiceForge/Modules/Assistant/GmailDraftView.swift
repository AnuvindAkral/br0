import AppKit
import SwiftUI

struct GmailDraftView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var editor: Editor

    @MainActor private final class Editor: ObservableObject {
        @Published var draft: EmailDraftHandoff
        @Published var status: String?

        init(reviewedText: String) { draft = EmailDraftHandoff(reviewedText: reviewedText) }
    }

    init(reviewedText: String) {
        _editor = StateObject(wrappedValue: Editor(reviewedText: reviewedText))
    }

    private var validationMessage: String? {
        do { _ = try editor.draft.composeURL(); return nil }
        catch { return error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Open in Gmail").font(SaytuckTheme.heading(28))
            Text("Opening Gmail sends these fields to Google in your browser. Review the signed-in account and check Gmail Drafts after the compose window loads.")
                .font(.callout).foregroundStyle(SaytuckTheme.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("To")
                    TextField("Add a recipient (optional)", text: $editor.draft.recipient)
                        .accessibilityLabel("Email recipient")
                }
                GridRow {
                    Text("Subject")
                    TextField("Subject", text: $editor.draft.subject)
                        .accessibilityLabel("Email subject")
                }
            }.textFieldStyle(.roundedBorder)
            Text("Body").font(.system(size: 14, weight: .medium))
            TextEditor(text: $editor.draft.body)
                .font(.system(size: 15)).scrollContentBackground(.hidden)
                .padding(10).frame(minHeight: 220)
                .background(SaytuckTheme.surface, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Email body")
            if let message = validationMessage {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(SaytuckTheme.secondary)
            }
            if let status = editor.status { Text(status).font(.callout).textSelection(.enabled) }
            HStack {
                Button("Close", role: .cancel) { dismiss() }
                Spacer()
                Button("Copy email") {
                    NSPasteboard.general.clearContents()
                    editor.status = NSPasteboard.general.setString(editor.draft.copyText, forType: .string)
                        ? "Email copied." : "Couldn’t copy the email. Select and copy the fields above."
                }
                Button("Open in Gmail") { openGmail() }
                    .buttonStyle(SaytuckPrimaryButton())
                    .disabled(validationMessage != nil)
            }
        }
        .padding(26).frame(minWidth: 560, idealWidth: 680, minHeight: 500)
        .background(SaytuckTheme.canvas).foregroundStyle(SaytuckTheme.ink)
        .onChange(of: editor.draft) { _, _ in editor.status = nil }
    }

    private func openGmail() {
        do {
            let url = try editor.draft.composeURL()
            editor.status = NSWorkspace.shared.open(url)
                ? "Opened Gmail compose. Check Gmail Drafts after it loads."
                : "Couldn’t open Gmail. Copy the email and paste it into Gmail."
        } catch { editor.status = error.localizedDescription }
    }
}
