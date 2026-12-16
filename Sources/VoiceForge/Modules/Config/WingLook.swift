import Foundation

/// Cosmetic choices stored in the existing app's preferences domain.
struct WingLook: Equatable, Sendable {
    enum Layout: String, CaseIterable, Identifiable, Sendable {
        case fold, relay, eclipse
        var id: String { rawValue }
        var label: String {
            switch self { case .fold: "Fold"; case .relay: "Relay"; case .eclipse: "Eclipse" }
        }
    }

    enum OrbMotion: String, CaseIterable, Identifiable, Sendable {
        case hover, continuous, still
        var id: String { rawValue }
        var label: String {
            switch self { case .hover: "On hover"; case .continuous: "While visible"; case .still: "Still" }
        }
    }

    enum Artwork: String, CaseIterable, Identifiable, Sendable {
        case vivid, soft, still, off
        var id: String { rawValue }
        var label: String {
            switch self { case .vivid: "Vivid"; case .soft: "Soft"; case .still: "Still"; case .off: "Off" }
        }
    }

    enum Contour: String, CaseIterable, Identifiable, Sendable {
        case wing, round
        var id: String { rawValue }
        var label: String { self == .wing ? "Wing" : "Rounded" }
    }

    var layout: Layout = .fold
    var orbStyle: Br0Orb.Style = .dots
    var orbMotion: OrbMotion = .hover
    var artwork: Artwork = .vivid
    var contour: Contour = .wing

    static let `default` = WingLook()
    static let preferenceKey = "NotchWingLook"

    static func load(from defaults: UserDefaults = .standard) -> WingLook {
        guard let saved = defaults.dictionary(forKey: preferenceKey),
              saved["version"] == nil || saved["version"] as? Int == 1 else { return .default }
        return WingLook(
            layout: (saved["layout"] as? String).flatMap(Layout.init(rawValue:)) ?? Self.default.layout,
            orbStyle: (saved["orbStyle"] as? String).flatMap(Br0Orb.Style.init(rawValue:)) ?? Self.default.orbStyle,
            orbMotion: (saved["orbMotion"] as? String).flatMap(OrbMotion.init(rawValue:)) ?? Self.default.orbMotion,
            artwork: (saved["artwork"] as? String).flatMap(Artwork.init(rawValue:)) ?? Self.default.artwork,
            contour: (saved["contour"] as? String).flatMap(Contour.init(rawValue:)) ?? Self.default.contour
        )
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(["version": 1, "layout": layout.rawValue, "orbStyle": orbStyle.rawValue,
                      "orbMotion": orbMotion.rawValue, "artwork": artwork.rawValue, "contour": contour.rawValue],
                     forKey: Self.preferenceKey)
    }
}
