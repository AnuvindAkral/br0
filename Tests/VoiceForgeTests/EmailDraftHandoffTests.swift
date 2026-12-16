import Foundation
import Testing
@testable import VoiceForge

@Suite struct EmailDraftHandoffTests {
    @Test func composeHandoffPreservesFieldsAndRejectsUnsafeOrOversizedLinks() throws {
        let body = "Hi Zoë,\n\nMonday, not Friday. नमस्ते 👋\nKeep + and & exactly.\n"
        var draft = EmailDraftHandoff(reviewedText: "**Subject:** Café + pilot\n\n" + body)
        #expect(draft.recipient.isEmpty)
        #expect(draft.subject == "Café + pilot")
        #expect(draft.body == body)
        draft.recipient = "zoe+pilot@example.com"
        let url = try draft.composeURL()
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "mail.google.com")
        #expect(components.path == "/mail/")
        #expect(components.user == nil && components.password == nil && components.fragment == nil)
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(Set(query.keys) == Set(["view", "fs", "to", "su", "body"]))
        #expect(query["view"] == "cm" && query["fs"] == "1")
        #expect(query["to"] == draft.recipient && query["su"] == draft.subject && query["body"] == body)
        #expect(url.absoluteString.contains("%2B"))
        #expect(EmailDraftHandoff(reviewedText: body).body == body)
        #expect(EmailDraftHandoff(reviewedText: "To: invented@example.com\n" + body).recipient.isEmpty)
        #expect(EmailDraftHandoff(reviewedText: "Subject: Pilot\r\n\r\n" + body).body == body)
        draft.subject = "Pilot\nBcc: other@example.com"
        #expect(throws: EmailDraftHandoff.HandoffError.self) { try draft.composeURL() }
        draft.subject = "Pilot"
        draft.recipient = "zoe@example.com\r\nother@example.com"
        #expect(throws: EmailDraftHandoff.HandoffError.self) { try draft.composeURL() }
        draft.recipient = ""
        draft.body = String(repeating: "👋", count: 3_000)
        let retained = draft.body
        #expect(throws: EmailDraftHandoff.HandoffError.self) { try draft.composeURL() }
        #expect(draft.body == retained && draft.copyText.contains(retained))
    }
}
