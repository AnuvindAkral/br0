# Rune orb-hover generation

This build uses actual code from [anomalyco/rune](https://github.com/anomalyco/rune)
to generate the production orb-hover animation. It does not embed Rune's UI
renderer or replace the SwiftUI/AppKit shell.

Pinned revision: [21ada395f2f20ba30668882c6213e4cec67a49de](https://github.com/anomalyco/rune/commit/21ada395f2f20ba30668882c6213e4cec67a49de).
`easing.rs` is the unchanged upstream
[`crates/rune-motion/src/easing.rs`](https://github.com/anomalyco/rune/blob/21ada395f2f20ba30668882c6213e4cec67a49de/crates/rune-motion/src/easing.rs).
It is 7,896 bytes, with no imports, packages, build scripts or required external
dependencies. The accompanying upstream MIT license is preserved here. Source
hashes are in `provenance.json`.

## Build path

`python3 script/generate_rune_hover.py` uses the installed Rust compiler to
compile that exact source leaf, then compiles and runs
`tools/rune-hover/generate.rs`. The generator calls Rune's actual
`Easing::ENTER.eval()` at 1,025 normalized progress positions. Rune's preset is
`cubic(0.2, 0.8, 0.2, 1)`; its documented 150 ms entrance duration is retained.

The output is checked in as
`Sources/VoiceForge/Modules/Config/RuneOrbHover.generated.swift`. Its
`RuneOrbHover.animation` is a native SwiftUI `CustomAnimation` driven by those
samples. `RuneOrbHover.value(at:)`, `duration` and `sourceRevision` are available
for inspection. The native hover caller owns Reduce Motion gating and visual
amplitude. This generated timing does not change shell open/close, focus/hit
targets, recording or any model/service behavior.

Normal app builds compile the checked-in Swift source and require no Rust
toolchain, data loader, external service or network. Regeneration and
`python3 script/generate_rune_hover.py --check` work offline with installed
Rust; no Cargo resolution or dependency installation occurs. The check fails
when pinned input hashes or generated Swift bytes differ.

## Verification

The generator ran with Rust 1.96.0. Two independent executions produced identical
Swift bytes. All four upstream easing unit tests passed. An independent
double-precision Bézier solver checked the app's linear interpolation at 8,193
positions: maximum progress error was 0.000002126. This is under 0.00001 point
for a four-point hover lift.

Verification gates use explicit failures, so Python optimization cannot remove
them. An optimized `--check` passed, and an intentionally stale-output fixture
was correctly rejected under `python3 -O`.

The generated Swift typechecked for Swift 6 targeting macOS 14. A linked native
probe instantiated its `Animation`, checked clamped endpoints and 8,193 finite,
monotone progress values. See `generation-receipt.json` and
`swift-verification.json`. These checks establish the generation and native API
bridge; the parent app's visual hover and Reduce Motion checks are separate.

Apple's [CustomAnimation documentation](https://developer.apple.com/documentation/swiftui/customanimation)
confirms macOS 14 availability. Context7 had no macOS 14-specific index and
served current Apple documentation; the local macOS 14 compiler target passed.

Keep this license and provenance with source reuse. Distribution packaging
should include the small Rune notices alongside the existing third-party
notices. No full Rune checkout or Rust executable is needed in the app.
