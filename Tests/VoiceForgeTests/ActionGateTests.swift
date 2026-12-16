import Testing
@testable import VoiceForge

@Suite struct ActionGateTests {
    @Test func irreversibleActionsRequireConfirmation() {
        for name in ["send email", "delete file", "pay invoice", "publish post", "upload document"] {
            guard case .confirmRequired = ActionGate.decide(actionName: name) else {
                Issue.record("\(name) should require confirmation")
                return
            }
        }
    }

    @Test func credentialFieldsAreDenied() {
        #expect(ActionGate.decide(actionName: "click login", targetsCredentialField: true)
            == .deny(reason: "Credential fields are never acted on."))
    }

    @Test func ordinaryNavigationIsAllowed() {
        #expect(ActionGate.decide(actionName: "click back") == .allow)
        #expect(ActionGate.decide(actionName: "show sidebar") == .allow)
    }

    @Test func substringsDoNotTriggerTheGate() {
        #expect(ActionGate.decide(actionName: "open sender settings") == .allow)
    }

    @Test func doubleEscapeWindow() {
        #expect(ShortcutEngine.isDoubleEscape(previous: 10, current: 10.5))
        #expect(ShortcutEngine.isDoubleEscape(previous: 10, current: 11.0) == false)
        #expect(ShortcutEngine.isDoubleEscape(previous: 0, current: 10.5) == false)
    }
}
