import Foundation
import Testing
@testable import VoiceForge

@Suite(.serialized) struct WingLookTests {
    private func isolatedDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "com.speakez.tests.WingLook.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test func firstLaunchKeepsTheCurrentLookAndDoesNotWritePreferences() throws {
        try isolatedDefaults { defaults in
            #expect(WingLook.load(from: defaults) == .default)
            #expect(WingLook.default.layout == .fold)
            #expect(WingLook.default.orbStyle == .dots)
            #expect(WingLook.default.orbMotion == .hover)
            #expect(WingLook.default.artwork == .vivid)
            #expect(WingLook.default.contour == .wing)
            #expect(defaults.object(forKey: WingLook.preferenceKey) == nil)
        }
    }

    @Test func everyAppearanceChoiceSurvivesReloadAndRestoreDefaults() throws {
        try isolatedDefaults { defaults in
            defaults.set("left", forKey: "NotchPlacement")
            var look = WingLook(layout: .relay, orbStyle: .ascii, orbMotion: .continuous, artwork: .soft, contour: .round)
            look.save(to: defaults)
            #expect(WingLook.load(from: defaults) == look)
            look = WingLook(layout: .eclipse, orbStyle: .dots, orbMotion: .still, artwork: .off, contour: .wing)
            look.save(to: defaults)
            #expect(WingLook.load(from: defaults) == look)
            look.artwork = .still
            look.save(to: defaults)
            #expect(WingLook.load(from: defaults) == look)
            WingLook.default.save(to: defaults)
            #expect(WingLook.load(from: defaults) == .default)
            #expect(defaults.string(forKey: "NotchPlacement") == "left")
        }
    }

    @Test func partialAndUnknownFieldsKeepValidChoices() throws {
        try isolatedDefaults { defaults in
            defaults.set(["layout": "eclipse"], forKey: WingLook.preferenceKey)
            #expect(WingLook.load(from: defaults) == WingLook(layout: .eclipse))
            defaults.set(["version": 1, "layout": "relay", "orbStyle": 99,
                          "orbMotion": "continuous", "artwork": "soft", "contour": "future-shape"],
                         forKey: WingLook.preferenceKey)
            #expect(WingLook.load(from: defaults) == WingLook(layout: .relay, orbStyle: .dots,
                orbMotion: .continuous, artwork: .soft, contour: .wing))
            defaults.set(["version": 1, "layout": "future", "orbStyle": "future", "orbMotion": "future",
                          "artwork": "future", "contour": "future"], forKey: WingLook.preferenceKey)
            #expect(WingLook.load(from: defaults) == .default)
        }
    }

    @Test func malformedOrNewerSchemaFallsBackWithoutRewritingIt() throws {
        try isolatedDefaults { defaults in
            defaults.set("not a look", forKey: WingLook.preferenceKey)
            #expect(WingLook.load(from: defaults) == .default)
            #expect(defaults.string(forKey: WingLook.preferenceKey) == "not a look")
            defaults.set(["version": 2, "layout": "relay"], forKey: WingLook.preferenceKey)
            #expect(WingLook.load(from: defaults) == .default)
            #expect(defaults.dictionary(forKey: WingLook.preferenceKey)?["version"] as? Int == 2)
        }
    }
}
