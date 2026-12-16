import ApplicationServices
import Foundation
import Testing
@testable import VoiceForge

@Suite struct MessagingReaderTests {
    private func box(_ y: CGFloat) -> CGRect {
        CGRect(x: 0.1, y: y, width: 0.5, height: 0.05)
    }

    @Test func mergeKeepsOcrGeometryAndAppendsOnlyNewAccessibilityLines() {
        let ocr = GuideSource(
            label: "WhatsApp · Priya",
            text: "Priya\nlook",
            windowID: 7, windowProcessID: 9, capturedWindow: true,
            lines: [
                GuideLine(text: "Priya", boundingBox: box(0.90), source: .ocr),
                GuideLine(text: "look", boundingBox: box(0.80), source: .ocr),
            ],
            windowTitle: "WhatsApp"
        )
        let ax = [
            GuideLine(text: "Priya", boundingBox: nil, source: .ax),
            GuideLine(text: "ok", boundingBox: nil, source: .ax),
        ]
        let merged = MessagingReader.merge(ocr: ocr, ax: ax, limit: 6_000)
        #expect(merged.lines.map(\.text) == ["Priya", "look", "ok"])
        #expect(merged.lines[0].boundingBox == box(0.90))
        #expect(merged.lines[2].source == .ax)
        #expect(merged.text == "Priya\nlook\nok")
        #expect(merged.coverage?.contains("Read 2 lines") == true)
        #expect(merged.coverage?.contains("Added 1 accessibility text line") == true)
    }

    @Test func mergeStatesWhenNoAccessibilitySupplementIsAvailable() {
        let ocr = GuideSource(label: "Chosen", text: "Only OCR",
                              lines: [GuideLine(text: "Only OCR", boundingBox: box(0.5), source: .ocr)])
        let merged = MessagingReader.merge(ocr: ocr, ax: [], limit: 6_000)
        #expect(merged.text == "Only OCR")
        #expect(merged.coverage?.contains("No accessibility text supplement") == true)
    }

    @Test func mergeBoundsTheExcerptAndKeepsLineIndicesAligned() {
        let ocr = GuideSource(
            label: "Window", text: "Priya\nFriday works?",
            lines: [
                GuideLine(text: "Priya", boundingBox: box(0.9), source: .ocr),
                GuideLine(text: "Friday works?", boundingBox: box(0.8), source: .ocr),
            ]
        )
        let ax = [GuideLine(text: "Monday at 10", boundingBox: nil, source: .ax)]
        let merged = MessagingReader.merge(ocr: ocr, ax: ax, limit: 20)
        #expect(merged.text == "Priya\nFriday works?")
        #expect(merged.text.count <= 20)
        #expect(merged.lines.map(\.text) == ["Priya", "Friday works?"])
    }

    @Test func headerPrefersTopVisibleOcrLineOverGenericWindowTitle() {
        let lines = [
            GuideLine(text: "Friday plans", boundingBox: box(0.60), source: .ocr),
            GuideLine(text: "Priya", boundingBox: box(0.90), source: .ocr),
        ]
        #expect(MessagingReader.headerText(windowTitle: "WhatsApp", lines: lines) == "Priya")
    }

    @Test func headerDoesNotGuessFromLowerRowsOrGenericTitles() {
        let lines = [
            GuideLine(text: "WhatsApp", boundingBox: box(0.94), source: .ocr),
            GuideLine(text: "Priya", boundingBox: box(0.80), source: .ocr),
        ]
        #expect(MessagingReader.headerText(windowTitle: "WhatsApp", lines: lines) == nil)
        #expect(MessagingReader.headerText(windowTitle: "Messages", lines: []) == nil)
        #expect(MessagingReader.headerText(windowTitle: nil, lines: []) == nil)
        #expect(MessagingReader.headerText(windowTitle: "WhatsApp", lines: [
            GuideLine(text: "https://example.com", boundingBox: box(0.93), source: .ocr),
        ]) == nil)
    }

    @Test func headerRejectsLongControlLikeOrCrowdedText() {
        let lines = [
            GuideLine(text: "one two three four five six seven", boundingBox: box(0.95), source: .ocr),
        ]
        #expect(MessagingReader.headerText(windowTitle: "WhatsApp", lines: lines) == nil)
        #expect(MessagingReader.headerText(windowTitle: String(repeating: "a", count: 61), lines: []) == nil)
        #expect(MessagingReader.headerText(windowTitle: "Priya: online", lines: []) == nil)
        #expect(MessagingReader.headerText(windowTitle: "Priya • online", lines: []) == "Priya • online")
    }

    @Test func headerFallsBackToFirstNamedSegmentOfWindowTitle() {
        #expect(MessagingReader.headerText(windowTitle: "Priya - WhatsApp - Google Chrome", lines: []) == "Priya")
        #expect(MessagingReader.headerText(windowTitle: "Priya Sharma | Messages", lines: []) == "Priya Sharma")
        #expect(MessagingReader.headerText(windowTitle: "Priya", lines: [
            GuideLine(text: "ignored AX", boundingBox: nil, source: .ax),
        ]) == "Priya")
    }
}

