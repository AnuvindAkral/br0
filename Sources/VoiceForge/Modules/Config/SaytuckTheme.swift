import AppKit
import CoreText
import SwiftUI

enum SaytuckTheme {
    static let canvas = adaptive(0xFAFAFA, 0x09090B)
    static let surface = adaptive(0xFFFFFF, 0x131316)
    static let sidebar = adaptive(0xF4F4F5, 0x0E0E11)
    static let ink = adaptive(0x18181B, 0xF4F4F5)
    static let secondary = adaptive(0x65656E, 0xA1A1AA)
    static let accent = adaptive(0x0752D6, 0x6EA8FE)
    static let recordingRed = adaptive(0xD92D20, 0xFF453A)
    static let errorRed = adaptive(0xB42318, 0xFF6961)
    static let onAccent = adaptive(0xFFFFFF, 0x0A1428)
    static let source = adaptive(0xF4F4F5, 0x1B1B20)
    static let line = adaptive(0xE3E3E8, 0x26262C)
    static let companionCanvas = adaptive(0xFAFAFA, 0x0B0B0E)
    static let companionHeader = adaptive(0xEFEFF2, 0x17171C)
    static let companionInset = adaptive(0xFFFFFF, 0x1B1B20)
    static let companionSignal = adaptive(0x0752D6, 0x6EA8FE)
    static let radiusControl: CGFloat = 8
    static let radiusCard: CGFloat = 12
    static let pressDuration: TimeInterval = 0.12
    static let panelDuration: TimeInterval = 0.20
    static let headingWeightAxis = 0x77676874
    static let headingOpticalSizeAxis = 0x6F70737A

    /// Deprecated shim (BR0-TYPE-SYSTEM-SPEC 5.1): legacy sizes map to role
    /// tokens for one cycle, then call sites migrate and this is deleted.
    static func heading(_ size: CGFloat) -> Font {
        if size >= 21 { return title() }
        if size >= 18 { return section() }
        if size <= 14 { return notchWordmark() }
        return section()
    }

    // Type tokens (BR0-TYPE-SYSTEM-SPEC): call sites name roles, not sizes.
    // Title/wordmark use the bundled Inter display face; all other roles are
    // native SF so Devanagari/Kannada text always cascades correctly.
    static func title() -> Font { Font(headingFont(20)) }
    static func section() -> Font { .system(.title3, weight: .semibold) }
    static func reading() -> Font { .system(.title3, design: .default) }
    static func body() -> Font { .body }
    static func choice(selected: Bool = false) -> Font { .system(.body, weight: selected ? .medium : .regular) }
    static func caption() -> Font { .system(.subheadline) }
    static func overLabel() -> Font { .system(.subheadline, weight: .medium) }
    static func metaTabular(medium: Bool = false) -> Font {
        .system(.subheadline, weight: medium ? .medium : .regular).monospacedDigit()
    }
    static func action() -> Font { .system(size: 13, weight: .semibold) }
    static func notchTitle() -> Font { .system(size: 13, weight: .medium) }
    static func notchBody() -> Font { .system(size: 12, weight: .regular) }
    static func notchChoice() -> Font { .system(size: 12, weight: .medium) }
    static func notchCaption(tabular: Bool = false) -> Font {
        tabular ? .system(size: 11).monospacedDigit() : .system(size: 11)
    }
    static func notchWordmark() -> Font { .system(size: 12, weight: .semibold) }
    static func icon(_ size: CGFloat, weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }

    static func headingFont(_ size: CGFloat) -> CTFont {
        let descriptor = CTFontDescriptorCreateWithNameAndSize("Inter" as CFString, size)
        let weighted = CTFontDescriptorCreateCopyWithVariation(descriptor, NSNumber(value: headingWeightAxis), size >= 20 ? 600 : 500)
        let optical = CTFontDescriptorCreateCopyWithVariation(weighted, NSNumber(value: headingOpticalSizeAxis), min(32, max(14, size)))
        return CTFontCreateWithFontDescriptor(optical, size, nil)
    }

    static func registerFonts() {
        for name in ["BricolageGrotesque", "Inter[opsz,wght]"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
                    ?? Bundle.module.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

extension Color {
    static let saytuckAccent = SaytuckTheme.accent
}

struct SaytuckPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(SaytuckTheme.action())
            .padding(.horizontal, 18).padding(.vertical, 8)
            .frame(minHeight: 34)
            .foregroundStyle(enabled ? SaytuckTheme.surface : SaytuckTheme.secondary)
            .background(enabled ? SaytuckTheme.ink : SaytuckTheme.line, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(focused ? SaytuckTheme.accent : .clear, lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: SaytuckTheme.pressDuration), value: configuration.isPressed)
    }
}

struct CompanionIconStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? SaytuckTheme.companionSignal : SaytuckTheme.secondary)
            .background(SaytuckTheme.source.opacity(configuration.isPressed ? 1 : 0.38),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(focused ? SaytuckTheme.companionSignal : .clear, lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .opacity(enabled ? 1 : 0.55)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CompanionRowStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @StateObject private var interaction = Interaction()
    @MainActor private final class Interaction: ObservableObject {
        @Published var hovered = false
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(SaytuckTheme.ink)
            .background(SaytuckTheme.source.opacity(configuration.isPressed ? 1 : interaction.hovered ? 0.65 : 0),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(focused ? SaytuckTheme.companionSignal : .clear, lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .opacity(enabled ? 1 : 0.55)
            .onHover { interaction.hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: interaction.hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
