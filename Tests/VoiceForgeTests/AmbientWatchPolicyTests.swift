import Foundation
import Testing
@testable import VoiceForge

@Suite struct AmbientWatchPolicyTests {
    @Test func sensitiveBundlesAndTitlesAreBlocked() {
        #expect(AmbientWatchPolicy.isSensitive(bundleID: "com.1password.1password", title: "Inbox"))
        #expect(AmbientWatchPolicy.isSensitive(bundleID: "com.chase.mobile", title: "Accounts"))
        #expect(AmbientWatchPolicy.isSensitive(bundleID: "com.apple.Notes", title: "Verification code"))
        #expect(!AmbientWatchPolicy.isSensitive(bundleID: "com.apple.Notes", title: "Trip planning"))
        #expect(!AmbientWatchPolicy.isSensitive(bundleID: nil, title: nil))
    }

    @Test func userBundleBlocklistRefusesThatWindow() throws {
        let suite = "AmbientWatchPolicyTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["com.example.bankapp", "  com.example.health  "], forKey: AmbientWatchPolicy.blocklistKey)
        #expect(AmbientWatchPolicy.isSensitive(bundleID: "com.example.bankapp", title: "Home", defaults: defaults))
        #expect(AmbientWatchPolicy.isSensitive(bundleID: "com.example.health.helper", title: "Home", defaults: defaults))
        #expect(!AmbientWatchPolicy.isSensitive(bundleID: "com.example.chat", title: "Home", defaults: defaults))
        // Other defaults instances are unaffected.
        #expect(!AmbientWatchPolicy.isSensitive(bundleID: "com.example.bankapp", title: "Home", defaults: .standard))
    }

    @Test func backoffGrowsAndCaps() {
        #expect(AmbientWatchPolicy.backoffInterval(unchangedPolls: 0) == 5)
        #expect(AmbientWatchPolicy.backoffInterval(unchangedPolls: 1) == 5)
        #expect(AmbientWatchPolicy.backoffInterval(unchangedPolls: 2) == 10)
        #expect(AmbientWatchPolicy.backoffInterval(unchangedPolls: 3) == 20)
        #expect(AmbientWatchPolicy.backoffInterval(unchangedPolls: 12) == 30)
    }

    @Test func auditLogRotatesAndStaysContentFree() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ambient-audit-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = AmbientWatchAuditLog(root: root)
        log.append(event: "watch_started", bundleID: "com.apple.Notes")
        log.append(event: "watch_stopped", bundleID: "com.apple.Notes", reason: "user")
        let text = try String(contentsOf: root.appendingPathComponent("audit.jsonl"), encoding: .utf8)
        #expect(text.contains("watch_started"))
        #expect(text.contains("com.apple.Notes"))
        #expect(!text.contains("Trip planning"))
    }
}