@Suite struct MessagingDraftRequestTests {
    @Test func draftRequestCarriesAcceptedDraftOnlyAsLabelledReference() throws {
        let request = try #require(GuideRequest(
            purpose: .draft, goal: "Reply to Priya about Friday", viewpoint: "", label: "WhatsApp · Priya",
            excerpt: "Priya: Friday works?", priorStep: nil, coverage: "Read 1 line.",
            acceptedDraftContext: "Monday works for me."
        ))
        #expect(request.acceptedDraftContext == "Monday works for me.")
        #expect(request.citedLines(in: "Answer [L1]") == [])
        #expect(request.messages.contains { message in
            message.content.contains("selected_source")
                && message.content.contains("Previously accepted draft")
                && message.content.contains("Monday works for me.")
        })
        let last = try #require(request.messages.last)
        #expect(!last.content.contains("Monday works for me."))
        #expect(last.content.contains("Reply to Priya about Friday"))
    }

    @Test func draftRequestNeedsAGoalAndClipsContext() throws {
        #expect(GuideRequest(purpose: .draft, goal: "  ", viewpoint: "", label: "Window",
                             excerpt: "Priya: Friday works?", priorStep: nil) == nil)
        let long = String(repeating: "x", count: 1_600)
        let request = try #require(GuideRequest(
            purpose: .draft, goal: "Reply", viewpoint: "", label: "Window",
            excerpt: "Excerpt", priorStep: nil, acceptedDraftContext: long
        ))
        #expect(request.acceptedDraftContext?.count == 1_500)
        let empty = try #require(GuideRequest(
            purpose: .draft, goal: "Reply", viewpoint: "", label: "Window",
            excerpt: "Excerpt", priorStep: nil, acceptedDraftContext: "   "
        ))
        #expect(empty.acceptedDraftContext == nil)
    }
}

@Suite struct MessagingInsertPolicyTests {
    @Test func insertNeedsConfirmedRecipientMatchingHeaderAndDraft() {
        #expect(MessagingInsertPolicy.gate(draft: "Hi", confirmedRecipient: "Priya", hasWindow: true,
                                           revalidation: .matches) == .allowed)
        #expect(MessagingInsertPolicy.gate(draft: "   ", confirmedRecipient: "Priya", hasWindow: true,
                                           revalidation: .matches) == .noDraft)
        #expect(MessagingInsertPolicy.gate(draft: "Hi", confirmedRecipient: nil, hasWindow: true,
                                           revalidation: .matches) == .recipientUnconfirmed)
        #expect(MessagingInsertPolicy.gate(draft: "Hi", confirmedRecipient: "Priya", hasWindow: false,
                                           revalidation: .matches) == .noWindow)
        #expect(MessagingInsertPolicy.gate(draft: "Hi", confirmedRecipient: "Priya", hasWindow: true,
                                           revalidation: .mismatch(read: "Rohan")) == .recipientMismatch(read: "Rohan"))
        #expect(MessagingInsertPolicy.gate(draft: "Hi", confirmedRecipient: "Priya", hasWindow: true,
                                           revalidation: .unreadable) == .headerUnreadable)
        #expect(MessagingInsertPolicy.gate(draft: "Hi", confirmedRecipient: "Priya", hasWindow: true,
                                           revalidation: nil) == .headerUnreadable)
    }

    @Test func mismatchAndUnreadableUseTheSectionFourCopy() {
        let mismatch = MessagingInsertGate.recipientMismatch(read: "Rohan")
        #expect(mismatch == .recipientMismatch(read: "Rohan"))
        #expect(mismatch.refusalCopy(confirmed: "Priya") == PersonResolver.refusalCopy(confirmed: "Priya", read: "Rohan"))
        #expect(MessagingInsertGate.headerUnreadable.refusalCopy(confirmed: "Priya") == PersonResolver.unreadableCopy(confirmed: "Priya"))
        #expect(MessagingInsertGate.allowed.refusalCopy(confirmed: "Priya") == nil)
    }
}

@Suite @MainActor struct MessagingWorkspaceStyleTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "br0.MessagingWorkspace.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test func acceptanceFeedsStyleOnlyWhenLearningIsOnAndPersists() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = AssistantArchive(directory: directory.appendingPathComponent("Assistant"))
        let library = KnowledgeLibrary(root: directory.appendingPathComponent("Library"))
        let workspace = AssistantWorkspace(defaults: defaults, archive: archive, library: library)

        workspace.learnFromEdits = false
        workspace.recordMessagingAcceptance(text: "ok", languageTag: .english, confirmedPerson: "Priya")
        #expect(workspace.messagingGuidance(for: "Priya").isEmpty)

        workspace.learnFromEdits = true
        workspace.recordMessagingAcceptance(text: "ok", languageTag: .english, confirmedPerson: "Priya")
        workspace.recordMessagingAcceptance(text: "sure", languageTag: .english, confirmedPerson: "Priya")
        #expect(workspace.messagingGuidance(for: "Priya").contains("Prefer short drafts."))
        #expect(workspace.messagingWritingPreferences(for: "Priya").contains("Prefer short drafts."))

        workspace.recordMessagingAcceptance(text: "done", languageTag: .english, confirmedPerson: "Priya")
        workspace.resetMessagingStyle(for: "Priya")
        #expect(workspace.messagingGuidance(for: "Priya").contains("Prefer short drafts."))

        let reopened = AssistantWorkspace(defaults: defaults, archive: archive, library: library)
        #expect(reopened.messagingGuidance(for: nil).contains("Prefer short drafts."))

        reopened.learnFromEdits = false
        let before = reopened.messagingGuidance(for: nil)
        reopened.recordMessagingAcceptance(text: "Later", languageTag: .english, confirmedPerson: "Priya")
        #expect(reopened.messagingGuidance(for: nil) == before)
    }
}
