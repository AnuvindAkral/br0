# Changelog

## 1.8.1 · 2026-12-13

- Voice shortcuts start off. The switch in setup and Dictation settings controls
  both Right Control and Command. Manual dictation still works with the button.
- A second copy checks for an existing instance before opening the store or
  attaching keyboard monitors. Older releases do not enforce the new lock.
- Refresh the Accessibility message when macOS grants access.

## 1.8.0 · 2026-12-13

- Added search over saved originals, personal tasks, offline highlights,
  opt-in writing feedback and a review step for one-time external AI requests.
- Added the separate br0 Island focus timer and optional playback controls.

## 1.7.0 · 2026-12-04

- Put meeting capture, upcoming calendar events and personal notes into one
  clearer native workflow. Keep Join separate from event recording reminders.
- Make local capture state and post-capture transcription timing explicit.
- Preserve existing global dictation, consent, recovery, local speech and
  follow-up paths. No live transcript or speaker identity is implied.

## 1.6.1 · 2026-11-26

- Choose Fold, Relay or Eclipse in Settings → Notch appearance. Give an upcoming event its own row in Relay or put a larger Talk target at the far right in Eclipse.
- Pick Dots or ASCII for the orb, choose when it moves and preview it in Settings. Reduce Motion takes precedence.
- Choose Vivid, Soft, Still or Off for the artwork behind the player. Keep the original cover and transport in every mode.
- Switch between Wing and Rounded corners. The visible shape and pointer hit area follow the same contour. Store these five preferences locally and restore their defaults together.

## 1.6.0 · 2026-11-25

- Ship the Wing notch with artwork, Talk and Today. Hover wakes a dotted orb with a 150 ms Rune curve. Smaller layouts carry the orb into the Talk shortcut.
- Give album colors a brighter, flowing music field. Keep controls fixed, grayscale artwork neutral and reduced-motion playback still.
- Show listening, processing and speaking in a compact voice panel with the relevant stop or finish controls.
- Ask macOS to verify the device owner before each full local-data export. Canceling verification leaves the destination untouched.

## 1.5.2 · 2026-11-25

- Rebuild the notch around a contained music bay, aligned calendar and quiet
  utility row. Remove the stepped bottom edge, enlarge the actual cover and
  keep the header/camera/calendar black. New generated concepts precede code.
- Move Kawarp into the player only and increase its animation clock 16.4 times.
  Preserve more artwork contrast, add coherent flowing light and bound actual
  GPU submissions. Pause/hidden/sleep/Reduce Motion still stop movement.
- Keep music metadata white over the moving field, reduce the Type/Connect
  emphasis and preserve native hit areas and narrow layouts.

## 1.5.1 · 2026-11-24

- Keep the compact window at its intended initial size after SwiftUI restoration
  by separating content minimum sizing from native resize bounds. Preserve
  user resizing after presentation and restore expanded-window bounds.
- Keep Stop voice outside scrolling content, wrap the memory introduction and
  avoid redundant GPU redraws while the artwork is paused.

## 1.5.0 · 2026-11-24

- Add an explicitly started local voice session. Finish each spoken turn, hear
  the reply, then listen again until Stop. Cancellation invalidates late work;
  changing models, sources, capture or settings stops the session. This uses
  finalized on-device transcription, not streaming recognition or automatic VAD.
- Keep, search, edit, attach and delete user-confirmed personal memories locally.
  Bound storage to 200 notes of 1,000 characters, retain original provenance and
  include memory in existing local export/deletion. Nothing is silently inferred.
- Put Voice, Calendar and cursor permissions in one setup sheet.
- Extend reviewed native toolbar guidance to selected apps, with a temporary
  highlight and the same exact window/control identity checks before clicking.
- Port MIT-licensed Kawarp domain warping and eight-pass artwork blur to Metal.
  Keep the physical camera black, the whole-notch art, readable controls,
  static fallback and pause/visibility/sleep/reduced-motion safeguards.

## 1.4.0 · 2026-11-24

- Enforce local AI processing at the shared client and every conversation/Guide
  entry point. Reject cloud presets, external/LAN addresses, known cloud-model
  routes and redirects before requests. Use on-device Apple Intelligence or a
  downloaded model served on this Mac. No cloud fallback.
