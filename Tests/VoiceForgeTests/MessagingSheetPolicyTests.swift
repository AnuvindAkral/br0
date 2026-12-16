import Foundation
import Testing
@testable import VoiceForge

@Suite struct MessagingLocalGuardTests {
    @Test func allowsOnDeviceAndLoopbackOnly() {
        #expect(MessagingLocalGuard.refusal(for: AssistantConfiguration(provider: .apple)) == nil)
        #expect(MessagingLocalGuard.refusal(for: AssistantConfiguration(provider: .ollama)) == nil)
        #expect(MessagingLocalGuard.refusal(for: AssistantConfiguration(provider: .compatible,
            baseURL: "http://127.0.0.1:1234/v1", model: "local")) == nil)
        #expect(MessagingLocalGuard.refusal(for: AssistantConfiguration(provider: .compatible,
            baseURL: "http://127.0.0.1:1234/v1", model: "qwen:cloud")) == MessagingLocalGuard.refusalCopy)
        #expect(MessagingLocalGuard.refusal(for: AssistantConfiguration(provider: .compatible,
            baseURL: "https://example.com/v1", model: "x")) == MessagingLocalGuard.refusalCopy)
        #expect(MessagingLocalGuard.refusal(for: AssistantConfiguration(provider: .gemini, model: "gemini")) == MessagingLocalGuard.refusalCopy)
        #expect(MessagingLocalGuard.refusal(for: AssistantConfiguration(provider: .openRouter, model: "m")) == MessagingLocalGuard.refusalCopy)
        #expect(MessagingLocalGuard.refusalCopy.contains("on this Mac"))
        #expect(MessagingLocalGuard.refusalCopy.contains("Ask another AI"))
    }

    @Test func destinationNamesLoopbackAndOnDevice() {
        #expect(MessagingLocalGuard.destination(for: AssistantConfiguration(provider: .apple)) == "Apple Intelligence · On this Mac")
        let loopback = MessagingLocalGuard.destination(for: AssistantConfiguration(provider: .ollama))
        #expect(loopback.contains("loopback"))
        #expect(loopback.contains("127.0.0.1"))
        let appleDestination = MessagingLocalGuard.destination(for: AssistantConfiguration(provider: .apple))
        #expect(!appleDestination.contains("loopback"))
    }
}

@Suite struct MessagingSheetPolicyTests {
    @Test func reviewGoalUsesQuestionsAndSummarisesDirectives() {
        #expect(MessagingSheetPolicy.reviewGoal("Which chat is about the flat viewing?") == "Which chat is about the flat viewing?")
        #expect(MessagingSheetPolicy.reviewGoal("  which chat mentions the flat ") == "which chat mentions the flat")
        #expect(MessagingSheetPolicy.reviewGoal("Summarise this thread") == "Summarise this thread")
        #expect(MessagingSheetPolicy.reviewGoal("Draft a reply to Priya about Friday") == MessagingSheetPolicy.defaultReviewGoal)
        #expect(MessagingSheetPolicy.reviewGoal("   ") == MessagingSheetPolicy.defaultReviewGoal)
    }

    @Test func candidatesWithoutHeaderListKnownPeopleWithProvenance() {
        let now = Date()
        let memories = [
            PersonalMemory(id: UUID(), text: "flatmate", sourceLabel: "Person: Priya", createdAt: now, updatedAt: now, confirmation: .userConfirmed),
            PersonalMemory(id: UUID(), text: "not a person", sourceLabel: "Work", createdAt: now, updatedAt: now, confirmation: .userConfirmed),
        ]
        let candidates = MessagingSheetPolicy.candidates(windowHeader: nil, memories: memories, previousRecipients: ["Rohan", "priya"])
        #expect(candidates.map(\.name).contains("Priya"))
        #expect(candidates.map(\.name).contains("Rohan"))
        #expect(!candidates.map(\.name).contains("not a person"))
        #expect(candidates.first(where: { $0.name == "Priya" })?.kind == .savedMemory)
        #expect(candidates.first(where: { $0.name == "Rohan" })?.kind == .previousRecipient)
    }

    @Test func candidatesWithHeaderUseDeterministicResolver() {
        let now = Date()
        let memories = [PersonalMemory(id: UUID(), text: "flatmate", sourceLabel: "Person: Priya Sharma",
                                       createdAt: now, updatedAt: now, confirmation: .userConfirmed)]
        let candidates = MessagingSheetPolicy.candidates(windowHeader: "Priya", memories: memories, previousRecipients: [])
        #expect(candidates.first?.kind == .windowHeader)
        #expect(candidates.first?.name == "Priya")
        #expect(candidates.contains(where: { $0.name == "Priya Sharma" }))
    }

