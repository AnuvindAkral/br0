---
name: br0
description: A local companion that keeps today’s work, meeting capture and next step in one clear workspace.
colors:
  canvas: "#FAFAFA"
  surface: "#FFFFFF"
  sidebar: "#F4F4F5"
  ink: "#18181B"
  secondary: "#65656E"
  accent: "#0752D6"
  on-accent: "#FFFFFF"
  source: "#F4F4F5"
  line: "#E3E3E8"
  canvas-dark: "#09090B"
  surface-dark: "#131316"
  sidebar-dark: "#0E0E11"
  ink-dark: "#F4F4F5"
  secondary-dark: "#A1A1AA"
  accent-dark: "#6EA8FE"
  on-accent-dark: "#0A1428"
  source-dark: "#1B1B20"
  line-dark: "#26262C"
typography:
  display:
    fontFamily: "system-ui, sans-serif"
    fontSize: "34px"
    fontWeight: 500
  review-heading:
    fontFamily: "system-ui, sans-serif"
    fontSize: "28px"
    fontWeight: 500
  wordmark:
    fontFamily: "system-ui, sans-serif"
    fontSize: "27px"
    fontWeight: 500
  title:
    fontFamily: "system-ui, sans-serif"
    fontSize: "23px"
    fontWeight: 500
  question:
    fontFamily: "system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 400
  body:
    fontFamily: "system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: 400
  draft:
    fontFamily: "system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: 400
  source:
    fontFamily: "system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 400
  action:
    fontFamily: "system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 500
  label:
    fontFamily: "system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 500
  route:
    fontFamily: "system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 400
rounded:
  control: "12px"
  review-panel: "12px"
  example: "16px"
  composer: "16px"
spacing:
  compact: "8px"
  row: "12px"
  panel: "16px"
  content: "20px"
  review: "24px"
  workspace: "32px"
components:
  button-primary:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-accent}"
    typography: "{typography.action}"
    rounded: "{rounded.control}"
    padding: "12px 16px"
  button-primary-disabled:
    backgroundColor: "{colors.line}"
    textColor: "{colors.secondary}"
    typography: "{typography.action}"
    rounded: "{rounded.control}"
    padding: "12px 16px"
  composer:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    rounded: "{rounded.composer}"
    padding: "{spacing.content}"
  question-editor:
    textColor: "{colors.ink}"
    typography: "{typography.question}"
  source-panel:
    backgroundColor: "{colors.source}"
    textColor: "{colors.ink}"
    typography: "{typography.source}"
    rounded: "{rounded.review-panel}"
    padding: "{spacing.panel}"
  draft-editor:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.ink}"
    typography: "{typography.draft}"
    rounded: "{rounded.review-panel}"
    padding: "12px"
  navigation-selected:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.accent}"
    rounded: "{rounded.control}"
    padding: "12px"
---

The app and browser preview use the open-zero br0 mark. It pairs powder blue
and coral speech shapes on an ink tile. The two diagonal gaps remain visible
at 16 and 32 pixels. The original artwork, transparent mark and Dock icon
live in `packaging/`. Follow-ups uses native status filters, one compact list
and one source inspector. The inspector fades between selections over 160 ms
and respects Reduce Motion.

# Design System: br0

## Companion and Island · 1.8

In 1.8.1, the compact window shows the voice button first. With voice shortcuts
off, the link below it opens setup. The same switch appears in Dictation
settings. The optional Command control appears only when shortcuts are on.
Accessibility readiness and the choice to use shortcuts are separate.

The compact window keeps search, setup, preferences and expansion in the
header. Today gives the source transcript and the summary separate spaces.
Meetings groups invitations, app switching, retention and recording consent.
Talk keeps the local destination visible beside the one-time provider action.
The provider sheet shows the text before sending and starts with sources off.
The smallest notch keeps room for the camera, a title and playback. Wider
layouts expose search. The standalone island offers a focus timer and optional
playback in a separate process. Both products respect Reduce Motion.

## Overview

**Creative North Star: "Today, together"**

