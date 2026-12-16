# Native Sidekick integration

24 November 2026 · br0 1.2.4 build 28

## Result

The approved Sidekick design is implemented in the native SwiftUI/AppKit app,
packaged, and running at `dist/br0-1.2.4/release/br0.app`. It replaces the running
1.2.0 copy through a normal quit/reopen; the old bundle and archives remain.
The bundle identifier, data directory and Keychain scope stay compatible.

The real panel was inspected on this Mac at **560×210 logical points**, with
CoreGraphics bounds **x 455, y 0** and window layer 26. The y 0 origin confirms the
panel reaches the display top rather than leaving a menu-bar gap. Hover over
the measured camera opened the panel. Moving away made the window non-visible;
the pointer was restored. Live Spotify metadata and an album cover with source
badge appeared beside the current Calendar event. No media command or meeting
recording was triggered.

The existing composer was visibly empty before switching. Its saved conversation
contained two messages and one generation receipt. The saved JSON hash remained
identical after launching the new build. The normal packaged entry point passed
the on-screen workspace check. The only running matching bundle was 1.2.4 (28),
PID 48076 at the time of verification.

## Native changes

- A connected camera header and asymmetric lower edge. The wide media bay
  ends 16 points above context, with a curved transition around 55% width.
- A 560-point normal minimum,600-point maximum and existing 486-point narrow
  breakpoint. The top anchor and physical camera exclusion remain measured.
- A 52-point cover/source icon, two-line track title, circular Play/Pause and
  capability-aware transport controls. No invented progress or player state.
- Small Today/event/time/Join grouping replaces the oversized date. Compact
  Type/Talk/Guide commands replace the equally sized footer blocks. Guide uses
  the cursor symbol and retains its existing reviewed guidance route.
- Clipboard, meeting consent and Reader use the full silhouette. A navigation
  callback keeps the outer outline synchronized with the actual Clipboard view.
- The 180 ms hover dwell,280/180 ms opening/closing and Reduce Motion remain.
  Clipboard contour/content transitions take 180 ms; text is not scaled.

## Verification

All **172 native tests in 33 suites passed**, with no skips, including native
window/notch/render checks and two new geometric cases. Actual bitmap alpha
checks prove the left floor is transparent for a stepped wide dashboard and
opaque for full-width prompt/Clipboard/narrow views. Geometry checks cover the
camera band, reveal, clamping, external display coordinates and top attachment.

The normal render pass covers368/460/530/560/600-point widths. Its offscreen
Accessibility tree remains unavailable on this host, so a copied-source fixture
explicitly initialized Clipboard with synthetic data. That focused render job
passed and produced full-width Clipboard images at all widths. It is an artifact
generator, not an additional behavioral-test count. Root inspected wide/narrow
dashboards, consent and Clipboard renders plus the actual packaged panel.

The extracted archive passed strict deep ad hoc signatures, ZIP integrity,
bundle/version checks and all ten executable self-checks. The app and media
adapter both contain arm64/x86_64. All 55 entries stay under br0.app; no private
research, screenshots, conversations or reference assets are packaged.

## Evidence and limits

Logs: `.build/br0-sidekick-native-test.log`,
`.build/br0-sidekick-clipboard-render.log`, `.build/br0-1.2.4-release.log`,
`.build/br0-1.2.4-selftest.log`, `.build/br0-1.2.4-signature.log` and
`.build/br0-1.2.4-package-check.json`.

Native fixture images: `.build/sidekick-native-review` and
`.build/sidekick-native-clipboard-review`. Real captures/receipts:
`.build/br0-sidekick-live-notch.png`, `.build/br0-sidekick-live-workspace.png`,
`.build/br0-sidekick-running.json`, `.build/br0-sidekick-revealed.json`,
`.build/br0-sidekick-idle-check.json` and
`.build/br0-sidekick-upgrade-baseline.json`. Keep actual UI captures private:
they contain the owner's Calendar/conversation content.

A ScreenCaptureKit workspace snapshot attempt failed; the exact-window system
screenshot fallback succeeded. Accessibility is not granted to this automation
host. Live mouse hover/exit and appearance were verified; native Clipboard
clicks, keyboard traversal, VoiceOver, capture and transport are not newly
claimed. No recording, model request, permission grant or public release was
performed. Streaming transcript and general cross-app Guide remain separate
feature work. The browser lab's simulated features were not shipped as real
native functionality.

Intel runtime, Developer ID signing, notarization and clean-machine installation
remain open. Impeccable Doctor reports no setup findings; its macOS platform
enum limitation remains, and the web detector is not native UI evidence.

Archive: `dist/br0-1.2.4/release/br0-1.2.4.zip`.
Size: 4,697,354 bytes.
SHA-256: `1206720f0647aeadbe9ecb8f94b4af3da54971147905b3993296896388da371b`.
