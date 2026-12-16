# br0 private alpha checks

## 1.6.1 build 36 · 26 November 2026

| Check | Verified result |
| --- | --- |
| Native suite | 233 tests passed in 41 suites, including appearance persistence, ASCII geometry and native layout renders. |
| Notch layout | Fold, Relay and Eclipse each rendered at 580 and 620 points with a black camera reserve and the orb in its expected lane. The run includes 40 native PNGs under `.build/br0-1.6.1-design`. |
| Artwork motion | A six-second, 24 fps native fixture movie on Apple M4 uses the same nine source files as the build. At 0.75 seconds, 81.17% of the music area changed and zero pixels outside it changed. The minimum artist contrast across four synthetic covers was 6.12:1. [Movie and measurement method](design/notch-concepts-2026-11-25/motion/MOTION-EVIDENCE.md) |
| Packaged app | The ZIP was extracted independently. Both the app and MediaRemoteAdapter contain arm64 and x86_64. Strict deep signature verification and all ten packaged self-checks passed. |
| Normal launch | The normal workspace opened as the only br0 process (PID 83784 at verification). The saved conversation digest matched before and after the upgrade. |
| Physical hover | The 26 November 1.6.1 check found the console locked and display asleep. It issued no pointer input. Live background-app hover remains unverified on an awake Mac. |
| Design records | Impeccable Doctor reported zero findings with its rule registry available after the motion tokens and layout breakpoint were updated. |
| Artifact | `dist/br0-1.6.1/release/br0-1.6.1.zip`, 5,442,189 bytes. SHA-256 `aeca0989d756e23dfb79e5c9b41080af7a86056b2e97182346775f6728e682cf`. |

The motion movie and layout screenshots use synthetic media and an isolated native fixture. This build uses local ad hoc signing. The packaged checks cover launch and diagnostics. Voice capture with a real microphone, an actual meeting, an owner-authenticated export and public distribution each require a separate test.

## 1.5.2 build 34 · 25 November 2026

The music-only notch refinement is running from
`dist/br0-1.5.2/release/br0.app`, PID 11872 at verification. One br0 copy runs.

- **206 tests / 37 suites**, all passed with native rendering/window flags and
  no skips. Real Metal pixel comparison at 0.75 s exceeds 0.015 meanRGBdelta and
  15% changed pixels, independently of text/metadata; deterministic repeat passes.
- **21 native notch artifacts** cover artwork brightness/playback/Reduce
  Motion,368–600pt layouts, meeting prompts and wide/narrow Calendar setup.
  Sampled music pixels are colored; camera/header/calendar/footer remain black;
  both bottom edges have one baseline. Small controls retain native hit areas.
- Two generated concept images and exact prompts preceded implementation in
  docs/design/notch-music-bay. They are concepts, not shipping screenshots.
- Extracted ZIP: strict deep signatures, arm64/x86_64 app and adapter,
  archive integrity, bundled Kawarp MIT/provenance and **10/10 self-checks** pass.
- ZIP: **5,122,275 bytes**; SHA-256
  `a48ec558f5c99469ca02782463049ab388097b85b325141ac1c4cf847852b095`.
- Conversation checksum unchanged. Hover-check pointer restored. Impeccable
  Doctor findings empty. No user recording, model request, playback command,
  permission grant, email, publication or extra runtime setup.

Normal-app diagnostics reported approximately 20 fps while visible and playing.
A final held-content screen capture was unavailable once the display slept;
CGDisplayIsAsleep returned true and the renderer correctly stopped. Do not claim
an image-based live-motion pass for 1.5.2. GPU motion and offscreen layout checks
above are distinct evidence. The temporary unique-ID native preview auto-exited,
starts no production services and retains no user data. Verify the on-screen
result while awake. Main-window compact launch geometry was not reverified in
this release; it was observed maximized. This remains a locally signed private
alpha without notarized public-distribution validation.

## 1.5.1 build 33 · 24 November 2026

The final app is running from `dist/br0-1.5.1/release/br0.app`, PID 97504 at
verification. Only this br0 copy runs. The previous bundles are retained.

- Native suite: **204 tests / 37 suites**, all passed with native notch/design/
  window flags enabled and no skips. Covers the real Metal shader, image pixels,
  pause/visibility, stale voice callbacks and speaker-tail interruption, settings
  cancellation, personal memory bounds/provenance/export/delete, reviewed native
  navigation scope and existing local-only policy/recovery flows.
- Native visual fixtures: **32** light/dark artifacts, including listening,
  transcribing, personal memory and setup. These use copied isolated sources,
  temporary data and disabled services. Their source manifest and log are in
  `.build/companion-review`; source snapshots are not real-user UI interactions.
