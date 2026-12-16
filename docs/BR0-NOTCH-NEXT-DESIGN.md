# br0 notch: design and integration direction

24 November 2026. This checkpoint contains generated concepts, a working browser
motion study, two native capture improvements and a prioritized integration plan.
Update: Sidekick is native in br0 1.2.4; see BR0-NATIVE-SIDEKICK-2026-11-24.md.
Live meeting recognition and general cross-app Guide remain separate work.

## Recommended direction

Use **Sidekick**, the asymmetric twin-bay concept. Keep one continuous black
camera header, with media in a shallow left bay and Today/Clips in a slightly
deeper right bay. Recording or reading temporarily joins the bays into one
surface. The shape reflects the work instead of surrounding equal dashboard
cards. Bridge is the simpler fallback; Focus gives one task the whole drawer.

The main design remains black, powder blue, off-white and coral. Artwork can
supply a restrained local tint; it must not recolor consent, errors, recording
or reading text. Use the bundled Bricolage only for short headings and system
text for the work. Keep source and editable drafts distinct.

The newest generated board is [Sidekick v2](design/notch-concepts/sidekick-v2.png).
It corrects Guide's cursor icon and adds an illustrative live transcript state.
The other candidates are [Bridge](design/notch-concepts/bridge.png) and
[Focus](design/notch-concepts/focus.png). The initial
[Sidekick](design/notch-concepts/sidekick.png) is retained as provenance, with its
older Teach label. These are AI-generated mockups, not measurements or screenshots
of the native app. Their perceived scale and small icons need native translation.
Prompts and built-in image-generation provenance live beside the images.

## Placement, controls and motion

- Reserve the measured camera exclusion. Nominal study size is 180×32 points;
  shipping placement must use the actual NSScreen geometry, not that constant.
- Normal expanded bounds are roughly 560×210 points. The preview's focused
  meeting state uses 288 points at wide size and 316 when narrow; dictation
  uses 230/268. A transcript should occupy two or three readable lines with its
  own scrolling area, keeping Finish and Pause in place.
- Hover dwell is 180 ms. Open over 280 ms and close over 180 ms. Expand the
  outline while revealing text at its final size. Do not scale text, add bounce
  to routine controls or make the physical camera move.
- Media changes crossfade the cover and rebase progress. Pending transport
  feedback stays distinct from confirmed Play/Pause. The prototype playback is
  simulated; actual native state still comes from the player.
- Current transcript words are provisional. Final lines settle without a
  typewriter replay, duplication or moving Stop. Manual scroll suspends follow
  mode until Resume. A waveform reports signal strength, not recognition quality.
- Reduce Motion removes spatial morphs and decorative graph animation while
  keeping text updates and every control available. Hide/idle stops animation.

Keep the icon family consistent. The native mapping below is a design contract;
the browser prototype uses original SVG equivalents, not copied SF Symbols.
Essential icon buttons keep accessible names, tooltips, focus outlines and at
least 30-point desktop hit areas. Icon-only navigation is for repeated compact
utilities; consequential actions keep labels.

| Purpose | Native symbol | Placement and behavior |
| --- | --- | --- |
| Dictate at cursor | `keyboard` / `waveform` | Left quick action; microphone waveform replaces it while capture is active. |
| Talk to br0 | `bubble.left.and.bubble.right` | Beside Type; opens conversation without changing the original dictation target. |
| Guide on screen | `cursorarrow` | Beside Talk; reviewed cursor-led guidance, separate from Reader. |
| Clipboard | `paperclip` | Safe upper-right wing; Recent/Favorites occupies the context bay. |
| Keep a clip | `star` / `star.fill` | Per-row action with selected state; ten recent clips, up to ten favorites. |
| Copy | `doc.on.doc` | Per-row action; success only after a successful write. |
| Calendar / join | `calendar` / `video` | Context bay; event title and time ahead of date decoration. |
| Capture control | `pause.fill`, `play.fill`, `stop.fill` | Fixed action area, explicit labels and observable state. |
| Mark a moment | `bookmark` | Meeting shortcut; proposed timestamped note, not automatic commitment. |
| Pin / close | `pin`, `pin.fill`, `xmark` | Upper wings; never inside the physical cutout. |
| Read a draft | `text.alignleft` | Secondary action; does not become Guide. |
| Privacy state | `eye.slash` | Explicit presentation control with actual scope explained. |

## ASCII and audio visualization

The preview offers a waveform and a compact Braille/dot-matrix treatment.
The latter is a character-based ASCII-inspired study, not strict 7-bit ASCII.
Use it as an optional listening accent. Keep the real transcript, controls and
icons readable; do not turn the interface into a terminal or encode state only
in changing characters. Display real levels in production, including silence.

The shipped meter patch measures PCM from Mac audio and microphone, normalizes
its level, bounds updates at 18 Hz, selects the strongest fresh source and clears
stale readings. This is not the RMS of the final mixed file and does not measure
transcription confidence. Old-session callbacks cannot revive a stopped meter.

## Spicetify inputs translated into native work

This was public source analysis. Spotify was not modified. The reusable value
is the interaction pattern, not a license to copy every Marketplace item.

