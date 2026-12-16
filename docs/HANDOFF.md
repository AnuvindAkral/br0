# br0 handoff

## Verification checkpoint · 13 December 2026

The recovered shared conversation was reconciled with the current local tree.
`./script/build_and_run.sh --build` completed and the packaged `dist/br0.app`
passed Info.plist lint and strict signature verification. The test command now
compiles and runs 235 tests in 41 suites. It records 26 issues, all concentrated
in PersonalMemory and TextInsertion clipboard scenarios because pasteboard
writes and reads are denied in the restricted execution session. Treat this as
an environment-limited verification result, not a clean suite and not an
automatic product regression. The full evidence is in
[the 13 December learning note](learning/2026-12-13.md).
A 16:16 UTC rebuild and test rerun reproduced the same result, with no source
or product changes made.

Next: verify clipboard and insertion on an awake, unlocked desktop session,
then run the consented same-input dictation latency and fidelity benchmark.
Keep the current local-only policy and do not change models or add features
until that evidence identifies a concrete failure.

## Weekly checkpoint · 7 December 2026

The latest review selected **real-device dictation fidelity and latency on
modest hardware** as the next evidence gap. No fresh X/Reddit signal justified
another feature or a model change. Jev is a hosted typed-decision model, not a
local text generator. AnyJev is a local open-source decision-style candidate,
but has not been measured on the spare RTX 2060 laptop or integrated with br0.
No application code, model settings, permissions or model weights changed.

`swift test --disable-xctest` failed before compilation: the active Command Line
Tools compiler does not match the installed SDK build, and SwiftPM could not
write its shared module cache. Full Xcode is unavailable in this environment.
No UI changed or required a visual review. The full evidence, counterevidence
and device benchmark plan are in [the 7 December learning note](learning/2026-12-07.md).

Next: restore a matching Swift build toolchain; then, when the user is ready,
benchmark the existing local speech path and one alternative with the same
consented audio on the actual Mac and spare laptop. Measure latency, corrected
text, insertion success, recovery and peak memory before changing models.

## Compact companion and color refresh · 4 December 2026

The native app now opens to a 460×510 control surface: voice typing at the
focused cursor, visible user-started meeting capture, the next calendar event,
and one recent transcript/notes preview. Settings and the expanded workspace
remain one click away. The main voice line is conversational; recording still
requires an explicit action. Handy and Yogurt informed interaction patterns only.

The app palette changed from cold blue to soft sage, evergreen, and warm poppy
for light and dark appearances. The compact view uses one calendar connection
action and a single recent-result area instead of repeated status panels. The
design record, Impeccable surface note, and color metadata are updated.

`./script/build_and_run.sh --build` completed successfully. The packaged app
passed `plutil -lint`, strict signature verification and `git diff --check`. A
previous packaged iteration was opened and visually checked in the compact
layout; the latest initial-frame restoration retry compiled, but was not
relaunch-inspected because the user had navigated the active app. No test suite
was run. No microphone, calendar or system-audio permission was granted during
review.

## Current design checkpoint · 4 December 2026

Applied the current visual and interaction direction to the native workspace
and its separate browser showcase. The visual thesis is a personal instrument:
Braun/NASA clarity leads, Mexico '68 contributes restrained geometry, while
Y2K and poster references stay mostly in the playback notch. DESIGN.md now
records the nine visual rules, the behavior principles and their limits, 4pt
spacing, 400–500 type weights, OKLCH palette authoring, nested-radius guidance,
subtle borders and motion boundaries. Human-factors guidance explicitly avoids
FOMO, fake progress and manufactured open loops. “Law of prognostics” is
documented as an uncertainty-display principle, not presented as an established
UX law; “uniform correctness” is flagged as nonstandard wording.

Visible refinements: the browser showcase uses 500-weight display type, a
four-point-aligned control rhythm, OKLCH color values with existing sRGB
fallbacks, blended borders and layered shadows. Decorative status dots and
periods in headings were removed. Review headings now use 500-weight text and
long source labels truncate in the middle while exposing the full label on
hover. Calendar and transcript content were not changed.

`./script/build_and_run.sh --build` completed successfully. `dist/br0.app`
remains build 37. SwiftPM reported user cache permissions and missing
CommandLineTools framework paths, but packaging and signature validation
completed. `git diff --check` passed. No tests were run. A browser visual pass
could not be opened in this session: the local server port was denied and the
Playwright browser reported its Chrome installation missing. The sidecar at
`.impeccable/design.json` is now synchronized with `DESIGN.md` and its updated
component examples. The installed launcher does not provide the documented
`document` command, so only the JSON sidecar was refreshed. `/impeccable doctor`
reports no findings for the updated assistant surface. The skill remains at
v4.9.0 because its in-session guidance forbids updating the skill in the same
session that uses it.

## Generated “Today, together” redesign · 4 December 2026

Used [the generated concept](design/voice-meeting-update/concept.png) as the
native app’s visual reference. The full workspace now opens to Today, with a
compact next-meeting strip, central recording and transcript area, a meeting
notes panel and a docked dictation action. Navigation keeps Today, Meetings and
Dictionary visible; Talk, Dictation, Follow-ups and History remain in More. The
Dictionary edits the local speech vocabulary. Light and dark semantic colors
were tuned to the image’s powder-blue, ink and coral palette. The default
workspace opens at 1180×760; the compact Talk window remains available.