- Real packaged launch: compact **460×510**, after fixing an intermediate
  1.5.0 maximum-size restoration regression. Notch **560×210 at x455/y0**.
  Current YouTube video cover/title present; hover reveals it. Two actual
  compositor frames three seconds apart yield mean RGB delta **0.0085986979**
  (> unchanged 0.003 threshold). The renderer pauses when hidden/occluded,
  paused, sleeping or reduced motion. Pointer restored after the check.
- The test-runner's temporary motion window was reported occluded by macOS and
  did not pass its temporal assertion. Its threshold/gate was not weakened.
  The real normal-app captures above supply the live-motion evidence instead.
- ZIP extracted independently: strict deep signatures, universal arm64/x86_64
  app and adapter, archive integrity and **10/10 self-checks** passed. Kawarp's
  full MIT license and pinned revision included in Resources/Kawarp.
- ZIP size **5,115,045 bytes**; SHA-256
  `9e1f6a233849895eceef2d1286d51b8abb60f9d1f3c4cac3d13548fcad8dd49a`.
- Saved conversation checksum unchanged across normal quit/launch. No data reset,
  private capture publication, recording, AI request, audio playback or playback
  control, permission grant, email or cloud connection was made. Impeccable
  Doctor findings empty with its rule registry available.

The new voice mode uses finalized on-device transcription and a deliberate
Finish turn. It needs Microphone/Speech/local-model setup and actual consented
voice/echo/latency validation. No streaming recognition, automatic VAD or live
speaker diarization claim. Memory is manually confirmed/selected, not automatic
model training. Broader Guide is limited to selected native navigation and has
not been clicked live because host Accessibility is unavailable. Calendar
permission and a real meeting capture remain user-dependent checks. This is a
locally ad hoc signed private alpha, not a notarized public distribution.

## 1.4.0 build 31 · 24 November 2026

The companion/workspace redesign and whole-notch artwork are running at
`dist/br0-1.4.0/release/br0.app`. All **183 native tests in 34 suites passed**
with no skips, including cloud-request rejection before transport or archive
mutation, source/draft preservation, old-profile migration, cache/palette/alpha
checks and camera/top-wing/Calendar pixel coverage. The final isolated layout
job rendered 24 synthetic light/dark states, plus two real compositor frames.
Their mean RGB change was **0.0148835**, above the unchanged 0.003 motion check.
This proves this fixture moves; it does not measure energy use or beat sync.

The extracted universal package passed strict deep ad hoc signature checks,
ZIP integrity and all ten executable self-checks. App and media adapter each
contain arm64 and x86_64. The inspected 1.3.0 copy quit normally; only 1.4.0
was running afterward (PID 65787). The real companion is 460×510 points and
the hover-revealed notch is 560×210 at x455/y0. Published browser-video artwork
and Play/Pause state appeared across the entire open notch. Two actual notch
frames three seconds apart had mean RGB change 0.0249667. Leaving hides it;
the pointer was restored. The saved conversation hash was unchanged.

No model request, real recording, playback control, permission grant or public
release occurred. The new locally signed app currently shows Voice setup and
Calendar Connect. Native Accessibility remains unavailable to the host, so this
pass does not establish live keyboard/button/VoiceOver or capture accuracy.
Local endpoints must themselves run downloaded local models; br0 cannot attest
an independently installed server's internals. Cloud fallback is blocked.

Native logs: `.build/br0-local-final-test.log`, `.build/companion-review/render.log`,
`.build/br0-1.4.0-package-check.json`, `.build/br0-1.4.0-live-check.json`.
The real workspace screenshots contain private conversation text; keep private.
Generated concepts and prompts: `docs/design/app-redesign/`.

Archive `dist/br0-1.4.0/release/br0-1.4.0.zip` · 4,737,111 bytes · SHA-256
`8ab26659dc715cea706db64c5dc700af2f17364ff3963dcdbd899b090597daef`.

## 1.2.4 build 28 · 24 November 2026

Applies Sidekick to the native notch. All **172 tests in 33 suites passed**, with
no skips, including new contour geometry and bitmap-alpha assertions. Wide,
narrow, consent and source-harness Clipboard renders were inspected. The freshly
extracted universal ZIP passed strict deep signatures, archive checks and ten
executable self-checks; both binaries contain arm64 and x86_64.

Normally quit the inspected idle 1.2.0 copy and launched 1.2.4. The normal
workspace passed its on-screen check. Real hover revealed the new notch at
560×210 points with top-origin y0; moving away hid it. Spotify artwork and the
current Calendar event were observed. The saved conversation's hash was
unchanged. Accessibility is unavailable, so live button/Clipboard/keyboard/
VoiceOver and new capture/transport actions are not claimed. No recording,
model request, permission grant or public distribution occurred.