br0 is a native Mac companion for a working day. Its first window is a compact
control surface: start voice typing at the focused cursor, explicitly record a
meeting, see the next calendar event, and reuse the latest result. The expanded
workspace keeps the dictionary, follow-ups, history, settings and source-linked
review workflows available on demand. Warm paper and charcoal ground the
interface; coral marks the primary action without turning the whole app into a
warning color.

Handy and Yogurt inform interaction patterns only: focused-field dictation and
visible local meeting capture. No code or runtime dependency is copied. The
Dictionary remains local and editable. The source and draft remain together in
Talk.

**Key Characteristics:**

- Voice typing leads the task; meeting capture and the next event stay close.
- Warm paper and charcoal ground the work surface; coral marks the primary action.
- Short expressive headings sit above familiar native reading text.
- Recording state stays visible; transcript and notes appear after processing.
- Light and dark appearances use paired semantic tokens.

## Direction checkpoint

- **Product:** br0 is a local Mac companion for dictation, consented meeting
  capture, memory and follow-through.
- **People:** Mac users who want voice and meeting work to stay on their device;
  people who send client follow-ups are the proposed first pilot, not the whole
  audience.
- **Distinctive feature:** capture speech where work happens, preserve its
  original wording, then turn only the material the user chooses into an
  editable, source-linked next step.

## Nine visual rules

1. Build spacing on a 4-point grid. Use 8, 12, 16, 20, 24 and 32 as the common
   steps; use exceptions only for measured notch geometry.
2. Keep text weights between 400 and 500. Create hierarchy with size, position,
   spacing and color instead of heavier type.
3. Keep the app's own colors: warm paper and charcoal for structure, coral for
   the action, evergreen only as the companion listening signal. No purple
   gradient panels, decorative glows or data-colored text.
4. Put one clear task in the foreground. Keep source and draft together when
   they need comparison; move setup and secondary choices behind their action.
5. Remove duplicate headings, badges and helper copy. Every line should explain
   a choice, a state, a result or the next action.
6. Use SF Symbols with one consistent visual weight. Don't use emoji as UI
   controls; give small symbols a generous native hit area.
7. Group by spacing and alignment before adding a panel. Use borders and
   surfaces to clarify actual interaction zones, not to decorate every block.
8. Animate feedback, not content volume. Use a short ease-out for entry/exit,
   a 0.97 press scale for pointer feedback, and no scroll-wide or repeated
   entrance choreography. Respect Reduce Motion and keep keyboard actions
   immediate.
9. Keep contrast, focus, empty/loading/error states and layout stability part
   of the visual design. Use tabular digits for changing counts and never rely
   on color alone.

## Motion and effect boundary

This is a native SwiftUI/AppKit product. CSS-only effects, Vite shader libraries,
web text-wrapping engines and card effects do not belong in the shipping Mac UI.
Keep the existing Metal artwork motion inside the active media bay and use the
native orb only to show voice state. Do not add parallax, page flythroughs,
particle disintegration, kinetic type or scroll-triggered transitions to task
screens. A stable surface helps people dictate, record and review without the
interface competing for attention.

This document records SwiftUI/AppKit in `Sources/VoiceForge`, not an iOS or web
application. The frontmatter uses portable CSS units for design tools; a value
written as px corresponds to the same numeric logical-point value in the Mac
source. The sidecar's HTML snippets are illustrative panel previews, not the
app's controls or its authoritative rendering. The separate browser showcase
may share palette and type without defining native navigation or behavior.

## Visual direction

The app should feel like a personal instrument with a warm human voice. Use
Braun and Dieter Rams for calm control placement, NASA's graphic manual and
mission-control displays for clear status and information hierarchy, and the
Mexico '68 poster language for a small set of strong geometric gestures.
Y2K Sony advertising, VHS sleeves, Jet Age posters, Nagel portraits, matchbooks,
Fortune covers, Dark Deco, Italian Futurism, French Open posters, Koichi Sato,
psychedelic ads, goofy signs and clear plastic are a reference library for
occasional character, not a checklist to place on every screen.