- Preserve older provider settings and credentials while switching an active
  nonlocal configuration to Apple Intelligence with a clear notice.
- Offer only local model choices and remove Gmail content handoff from draft
  review. Copy and local Save remain available.
- Include the whole-notch artwork motion, feathered color clouds, refined curves
  and companion/workspace redesign verified in this update.

## 1.3.1 · 2026-11-24

- Keep the shared Talk stage flexible without advertising its maximum size as
  the compact window's preferred size on reopening a saved conversation.
- Extend album-derived color and motion across the entire expanded notch,
  including Calendar and the top wings, while preserving the black camera area.
- Normalize dark covers, cache feathered color clouds and start animation after
  the first frame. This fixes the nearly invisible background and hard diagonal
  layer edges. Pause, hidden state and Reduce Motion stop ambient movement.
- Refine shoulders and lower corners with smooth cubic curves based on the
  generated whole-notch design. Preserve top attachment and control placement.

## 1.3.0 · 2026-11-24

- Redesign the compact companion and workspace around one Talk surface, with
  a stationary input, visible model destination and three clear starting paths.
- Give navigation a powder-blue ground, refine typography/icons and simplify
  source, voice and writing-style setup. Keep context and unfinished reviews
  across view changes; deleting local data clears retained review state.
- Split follow-ups into a list and review pane on wider windows, with a stacked
  layout in smaller windows. Retain source comparison and reviewed drafting.
- Bring album/video colors into the music bay with cached, preblurred artwork
  and gentle native motion. Pause or hide the notch to stop motion; Reduce
  Motion uses a still background. Missing artwork keeps the source-app icon.
- Soften the notch's shoulders, widen its lower curves and smooth its stepped
  media edge while retaining the measured top attachment and camera clearance.

## 1.2.4 · 2026-11-24

- Apply the Sidekick notch design to the native Mac app: one connected camera
  header, an asymmetric lower edge and a 560-point standard width.
- Enlarge album/video artwork and simplify playback with a clear circular
  Play/Pause control. Keep the next meeting's title, time and Join together.
- Replace the large date and equal-width action bar with quiet Type, Talk and
  cursor-led Guide entries.
- Let Clipboard, meeting consent and Reader use the full-width surface. Retain
  measured top placement, hidden idle state, hover motion and Reduce Motion.

## 1.2.3 · 2026-11-24

- Feed the recording notch with measured Mac-audio and microphone levels.
  Bound updates, clear stale levels and reject callbacks from older sessions.
- Save capture start/stop times before transcription, retain them through
  recovery retries and include them in local export and deletion.
- Show a notch notice when dictation needs microphone or speech-model setup.
- Add a separate interactive notch design lab with three silhouettes,
  cursor-led Guide, sample live transcript motion and waveform/dot-matrix options.
  The design lab uses synthetic data and does not replace the native interface.

## 1.2.2 · 2026-11-23

- Ask before discarding edits when draft review closes. Keep the review open
  when saving fails.
- Offer the labeled prewritten example in compact mode, with actions that fit
  narrow windows.
- Show the writing-preference character count and explain when a long paste
  is shortened to 800 characters, including an accessibility announcement.
- Preserve filenames and exact source quotations while cleaning generated
  prose. Use plain labels and sentence case without stock assistant wrappers.
- Clarify meeting recording consent, saved-content deletion and the reader's
  inclusive 16,000-character limit.

## 1.2.1 · 2026-11-23

- Send explicit Play or Pause based on the current player state and allow a
  short bounded observation window for delayed browser responses.
- Queue a playback click during a background refresh instead of dropping it.
  Refreshing metadata no longer disables the controls.

## 1.2.0 · 2026-11-23

- Read a draft beneath the camera with local play/pause, hover pause, line
  navigation, speed and text-size controls. Calls can stay in front; capture,
  meeting prompts and system sleep pause the reader.
- Keep published Now Playing sessions available when their title is missing
  or only a parent app identifier is supplied. Report the player's actual
  state after Play/Pause and use a clear status when no title is provided.
- Show reported album or video artwork beside playback, with a source-app
  badge. Missing or invalid covers retain the player icon and controls.

## 1.1.8 · 2026-11-23

- Include unfinished meeting checkpoints in local exports so saved notes,
  action evidence and stable IDs remain recoverable with their audio.

## 1.1.7 · 2026-11-20