See [native integration evidence](BR0-NATIVE-SIDEKICK-2026-11-24.md) for logs,
render paths, source changes and remaining distribution checks.

Archive `dist/br0-1.2.4/release/br0-1.2.4.zip` · 4,697,354 bytes · SHA-256
`1206720f0647aeadbe9ecb8f94b4af3da54971147905b3993296896388da371b`.

## 1.2.3 build 27 · 24 November 2026

Packages measured meeting audio-level feedback, capture time receipts retained
through recovery/export, and visible missing-setup feedback. All **170 tests in
33 suites passed**, with no skips. The extracted universal app passed strict
deep ad hoc signature verification, ZIP integrity and all ten executable
self-checks. Both app and media adapter contain arm64/x86_64. Normal native
launch and live capture/insertion remain unverified; the running app was not
replaced. No new permissions, real recording or model request was used.

The Sidekick/Bridge/Focus design images, browser motion study, cursor Guide and
synthetic transcript/ASCII-inspired graph are separate concept artifacts.
See [the complete checkpoint](BR0-NOTCH-NEXT-CHECKS.md) for exact test, render,
research, capture/privacy boundaries and package receipts.

Archive `dist/br0-1.2.3/release/br0-1.2.3.zip` · 4,657,961 bytes · SHA-256
`d5c5773efbf78b5507097dd048def30ffeb2e839e7b5d7717910878f3a1ec8de`.

## 1.2.2 build 26 · 23 November 2026

The Impeccable/Unslop pass fixes dirty draft dismissal, compact example access,
writing-preference limit feedback, source-quotation/filename preservation and
inaccurate recording/deletion copy. See
[the design and writing review](BR0-DESIGN-UNSLOP-REVIEW-2026-11-23.md).

All **160 native tests in 31 suites passed**, with no skips, using
`BR0_VERIFY_NATIVE_NOTCH=1`, `BR0_RENDER_DESIGN=1` and
`BR0_VERIFY_NATIVE_WINDOWS=1`. Four new writing regressions cover filenames,
exact source quotations, overlapping protected text and idempotence. Separate
current-source offscreen fixtures produced 14 light/dark images for compact
empty/example layouts, dirty review content and the preference-limit state.
These renders prove bounded content layout, not live confirmation, scrolling,
save behavior or VoiceOver. Fresh notch prompt/dashboard fixtures were inspected.

Doctor initially reported three setup findings; its final report is empty.
The sidecar and target brief metadata are current, comp-first is saved for future
landing/showcase work, and the hook manifest is wired. Hook activation still
depends on the harness loading/trusting it; this session does not prove that.
The tool's platform enum lacks macOS, so its fallback web detector does not
establish native UI coverage. PRODUCT.md preserves the correct platform.

The freshly extracted universal ZIP passed all ten executable self-checks,
strict deep ad hoc signatures, ZIP integrity and bundle/version checks. App and
media adapter contain arm64 and x86_64. All 55 entries are inside br0.app;
private docs, reference media and render fixtures are excluded. Logs:
`.build/br0-design-unslop-native-test.log`, `.build/br0-1.2.2-release.log`,
`.build/br0-1.2.2-selftest.log`, `.build/br0-1.2.2-signature.log`,
`.build/br0-1.2.2-package-check.json` and `.build/design-unslop-review/render.log`.

Normal GUI launch and live Play/Pause remain pending because desktop control
is unavailable. The last observed running copy was 1.2.0 build 24. This pass did
not quit or replace it, make a model request, capture audio, grant permissions
or publish a release. Intel runtime, Developer ID signing, notarization and
clean-machine installation remain open.

Archive `dist/br0-1.2.2/release/br0-1.2.2.zip` · 4,600,851 bytes · SHA-256
`4254d48ae08b93f8ba5fe9f81db6ca963afddd878ea317649cd8ad53694900ac`.

## 1.2.1 build 25 · 23 November 2026

All **156 tests in 31 suites passed with no skips**, using native notch,
window and render flags outside the restricted host. New cases cover the
in-memory reader, background-app versus sleep lifecycle, image type/size
limits, untitled sessions, explicit Play/Pause, delayed state without repeated
commands, and the bounded polling queue. Independent source reviews found no
material reader/artwork/busy-lock issue. Queue drain has a small task-scheduling
ordering window; strict global request ordering is not established.

The freshly extracted release passed all ten executable self-checks, strict
deep ad hoc signatures and ZIP integrity. Both app and media framework contain
arm64 and x86_64. All 55 archive entries remain under br0.app; no research,
NotchPeek source, reference media or private documents are included. Logs:
`.build/br0-1.2.1-native-test.log`, `.build/br0-1.2.1-release.log`,
`.build/br0-1.2.1-selftest.log`.

Live observations before desktop tools were removed:

- Changed Settings from Music to All apps and observed the saved selection.
- Opened the intermediate packaged reader through reply More. The native
  520×210-point panel retained the camera header and exposed all controls.
  Next line changed progress from 0 to 0.125; Larger text reflowed the same
  passage. Auto-scroll/hover motion and keyboard actions were covered by
  fixtures, not fully exercised in the live UI.
- On build 24, the notch displayed the currently playing Brave Hotstar video
  title and playback controls. Its normal on-screen screenshot was inspected
  after an initial capture caught the opening transition. A metadata read
  confirmed that source provided no artworkData/MIME, matching the app-icon
  fallback. Real album-cover display is not claimed; image fixtures passed.
- Live build-24 Pause clicks via AX and coordinates left playing true. A
  separate explicit Pause1 helper probe changed that same Brave session to
  false; Play0 ultimately restored true after another explicit request.
  Helper dispatch success alone was never treated as playback confirmation.

Build 25 fixes explicit command selection and the polling drop race, but its
normal GUI entry and button action have **not** been observed: desktop-control
tools disappeared at interruption. Last observed running build was 1.2.0 (24).
Do not substitute the passing tests/self-checks for that pending device check.
No new audio capture, model request or security permission was used. The saved
conversation was preserved through intermediate upgrades. Intel execution,
Developer ID signing, notarization and clean-machine installation remain open.

Archive `dist/br0-1.2.1/release/br0-1.2.1.zip` · 4,562,275 bytes · SHA-256
`e5d43c196ce7e23100dd337135df42ff36cea86268458ebfb38854811797e957`.

## 1.1.8 build 22 · 23 November 2026

Packages the weekly meeting-checkpoint export fix. All **131 Swift tests in
29 suites passed**, with no skips, using `BR0_VERIFY_NATIVE_NOTCH=1`,
`BR0_RENDER_DESIGN=1` and `BR0_VERIFY_NATIVE_WINDOWS=1`. The native fixtures ran
outside the restricted filesystem host and used private synthetic pasteboards;
the earlier seven pasteboard-test failures did not recur. The two new
regressions retain identical staged meeting data across local export/deletion
and reject a symlinked checkpoint folder with partial-export rollback.
Offscreen render accessibility remains unavailable at some widths; passing
the fixture is not a live Clipboard interaction claim.

The freshly extracted universal ZIP passed strict deep ad hoc signature checks
and all ten executable self-checks. Both the app and MediaRemoteAdapter framework
contain arm64 and x86_64. ZIP integrity passed; its 55 entries are confined to
br0.app and contain no private docs, research caches or reference media.
Logs: `.build/br0-1.1.8-native-test.log`, `.build/br0-1.1.8-release.log` and
`.build/br0-1.1.8-selftest.log`.

Opened `dist/br0-1.1.8/release/br0.app` normally. About displayed **1.1.8 (22)**
and `script/check_window.swift` confirmed its workspace on screen. The existing
conversation, source reference and Apple Intelligence selection were restored;
the saved conversation's hash was unchanged. Initial automatic approval review
rejected quitting because unsaved state had not been established. The visible
conversation was then matched to the local archive, the composer was empty,
and enabled capture-blocked controls confirmed idle state. A normal quit/relaunch
then succeeded. No request was resubmitted and no recording or new permission
was started.

The ZIP is a local ad hoc build. Developer ID signing, notarization, Intel
runtime and clean-machine installation remain open, as do the earlier live
playback, keyboard dictation, two-sided call and speaker-attribution checks.
No user data was exported/deleted through the live UI; the export-resume proof
uses isolated temporary fixture roots. This release adds no import UI.

Archive `dist/br0-1.1.8/release/br0-1.1.8.zip` · 4,313,018 bytes · SHA-256
`c74d99af252236d8d10960df479be98cc51e0e09b3644820f0d7e60be9c89bd3`.

## 1.1.7 build 21 · 20 November 2026

All 129 Swift tests in 29 suites passed with native notch, window-sizing and
offscreen design checks enabled. The window suite includes a real pre-display
`NSWindow.update()` event, restoration completion, visible background windows,
fullscreen deferral and preservation of later manual resizing. These AppKit
fixtures are distinct from the packaged SwiftUI launch check below. All ten
packaged executable self-checks passed. Logs are `.build/br0-design-native-test.log`,
`.build/br0-design-selftest.log` and `.build/br0-design-release.log`.

Opened the final `dist/br0-design/release/br0.app` through its normal entry
point after quitting from the expanded workspace. Its compact screenshot was
920×1020 pixels at 2×, corresponding to 460×510 logical points. Expand/Compact
preserved the existing conversation and selected provider. The actual notch
dashboard rendered at 1040×420 pixels (520×210 points), with a complete wordmark,
camera-reserved header and readable coral Type control. Existing user text was
not resubmitted. Recent/Favorites selection was exercised earlier in the design
pass; final attempts to reopen Clipboard were interrupted by desktop state
changes, so no final-build clipboard interaction coverage is claimed.