Keep the work surface familiar and restrained. Let the menu-bar notch carry
the expressive art direction: cover-led color, smooth curves and motion tied
to playback or listening. Keep those treatments contained to that media
surface. The main app keeps warm paper, charcoal and coral, short Bricolage
headings, native system reading text and purposeful SF Symbols. Do not
introduce a texture, material, gradient or retro motif unless it makes a
specific state easier to recognize.

## Human-factors principles

Use these as checks against observed tasks, not as psychological levers to keep a
person engaged:

- **Aesthetic usability:** craft matters because it affects first impressions,
  but a polished appearance is not evidence that recognition or AI output is
  correct. Verify task completion and correction effort separately; a
  longitudinal study found the perception effect weakens with exposure
  ([Sauer & Sonderegger](https://pubmed.ncbi.nlm.nih.gov/22506866/)).
- **Proximity, common region, similarity and connectedness:** keep a source,
  its draft and their actions together. Use the same appearance for actions
  with the same behavior. Draw a line or add a region only when it means the
  items belong together.
- **Von Restorff and serial position:** make the current task and its one main
  action easiest to find. Do not give every action equal emphasis or bury
  important content at the end of a long list.
- **Progressive disclosure, recognition over recall and cognitive load:** show
  the next useful choice in context; keep optional settings and advanced
  choices nearby but closed until requested. Keep labels visible and use
  familiar Mac controls.
- **Tesler's law and Occam's razor:** absorb complexity in the app where it is
  safe to do so, but expose meaningful choices such as what is recorded,
  which source is attached and where data goes. Remove steps that have no user
  value; do not hide a consequential choice just to make the screen look simple.
- **Pareto and Parkinson:** put frequent, high-value actions first and keep
  writing and review bounded. Less-used functions remain findable; time limits
  never erase work or pressure a user to finish sooner.
- **Zeigarnik and goal gradient:** show a small, accurate next step for an
  unfinished follow-up and clear it when done. Never manufacture open loops,
  streaks or urgency to increase engagement.
- **Defaults and prognostics:** use a safe local default, make it visible and
  reversible, and distinguish known facts from estimates. Calendar previews,
  inferred tasks and predictions show their source and time; uncertain data is
  labeled as uncertain and never starts recording or sends content by itself.
  “Law of prognostics” is an engineering interface concern rather than a
  standard UX law; the NASA guidance separates converged from unreliable
  predictions and calls for uncertainty to be visible
  ([prognostics uncertainty design](https://c3.ndc.nasa.gov/dashlink/static/media/publication/2015_PrognosticsDesign.pdf)).
- **Uniform correctness:** this is not a standard UX-law name. Keep like
  controls consistent and confirm the actual result of an action. If the
  intended term is the Gestalt law of uniform connectedness, use it only to
  connect elements with a true relationship.
- **Paradox of the active user:** help people who skip setup recover in place;
  offer an example and explain only the permission or setting needed for the
  task they chose.
- **Peak-end:** make the finish useful: preserve the original, show what was
  saved, copied or failed, and provide a clear recovery path. Do not add a
  celebratory animation when a plain confirmation is enough.

Behavioral principles do not justify scarcity, FOMO, loss aversion, variable
rewards or fake progress. A morning brief should reduce mental load, not create
another obligation.

## Craft details

- Keep the 4-point spacing grid. For nested surfaces, derive the inner corner
  radius as `max(0, outer radius - inset)`; avoid same-radius nested boxes.
- Prefer a translucent semantic border over a solid hex line where the border
  sits on a variable surface. Keep focus rings opaque and high contrast.
- Choose palette relationships in OKLCH, then resolve paired light/dark
  semantic colors for the native renderer. Avoid gray midpoints in any authored
  gradient; use OKLCH interpolation only when an actual gradient serves a state.
- Match SF Symbol weight to the neighboring text. Fade an icon change only
  when it communicates a state change; keep it brief and skip it under Reduce
  Motion.
- Use the lighter dark surfaces already defined to create depth instead of
  compensating with bright shadows.
- In the separate web preview, use `100dvh` only for full-height mobile
  compositions, preserve fallback behavior, and reserve image aspect ratios.
  There are no carousels or product photographs in the native workspace.
- Preserve filename extensions when a narrow row requires truncation; prefer
  middle truncation and keep the complete name available to accessibility and
  help text.

## Colors

The palette pairs warm paper surfaces with charcoal ink and one coral action
color. `SaytuckTheme.swift` defines the paired light/dark values; native
appearance selects the appropriate member of each pair.

### Primary

- **Coral / Soft coral:** `accent` and `accent-dark` identify the primary action.
  Charcoal carries navigation and secondary controls. `onAccent` supplies the
  appearance-appropriate text color for a filled action.

### Secondary

- **Warm sand / Deep umber:** the `source` pair gives selected reference
  text its own reading area. It is an informational surface, not a second call
  to action.

### Neutral

- **Warm paper / Charcoal ground:** `canvas` is the workspace background.
- **Paper / Charcoal surface:** `surface` holds editable content and selected rows.
- **Warm sand / Night rail:** `sidebar` separates navigation from the work.
- **Ink / Light ink:** `ink` carries readable content and commands.
- **Supporting ink:** `secondary` carries route details, instructions and labels.
- **Quiet line:** `line` divides surfaces and supplies the inactive action fill.

**The Meaningful Color Rule.** Use saturation for a command, selection or actual
state. Do not add colored badges or panels merely to fill space.

The paired colors keep body text and primary actions distinct in both appearances.
Verify the actual native controls at launch because system effects can change
their rendered contrast. Disabled action text uses a lower-contrast treatment;
do not reuse it for ordinary reading. Errors retain native semantic red and an
explicit icon/message rather than relying on hue.

## Typography

**Display Font:** Bricolage Grotesque, with an explicit variable weight of 500 for
short headings.
**Body Font:** the native macOS system font.
**Count Treatment:** system numerals with `monospacedDigit()` for changing counts.

**Character:** Bricolage provides a human, slightly irregular voice in the
wordmark and task headings. The system face keeps questions, drafts, controls
and metadata familiar. Do not apply the display face to paragraphs or settings.

### Hierarchy

- **Display** (32 pt): task headings.
- **Review heading** (28 pt): a focused draft-review task.
- **Wordmark** (27 pt): sidebar product name.
- **Title** (23 pt): the example's editorial heading.
- **Question** (17 pt): writing in the main composer.
- **Body** (16 pt): conversation content, with 5 pt additional line spacing.
- **Draft** (15 pt): editable review content and supporting introductions.
- **Source** (14 pt): source excerpts, with 5 pt additional line spacing in review.
- **Action** (14 pt medium): the custom filled primary button.
- **Label** (13 pt): starters and message roles.
- **Route** (12 pt): destination details. Other native controls retain semantic
  styles such as body, callout, headline and caption.

The variable font is bundled as
`Sources/VoiceForge/Resources/Fonts/BricolageGrotesque.ttf`, with the accompanying
`OFL.txt`. Its copyright attributes the Bricolage Grotesque Project Authors and
its metadata names Mathieu Triay / Atelier Triay. The SIL Open Font License 1.1
allows bundling under its conditions; keep that notice with distributed copies.
The file exposes optical-size, weight and width axes. It is not an Avenir asset
or a font licensed by merely being installed on the developer's Mac.

The bundled face's PostScript name is `BricolageGrotesque-96ptExtraBold`.
`SaytuckTheme.headingFont` creates that CoreText face with weight 500 and optical
size matched to the requested point size, clamped to the font's 12-96 range,
then passes the resulting font to SwiftUI. This avoids an unavailable family
alias silently resolving to a system fallback. The font regression test checks
the resolved PostScript name and effective variation values, including optical
range limits. Keep those checks when replacing the asset.

**The Reading First Rule.** Keep expressive type in short headings; never trade
source or draft legibility for a more distinctive display treatment.

## Layout

Use the Mac's `NavigationSplitView`, with a sidebar width of 180-240 pt
(205 pt ideal). Ask, Dictation and Meetings create work; a clear divider separates
Follow-ups and History. Settings occupies the stable lower position. An open
follow-up count represents tracked items only.

The workspace has a 32 pt inset and an 820 pt maximum content frame, aligned to
the leading edge. The full workspace minimum is 660 by 480 pt. Content scrolls above a
bottom status inset. These are Mac window constraints, not phone breakpoints.
The compact companion has a 390 by 440 pt minimum, a 460 by 510 pt initial
size and a 600 by 720 pt maximum. SwiftUI content-size constraints apply to
restored windows too. A one-time post-restoration sizing pass and explicit
mode changes set the intended frame without repeatedly overriding manual sizing.

Both sizes share one Talk surface with a scrollable conversation and stationary
65-point editor. The composer has a 12-point inset; its optional source/style
content scrolls within a 260-point cap. The actual model and destination sit
outside that scroll region and remain visible. Talk/voice setup and Attach sit
opposite Send. A warm sand header carries Today, More and the size control.

Three native entry rows offer Think out loud, Work with a note and Pick up a
project. Thinking selects Yap without starting capture. Draft-email, prompt,
summary, word explanation and insight starters live under More → Start with a prompt. Reply actions keep
Review and Copy visible; secondary reading/knowledge actions live in More.
Saved-source search is opened explicitly from Attach. Personal style is optional,
visible in the request composer and editable in Settings. Calendar preparation
stays in Meetings, with per-event options and an explicit arming confirmation.
The empty compact conversation also offers the same labeled prewritten example,
inside the scrolling content. Its actions stack when they do not fit beside one
another; the composer and destination stay in their existing positions.

The review sheet uses a 26 pt inset, minimum 610 by 540 pt and ideal 800 by
580 pt. At an available review content width of 680 pt or more, source and draft
are side by side; source receives 42% of the width. Below that threshold, they
stack and the source area is bounded to 150 pt. Scrollable source text and an
editable draft remain separate regions.

## Elevation & Depth

The workspace is flat at rest. Tonal separation and a subtle composer outline
establish hierarchy. There are no custom card shadows. Menus, sheets, toolbars
and standard controls retain native system depth rather than a hand-built glass
or floating-panel treatment. The capture notch is its own AppKit overlay and
uses a dark ground with legible text and state indicators.

## Shapes

Corners are softly curved: controls and selected rows use the control radius;
review panes use the panel radius; the example and composer have their own
slightly larger radii. The numeric values are in the frontmatter. Native buttons,
pickers, text fields and settings groups retain the platform's own geometry.
Do not turn every action or status into a pill.

## Components

### Buttons

The custom filled button is reserved for the next consequential step, such as
Ask or Save to history. It uses the action typography, horizontal/vertical
padding and control radius recorded above. Pressing reduces opacity to 0.84;
the 150 ms ease-out animation is disabled under Reduce Motion. Disabled actions
use the line and secondary tokens. Secondary actions remain recognizable native
buttons or text links. Custom primary and compact icon controls expose a
two-point focus border while preserving native keyboard behavior. Compact
utility icons dim when disabled rather than looking available.

### Inputs / Fields

The main question uses a native `TextEditor` with a transparent scrolling
background inside the outlined composer. Empty-state text is a noninteractive
overlay, with a separate accessible input label. The selected source is a
disclosure above the editor, with a labeled removal button. Provider address,
model and key fields belong in grouped native settings and reveal according to
the selected route.
Compact mode also exposes Change model beside the full provider and destination.
Teach me remains under Attach; the compact top bar does not repeat that action.
While generating, the status and Stop action remain visible. A failed last
question can be restored without retyping it, including in compact mode.

### Navigation

The 1.1 compact window opens at 460 by 510 points. Its top bar carries the
original br0 mark, Today, More and Open workspace. The question and key actions
stay in place while replies scroll. The compact colors are `#F1F5F8` / `#101A21`
for the canvas, `#FFFFFF` / `#162630` for the editor and `#285772` / `#B3DFF0`
for utility symbols. Poppy marks the next action or recording. Native symbols
use accessible names and tooltips. Press feedback takes 120 ms, the recording
and attachment transitions take 160 ms, and a reply scrolls into view over
180 ms. The island opens over 420 ms and retracts over 360 ms, with a fade and
3-pixel blur during the transition. Reduce Motion removes spatial transitions.

On a display with a camera cutout, the idle panel is hidden. The hover target
covers the cutout and a narrow strip just below it. A brief reminder banner
or an explicit open can also reveal the panel. Active capture and its controls
stay visible.

The attached hub uses up to 620 logical points of width. Its black
surface reaches the physical display top, with header controls in the wings
and the measured camera area reserved between them. On the measured MacBook
Air the total height is 210 points, split into a 32-point camera header and
178 points of content. Widths below 580 points use a taller hub. Displays
without a notch receive a separate 32-point header above the content. Idle
state paints no visible pixels. Hover waits 180 ms before opening. Reduced
Motion keeps the same placement and skips the morph.
Its decorative playback meter is static, and a reduction change during reveal
shows the complete silhouette immediately. Header space is at least 32 points
even when the measured camera is shorter. At narrow widths the paperclip moves
to the Calendar row so the wordmark and pin remain complete.

Notch primary controls use explicit filled styles, independent of whether the
panel is key. Type, Start recording and Finish use coral; completed Copy uses
the source tone. Their labels remain readable on inactive panels, with a
white keyboard-focus border. Quiet controls show restrained hover and focus
feedback. Meeting consent text can scroll while its actions remain available;
long action groups wrap instead of escaping the panel.

Type, Talk and Teach provide the three primary entry points. Type dictates into
the focused text field. Double-tap Command starts voice; a single Command tap
stops it, as does holding Command for two seconds and releasing. Ordinary
Command chords and Right Control dictation retain their behavior.

Clipboard entries expose Copy and Ask as separate actions. The ten recent
clips stay in RAM. Up to ten explicitly saved favorites persist locally in
`SpeakEZ/Clipboard/favorites.json`, with export and deletion support.
Recent and Favorites use a native segmented selection with accessible selected
state. Copy rows retain keyboard focus and visible hover feedback.

The Calendar row provides Connect if needed, then shows the next event and its
time. For validated links near the start, Join is a secondary action beside
Today. The event gets an In progress state once it starts. A fresh Calendar
read protects the action from changes made while the panel was open.
Pinned Clipboard supports Up, Down and Return. The row shows a brief result
from the actual pasteboard write, and Ask remains a separate action.

An online meeting can prompt once per invite revision from one minute before
until five minutes after its start. Present this in the top island without
taking keyboard focus; use the small corner panel when the island is disabled.
Record, Join, snooze and dismissal are explicit actions. Before recording,
show “Mac audio + microphone. Start only after everyone agrees.” Confirm consent,
recheck the invite and preserve its title. The capture ends at the event end
or three hours, with its timer scoped to the recording it started. Join opens
the call link. Speaker diarization and participant identification remain future
work.

All apps Now Playing uses a BSD-licensed adapter to the current private macOS
interface. Display only metadata and controls the player exposes. Commands may
be ignored by a player; shuffle only reports its current status. Metadata
observation does not capture arbitrary raw audio. This is an alpha compatibility
boundary that still needs native player checks.

Published artwork fills the player thumbnail with a small
source-app badge. Missing, invalid or oversized art retains the source icon
without hiding playback. Embedded image bytes are downsampled off-main to a
maximum 128-pixel PNG; no network poster lookup or persistent cache is used.
Metadata refresh does not disable controls. One pending explicit command can
wait for a refresh; player selection changes discard a stale pending command.

Read from notch extends the same island with a 178-point reading body below
the camera-reserved header. Native system text starts at 22 points and can vary
from 16 to 28; speed is 10–60 points per second. The exact chosen script starts
paused. Coral Play/Pause is the primary control; cream text and progress,
line navigation, Edit and an options menu stay secondary. Hover temporarily
suspends scrolling without changing the explicit Play state. Reflow preserves
the current passage. Keyboard controls act only within the focused script.
Reduce Motion leaves manual line navigation available. Calls in another app
can stay in front; hiding, capture, meeting prompts and sleep pause the reader.
No additional permanent workspace destination or visual identity is introduced.

The 1.0 companion extensions use secondary sheets from Attach for Teach me,
chat/file reading and project checkpoints. A source editor stays above the
single reply; referenced lines expand on demand. Stop remains reachable during
processing. The expanded island gives priority to active recording controls.
The optional corner panel opens Talk, Yap and Teach me without adding another
permanent workspace navigation section.

Morning, bro uses a 390-point corner panel with a scrollable daily overview and
fixed Dismiss/Show in br0 actions. The scheduled popup leaves keyboard focus
alone; an explicit preview takes focus. Source availability is visible, and
review candidates stay distinct from tracked items. Existing Bricolage headings,
system reading text, warm surfaces and coral actions apply throughout.

Sidebar rows pair SF Symbols with clear destination names. The selected row
uses the surface fill, accent text and selected accessibility trait. Controls
do not depend on hover to become available. Keep the ordinary Mac menu-bar and
window behavior; do not transpose a browser header or phone tab bar into it.

### Source and Draft Review

The source-blue panel is titled “What was said”; the adjacent native editor is
titled “Your draft.” The source is selectable and scrollable. No attached source
is stated plainly. An optional literal-number warning identifies details to
check; it is not an accuracy verdict. The comparison checkbox records the
person's assertion and resets when the draft changes. It never replaces reading
the passage. Copy reuses edited text; Save preserves the draft and its provenance.
Closing an edited draft, including Escape, offers Save to history, Discard
changes and Keep editing. A failed save leaves the review open with its error.
An unedited draft closes directly.

Writing preferences show a live count against the 800-character limit. When a
paste exceeds it, the editor retains the first 800 characters, explains the
shortening and posts a native accessibility announcement. The notice clears
when the person edits below the limit.

Generated prose uses plain labels and sentence case, without stock assistant
wrappers or em dashes. Cleanup preserves code, URLs, paths, filename-shaped
tokens and exact single-line quotations present in the chosen source, including
Markdown blockquotes. Verbatim output and the original transcript remain intact.
These rules preserve text; they do not prove model accuracy or recognition of
slang, dialect or code-switching in audio.

**The Source Stays Source Rule.** Preserve the distinction between original
material, generated writing and user edits. A checked box or a matching number
does not turn generated text into verified evidence.

### Examples and Feedback

The client-call example is labeled illustrative and prewritten. It teaches that
Friday was requested while Monday was agreed. Its 200 ms disclosure animation
respects Reduce Motion. Actual listening feedback responds to captured audio
level, while processing, failure and readiness also have text. Do not substitute
ambient animation for meaningful state.

Mac-audio meeting capture now supplies measured PCM levels to the same notch
meter. Updates are capped at 18 Hz; recent microphone and Mac-audio measurements
are combined by their maximum display level. Stale readings return to zero and
old-session callbacks are rejected. The graph indicates signal amplitude, not
recognized words, speaker identity or ASR confidence.

Successful dictations, spoken questions and meeting notes include capture start
and stop times. Small local CaptureReceipts preserve those boundaries alongside
recoverable audio through retries and exports. Legacy or imported audio without
a known receipt does not acquire an invented capture time.

Wing meets the display at its upper edge. In the Wing shape, 16-point shoulders curve into 32/48-point lower corners. The media-side floor rises 8 points in compact layouts and 14 points in the wide layout, then sweeps into the full-height Talk and calendar wing. The hit shape follows the visible mask. Clipboard, reader, consent and active voice return to a level floor. Rounded uses matching lower corners of up to 34 points. Header actions sit beside the measured camera reserve. A 32-point camera inset gives a 620×210-point open dashboard on the reference display.

Fold puts music on the left, Talk in the middle and Today on the right. Its 58-point orb has a 72-point lane, 16-point gutters and 8 points above its 12-point caption. Relay places an album strip and a 50-point orb above a row for the next event. Eclipse places music on the left, Today in the middle and a 66-point orb in an 84-point lane at the right. All three stack below 580 points, where a 24-point orb sits beside Talk in the utility row. Track titles are 14 points in Fold and Eclipse and 15 in Relay. Artist names are 12 points. Times use tabular digits.

A reflected warp and a smaller opposing current carry the album or video cover’s colors across the playback area. A 58% black scrim protects the controls. Vivid displays this field at its usual brightness. Soft darkens it, Still freezes it and Off leaves only the sharp cover on a neutral background. A grayscale cover yields silver and charcoal. The artwork renderer prepares textures when the cover changes and limits submissions to 24 fps.

The orb draws the same voice-state geometry with either depth-shaded dots or a fixed grid of ASCII characters. On hover wakes it on pointer entry or focus. While visible adds continuous movement. Still and system Reduce Motion hold the geometry in place. The 150 ms Rune curve allows up to 6% hover enlargement and two points of displacement. The caption and hit area stay fixed. Clicking Talk enters the voice flow. A 32-point camera inset gives the active voice panel a 400×112-point frame with visible Finish, Cancel or Stop actions.

See the [three layout concepts and measurements](docs/design/wing-layouts/README.md) and [native motion evidence](docs/design/notch-concepts-2026-11-25/motion/MOTION-EVIDENCE.md).

The window owns draft-review presentation state across sizing/navigation. Local
data deletion clears it at that owner, including retained source, query, edited
text, Gmail sheet and reply identity. Follow-ups use a bounded list/review split
from 680 points of available content width, and stack below it.

The separate `preview/notch-lab` also explores Bridge and Focus silhouettes,
cursor-led Guide, synthetic meeting text, waveform/dot-matrix styles and compact
recording states. It is an interactive concept, not the native app's renderer.
Use the native Wing fixtures to review the shipping layout. The browser gallery records earlier studies of alternate silhouettes and streaming transcript presentation.

## Do's and Don'ts

### Do:

- **Do** put the editable task and next step ahead of brand decoration.
- **Do** keep the selected source and destination inspectable.
- **Do** use the paired appearance tokens and test actual rendered states.
- **Do** preserve native controls, text selection, focus and reduced-motion behavior.
- **Do** label examples and distinguish a draft, a copy and an external send.

### Don't:

- **Don't** reintroduce the purple welcome tile, decorative icon cards or filler badges.
- **Don't** use coral or warm sand as meaningless ornament.
- **Don't** apply display typography to long reading or settings labels.
- **Don't** call numeric comparison, model output or a review checkbox verification.
- **Don't** treat a browser preview or a phone convention as native Mac evidence.


## Strictly local companion direction

AI processing stays on this Mac. The model picker offers Apple Intelligence,
Ollama and a local compatible server. Cloud presets and non-loopback addresses
are blocked in shared request code, including Guide. Old remote settings cannot
authorize a request. Model destination is always visible; original notes,
recordings and local memory retain their current export/deletion paths. The
Gmail data handoff is removed from draft review; Copy and Save remain.

Open-LLM-VTuber supplies a new reference for voice turn cancellation, optional
avatar states and modular local speech. It is not installed as br0's runtime.
The current app has local read-aloud, not a shipped continuous voice loop or
arbitrary autonomous desktop control. See the companion architecture record for
that staged plan. Native motion stays native. CSS and the locally bundled
Three.js belong to the separately labeled interactive web study.

## Voice and personal memory extension

Voice is explicitly armed from the waveform-circle action. During a session,
the composer gives way to a fixed listening/thinking/speaking panel with Finish
turn or Speak again and an always-visible Stop voice. The microphone is off
while the finalized transcript is processed and the reply is spoken. Starting
another workflow or opening a review stops the session. This is a half-duplex
loop, not streaming ASR. Model route remains visible below the controls.

One setup sheet exposes Microphone, On-device speech, Calendar and Cursor
guidance with current readiness and explicit OS permission actions. Personal memory
lives behind More/Attach, with search, 1,000-character editor, provenance,
explicit Keep, edit-discard and deletion review. Use in Talk asks before replacing
an attached source. Nothing is auto-inferred or silently added to a request.

## Voice and meeting workflow · 1.7

Meetings leads with one start/stop control, plain local-capture status and a
short explanation that transcription begins after capture. Upcoming events use
scannable rows with Join visible and consent-based recording reminders in the
options menu. The note editor stays available but secondary; saved notes retain
the source transcript. Keep the design within the existing warm paper, charcoal and coral
tokens. Live transcript and diarization are future capabilities, not simulated
in the interface.