    @Test func draftRequestCarriesAcceptedDraftAndTag() {
        let source = GuideSource(label: "WhatsApp · Priya", text: "Priya: Friday works?",
                                 lines: [GuideLine(text: "Priya: Friday works?", boundingBox: nil, source: .ocr)])
        let request = MessagingSheetPolicy.draftRequest(goal: "Reply yes", source: source, acceptedDraft: "Monday works.")
        #expect(request?.purpose == .draft)
        #expect(request?.acceptedDraftContext == "Monday works.")
        #expect(request?.goal == "Reply yes")
        #expect(MessagingSheetPolicy.draftRequest(goal: "  ", source: source, acceptedDraft: nil) == nil)
        #expect(MessagingSheetPolicy.draftRequest(goal: "Reply", source: nil, acceptedDraft: nil) == nil)
    }

    @Test func auditReasonCodesAreContentFree() {
        #expect(MessagingSheetPolicy.insertReason(.noDraft) == "no_draft")
        #expect(MessagingSheetPolicy.insertReason(.noWindow) == "no_window")
        #expect(MessagingSheetPolicy.insertReason(.recipientUnconfirmed) == "recipient_unconfirmed")
        #expect(MessagingSheetPolicy.insertReason(.recipientMismatch(read: "Rohan")) == "recipient_mismatch")
        #expect(MessagingSheetPolicy.insertReason(.headerUnreadable) == "header_unreadable")
        #expect(MessagingSheetPolicy.insertReason(.allowed) == nil)
    }

    @Test func suppressionCopyCoversEveryReason() {
        for reason in [MessagingSuppressionPolicy.Reason.captureBusy, .calendarMeeting, .quietHours, .voiceConversation] {
            let copy = MessagingSheetPolicy.suppressionCopy(reason)
            #expect(!copy.isEmpty)
            #expect(!copy.contains("Priya"))
        }
    }
}

@Suite struct AmbientWatchAuditTests {
    @Test func auditLineHasOnlyContentFreeFields() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = AmbientWatchAuditLog(root: root)
        log.append(event: "messaging_insert_refused", bundleID: "net.whatsapp.WhatsApp", reason: "recipient_mismatch")
        let data = try Data(contentsOf: root.appendingPathComponent("audit.jsonl"))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(Set(object.keys) == ["ts", "event", "bundle", "reason"])
        #expect(object["event"] == "messaging_insert_refused")
        #expect(object["bundle"] == "net.whatsapp.WhatsApp")
        #expect(object["reason"] == "recipient_mismatch")
        let attrs = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("audit.jsonl").path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }
}

@Suite @MainActor struct MessagingKeepTests {
    @Test func keepSavesDraftAndSourceAndFeedsStyleAggregateOnly() throws {
        let suite = "br0.MessagingKeep.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let localStore = LocalStore(root: directory)
        let workspace = AssistantWorkspace(defaults: defaults,
                                           archive: AssistantArchive(directory: directory.appendingPathComponent("Assistant")),
                                           library: KnowledgeLibrary(root: directory.appendingPathComponent("Library")),
                                           localStore: localStore)
        workspace.learnFromEdits = true
        let source = GuideSource(label: "WhatsApp · Priya", text: "Priya: ok\nMe: Monday works.")
        let kept = workspace.keepMessagingDraft(text: "ok", generated: "Okay", source: source, goal: "Reply to Priya",
                                                languageTag: .english, confirmedPerson: "Priya")
        #expect(kept)
        #expect(workspace.messagingStyle.sampleCount(for: "Priya") == 1)
        #expect(localStore.entries().contains { $0.lastPathComponent.hasPrefix("draft-") })
        #expect(workspace.librarySummary != "No saved knowledge yet")
        let draftText = try String(contentsOf: localStore.entries().first { $0.lastPathComponent.hasPrefix("draft-") }!)
        #expect(draftText.contains("## Original draft"))
        let encoded = String(decoding: try JSONEncoder().encode(workspace.messagingStyle), as: UTF8.self)
        #expect(!encoded.contains("Priya"))
        #expect(!encoded.contains("Monday works"))
    }

    @Test func keepWithLearningOffDoesNotChangeStyle() throws {
        let suite = "br0.MessagingKeepOff.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let workspace = AssistantWorkspace(defaults: defaults,
                                           archive: AssistantArchive(directory: directory.appendingPathComponent("Assistant")),
                                           library: KnowledgeLibrary(root: directory.appendingPathComponent("Library")),
                                           localStore: LocalStore(root: directory))
        workspace.learnFromEdits = false
        let source = GuideSource(label: "Messages · Priya", text: "Priya: ok")
        #expect(workspace.keepMessagingDraft(text: "ok", generated: "ok", source: source, goal: "Reply",
                                             languageTag: .english, confirmedPerson: "Priya"))
        #expect(workspace.messagingStyle.sampleCount(for: "Priya") == 0)
        #expect(workspace.messagingGuidance(for: "Priya").isEmpty)
    }
}