Nine synthetic dashboard/Clipboard/meeting-prompt renders at 368, 460 and 530
points were inspected. Six inert renders of the exact recording/result view
confirmed readable Finish/Copy controls at attached 310 and 260-point widths
and floating 310-point width. These never-key fixtures made no audio capture
and do not establish live action, VoiceOver or screen-reader focus behavior.
Artifacts remain under `.build/design-review/` and are excluded from the app.

The extracted ZIP passed strict deep ad hoc signature and integrity checks.
Both the app and BSD MediaRemoteAdapter framework contain arm64 and x86_64.
Archive contents contain no private docs, design-review cache or reference media.
Developer ID signing, notarization, Intel runtime and clean-machine installation
remain open. Microphone access was not available in this build's live UI;
no permission was granted during design verification. Real keyboard dictation,
browser playback, Calendar recording prompts, two-sided calls, speaker labeling,
VoiceOver and live appearance/motion changes remain separate work. Speaker
diarization/naming is not implemented.

Archive `dist/br0-design/release/br0-1.1.7.zip` · 4,313,153 bytes · SHA-256
`39f1c63662cffdbe76d96124f2952ef646ae5194aa2894669ce1c1c2b1d19a18`.

## 1.1.6 build 20 · 19 November 2026

All 120 Swift tests in 27 suites passed with `BR0_VERIFY_NATIVE_NOTCH=1`,
including actual AppKit reveal/hide and top-edge checks, private pasteboard
transactions, ten-item favorites persistence, meeting-prompt receipts and
Command gesture policies. The nine paste fixtures use injected senders;
they do not paste into another app or record sound. All 10 packaged executable
self-checks passed. Logs are `.build/br0-island-native-test.log`,
`.build/br0-island-selftest.log` and `.build/br0-island-release.log`.

The universal release includes arm64 and x86_64 for both br0 and the independently
licensed BSD MediaRemoteAdapter framework. Strict ad hoc signature and ZIP
integrity checks passed. No Foundation model, competitor binary, reference video,
private research or personal data is bundled. The system media helper previously
returned no active session; browser playback and shuffle still need a live test.

The new contour fills both top wings around the measured camera area. On the
previously measured 1470×956-point display the preferred panel is 520×210 points.
The native fixture confirms the actual display-top anchor and hidden idle state.
Rendered visual QA of the packaged build, real keyboard dictation/insertion,
Calendar consent delivery and a two-sided meeting remain unobserved.

The desktop-control connection closed during the final relaunch attempt and
stayed unavailable on one safe retry. The earlier br0 process was not quit,
so its unfinished draft was left intact. REA inspection also returned
Transport closed on its initial call and one safe retry. No successful REA
inventory of build 20 or normal GUI relaunch is claimed. Reconnect the desktop
tools, check for an active recording and preserve the draft before relaunching.

Speaker diarization and participant naming are not implemented. This release
records mic and Mac audio on explicit consent and generates notes from the
transcript. It does not silently join a meeting or suppress system indicators.
Developer ID signing, notarization, clean-machine installation and Intel runtime
verification remain separate from the passing local ad hoc package checks.

Archive `dist/br0-island/release/br0-1.1.6.zip` · 4,175,321 bytes · SHA-256
`1a61b7d9344e98d82a6f5e68eac81602a96a889c6785c765d013aaf45bf8f168`.


## 1.1.5 build 19 · 17 November 2026

92 Swift tests across 23 suites and all 10 packaged checks passed. The native
fixtures used the Mac's actual camera cutout to check hidden idle, reminder
reveal, opening the hub, flush placement and hiding. The native clipboard
fixture used a named synthetic pasteboard. It confirmed that copying restores
the full entry and preserves line breaks. The calendar fixture covered just
before the Join window, the start and end, an offline event and a provider
mismatch.

The ZIP extract passed strict ad hoc signature verification and includes
arm64 and x86_64. REA recorded the final app inventory as
`ev_bdfce6f3cbfbd02ca8cdf5c565df72ebef9f70b9de61839cee0cd112fcfe3439`.
The live workspace launch guard found another copy running and left it open.
Real Calendar permission, a live meeting link and keyboard interaction in the
signed app were not exercised.

Archive `dist/br0-next/release/br0-1.1.5.zip` · 3,838,043 bytes · SHA-256
`b0bbe8ad56ecc8f201506724ea6e9a4cb4c9e2a24c13cfd1d80557e2232a7f10`.

## 1.1.4 build 18 · 17 November 2026