- Keep compact mode bounded during window restoration. Correct pre-display
  sizing and preserve manual resizing after the initial mode is applied.
- Keep model selection, the complete destination, generation status and failed
  question recovery accessible in compact mode. Remove the duplicate Teach entry.
- Fit the wordmark, camera-reserved header, clipboard and meeting actions at
  narrow notch widths. Keep meeting consent actions outside scrolling text.
- Give inactive notch buttons explicit readable fills, clipboard tabs native
  selected states, and custom controls visible keyboard focus.
- Respect Reduce Motion for the whole silhouette and decorative playback meter.
- Pass 129 Swift tests and all ten packaged checks. Verify the compact packaged
  relaunch and actual notch dashboard; retain live audio and VoiceOver limits.

## 1.1.6 · 2026-11-19

- Connect the open island to both sides of the camera with a reserved physical
  cutout, side-by-side playback and Calendar, and reduced-motion-aware morphing.
- Follow macOS Now Playing across supported apps. Add capability-aware shuffle
  and retain direct Music/Spotify connections.
- Keep ten recent copied texts in memory and up to ten explicit local favorites.
  Favorites participate in local export and deletion.
- Ask to record at online Calendar meeting time. Keep per-invite receipts,
  explicit combined-audio consent, snooze, stale-invite guards and bounded stops.
- Dictate at the original cursor through the notch Type action, double-tap
  Command / tap to finish, or hold Command for two seconds / release to finish.
  Keep ordinary shortcuts and the Right Control hold path.
- Add a guarded paste fallback for supported text fields, preserving the
  clipboard and refusing changed or secure targets. Transcript stays in History.
- Pass 120 Swift tests and all ten packaged self-checks. Live packaged UI and
  two-sided call verification remain open; speaker identification is not shipped.

## 1.1.5 · private alpha

- Added Connect Calendar and Join to the notch. Supported calls can be opened
  shortly before they start and while they are active.
- Added keyboard navigation and confirmed copy feedback to the clipboard.
- Kept the standard macOS reminder presentation available when the notch
  is already open or has no display.

## 1.1.4 · private alpha

- Sized the hub to the display in logical points and kept the reveal centered
  on the measured cutout. One outline grows from the camera with a brief
  hover dwell.
- Kept a reminder visible while you approach it and let the panel retreat
  when you leave.
- Added an Ask action beside each clipboard clip. The clip stages for review
  and sends when you submit a question.

## 1.1.3 · private alpha

- Hid the idle panel on Macs with a camera cutout. Hovering at the cutout
  reveals the controls, and a new br0 reminder reveals a brief banner.

## 1.1.2 · private alpha

- Matched the top of the overlay to the camera cutout and made the collapsed
  controls shorter. Verified the live panel stayed flush while opening and closing.
- Added Open notch controls to the compact workspace menu.

## 1.1.1 · private alpha

- Buffered floating panel layout changes and restored the workspace when
  reopening br0.
- Attached the notch to the top of displays with a camera cutout. Added a
  menu-bar command to open its controls directly.
- Refreshed the selected music player and upcoming Calendar events while the
  notch is idle. Added links to restore macOS permissions.
- Added optional, in-memory history for up to 10 recent text copies.

## 1.1.0 · private alpha

- Made the compact companion the default. The composer stays available while
  replies scroll. Workspace switching keeps the draft, source and Yap mode.
- Redesigned the notch with an anchored transition, a glance status, playback,
  Today and companion actions. It respects Reduce Motion.
- Added macOS login and wake handling for the morning brief.
- Added a local chosen-window watching preview and reviewed native ChatGPT
  sidebar clicks for Teach me.

## 1.0.0 · private alpha

- Added a daily morning check-in using connected Calendar events, br0 reminders,
  saved follow-ups and project next steps. It waits for an appropriate moment,
  runs locally and can be previewed or disabled in Settings.
- Expanded the shared writing rules for natural replies and emails. Cleanup
  protects code, links, paths and phrases the user explicitly supplied.
- Added a notch hub with companion entry points, upcoming Calendar events,
  br0 reminders and Music or Spotify controls.
- Added an optional companion panel for Talk, Yap and Teach me.
- Added selected-window teaching through the macOS picker and on-device text
  recognition. Choose the same window again to check a step.