The mock transcript and speaker names in the generated concept are sample
content, so the new UI does not display them as real meeting data. It reports
that transcription and notes appear after capture, which matches the current
product behavior. `./script/build_and_run.sh --build` succeeded and refreshed
`dist/br0.app` (bundle `com.speakez.app`, version 1.7.0, build 37). After launch,
the native window check confirmed the workspace on screen (PID 63061). No test
suite was run. The desktop inspection bridge could not return a screenshot, so
visual confirmation was limited to the native window check. `DESIGN.md` and the
Impeccable sidecar now record the new direction.

Local deployment completed on 4 December 2026. The `--verify` build refreshed
`dist/br0.app`, validated its code signature and bundled media adapter, and the
packaged app passed its built-in self-check (10/10). The first Launch Services
open was blocked by session access; opening the app with system access then
confirmed the br0 workspace on screen
(PID 53752). This is a local ad hoc-signed build, not a notarized public release.

## Wing contour and relaunch · 4 December 2026

The Wing contour now has a live media-side lift: 8 points below 580 points and
14 points from 580 to 620. It sweeps back to the full-height Talk/calendar side.
The same mask is used for cursor hit testing, preventing clicks from landing in
visually clipped corners. Clipboard, Reader, meeting consent and active voice
stay level. Rounded keeps matching corners. The previous implementation left
`sidekickStep` at zero and applied the contour only in offscreen fixtures, so the
generated Wing never appeared in the shipping notch.

`./script/build_and_run.sh --verify` rebuilt `dist/br0.app` and confirmed the
workspace window on screen (PID 71589). The earlier `kLSNoExecutableErr` came
from the restricted command session being unable to reach Launch Services; the
app bundle's executable and signature were present. Opening through the desktop
launch service succeeded with system access. **NotchTests: 21 passed, 2 skipped.**
Native offscreen design render: **4 passed**, including all three arrangements,
six widths, the camera reserve, playback art, and the Wing mask. The full suite
ran 235 tests and failed with 26 reported issues; failures surfaced in
`PersonalMemoryTests`. The focused notch suites pass. The Graphify command installed on this Mac does not
support the skill's documented `build` command, so no graph index was generated.

## Current checkpoint · 1.7.0 build 37 · 4 December 2026

The native Meetings workspace now groups capture, upcoming events and personal
notes in a clearer sequence. It keeps the visible local capture state, explicit
consent gate, event Join action, event recording reminder, recovery path and
post-capture transcript/notes behavior. The current speech engine processes the
audio file after capture; live meeting transcript and diarization remain future
work and are not represented as working features in the UI.

The focused comparison, critique, architecture stages and acceptance checks are
in [voice-meeting-update](design/voice-meeting-update/README.md), alongside its
generated design concept. Handy and Yogurt informed behavior only; no repository
code or runtime dependency was copied. The native screen uses existing br0
palette, Bricolage headings, SF Symbols and SwiftUI components.

Build: `./script/build_and_run.sh --build` completed successfully. The resulting
`dist/br0.app` reports bundle ID `com.speakez.app`, version 1.7.0, build 37, and
the script validated the app and bundled media adapter signatures. This was a
build only; the GUI was not opened and the test suite was not run. SwiftPM emitted
warnings because user-level cache paths were read-only and the active Command
Line Tools framework search paths were absent; the build still completed.

The project `dist/` folder has been consolidated to one current app bundle:
`dist/br0.app`. Old generated bundles and archives under `dist/`, plus the root
`SpeakEZ.app` 0.1.0 bundle, were removed. Source history, product documents,
recordings, SpeakEZ application-support data and Keychain data were not deleted.
This cleanup only covered this project workspace, not apps installed elsewhere
on the Mac.

Project invariants preserved from the earlier handoff: resume this native macOS
project from the existing working tree. Older names are Saytuck, SpeakEZ and
VoiceForge. Keep `com.speakez.app`,
the SpeakEZ application-support directory and the Keychain scope compatible.
Read README.md, PRODUCT.md, DESIGN.md and AGENTS.md before changing the app.

## Current checkpoint · 1.6.1 build 36

30 November continuation is limited to minimal setup and understanding by user request. Diagram Design and Archify are installed and their local entry points checked. Design execution awaits the user's switch to 6.2 Astra with Ultra. One Copy text action for saved personal memory was implemented before that narrowing and passed the 235-test suite. It remains source-only. See [the weekly checkpoint](learning/2026-11-30.md) for setup versions, evidence and the next experiment.

Open `dist/br0-1.6.1/release/br0.app`. The normal workspace opened as the only running copy (PID 83784 at verification). Its saved conversation digest matched the pre-upgrade digest. The [release checks](RELEASE-CHECKS.md) record the archive and its verification.

Settings → Notch appearance controls layout, orb style, orb motion, playback artwork and the outer shape. The default Fold arrangement places Talk between the player and Today. Relay gives the next event its own row. Eclipse moves a larger Talk orb to the right. All three share the compact arrangement below 580 points. The five choices share one versioned preference entry in the existing defaults domain. Missing fields take individual defaults. Restore defaults resets this group.

The native suite passed 233 tests in 41 suites. Six wide fixtures sample the camera and orb positions across all layouts at 580 and 620 points. The 40 rendered PNGs and measured artwork samples are in `.build/br0-1.6.1-design`. [Concepts and layout measurements](design/wing-layouts/README.md) · [Native motion preview and measurements](design/notch-concepts-2026-11-25/motion/MOTION-EVIDENCE.md) · [Preference behavior and Settings captures](design/notch-concepts-2026-11-25/WING-LOOK-PREFERENCES.md).