The development Mac reported 1470 × 956 logical points and a 179 × 32-point
camera cutout. The layout gives that screen a 368 × 220-point open panel.
Fixtures cover multiple logical widths, an asymmetric camera with an off-origin
display and side Dock, and the silhouette throughout its reveal.

All 89 Swift tests in 23 suites and all 10 packaged self-checks passed. The
extracted universal ZIP passed strict ad hoc signature verification. Build 18
is packaged separately while build 17 is running. Live launch, hover, reminder
delivery and clipboard-to-Ask still need a native interaction check on build 18.

Archive `dist/br0-responsive/release/br0-1.1.4.zip` · 3,772,394 bytes · SHA-256
`e7a2ea3412833b3d244ed720b43b8ccb1adf59f139c2d52feca5809573edf1d6`.

## 1.1.3 build 17 · 17 November 2026

The updated app opened on the development Mac with its notch panel hidden.
The workspace menu opened the panel flush with the camera edge. Closing it
removed the panel, and subsequent pointer movement produced repeated reveal
and hide transitions. Tests cover the activation zone and reminder visibility.
Delivery of a scheduled macOS reminder was not exercised.

All 86 Swift tests in 23 suites passed. The extracted universal ZIP passed
strict signature checks and all 10 packaged self-checks. Updated the three
existing br0 launch paths to build 17.

Archive `dist/br0-compact/release/br0-1.1.3.zip` · 3,734,602 bytes · SHA-256
`d47331612d91caf75f45a1ea12a18c96994c8731378a878f9a8539493da10f64`.

## 1.1.2 build 16 · 17 November 2026

| Check | Result |
| --- | --- |
| Launch | Opened the updated bundle on the development Mac. AppKit layout exceptions affected the previous br0 builds. The shared AppKit container now owns floating panel sizing. The three existing br0 bundle paths were updated to build 16. |
| Actual notch placement | On the development Mac, AppKit reported the screen top, requested panel top and actual panel top at 956 points at launch and throughout expansion and collapse. The camera-width black top and shorter collapsed body were visible in the panel crop. |
| Live controls | Opened the notch from the workspace menu, checked Calendar and playback controls, opened Clipboard, returned to the hub and collapsed it. Calendar, playback authorization and system clipboard capture were left for opt-in. |
| Automated checks | 85 tests across 23 suites and all 10 packaged self-checks passed. The freshly extracted universal ZIP passed strict ad hoc signature verification. |

Archive `dist/br0-compact/release/br0-1.1.2.zip` · 3,687,660 bytes · SHA-256
`2815b1423f7cfba6b1170861304708c9e21bc878514b0dc2f13e7be9f214d329`.

## 1.1.0 build 14 · 16 November 2026

| Check | Result |
| --- | --- |
| Swift and package | 81 tests in 22 suites and all 10 executable self-checks passed. The extracted package passed strict ad hoc signature and ZIP integrity checks. Its binary includes arm64 and x86_64. |
| Compact native window | Opened on Apple silicon at 460 points wide. Checked the scroll position, pinned composer, Today and Teach entry points, draft and Yap continuity during expand/compact, and the Keep working response to New conversation. |
| Login and morning | macOS reported Start br0 at login enabled for the packaged app. Morning check-in and idle notch were enabled. Native Today preview opened. A real login and next-morning wake were not exercised. |
| Teaching | The native sheet opened and handed the ChatGPT link to the browser. The selected-window Watch and native ChatGPT toolbar click require a live permission test. |
| Notch | Swift geometry and build checks passed. Real hover animation, focus and playback still need device verification. |
| Writing | The on-device model correctly identified Monday and eight seats and rejected a claimed repeated pattern on follow-up. A later draft added a misleading subject and source lines despite the prompt. Keep drafts reviewable and evaluate each model on writing fidelity. |

Archive `dist/br0-compact/release/br0-1.1.0.zip` · 3,588,722 bytes · SHA-256
`c92fec992f7f4d7774cd73e25a4415fa53b7f0916c5158f5c34f33bd83e882b9`.

## 0.9.0 build 12 · 16 November 2026

| Check | Actual result |
| --- | --- |
| Swift suite | 66 tests in 19 suites passed. Coverage includes both excerpts through saved history, rejected third attachments, the library excerpt range, Yap raw recovery, writing examples, Gmail compose parameters and OpenRouter fixture routing. |
| Extracted package | All 10 self-checks passed. Strict ad-hoc signature verification and ZIP integrity passed. The ZIP includes arm64 and x86_64 and the new icon. |
| Live Apple Intelligence | Three synthetic requests. The model flagged a six-month build without user feedback and suggested a small prototype. It distinguished Friday/12 proposed from Monday/8 agreed and preserved the open commitment in the follow-up. The email added a generic closing line. Prompt guidance needs further testing across providers. |
| Native interaction and deployment | Earlier workspace launch verified on the development Mac. The computer-use inspection timed out during the upgrade. The final native interaction pass, signed-in Gmail, authenticated OpenRouter, physical shortcut and meeting capture remain open. The local package is ad-hoc signed. |