| Inspected source | Useful lesson | br0 decision |
| --- | --- | --- |
| [Comfy styling](https://github.com/Comfy-Themes/Spicetify/blob/main/Comfy/app.scss) and [settings](https://github.com/Comfy-Themes/Spicetify/blob/main/Comfy/theme.script.js) | Consistent radii, artwork sizing and separate control/text colors. | Keep a single control family and restrained chrome. Avoid persistent animation loops for decoration. |
| [Lucid backgrounds](https://github.com/sanoojes/spicetify-lucid/blob/main/src/components/background/Background.tsx) and [color cache](https://github.com/sanoojes/spicetify-lucid/blob/main/src/features/setColors.ts) | Artwork can inform a visual world; color work can be cached. | Recompute a small local tint when the cover changes; preserve stable contrast and recording colors. |
| [Beautiful Lyrics styling](https://github.com/surfbryce/beautiful-lyrics/blob/main/Extension/Source/Stylings/Lyrics.scss) and [scroll controller](https://github.com/surfbryce/beautiful-lyrics/blob/main/Extension/Source/Modules/LyricsRenderer/LyricsScroller.ts) | Active-line hierarchy and interruption of auto-scroll by manual interaction. | Use readable emphasis without text blur, enlarged lyric jumps or removed keyboard focus. |
| [Full Screen lifecycle](https://github.com/daksh2k/Spicetify-stuff/blob/master/Extensions/full-screen/src/app.tsx) | Explicit focus mode, exit and activation state. | One task can own the island, with a visible Close and normal pointer behavior. |
| [Marketplace snippets](https://github.com/spicetify/marketplace/blob/main/resources/snippets.json) | Hover Panels uses progressive reveal; Smooth Progress/Volume interpolates updates. | Keep keyboard/explicit-open paths and Reduce Motion. Rebase progress at seek/pause/track changes. |

Repository declarations reviewed were Comfy's WTFPL, Lucid's AGPL, Full Screen's
MIT and Marketplace's MIT. Each third-party item needs its own license check;
Beautiful Lyrics reuse permission was not established. The prototype's icons,
layout and interactions are original. Browser fullscreen/DOM overlays do not
establish native keep-on-top behavior.

## Feature order and current status

| Priority | Feature | Current evidence and next integration |
| --- | --- | --- |
| 1 | Global dictation with unmistakable notch state | Native Command double-tap and two-second hold paths, guarded cursor insertion and History already exist. This patch adds missing-setup feedback, measured system-audio levels and preserved capture start/stop times. Live global dictation still needs a device check. |
| 2 | Live meeting words and markers | Browser concept demonstrates partial/final lines, Pause, actions and waveform/dots using sample data. Native transcription still starts after recording stops. Stream audio and retain timed partial/final segments before promoting this UI. |
| 3 | Cursor-led Guide | Browser demo highlights and activates real controls within its dummy app. Existing native guidance supports a narrow reviewed path; general cross-app action is future work. Use Accessibility targets first, OCR fallback, an explicit action, then re-observe. |
| 4 | Conversation to follow-up | Use the existing source-linked review, local notes, action candidates and Gmail draft handoff. Add a meeting Mark action that links a point to its supporting time range; keep commitments reviewable. |
| 5 | Small, deliberate local memory | Keep raw text, selected notes, confirmed spellings and reusable workflows. Distinguish facts from model suggestions. Save a reversible recipe when requested; do not retain every screen video by default. |
| 6 | Personal presentation privacy | Prototype hides the island inside its simulated desktop. Validate native app/window sharing and an explicit hidden-state control; do not claim universal capture exclusion. |

Guide should observe the chosen application, point at a verifiable control,
explain the next step, act when asked, and read the result. It does not teach a
new application by placing a transcript near the camera. Screen capture and
local learning require explicit scopes, retention controls and reviewable
memory. Use existing models and optional chosen providers; no new foundation
model is needed to prototype the interaction.

Apple now documents `NSWindow.SharingType.none` as a legacy constant macOS no
longer uses. A blanket “invisible on every screen share” promise would therefore
be false. br0 can filter its own ScreenCaptureKit streams, but cannot impose a
filter on another app's capture. Prefer sharing a chosen application/window and
provide an honest Hide control. [Window sharing](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum),
[capture filters](https://developer.apple.com/documentation/screencapturekit/sccontentfilter).
Face/password login is explicitly on hold.

## Accuracy plan

[The Granola/Wispr research](BR0-TRANSCRIPTION-DIRECTION.md) records actual REA
package evidence and primary documentation. A level graph and polished prose
do not prove recognized words are correct. Keep raw recognition, dictionary
hints, optional editing and diarization separate. First add bounded streaming
partials/finals to Apple's existing local path. Then compare a relevant engine
only on measured failures, using the same consented clips and critical terms.
Yogurt's documented live/final two-stage approach and WhisperKit's confirmed/
unconfirmed segment model are useful references. Do not claim that either makes
br0 more accurate without measurements.

## Artifacts and verification

Open `preview/notch-lab/index.html` through its local HTTP server on port 8796.
The workbench exposes three outlines, width choices, artwork tint, clipboard,
dictation, meeting, Guide, Reader, Reduced Motion and a tour. It clearly labels
synthetic data, page-local Command handling and the presentation simulation.

Browser checks cover widths 560/460/368 and a 390-pixel page, actual clipboard
writes/denial, consent, sample partial/final transitions, pause, notes, Guide
steps and sample insertion receipts. Source/build checks belong to the native
app. The independent final pass checks readable functional text, visible action
bounds and fresh screenshots. See `preview/notch-lab/qa/` and
`.build/notch-lab-final-qa.log` for the exact final outcome.

The recorded browser videos are motion studies, not generated claims of native
behavior. The initial MP4 is 14.2 seconds; the final capture is regenerated after
legibility fixes. Image prompts and originals are retained. Nothing was deployed
publicly or installed over the running app.