The physical hover check on 26 November found the console locked and the display asleep. It issued no pointer input. A person using an awake, unlocked Mac still needs to confirm how the orb responds while another app is active.

br0 asks macOS to verify the device owner for each full data export. This protects that operation. Login, saved meeting files and exported readable copies continue to follow their own macOS access rules. [Owner verification and research](design/notch-concepts-2026-11-25/PRIVACY-AND-PERSONALIZATION.md).

## Previous checkpoint · 1.5.2 build 34

br0 **1.5.2 build 34** is built, verified, packaged and running at
`dist/br0-1.5.2/release/br0.app` (PID 11872 at verification). ZIP:
`dist/br0-1.5.2/release/br0-1.5.2.zip`, 5,122,275 bytes, SHA-256
`a48ec558f5c99469ca02782463049ab388097b85b325141ac1c4cf847852b095`.
Only this br0 copy runs. Earlier bundles remain intact.

Latest user direction supersedes whole-notch color: the layout looked out of
place; Kawarp must stay on the music side and move very fast. Two generated
concepts preceded code, saved with exact prompts under docs/design/notch-music-bay.
Use the dedicated .impeccable/surfaces/notch.md contract.

The header, camera, Calendar and utility row are now black. Artwork is clipped
to a rounded music bay, about 308×122 at x24/y40 in the 560×210 notch. Its crisp
cover is 62 points; metadata and transport align beside it. Type/Talk/Guide are
quiet 30-point actions, Connect Calendar a quiet text action. The root silhouette
has one symmetric bottom edge; the raised left floor is removed. Narrow layouts
stack with a 56-point cover. No app workflow, recording, provider policy or data
identity changed in this refinement.

Kawarp clock changed from 0.05 to 0.82 (16.4×); higher spatial variation, lower
saturation clipping, smaller cached blur radii and coherent traveling light make
the music field more active. White music metadata at 92% plus 58% black scrim
preserves contrast. Actual GPU submissions are capped at 24 fps. Pause, hidden,
occluded, sleep and Reduce Motion still stop movement. No fake beat sync, audio
capture, cloud service or extra runtime dependency. License/customization record
is bundled in Resources/Kawarp.

Verification: **206 tests / 37 suites**, no skips, including real Metal 0→0.75 s
artwork pixel meanRGBdelta>0.015 and >15% changed pixels, deterministic repeat,
black camera/calendar/header/footer samples, symmetric baseline, Calendar setup
and 368–600pt layouts. 21 native notch fixture PNGs are under
.build/br0-1.5.2-design. Extracted universal app/adapter, strict deep signatures,
archive and 10 self-checks passed. Saved conversation hash unchanged; pointers
restored after hover checks. Impeccable Doctor findings empty.

**Live visual limit:** normal app diagnostics recorded continuous visible
rendering near 20 fps in the 307×122 music view. A final fixed-metadata compositor
capture did not complete: the display went to sleep, confirmed by public
CGDisplayIsAsleep and renderer sleep/occlusion notifications. Do not claim a
passing live 0.75 s compositor image comparison for 1.5.2. It remains to check with
the display awake. The isolated preview app auto-exited; no helper remains.
It uses bundled sample artwork, a unique bundle ID, temporary receipts, no
AppState/services and no user-data permissions. Earlier attempts to read an
external Documents sample blocked on OS file access; no permission was granted.
Fixed it by bundling the sample. Native main-window size was observed maximized
during this run, so don't claim new compact-window launch verification here.

No playback command, real recording, AI request, permission grant, email or
publication was performed. Strict local policy and 1.5.1 voice/memory/guidance
capabilities remain. Voice/Calendar setup and consented live voice testing remain
user-dependent. Source files were unchanged after final tests/package; subsequent
fixture changes exist only under .build.

## Previous checkpoint (1.5.1, superseded)

br0 **1.5.1 build 33** is verified, packaged and running at
`dist/br0-1.5.1/release/br0.app` (PID 97504 at verification). The final ZIP is
`dist/br0-1.5.1/release/br0-1.5.1.zip`, 5,115,045 bytes, SHA-256
`9e1f6a233849895eceef2d1286d51b8abb60f9d1f3c4cac3d13548fcad8dd49a`.
The previous 1.4.0 and intermediate 1.5.0 bundles remain intact. Do not resume
from their older implementation claims below.

Delivered in this continuation:
- Explicit local half-duplex voice conversation: Begin, Finish turn, spoken
  reply, 650ms speaker-tail delay and renewed listening until Stop. Each capture
  caps at 60 seconds. Turn IDs invalidate late ASR/model/TTS callbacks. Sleep,
  shutdown, conflicting capture, source/review and model/style changes stop it.
  This is finalized file ASR, not streaming ASR/VAD or live meeting diarization.
- Personal memory: explicit Keep, provenance/dates, search, edit, delete and
  reviewed attachment to the next question. At most 200 records of 1,000
  characters in `Library/PersonalMemory.json`, within local export/delete.
  No automatic fact inference, silent retention or automatic memory retrieval.
- One Voice/Calendar/Guidance setup sheet and an always-visible Stop voice
  panel outside the scrolling editor. Reviews stop a running voice session.