@Suite struct MessagingLookupTests {
    private func source(_ lines: [String]) -> GuideSource {
        GuideSource(label: "WhatsApp · Priya", text: lines.joined(separator: "\n"),
                    lines: lines.map { GuideLine(text: $0, boundingBox: nil, source: .ocr) },
                    windowTitle: "Priya")
    }

    @Test func findsFlatViewingWithoutStopWords() {
        let terms = MessagingSheetPolicy.searchTerms("Which chat is about the flat viewing?")
        #expect(terms == ["flat", "viewing"])
        #expect(MessagingSheetPolicy.isLookupGoal("Which chat is about the flat viewing?"))
        #expect(!MessagingSheetPolicy.isLookupGoal("Reply to Priya about Friday"))
        let material = source(["Priya: Flat viewing is Saturday at 11.",
                               "Me: Works for me.",
                               "Priya: Bring the deposit?"])
        let located = MessagingSheetPolicy.locatedSource(material, for: "Which chat is about the flat viewing?")
        #expect(located?.text.contains("Flat viewing is Saturday") == true)
        #expect(located?.lines.count == 2)
        #expect(located?.coverage?.contains("around the matches") == true)
    }

    @Test func honestNegativeWhenTermsAbsent() {
        let material = source(["Rohan: Lunch today?", "Me: Yes at 1."])
        #expect(MessagingSheetPolicy.locatedSource(material, for: "which chat mentions the flat viewing?") == nil)
        #expect(MessagingSheetPolicy.lookupMissingCopy.contains("Not in the visible text of the windows you picked."))
        #expect(MessagingSheetPolicy.visibleLimitCopy.contains("only the text visible in them"))
    }

    @Test func nonLookupGoalKeepsFullSource() {
        let material = source(["Priya: Friday?"])
        #expect(MessagingSheetPolicy.locatedSource(material, for: "Reply yes")?.text == material.text)
    }

    @Test func matchesAcrossLatinCaseAndDiacritics() {
        let material = source(["Résumé review tomorrow", "Bring notes", "Portfolio due Friday"])
        let terms = MessagingSheetPolicy.searchTerms("Where is the resume review?")
        #expect(terms == ["resume", "review"])
        let located = MessagingSheetPolicy.locatedSource(material, for: "Where is the resume review?")
        #expect(located?.text.contains("Résumé review") == true)
    }

    @Test func searchTermsAreBoundedLowercaseAndUnique() {
        let terms = MessagingSheetPolicy.searchTerms("Which FLAT flat viewing, viewing? FLAT viewing")
        #expect(terms == ["flat", "viewing"])
        let many = MessagingSheetPolicy.searchTerms("one two three four five six seven eight nine ten eleven twelve thirteen fourteen")
        #expect(many.count == 12)
        #expect(many.last == "twelve")
        let script = MessagingSheetPolicy.searchTerms("कन्नड़ फ्लैट दिखाना")
        #expect(script == ["कन्नड़", "फ्लैट", "दिखाना"])
    }

    @Test func lookupWorksWithoutLineGeometry() {
        let plain = GuideSource(label: "Chosen chat", text: "Rohan: Lunch today?\nMe: Flat viewing at 11.\nRohan: See you.")
        let located = MessagingSheetPolicy.locatedSource(plain, for: "which chat mentions the flat viewing?")
        #expect(located?.text.contains("Flat viewing at 11.") == true)
        #expect(located?.lines.map(\.source) == [.plain, .plain, .plain])
    }

    @Test func lookupAtWindowEdgeKeepsAvailableContext() {
        let material = source(["Priya: Flat viewing is Saturday.", "Me: Works.", "Priya: Bring the deposit?"])
        let located = MessagingSheetPolicy.locatedSource(material, for: "where is the deposit?")
        #expect(located?.lines.map(\.text) == ["Me: Works.", "Priya: Bring the deposit?"])
        #expect(located?.coverage == "Showing 2 visible line(s) around the matches of 3.")
    }

    @Test func continuationCopyNamesCarriedContext() {
        #expect(MessagingSheetPolicy.continuationCopy(recipient: "Priya", goal: "Draft a reply about Friday")
                == "Continuing Priya and Draft a reply about Friday. Pick the window to read it.")
        #expect(MessagingSheetPolicy.continuationCopy(recipient: "Priya", goal: "  ") == "Continuing Priya. Pick the window to read it.")
        #expect(MessagingSheetPolicy.continuationCopy(recipient: nil, goal: "Reply") == nil)
    }

    @Test func suppressionCopyIsSpecific() {
        #expect(MessagingSheetPolicy.suppressionCopy(.calendarMeeting).contains("2 minutes"))
        #expect(MessagingSheetPolicy.suppressionCopy(.quietHours).contains("9 pm to 8 am"))
    }
}
