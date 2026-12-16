# br0 voice and meeting update

Date: 4 December 2026  
Scope: native macOS voice and meeting workflow, compared with Yogurt and Handy.

![br0 voice and meeting concept](concept.png)

## Product direction

One local capture system, with two clear intents:

- **Dictate anywhere:** use the existing global shortcut, preserve the original
  transcript, and insert the reviewed result into the focused app when macOS
  Accessibility permission allows it.
- **Capture a meeting:** ask before recording, show persistent capture state,
  then transcribe and prepare notes on this Mac. Keep the meeting title, capture
  time, source transcript and generated notes together in local history.

The app surface should make the next action obvious: start, stop, review. Put
advanced source choices behind Recording options. Meeting rows expose Join when
a calendar link exists and keep recording arming separate from joining.

## Comparison

| Reference | Strong pattern | Product limit to avoid inheriting | br0 application |
| --- | --- | --- | --- |
| Yogurt | Local mic plus computer audio, live transcription, meeting summaries, source-aware search, vocabulary and export | Live transcription and speaker labels are not br0 capabilities today; Yogurt also needs model downloads and at least 8 GB RAM | Reuse the one-button meeting intent, local-first lifecycle, vocabulary, source-linked notes and searchable history. Stage live ASR and diarization behind real model/device support. |
| Handy | Hold or toggle shortcut, speech into the active field, local VAD/transcription, dictionary and extensibility | Adding arbitrary transcription hooks makes the paste path less predictable and harder to trust | Preserve br0's existing double Command / hold / release shortcut, guarded paste transaction, local vocabulary and original transcript. Keep any future transformation visible and reversible. |

These are capability references, not implementation sources. Both repositories
are MIT licensed, but this update adds no third-party runtime or copied code.

## Critique of the current flow

1. Meeting capture, audio-file transcription, calendar actions and a scratchpad
   appear together without a clear order.
2. The record action, per-event arming and joining are easy to confuse.
3. The view shows an audio level while capture runs, but does not explain that
   the current transcript is produced after capture ends. Showing a fabricated
   live transcript would mislead people.
4. Dictation and meetings share underlying speech/capture concepts but look like
   separate tools. The global shortcut is already the cross-app path, so another
   large dictation control surface is unnecessary.
5. The current local meeting pipeline preserves the source transcript inside
   saved notes, but does not provide live diarization or named speakers.

## Changes in this update

- Give meeting capture a single prominent start/stop action and a compact state
  banner with clear local processing and consent language.
- Reduce the calendar list to a few scannable upcoming events. Keep Join visible
  and put arm/cancel controls in the event menu.
- Make an empty calendar state actionable and keep notes available without
  making the scratchpad dominate the page.
- Preserve existing audio capture, consent confirmation, local speech route,
  recovery files, event arming, follow-up creation and local storage behavior.
- Keep this design native SwiftUI and aligned with br0's existing powder-blue,
  ink and poppy palette, Bricolage headings and SF Symbols.

## Design and build method

The design uses br0's existing visual system and the requested design guidance:
clear product-specific hierarchy, keyboard/accessibility labels, readable
states, restrained motion and minimal new code. Ponytail's reuse-first rule
means no new package or parallel capture pipeline. Graphify's installed
language support does not include Swift, so it cannot produce a truthful call
graph for this native feature; the JavaScript preview graph would not map this
screen's implementation.

## Architecture and stages

```text
Global shortcut ──> microphone capture ──> local ASR ──> guarded active-field insertion
Calendar/manual ──> consent prompt ──> mic + Mac audio capture ──> recovery audio
                                                        └──> local ASR
                                                            └──> transcript + notes
                                                                └──> local history
```

**Now:** improve the capture/review UI while keeping the existing file-based
local transcription. **Next:** add genuinely incremental ASR using the same
recognition engine and persistent capture contract; show partial words only
when confidence and latency are acceptable. **Later:** diarization, speaker
names (always user-editable), search across meetings with timestamp citations,
and a verified local export/MCP boundary. Do not introduce silent capture,
hidden meeting overlays, auto-joining, or cloud processing.

## Acceptance checks for this build

- A first-time user can tell which audio source is recorded and that consent is
  required before the recorder starts.
- A running capture always exposes a visible stop action and capture status.
- Calendar join and recording setup are separate actions.
- Empty calendar, unavailable system audio, recording, processing and saved-note
  states each explain the next useful action.
- Existing shortcuts, keyboard focus, VoiceOver labels, reduced motion, local
  data identity and recovery behavior remain intact.

## Limits

This visual concept is not a screenshot of the app. The current speech engine
transcribes captured files after capture; no real-time meeting transcript,
speaker diarization, automatic call-end detection or cross-meeting source search
is claimed by this design update. Those require separate implementation and
hardware/model validation.