- Guide highlights native toolbar navigation controls in the selected app and
  reviews a click. Same PID, app launch, window identity/geometry and exact
  control must still match. No web-control or arbitrary autonomous clicking.
- Native Kawarp Metal port: pinned MIT source, 128-pixel textures, eight blur
  passes per artwork change, fluid domain warp up to 24fps. Static fallback,
  camera reserve, current crisp cover, whole-notch colors and visibility/pause/
  sleep/Reduce Motion gates remain. Full license/provenance ship in Resources.

Verification: **204 tests in 37 suites**, no skips, including actual Metal
compilation/pixel differences and visibility/playback pause fixtures; 32 isolated
light/dark native screen renders; extracted universal app/adapter, deep strict
signatures and 10 executable self-checks. Source test log is
`.build/br0-1.5.1-tests.log`; rendering source manifest/log and PNGs are under
`.build/companion-review`. The temporary test-runner motion window remained
occluded, so it does not supply a passing motion claim. The normal packaged app
was checked separately: compact 460×510, notch 560×210 at x455/y0, real published
YouTube cover, two frames three seconds apart mean RGB delta **0.0085986979**
above the unchanged 0.003 threshold. Pointer restored, saved conversation hash
unchanged. Actual captures stay private under `.build/br0-1.5.1-live-*`.

The intermediate 1.5.0 launch exposed a SwiftUI content-sizing race that reopened
at the compact maximum. 1.5.1 switches the scene to content minimum sizing and
lets the existing native sizer apply initial size and compact content caps,
releasing caps on expansion. Normal 1.5.1 launch confirms the fix. No further
source edits occurred after final tests and packaging.

No real microphone capture, model request, TTS playback, calendar recording,
permission grant, playback control, email or external publication was performed.
Live voice accuracy/latency/echo behavior, permissions and calendar capture still
need user setup and consent. Host Accessibility remains false; Guide clicks,
keyboard and VoiceOver interaction are not live-verified. Strict-local policy,
com.speakez.app identity, SpeakEZ store and Keychain identity remain. No MiroFish
setup, model training or new runtime dependency. Impeccable Doctor findings empty.

## Previous checkpoint (1.4.0, superseded)

br0 **1.4.0 build 31** is verified, packaged and running at
`dist/br0-1.4.0/release/br0.app`; ZIP:
`dist/br0-1.4.0/release/br0-1.4.0.zip`. Only this copy runs (PID 65787).
Native changes: shared compact/expanded Talk stage with fixed input and visible
model route, three starting actions, powder rail/header, retained review state,
local-deletion reset, wide follow-up list/review layout and compact-size fix.

The artwork now fills the entire open notch: Calendar and both top wings too.
Camera stays black. Cached normalized palette clouds have feathered alpha edges;
7-second opposing native transforms start after an 80ms first-frame delay.
Paused, hidden, no-display/sleep and Reduce Motion stop movement. Missing art
clears stale covers. The actual 52-point cover remains crisp. Curves follow the
new generated design: 16-point shoulders, 34-point smooth cubic bottom corners,
26-point lower transition and the existing 16-point raised media floor.

**Latest user constraint: strictly local.** It overrides earlier cloud and spare
GPU-laptop plans. Shared client/conversation/Guide guards reject cloud presets,
remote/LAN addresses, known cloud-model suffixes and redirects before sending,
reading a credential or clearing/persisting the user's draft. Apple on-device
and same-Mac Ollama/compatible servers remain. Older profiles/keys are preserved;
an active nonlocal setting selects Apple with a notice. The model picker is local
only and Gmail content handoff is removed. A separately installed local server
must itself perform local inference, rather than proxying a cloud.

All **183 tests in 34 suites** passed, with no skips. The isolated native review
rendered 24 light/dark artifacts and actual compositor motion passed unchanged
threshold (mean RGB delta 0.0148835). The extracted universal ZIP passed deep strict
signatures, archive checks and ten executable self-checks. On the real Mac the
companion is 460×510 and notch 560×210 at x455/y0. Published YouTube video art
appeared, hover opened it, leaving hid it, pointer restored and conversation
hash unchanged. Read RELEASE-CHECKS.md for exact receipts. Impeccable Doctor's
final findings are empty; its platform enum still does not model native macOS.

No recording, provider/model request, playback command or permission grant was
performed. This locally signed app shows Voice setup/Calendar Connect; those
need user setup before their live tests. Accessibility is unavailable to the
host, so do not claim new interactive button/keyboard/VoiceOver verification.
Actual workspace captures contain private conversation text and stay private.

Fresh image concepts precede code in docs/design/app-redesign (four images,
exact prompts, built-in image tool). Latest whole-notch-v2.png is a direction,
not a screenshot. Current source/native captures remain authoritative.
Ponytail applied native/stdlib reuse; installed Graphify's actual Python CLI used
`update --no-cluster` on preview/notch-lab (62 nodes, 175 edges), then queried the
layout call paths without an LLM. It is not a Swift call-graph claim. The existing
locally bundled Three.js/CSS web study remains a separate synthetic prototype.

Open-LLM-VTuber is the latest companion reference. Continuous interruptible
voice, deeper editable memory and general cursor-led guidance are staged work,
not shipped as a hidden promise in this visual/local-only update. Read BR0-NEXT-COMPANION-BUILD-PLAN.md for the next stages. The README
and docs disagree on current long-term memory; verify source/version before
reusing any memory claim. Never install MiroFish. Face/password login remains
on hold. No blanket screen-share invisibility guarantee was implemented.

