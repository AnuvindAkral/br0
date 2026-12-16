import AppKit
import Testing
@testable import VoiceForge

@Suite struct VoiceShortcutSafetyTests {
    @Test func accessibilityAloneNeverEnablesKeyboardMonitoring() {
        for trusted in [true, false] {
            let idle = VoiceShortcutPolicy(enabled: false, trusted: trusted, recording: false)
            #expect(idle == .off)
            #expect(idle.localEvents.isEmpty)
            let recording = VoiceShortcutPolicy(enabled: false, trusted: trusted, recording: true)
            #expect(recording == .cancelInApp)
            #expect(recording.localEvents == [.keyDown])
        }
    }

    @Test func backgroundMonitoringRequiresBothChoices() {
        for recording in [false, true] {
            #expect(VoiceShortcutPolicy(enabled: true, trusted: false, recording: recording) == .local)
            #expect(VoiceShortcutPolicy(enabled: true, trusted: true, recording: recording) == .global)
        }
    }

    @Test func oldCommandSettingIsNotConsentForShortcuts() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!VoiceShortcutPolicy.isEnabled(in: defaults))
        for oldValue in [true, false] {
            defaults.set(oldValue, forKey: "CommandVoiceShortcut")
            #expect(!VoiceShortcutPolicy.isEnabled(in: defaults))
        }
        defaults.set(true, forKey: VoiceShortcutPolicy.preference)
        #expect(VoiceShortcutPolicy.isEnabled(in: defaults))
        defaults.set(false, forKey: VoiceShortcutPolicy.preference)
        #expect(!VoiceShortcutPolicy.isEnabled(in: defaults))
    }

    @Test func onlyOneCopyCanOwnTheSharedStoreAndExitReleasesIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let first = try #require(try Br0Instance(root: folder))
            try withExtendedLifetime(first) {
                let duplicate = try Br0Instance(root: folder)
                #expect(duplicate == nil)
                #expect(LocalStore(root: folder).entries().isEmpty)
            }
        }
        let next = try Br0Instance(root: folder)
        #expect(next != nil)
    }

    @Test func lockNeverFollowsAFileLink() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: folder) }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent("unrelated")
        try fm.createSymbolicLink(at: folder.appendingPathComponent(".br0-instance.lock"),
                                  withDestinationURL: destination)
        #expect(throws: POSIXError.self) { _ = try Br0Instance(root: folder) }
        #expect(!fm.fileExists(atPath: destination.path))
    }
}
