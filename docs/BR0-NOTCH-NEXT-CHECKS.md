# Notch design and native capture checkpoint

24 November 2026 · br0 1.2.3 build 27

## Native changes

- Actual Mac-audio/microphone measurements now feed the existing notch meter.
  Updates are bounded at 18 Hz, quiet/stale sources cannot hold a false peak,
  and old recording sessions cannot update a new one.
- Capture start/stop boundaries are recorded before recognition or rewriting.
  Small CaptureReceipts are saved alongside owned recovery data, survive retry
  and local export, and are removed with successful audio cleanup or local
  deletion. Existing receipts are preserved on repeat processing.
- Meeting database start times use the known capture start. Old/imported audio
  without a receipt remains receipt-free. Invalid clock order is not invented
  into a valid capture range.
- A missing dictation prerequisite now produces a visible notch attention state.
  The existing Command gestures, original-cursor guards and ordinary Command
  shortcuts are retained.

All **170 native tests in 33 suites passed**, with no skips, including the
native notch, window and design fixtures. Ten new tests cover the signal-meter
formats/lifecycle and capture time persistence/export/deletion/corruption.
One early fixture compared temporary URL representations directly; the check
was corrected to compare the returned retry filenames. A later full run passed.
Logs: `.build/br0-notch-next-native-test.log`.

A source reviewer found that an initial in-memory receipt would disappear after
recognition failure. The recovery receipt store fixes that issue. Its tests
preserve the first timestamps through a later retry, export the recovery pair,
delete the original data, load from the export and clean up after audio deletion.
Corrupt or redirected receipt storage fails without changing audio.

## Package

The freshly extracted universal app passed all ten executable self-checks,
strict deep ad hoc signature verification, ZIP integrity, bundle ID and version
checks. App and MediaRemoteAdapter contain arm64 and x86_64. All 55 ZIP entries
stay inside br0.app; no design mockups, videos, research, provider data or local
capture receipts are included.

`dist/br0-1.2.3/release/br0-1.2.3.zip` · 4,657,961 bytes.
SHA-256: `d5c5773efbf78b5507097dd048def30ffeb2e839e7b5d7717910878f3a1ec8de`.
Logs: `.build/br0-1.2.3-release.log`, `.build/br0-1.2.3-selftest.log`,
`.build/br0-1.2.3-signature.log` and `.build/br0-1.2.3-package-check.json`.

Normal launch, real global shortcut/cursor insertion, current-player control,
real two-sided capture, accessibility announcements and Intel execution remain
device checks. The running app was not quit or replaced. This local alpha is
ad hoc signed; Developer ID signing/notarization and clean-machine installation
remain open. No live capture, model request or new permission was used.

## Design evidence

Three generated image directions and one targeted Sidekick refinement are saved
with prompts under `docs/design/notch-concepts`. The edit replaces Teach's cap
with Guide's cursor and illustrates a live transcript/audio-level state. These
are image-generation concepts. The browser lab implements original drawn icons,
a measured camera reserve, three responsive outlines, synthetic meeting and
voice graphs, page-local dictation, a cursor-led dummy-app tutorial and a
Braille/dot-matrix option. It does not control native applications or recognize
real speech.

The first browser checks cover clipboard success/denial, favorites, consent,
partial/final sample words, pause, kept notes, Guide steps, insertion receipts,
Command/chord behavior and reduced motion. A root visual pass found excessive
recording height and small text. The live meeting was compacted to 288/316px;
dictation uses 230/268px. Functional text was raised to at least 11px, ordinary
content to 12–14px, and muted/hover contrasts were corrected. The simulated menu
bar and decorative matrix remain smaller illustrations.

The final mechanical pass after those edits found no remaining contrast or
undersized-functional-text findings. Native-token advisories describe the
separate browser simulation. Nested-card warnings correspond to the dummy app
inside its simulated desktop, not production nested cards. A local font alias
was corrected to the actual bundled Bricolage Grotesque name. Final render/
interaction outcomes and screenshots are under `preview/notch-lab/qa/`. The root
pass found no clipped controls or functional text below 11px at the tested
widths, no 390px page overflow, no JavaScript errors and no external requests.
It verified sample insertion, pause, all three Guide actions and reduced motion.

The initial 14.2-second video records actual browser interactions. The final
12.48-second H.264 video records the updated type/layout and the same kinds of
interactions. Both
are labeled design studies; neither is evidence of native streaming recognition.

## Research and next stage

[The design brief](BR0-NOTCH-NEXT-DESIGN.md) contains icon placements, motion,
Spicetify source inputs and six ranked feature areas. [Transcription research](BR0-TRANSCRIPTION-DIRECTION.md)
contains actual REA package metadata for installed Granola/Wispr, vendor methods,
open-source examples and an accuracy evaluation plan. No competitor model was
extracted or accuracy comparison run. Browser/fullscreen behavior does not
establish native topmost or screen-share behavior.

Next integrate streaming timed segments with source/revision/finality into the
existing audio path, retaining recovery writes. A segment should carry session,
source, ID, start/end time, revision, finality and text. Stable finals persist;
partial revisions replace their prior span. On Stop, drain final results before
cleanup. Verify local resource use, quiet speech, overlap, terms, negation,
interruptions and error recovery before connecting the live UI.

General cursor-led Guide follows selected-window observation, target location,
a user-requested action and a fresh observation. Store an explicit reusable
recipe rather than keeping all screen video. Universal hidden screen sharing
is not promised. Face/password login remains on hold.