### Previous Sidekick checkpoint

br0 **1.2.4 build 28** is packaged and running at
`dist/br0-1.2.4/release/br0.app`; ZIP:
`dist/br0-1.2.4/release/br0-1.2.4.zip`. The user explicitly asked to apply the
approved UI to the current app. Sidekick is now native, with a 560-point minimum,
16-point media-bay lift, 52-point artwork, compact Type/Talk/Guide, circular
transport and a small Today area. Clipboard, consent and Reader stay full-width.

All **172 native tests in 33 suites** and ten extracted-package checks passed.
The universal app was opened normally after inspecting an empty composer, idle
capture geometry and the saved conversation. Only the new copy was running
(PID 48076). Its normal workspace passed the on-screen check, and its real notch
was captured at **560×210 points, x455/y0**, with published Spotify artwork and
Calendar data. Hover opened it; leaving hid it. The pointer was restored and the
conversation JSON hash was unchanged. The old bundle was retained.

Read BR0-NATIVE-SIDEKICK-2026-11-24.md for receipts and limits. Accessibility is
unavailable to the automation host; new native Clipboard/button/keyboard/
VoiceOver, audio and transport interaction passes are not claimed. Exact-window
system screenshots worked after a ScreenCaptureKit screenshot attempt failed.
Do not publish the actual UI captures containing personal Calendar content.
Streaming recognition and general cursor-led app control remain feature work;
the browser lab's sample data was not embedded as native functionality.

### Previous meter and concept checkpoint

br0 **1.2.3 build 27** is now packaged at `dist/br0-1.2.3/release/br0.app`,
with `dist/br0-1.2.3/release/br0-1.2.3.zip`. All **170 native tests in 33 suites**
passed; the extracted universal app passed signature/archive checks and ten
self-checks. This package has not had a normal GUI launch or replaced the running
copy. Device capture/keyboard/transport and public-distribution checks remain.

New native changes: measured Mac/microphone audio-level delivery to the notch,
session-safe stale reset, capture start/stop receipt storage through retries and
exports, and notch feedback for missing dictation setup. CaptureReceipts is part
of LocalStore export/deletion ownership. Old/imported files stay receipt-free.

Design artifacts: `preview/notch-lab` is a separately labeled browser concept on
port 8796; `docs/design/notch-concepts` contains three image directions, a refined
Sidekick board, prompts and real browser motion recordings. Guide uses cursor
highlight/action in a dummy app; live sample text and page-local Command events
are simulated. They do not establish general native control or live recognition.
The recommended next shape is Sidekick, not yet promoted into the native app.
See BR0-NOTCH-NEXT-DESIGN.md, BR0-NOTCH-NEXT-CHECKS.md and
BR0-TRANSCRIPTION-DIRECTION.md before continuing. Keep actual raw/edited text,
model evidence and confirmed user preferences separate. Face/password login is
on hold; no blanket screen-share invisibility guarantee was implemented.

### Prior design and writing package

br0 **1.2.2 build 26** is packaged at `dist/br0-1.2.2/release/br0.app`, with
`dist/br0-1.2.2/release/br0-1.2.2.zip`. All **160 tests in 31 suites** passed
with no skips. The extracted universal package passed strict deep ad hoc
signatures, ZIP integrity and all ten executable self-checks. See RELEASE-CHECKS.md.

The current design/writing pass adds dirty-close confirmation for draft edits,
compact access to the prewritten example, explicit 800-character preference
feedback, and preservation of filenames/exact source quotations during prose
cleanup. Independent source review found no new material issue. Fourteen
current-source light/dark offscreen fixtures cover compact and review content
and the limit state, with isolation and source hashes recorded. They do not
prove confirmation interactions, keyboard navigation, scrolling or VoiceOver.
See BR0-DESIGN-UNSLOP-REVIEW-2026-11-23.md for scope and limits.

Impeccable Doctor now reports no setup findings. The user explicitly chose
comp-first for future landing pages/showcases; native app screens remain
code-led. Existing palette/type/identity were preserved. Hook configuration is
wired but this session does not prove harness activation; the web detector does
not audit SwiftUI, and the tool's platform enum still lacks macOS. Do not change
PRODUCT.md to a false web/iOS platform. A 4.9.1 skill update was available but
was not performed while using the loaded 4.9.0 instructions.

This package adds Read from notch, follows untitled/parent-attributed Now Playing
sessions, and displays embedded album/video artwork in the existing player
image with a source badge. The owner's saved source was Music; the UI was
explicitly changed to All apps. A live 1.2.0 build displayed the active Brave
Hotstar video title. That session published no artwork or MIME, so its Brave
icon was the correct fallback. Covers from this provider were not observed.

The reader was opened through the reply More menu on build 23 and inspected
at 520×210 points. Next line advanced progress and Larger text reflowed the
same passage. Source review found no material layout/lifecycle issue. REA
actually analyzed the public NotchPeek demo, not its unavailable native app:
read BR0-NOTCHPEEK-RESEARCH.md for Evidence IDs and feature/unknown boundaries.

