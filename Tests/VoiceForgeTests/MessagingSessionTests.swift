import Foundation
import Testing
@testable import VoiceForge

@Suite struct MessagingSessionTests {
    @Test func expiryClearsGoalDraftAndRecipientButKeepsHistory() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var session = MessagingSession(startedAt: start)
        session.setGoal("Reply to Priya about Friday")
        _ = session.confirmRecipient("Priya")
        session.acceptDraft("Yes, Friday works.", language: .english)
        #expect(session.confirmedRecipient == "Priya")
        #expect(session.expireIfNeeded(at: start.addingTimeInterval(MessagingSession.lifetime - 1)) == false)
        #expect(session.goal == "Reply to Priya about Friday")
        #expect(session.expireIfNeeded(at: start.addingTimeInterval(MessagingSession.lifetime)) == true)
        #expect(session.goal.isEmpty)
        #expect(session.lastAcceptedDraft == nil)
        #expect(session.confirmedRecipient == nil)
        #expect(session.languageTag == .unknown)
        #expect(session.previousRecipients == ["Priya"])
        #expect(session.expireIfNeeded(at: start.addingTimeInterval(MessagingSession.lifetime + 5)) == false)
    }

    @Test func confirmRecipientTrimsRejectsEmptyAndDeduplicatesFolded() {
        var session = MessagingSession()
        #expect(session.confirmRecipient("   ") == nil)
        #expect(session.confirmedRecipient == nil)
        #expect(session.confirmRecipient("  Priya ") == "Priya")
        #expect(session.confirmRecipient("priya") == "priya")
        #expect(session.previousRecipients == ["priya"])
        #expect(session.previousRecipients.count == 1)
    }

    @Test func insertRequiresConfirmedRecipientAndNonEmptyDraft() {
        var session = MessagingSession()
        #expect(!session.canInsert(draft: "Hello"))
        _ = session.confirmRecipient("Priya")
        #expect(!session.canInsert(draft: "   "))
        #expect(session.canInsert(draft: "Hello"))
    }

    @Test func acceptDraftRecordsLanguageAndUpdatesRecipientHistory() {
        var session = MessagingSession()
        _ = session.confirmRecipient("Rahul")
        session.acceptDraft("Naale sigona", language: .kannadaRoman)
        #expect(session.lastAcceptedDraft == "Naale sigona")
        #expect(session.languageTag == .kannadaRoman)
        #expect(session.previousRecipients.first == "Rahul")
    }

    @Test func newScopeKeepsContextButNeverReadingRights() {
        var session = MessagingSession()
        session.setGoal("Send flat viewing details")
        _ = session.confirmRecipient("Priya")
        session.acceptDraft("The viewing is at 5.", language: .english)
        session.beginScope(bundleID: "net.whatsapp.WhatsApp")
        #expect(session.scopeBundleID == "net.whatsapp.WhatsApp")
        // Same app keeps the picked scope.
        #expect(session.beginScope(bundleID: "net.whatsapp.WhatsApp") == false)
        // Different app requires a fresh pick but carries BR0-side context.
        #expect(session.beginScope(bundleID: "com.apple.MobileSMS") == true)
        #expect(session.scopeBundleID == "com.apple.MobileSMS")
        #expect(session.goal == "Send flat viewing details")
        #expect(session.confirmedRecipient == "Priya")
        #expect(session.lastAcceptedDraft == "The viewing is at 5.")
    }

    @Test func resetClearsRecipientConfirmation() {
        var session = MessagingSession()
        session.setGoal("Move tea to 5")
        _ = session.confirmRecipient("Nisha")
        session.clearRecipient()
        #expect(session.confirmedRecipient == nil)
        #expect(session.previousRecipients == ["Nisha"])
        #expect(session.goal == "Move tea to 5")
    }
}