Archive `dist/br0/release/br0-0.9.0.zip` · 2,421,452 bytes · SHA-256
`d510b2a8b9b85e2c64217ce6a20fcd72fcf47e38bc00078fd69690c945456d8e`.

## 0.7.0 build 9 · 16 November 2026

| Check | Actual result |
| --- | --- |
| Swift suite | 57 tests in 15 suites passed, including Command timing, source and style encoding, the Gemini request fixture, audio alignment and checkpoint retries. |
| Extracted package | All 10 executable self-checks passed. Strict ad-hoc signature verification and ZIP integrity passed. The archive contains arm64 and x86_64, the new icon and the bundled typography. |
| Normal startup | The release app opened a 735 × 923 logical-point workspace on the development Mac. |
| Live devices and distribution | Real shortcut, two-sided meeting audio, calendar admission, long calls, cloud credentials, Intel runtime and clean-machine installation are pending. Developer ID signing and notarization are pending. |

Archive `dist/br0/release/br0-0.7.0.zip` · 2,200,937 bytes · SHA-256
`ceade854da88ca551d2547297ebbb8be75f0dfa4a72f66b329cb1f12227e1aa8`.

## 0.6.0 build 8 · 16 November 2026

| Check | Actual result |
| --- | --- |
| Swift regression suite | 45 tests in 12 suites passed, including calendar consent/expiry/ownership, checked storage failure, compact knowledge, edited-source retention, export/delete the real variable-font axes and background completion of the legacy speech-permission callback. |
| Packaged entry checks | A newly extracted universal ZIP passed strict signature verification and all 10 executable self-checks. The actual Bricolage face and semibold weight resolve from packaged resources. arm64 and x86_64 slices are present; only Apple silicon executed. |
| Normal 0.6 startup | Process stayed running and created a 735 × 923 logical-point workspace. The on-screen-only check timed out; metadata showed the workspace outside the current on-screen set. This is window creation evidence, not an on-screen interaction pass. |
| Archive | ZIP integrity passed. 3,265,418 bytes compressed. No private research documents, analysis bundles or local MiroFish files are included. |
| Real model/UI evidence | The earlier redesigned native build used Apple Intelligence on a synthetic Friday-request/Monday-agreement source and returned Monday without em dash or assistant signature. Changing 12 to 20 raised the numeric aid and reset the source-review check. |
| Final native visual scope | REA observed a 735 × 923 logical-point Ask window. The complete post-font-fix/0.6 feature matrix remains unverified: CUA became unavailable and REA's host lacks Accessibility for view-changing tests. No permission was granted. The rendered finish review remains partial/recapture. |
| Static review | Fixed unique knowledge-result identity, expired-plan display state and fail-closed calendar reconciliation. The reviewer confirmed the specific stale-consent fix in source. This is not a full GUI or live-capture verdict. |
| Web companion | Local Three.js r170 and bundled font, synthetic data, no model request. Browser QA covered attachment gating, editing/copy/reset, reduced motion, module fallback and widths 320/390/768/1024/1440 without horizontal overflow; no external requests or JS errors were observed. Root inspected desktop/mobile screenshots. Local HTTP server returned 200. |

Live calendar permissions, call admission, actual Mac-audio recording, microphone
plus system audio, long meetings, language fidelity, final complete native
light/narrow/saved-work UI states, Intel execution, Developer ID signing,
notarization and clean-machine installation remain open. A prepared calendar
meeting opens its supported link and records only Mac audio after explicit
arming; it does not guarantee unattended joining or capture the microphone.

The app is an ad-hoc-signed local alpha. No public deployment or release was
published. The weekly improvement heartbeat is active in Codex; the portable
process and remaining tests are in IMPROVEMENT-LOOP.md and HANDOFF.md.

## 0.4.0 · 16 November 2026

The Swift suite passed 19 tests. New coverage checks dash normalization,
the unwanted signature observed in 0.3.0, casual and mixed-language phrasing
in text, bounded vocabulary, and persistent follow-up completion and reopening.
The universal app opened its native workspace with the Follow-ups entry.
Selected-text attachment across apps still needs a test with Accessibility
granted. Test actual slang and code-switching recognition on real speech before
making coverage or accuracy claims. The new text fixtures verify cleanup,
and the on-device recognizer still needs to hear the words correctly.

## 0.3.0 · 16 November 2026