Build 24's notch Pause did not change the Brave state in live UI attempts.
An explicit packaged-helper Pause1 probe did pause the same Brave session;
Play0 restored it, requiring a later resend before reported playing was true.
Build 25 therefore uses explicit state-selected commands, bounded observation
retries without resending, and a one-request queue so polling cannot discard
a click. Source/synthetic checks passed. A tiny scheduling window between
queue drain and its task start can let a newer request overtake the drained
one; it is not a strict total ordering of arbitrarily concurrent requests.

The desktop-control tools were removed at interruption before **build 25's
normal GUI launch or button verification**. Build 26 also remains unlaunched. The last observed running copy
was `dist/br0-1.2.0/release/br0.app`; do not claim 1.2.1 or 1.2.2 is running, or
that the latest notch buttons passed live. Do not replace or quit a running copy without first
checking for capture and an unsaved question. Reconnect desktop control, then
perform a safe restart and test Pause/Play with state receipts. No permissions
were granted, no recording/model request was made, and playback was restored
before interruption. Native source/data identities remain compatible.

### Previous export-fix release

br0 **1.1.8 build 22** was packaged and running at
`dist/br0-1.1.8/release/br0.app`; its ZIP is
`dist/br0-1.1.8/release/br0-1.1.8.zip`. The normal packaged launch was observed,
About displayed 1.1.8 (22), and the on-screen workspace check passed. The
conversation and selected Apple Intelligence model were restored; the saved
conversation file's hash was unchanged. The idle app was quit normally only
after verifying the empty composer, saved conversation and inactive capture.

The weekly export fix includes MeetingCheckpoints in the same ownership list
as Recovery and the other exported/deleted folders. Synthetic tests recover the
same notes, action IDs, evidence and scratchpad after deleting the original
temporary recovery files, replay the commit twice, and finish from the exported
SQLite backup. A symlinked checkpoint folder rejects the export and removes the
partial destination. No model call or extra UI was added. See
[the weekly evidence and checks](learning/2026-11-23.md).

All **131 Swift tests in 29 suites passed**, with no skips, using the native
window/notch/design fixtures and private synthetic pasteboards outside the
restricted test host. This supersedes the earlier filtered weekly run's limits.
The extracted release passed all ten executable self-checks, strict deep ad hoc
signatures and ZIP integrity. The app and media adapter are universal. The
offscreen render harness still reports unavailable accessibility at some widths;
no new live Clipboard, audio, model or meeting check is implied. Independent
source review found no material issue. See RELEASE-CHECKS.md for the hash and
distribution limits. No external publication or deployment occurred.

Last packaged checkpoint, **20 November**: br0 **1.1.7 build 21** was packaged and running at
`dist/br0-design/release/br0.app`; the ZIP is
`dist/br0-design/release/br0-1.1.7.zip`. All 129 Swift tests in 29 suites passed
with native notch, private-pasteboard, window lifecycle and design fixtures;
all ten packaged self-checks passed. The app and bundled media adapter are
universal. The extracted ZIP passes strict deep ad hoc signatures and integrity.
See RELEASE-CHECKS.md for the final hash and detailed evidence limits.

The design pass fixed compact launch/restoration, narrow header and meeting
action fit, inactive-panel button contrast, clipboard selected/focus states,
compact model destination and recovery/status controls. Bricolage and the
powder/coral direction remain. Compact content is bounded to 390–600 by
440–720 points, initially 460×510; the full workspace stays expandable.
SwiftUI content-size constraints and AppKit's pre-display update/restoration
events enforce the mode without repeatedly overriding manual resizing.
The decisive final packaged relaunch opened at 460×510 after quitting from the
expanded workspace. Existing conversation and provider were preserved. The
old 1.1.3 copy was closed safely before verification. No request was sent.

The open island now fills both wings at the display top around an empty measured
camera area, with a 520–600-point player/calendar composition. On the measured
Air display it is 520×210 logical points. It morphs open in 280 ms and retracts
in 180 ms, with a brief content fade/blur and reduced-motion handling. At rest it
is fully hidden. The paperclip opens Recent at left and Favorites at right.
Recent capture remains opt-in and keeps ten texts in RAM. Up to ten explicit
favorites persist under SpeakEZ/Clipboard/favorites.json, included in local
export/deletion. Copy and Ask resolve either list, even when recent capture is off.

All apps playback uses the active macOS Now Playing session through pinned BSD
MediaRemoteAdapter source, built and signed into the app. It does not capture
sound. Music/Spotify direct fallbacks remain. Metadata, skip and shuffle depend
on the publishing player; arbitrary sound has no fabricated title or controls.
The helper's lifecycle/timeout probes passed, but a live browser playback test
is still needed. The SDK/adapter uses a private macOS interface and can break
on OS changes. No new service or model download is installed.

The notch's primary action is Type into the original cursor. Double-tap the same
Command key to start dictation, tap once to finish, or hold Command two seconds
and release to finish. Normal Command chords cancel pending gestures; Right
Control hold remains. Supported original fields use AX insertion first, then a
bounded guarded paste fallback. Secure/changed targets are refused. Dispatching
paste is reported as a request, not acknowledged delivery. The transcript is
saved independently. Live third-party paste/gesture/audio behavior is unobserved.

Connected online Calendar events can prompt at the top island from one minute
before through five minutes after start. The prompt asks whether to record,
with Join, snooze and dismissal. Receipts suppress repeat polling and survive
restart; changed invitations invalidate stale actions. Recording asks for final
participant consent, uses microphone plus Mac audio and stops at event end or
three hours. It does not join as a bot. Flat text transcription, humanized
summaries and original notes remain. **Speaker diarization/naming is not shipped.**

