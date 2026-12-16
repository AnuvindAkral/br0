//! Generates the actual native orb-hover animation from Rune's unmodified easing leaf.
use rune_easing::Easing;
use std::io::{self, Write};

const REVISION: &str = "21ada395f2f20ba30668882c6213e4cec67a49de";
const INTERVALS: usize = 1024;

fn main() -> io::Result<()> {
    let mut output = io::stdout().lock();
    writeln!(output, "// Generated offline by script/generate_rune_hover.py using actual anomalyco/rune Easing::ENTER.")?;
    writeln!(output, "// Upstream revision: {REVISION}. MIT, copyright 2026 Anomaly; see ThirdParty/Rune.")?;
    output.write_all(br#"import SwiftUI

/// Rune-generated hover timing. This does not control shell reveal or recording.
enum RuneOrbHover {
    static let duration: Double = 0.15
"#)?;
    writeln!(output, "    static let sourceRevision = \"{REVISION}\"")?;
    output.write_all(br#"    static var animation: Animation { Animation(HoverAnimation()) }
    private static let samples: [Double] = [
"#)?;
    for index in 0..=INTERVALS {
        if index % 8 == 0 { write!(output, "        ")?; }
        // This is Rune's actual evaluator, not a Swift/Python reimplementation.
        let sample = Easing::ENTER.eval(index as f32 / INTERVALS as f32);
        write!(output, "{sample:.9}")?;
        if index != INTERVALS { write!(output, ", ")?; }
        if index % 8 == 7 || index == INTERVALS { writeln!(output)?; }
    }
    output.write_all(br#"    ]

    static func value(at normalizedTime: Double) -> Double {
        guard normalizedTime.isFinite else { return normalizedTime.sign == .minus ? 0 : 1 }
        let location = min(1, max(0, normalizedTime)) * Double(samples.count - 1)
        let lower = min(Int(location), samples.count - 2)
        let fraction = location - Double(lower)
        return samples[lower] + (samples[lower + 1] - samples[lower]) * fraction
    }

    private struct HoverAnimation: CustomAnimation {
        func animate<Value: VectorArithmetic>(value: Value, time: TimeInterval,
            context: inout AnimationContext<Value>) -> Value? {
            guard time.isFinite, time <= RuneOrbHover.duration else { return nil }
            return value.scaled(by: RuneOrbHover.value(at: time / RuneOrbHover.duration))
        }
    }
}
"#)
}