- Added chat and file reading with editable excerpts, referenced lines,
  follow-up questions and Markdown exports.
- Kept prior model replies separate from source evidence, made chat analysis
  answer the actual question and retained extraction limits in saved receipts.
- Added dated project checkpoints to pick up where you left off.
- Dictation checks that the caret or selected text still matches the original
  target before inserting. Copy remains available when the check fails.

## 0.9.0 · private alpha

- Added a br0 symbol with two speech shapes forming an open zero. The Mac app
  icon and browser demo use the same artwork.
- Rebuilt Follow-ups around status filters, a selected item and its source.
  A follow-up opens as an editable request in Ask with the current model.
- Added two-source comparison. The reply keeps its selected excerpts.
- Added Yap to save raw thoughts locally and turn them into a structured plan.
- Added optional writing examples, constructive pushback and teaching prompts.
- Added an editable email handoff to Gmail compose and an OpenRouter preset.
  The app remembers the model and endpoint chosen for each provider.

## 0.7.0 · build 9 · private alpha

- Renamed the Mac app to br0 and kept the existing bundle, data and Keychain identities.
- Added manual microphone and Mac audio capture on macOS 15 or later, with one
  locally aligned speech file. macOS 14 uses one source at a time. Calendar
  recording stays opt-in per event and captures Mac audio only.
- Staged owned meeting notes and actions under a stable ID so a retry can
  finish saving the same meeting after a storage error.
- Added the Gemini API provider, email drafts and typed help from meeting notes.
- Double-tap either Command key to start or finish a voice request. Both taps
  use the same key, and the transcribed question is editable before Ask.
- Centralized the assistant prompt and separated selected evidence from writing preferences.

## 0.6.0 · private alpha

- Added an explicitly saved local knowledge library with source and note
  deduplication, original-excerpt search, and inclusion in export/delete.
- Added personal writing preferences, prompt improvement, word explanations and
  insight prompts. These use the existing chosen model with no extra agent loop.
- Added per-event calendar preparation: supported call links, explicit arming,
  visible Mac-audio capture, bounded duration and manual stop. Relaunches require
  confirmation again. Call admission and microphone capture remain separate.
- Personal meeting notes survive app restarts and can be saved without a call.
- Corrected the bundled variable-font lookup and verified its actual weight and
  optical-size axes rather than relying on a font-name fallback.
- Corrected legacy speech-permission callback isolation and added a background
  completion regression test for the crash path recorded by macOS.

## 0.5.0 · private alpha

- Replaced the purple welcome panel with a work-first native workspace, local
  Bricolage Grotesque headings, a poppy action color and adaptive blue surfaces.
- Added editable starter prompts and a clearly labeled client-call example.
- Review a draft beside the source used for that reply. New literal numbers
  absent from the source are flagged; editing resets the source-review check.
  Saved drafts record whether the user confirmed comparison.
- Saved meetings and their follow-ups now use one checked transaction. A failed
  structured save keeps notes in History and recovery audio available for retry.
- Added durable product/design records for continuation across coding harnesses.

## 0.4.0 · private alpha

- Added locally saved speech vocabulary and optional casual speech examples.
- Added a common style pass for cleaned transcripts, meeting summaries and Ask replies.
- Added Ask About Selected Text from the menu bar for supported apps.
- Added persistent Follow-ups with source excerpts and manual tracking, completion and reopening.

## 0.3.0 · private alpha

- Added the Ask workspace with voice or typed questions, selected sources and editable drafts.
- Added Apple Intelligence, Ollama and OpenAI-compatible model routes with Keychain credentials.
- Added local conversation recovery and Markdown drafts with attached sources and model details.
- Added stop, read aloud, provider confirmation and a sample that works without model setup.

## 0.2.0 · private alpha

- Renamed the app to Saytuck and added the waveform logo, violet workspace, and optional result sound.
- Replaced the broken app bundle with a repeatable signing, ZIP, and launch workflow.
- Added a visible workspace, a no-permission dictation sample, and a non-activating notch with recording and result controls.
- Made speech recognition on-device only and added local recovery when transcription fails.
- Added searchable transcripts, separate microphone and system-audio meeting capture, editable meeting notes, and source quotes for candidate commitments.
- Kept the existing bundle identifier and app data directory. The ad-hoc alpha can require fresh macOS privacy approvals.