The desktop connection was restored for build 21. The normal packaged entry
point and actual 520×210-point notch dashboard were inspected. Earlier live
Clipboard switching confirmed Recent/Favorites selected states; final-build
Clipboard reopening attempts were interrupted by desktop state changes, so
do not claim that final interaction passed. Exact inert capture/result views
were rendered in never-key hosts, not by recording. REA's previous transport
failure remains historical; no new REA inventory was attempted in this pass.

The three user-linked NotchNook videos were temporarily fetched from public
video URLs and decoded for layout/motion study. Only private research notes and
frame sheets under .build remain; no competitor media/code is bundled. Read
BR0-ISLAND-REFERENCE-NOTES.md and BR0-YOGHURT-TEARDOWN.md for the next-stage
source evidence. Yogurt is FrigadeHQ/yogurt, MIT, inspected at commit
fade7d62fda71e6b2a2e3bb4e45b30d1bbc3a5a6. Its lightweight speaker attribution
combines separate audio sources with observed call UI activity, not an acoustic
diarization model. Prioritize timed/source-tagged transcripts, evidence-linked
names and compact recovery fragments next. No Yogurt runtime or models were
installed. Its reviewed source establishes a Granola alternative, not a complete
system-wide Wispr Flow dictation replacement. OpenWhisper was not found in checked app folders or Spotlight;
confirm its exact app path before claiming an installed-artifact inspection.

Morning, bro reads connected Calendar events, requested reminders, saved
follow-ups and project next steps on the Mac. The owner's 09:00 fallback,
morning check-in, idle notch and macOS startup were enabled during native QA.
An eligible login or wake in the morning can show the brief before the
configured time. A real scheduled login/wake delivery remains unobserved.

The previous Yap, source comparison, single follow-up inspector, writing
examples, Gmail compose handoff and model profiles remain. Shared writing
instructions now include the installed Humanizer's natural-language principles.
Code, URLs and paths survive deterministic cleanup. The paired speech shapes
form the open zero in the app icon. Native screens use SwiftUI and AppKit;
`preview/` remains a separate local Three.js demonstration with synthetic data.
Resume from the [build plan](BR0-BUILD-PLAN.md).

Use existing Apple models, Ollama, Gemini API, OpenRouter or an OpenAI-compatible endpoint.
Ask makes one model request with up to six recent messages within 3,500 characters, the chosen
source up to 6,000 characters (2,800 per comparison excerpt), optional writing
preferences up to 800 characters, optional pasted writing examples up to 2,400,
and the current question. Copy, lexical search and number checks use no model
call. A selected remote provider receives these inputs after the app's
destination confirmation. API keys remain in scoped Keychain records.
Gemini and OpenRouter use fixed destinations and user-supplied model IDs and keys.
See [the prompt design](BR0-PROMPT-DESIGN.md) for the request boundaries.

OutputStyle applies conservative punctuation and wrapper cleanup to generated
outputs. Original and Verbatim preserve recognized text. Vocabulary hints are
bounded and checked against proposed rewrites. Gen Z and mixed-language speech
quality still depends on the selected recognizer and needs recorded evaluation.

## User-facing workflows

- Morning, bro: Start br0 at login is set via macOS Service Management. The
  corner popup checks after launch or wake from 05:00 until noon, with a
  configurable backup time and a 60-second scheduler while br0 is running.
  It waits for capture, generation and app dialogs.
  Manual preview takes focus; the scheduled popup does not. Show in br0 stages
  the snapshot only when Ask has no unfinished draft or attachment. Calendar
  requires an explicit connection. No inbox or contacts adapter is present.
- Teach me: open ChatGPT or choose another window through the macOS picker.
  On macOS 15.2+, check once or watch the chosen window at five-second intervals.
  br0 presents the latest local text preview for explicit use in a question.
  The native ChatGPT click path supports exact sidebar navigation labels only,
  requires Accessibility and rechecks the window and control. Watch and AX
  clicks have not yet been verified on a permissioned device session.
- Read a chat or file: paste text or choose UTF-8/JSON, a text PDF or an image.
  Extraction is bounded; unreadable PDF pages and extra image frames are labeled.
  Each request uses the chosen excerpt, question, optional chat name, writing
  preferences/examples and at most one previous reply. A previous reply is
  assistant history, never factual source evidence. Valid line tags resolve
  to original passages; they do not establish semantic correctness. Keep/export
  retains source extraction limits and the writing inputs used.
- Project checkpoints: save a name, where you left off and a next action.
  Use in Ask attaches the dated record. Stale edits are rejected. This is one
  current record per project, without automatic memory mining or revision history.
- Ask: speak/type, optionally attach a selected excerpt, review the destination,
  ask, compare the draft with its source, edit and copy/save.
- Double-tap the same left or right Command key to dictate into the original
  field. A single tap finishes; a two-second hold records until release. The
  shortcut needs Accessibility in other apps. Hold Right Control also works.
  Speak in the Ask composer remains a separate question-recording action.
- Draft an email stages a subject-and-body request for the selected model.
  More tasks include summarizing, explaining a word and finding insights.
- Knowledge: explicitly keep a reply from More, or opt to retain an edited
  version in draft review. Attach > A saved source searches original excerpts.
  Repeated notes and shared sources are deduplicated as portable Markdown.
  A saved model answer is never silently substituted for the original source.
