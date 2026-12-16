import Testing
@testable import VoiceForge

@Suite struct TeachingDesktopTests {
    @Test func permitsExactNativeSidebarButtonLabels() {
        for title in ["Open sidebar", "Close Sidebar", "Show sidebar", "Hide sidebar", "Toggle sidebar"] {
            var control = identity()
            control.title = title
            #expect(TeachingActionPolicy.isAllowed(control))
        }
        for title in ["", "Open all sidebars", "Open sidebar and continue", "Next", "New chat", "Send", "Allow"] {
            var control = identity()
            control.title = title
            #expect(!TeachingActionPolicy.isAllowed(control))
        }
    }

    @Test func selectedAppsCanUseOnlyExactNativeNavigationControls() {
        var otherApp = identity()
        otherApp.bundleID = "com.brave.Browser"
        #expect(TeachingActionPolicy.canPress(expected: otherApp, current: otherApp))
        otherApp.title = "Go back"
        #expect(TeachingActionPolicy.isAllowed(otherApp))
        for title in ["Delete", "Buy", "Send", "Allow", "Next", "Go back and send", "Open", "Run"] {
            otherApp.title = title
            #expect(!TeachingActionPolicy.isAllowed(otherApp))
        }
        var ownApp = identity()
        ownApp.bundleID = "com.speakez.app"
        var unknownApp = identity()
        unknownApp.bundleID = nil
        var webContent = identity()
        webContent.inToolbar = false
        var otherRole = identity()
        otherRole.role = "AXCheckBox"
        for control in [ownApp, unknownApp, webContent, otherRole] {
            #expect(!TeachingActionPolicy.canPress(expected: control, current: control))
        }
    }

    @Test func pressRequiresTheOriginalAppWindowAndTitle() {
        let expected = identity()
        #expect(TeachingActionPolicy.canPress(expected: expected, current: expected))

        var otherProcess = expected
        otherProcess.processID += 1
        var otherWindow = expected
        otherWindow.windowID += 1
        var otherLabel = expected
        otherLabel.title = "Close sidebar"
        for current in [otherProcess, otherWindow, otherLabel] {
            #expect(TeachingActionPolicy.isAllowed(current))
            #expect(!TeachingActionPolicy.canPress(expected: expected, current: current))
        }
    }

    @MainActor @Test func windowPreviewStaysSeparateFromTheExcerptUntilUsedAndClearsOnClose() {
        let session = CompanionGuideSession(purpose: .teach)
        session.goal = "Learn the sidebar"
        session.excerpt = "My first excerpt"
        let first = GuideSource(label: "Chosen example", text: "First observed text", windowID: 12,
                                windowProcessID: 71, capturedWindow: true)
        session.desktop.stageInitial(first)
        session.desktop.stageInitial(first)
        #expect(session.desktop.observedChanges == 1)
        #expect(session.request?.excerpt == "My first excerpt")

        session.useObservedText()
        #expect(session.request?.excerpt == first.text)
        #expect(session.request?.label == first.label)

        let longText = String(repeating: "x", count: GuideSource.excerptLimit + 10)
        session.desktop.stageInitial(GuideSource(label: first.label, text: longText, windowID: first.windowID,
                                                windowProcessID: first.windowProcessID, capturedWindow: true))
        #expect(session.desktop.observedChanges == 2)
        #expect(session.desktop.latest?.text.count == GuideSource.excerptLimit)
        #expect(session.desktop.latest?.coverage != nil)
        #expect(session.request?.excerpt == first.text)

        session.close()
        #expect(session.desktop.latest == nil)
        #expect(session.desktop.observedChanges == 0)
        #expect(session.request == nil)
    }

    private func identity() -> TeachingControlIdentity {
        TeachingControlIdentity(processID: 42, windowID: 900, bundleID: "com.openai.chat",
                                role: "AXButton", title: "Open sidebar", inToolbar: true)
    }
}
