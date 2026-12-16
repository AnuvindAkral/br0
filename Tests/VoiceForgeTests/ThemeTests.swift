import CoreText
import Foundation
import Testing
@testable import VoiceForge

@Suite struct ThemeTests {
    @Test func bundledHeadingsResolveWithTheRequestedWeightAndOpticalSize() throws {
        SaytuckTheme.registerFonts()
        for (size, opticalSize) in [(8.0, 14.0), (32.0, 32.0), (120.0, 32.0)] {
            let font = SaytuckTheme.headingFont(size)
            #expect((CTFontCopyPostScriptName(font) as String).hasPrefix("Inter"))
            let axes = try #require(CTFontCopyVariation(font) as? [NSNumber: NSNumber])
            // Title sizes carry semibold; smaller headings stay medium.
            #expect(axes[NSNumber(value: SaytuckTheme.headingWeightAxis)]?.doubleValue == (size >= 20 ? 600 : 500))
            let definitions = try #require(CTFontCopyVariationAxes(font) as? [[String: Any]])
            let optical = try #require(definitions.first {
                ($0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber)?.intValue == SaytuckTheme.headingOpticalSizeAxis
            })
            let defaultOptical = try #require((optical[kCTFontVariationAxisDefaultValueKey as String] as? NSNumber)?.doubleValue)
            let effectiveOptical = axes[NSNumber(value: SaytuckTheme.headingOpticalSizeAxis)]?.doubleValue ?? defaultOptical
            #expect(effectiveOptical == opticalSize)
        }
    }
}