- Follow-ups: use Needs review, Tracked and Completed. Select a candidate to
  inspect its evidence and choose a status action or Draft in Ask.
- Yap: turn on Yap, speak or type, then Make a plan. The raw note goes to History
  before generation. A single planning input can use up to 6,000 characters.
- Gmail: draft review opens an editable handoff. Browser compose uses the
  signed-in account. Confirm draft persistence in Gmail.
- Meetings: the manual combined mode captures microphone and Mac audio in one
  ScreenCaptureKit stream on macOS 15 or later. It aligns track timestamps into
  one local WAV. macOS 14 uses one source at a time. The visible controls stop
  capture. Type in Your notes, stage Help with these notes in Ask, or save the
  note without recording.
- Calendar: Check Calendar reads supported online invites for the next day.
  Each armed meeting needs explicit confirmation and existing audio/speech
  permissions. Keep br0 open. It opens the link and records Mac audio only.
  The user may still need to join or be admitted. Stop controls remain
  available. Relaunches and changed invitations need confirmation again.

## Data and recovery

LocalStore owns History Markdown, Assistant, Recovery, Library, MeetingAssist,
MeetingCheckpoints, Projects and Clipboard favorites.
Export includes those folders, the SQLite backup and selected preference data.
Delete clears app-owned records and cached review/search material; exported
copies remain outside app deletion. Knowledge initialization ingests nothing.

The library stores one raw text object per content hash, small separate notes
and compact index/log projections. Provenance remains distinct from content
deduplication. Do not bulk-download clips, installers or models to learn from
a public reference. Save useful text, URLs, dates and evidence limits.

For owned recordings, a local meeting checkpoint ties the transcript, note and
actions to a stable ID. A retry after staging reuses that ID and can finish the
Markdown and SQLite writes without creating another meeting. The app keeps
recovery audio when the capture, mix, transcription or save fails. A combined
capture keeps each usable track if mixing fails. Imports leave the chosen file
at its original location.

The scheduler consumes starts durably, bounds late starts and capture duration,
uses capture ownership tokens, and blocks starts without a successfully
reconciled calendar snapshot. Reconciliation failure pauses assistance. A
monotonic hard-stop task supplements event-end checks. No background bot or
silent platform admission is implemented.

## Verification and open work

The current 1.1.7 build 21 ZIP is `dist/br0-design/release/br0-1.1.7.zip`.
All 129 Swift tests in 29 suites passed with native fixtures enabled; all ten
packaged checks passed. Final compact relaunch, workspace switching and the
notch dashboard were inspected. The native source/render review is in
BR0-DESIGN-AUDIT-2026-11-20.md, with captures under `.build/design-review/`.
The current live build shows Set up voice; microphone access was not granted
during the design pass. Real dictation and audio capture remain unverified.
Release-package checks and precise verification limits are recorded in
[release checks](RELEASE-CHECKS.md).

The following model, import and morning observations predate build 21.

Native QA opened chat reading, generated replies with Apple Intelligence,
exported a synthetic source/result to Markdown, and opened the project editor.
The initial chat-analysis prompt forced unsupported repeated-pattern claims;
the revised goal-first prompt rejected the repeated-pattern claim on follow-up.
It still used some unnecessary wording, so model fidelity remains an evaluation
target. The final writing policy removes the stock challenge catchphrase and
distinguishes source-cited analysis from a clean requested draft.

The morning setting persisted across relaunch. Native QA inspected the actual
corner popup and its missing-access states, then staged it into Ask without
making a model request. The test attachment/composer were cleared afterwards.
Native notch QA opened the hub, switched to Clipboard and back, and collapsed
the notch. AppKit reported the same top edge across those steps. Live Calendar,
Music or Spotify permissions, actual clipboard capture and chosen-window
capture still need device checks.

A real Apple Intelligence request on the synthetic Friday-request/Monday-agreement
example used Monday, with no em dash or assistant signature. Actual review UI
flagged a change from 12 to 20 and reset the user's comparison check. Those
captures predate the final typography and feature integration.

Prior native screenshots include a 735 by 923 logical-point Ask window. The
remaining interaction matrix is open. Verify the same-key Command gesture,
provider selection and consent, live Gemini with a user-provided key, two-sided
audio on a physical call, long calls, calendar admission, and recovery after an
interruption. Intel execution, Developer ID signing, notarization and
clean-machine installation remain separate checks. Compare names, dates and
commitments against the source during review.

## Continuous improvement

A Codex heartbeat named Improve Saytuck weekly is active on Mondays at
10:00 a.m. Asia/Kolkata. The portable process is IMPROVEMENT-LOOP.md.
Each run reads this checkpoint, researches new evidence, critiques a bounded
gap, makes at most one justified local improvement, tests/reviews and records
the result. No automatic publication, sends, purchases, new permissions or
foundation-model training. Local MiroFish setup remains cancelled.

Manyways and Heykick are separate products, according to the user; their exact
links are still awaited. Do not silently treat them as Minimi or HeyClicky.

Private reference analysis is ignored by Git: REDESIGN-PRODUCT-2026-11-16.md,
REDESIGN-DIRECTION-2026-11-16.md, REDESIGN-REA-2026-11-16.md,
MEETING-ASSIST-RESEARCH.md and earlier research notes. They distinguish static
package findings, public demonstrations, vendor claims and user anecdotes.
No competitor code, videos or assets are included in the app.

