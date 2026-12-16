import SwiftUI

/// Native adaptation of the supplied Annnimate floating-navbar/feature-dialog
/// easing. Sources and reuse permission: docs/design/component-library/annnimate-starter-pack/.
enum NotchMotion {
    static let openDuration = 0.42
    static let closeDuration = 0.36
    static var open: Animation { .timingCurve(0.3, 0.9, 0.1, 1, duration: openDuration) }
    static var close: Animation { .timingCurve(0.7, 0, 0.16, 1, duration: closeDuration) }
    // Accordion-style continuity without delaying actual transcript text.
    static var detail: Animation { .timingCurve(0.7, 0, 0.16, 1, duration: 0.24) }
}