The universal ZIP is built with arm64 and x86_64 slices and ad-hoc signing.
The archive was extracted to a scratch directory, its signature was verified,
and its executable passed all eight packaged self-checks. The Swift suite
passed 12 tests, including synthetic Ollama and OpenAI-compatible requests,
error handling, cancellation and credential scoping.

On this Apple silicon Mac, the normal native app window opened and loaded a
synthetic meeting example into the editable composer. Apple Intelligence
generated a reply on device. The first attached-source test reversed who
would send the proposal. The revised prompt and example clarified the people
and commitments. The retry correctly put the Friday proposal and 12-seat cap
in the sender's voice. It still inserted an unwanted Saytuck signature,
which the editor can remove. Repeat these cases before treating the workflow
as suitable for unattended delivery.

The draft editor saved a corrected sample. History reopened its edited text,
original model reply, attached source and processing route. Opening the
packaged app again restored the recent conversation. These checks used
synthetic material. Live microphone permissions, real cross-app insertion,
system audio capture, credentialed cloud providers, a real Ollama model,
Intel execution and public distribution need their own checks.

```sh
./script/build_and_run.sh --test
SAYTUCK_OUTPUT_DIR="$PWD/dist/companion" ./script/build_and_run.sh --zip
codesign --verify --strict dist/companion/release/Saytuck.app
./dist/companion/release/Saytuck.app/Contents/MacOS/Saytuck --selftest
```

## 0.2.0

15 November 2026 · Apple silicon Mac · macOS 27.2 · Swift 6.4 Command Line Tools

## Launch failure

The old app's crash reports recorded `CODESIGNING` termination, with `Taskgated Invalid Signature` and `Invalid Page` indicators. `codesign --verify --strict` rejected the old bundle. The source also contained a malformed duplicated menu-bar branch. The release script now compiles, assembles, and signs the entire bundle in that order, then checks the signature before exporting. The app has a visible workspace and a menu-bar entry.

## Verified

| Check | Observation |
|---|---|
| Native GUI | The repaired SpeakEZ workspace opened. The Saytuck release opened with its icon, Dictation, Meetings, History, and Settings. The sample showed cleaned output and the preserved original transcript. The final clean release opened and its Speech Model changed from Download Model to Ready after setup. |
| Swift regression suite | 5 passed, including writing fidelity, action evidence, idle capture safety and retry-file lifecycle. |
| Packaged smoke suite | 8 passed from a freshly unzipped copy, with temporary storage. |
| ZIP and signature | The ZIP was rebuilt from a freshly unpacked source archive with an empty build directory. ZIP integrity and extracted `.app` signature checked. Its executable has arm64 and x86_64 slices. The GUI was exercised on Apple silicon. |
| System audio writer | Synthetic planar/interleaved PCM produced readable WAV output. Partial recovery and empty-file cleanup were exercised in isolation. |
| Notch geometry | Physical notch, secondary-display coordinates and top/bottom placement checked in an isolated harness. |
| Competitor package inspector | Four installed app metadata scans, three downloaded DMG hashes, and synthetic fixtures for filtering and symlink handling. |

## Remaining validation

- macOS device permissions and the selected locale’s local speech asset are required for physical dictation. The release uses SpeechAnalyzer where available, an explicit model download, and local-only legacy recognition otherwise. The restricted shell reported no equivalent en-US locale for the modern backend, no legacy en-US asset, and denied microphone/speech permission. The Finder-launched app reported a ready modern speech model after setup. A native recognition session still needs to be completed with an audio input. The UI sample proves transcript review, and live transcription still needs a successful device run. An ad-hoc re-signed build can need fresh permission approvals.
- System audio permission denial was observed in the repaired workspace and handled without closing it. A consented microphone or system-audio run, cross-app insertion, long calls, live notch pointer behavior and Intel execution remain unverified.
- macOS disk-image tooling returned `Device not configured` in this environment. The delivered ZIP contains the verified, ad-hoc-signed app. Public distribution still needs Developer ID signing, notarization and a fresh-machine Gatekeeper run. No public release was published.

## Reproduce

```sh
swift test --disable-xctest
./script/build_and_run.sh --verify
./script/build_and_run.sh --zip
codesign --verify --strict --verbose=2 dist/release/Saytuck.app
./dist/release/Saytuck.app/Contents/MacOS/Saytuck --selftest
./dist/release/Saytuck.app/Contents/MacOS/Saytuck --diagnose
```

## Development evidence

Used the DIY Setup system inventory and prior project notes, Ponytail and ECC, a local Graphify Swift structure audit, REA’s bounded inspection and native GUI verification. APEX’s local SearXNG endpoint failed its health check, qmd could not open its index, and Agent Reach’s public GitHub route was blocked by runner DNS and permissions. Competitive claims use primary public sources with separately labeled user reports. External GitHub repositories provided design and dependency candidates, with no additional build-time packages pulled into Saytuck.
