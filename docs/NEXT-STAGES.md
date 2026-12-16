# br0 next stages

16 November 2026. Build a useful Mac product around one complete job: bring a
thought or call note, choose context, make a draft, compare it, and follow through.
Use existing models. Treat broader audiences and revenue as hypotheses to test.

## Current 0.7 alpha

- A redesigned work-first workspace with bundled typography and light/dark
  colors; a separate local Three.js demonstration.
- Dictation, selected-text Ask, model choice, attached notes and editable drafts.
- Double-Command voice shortcut, email draft starter, Gemini API and typed
  questions from a meeting scratchpad.
- A source-beside-draft review with a literal-number check and a user comparison
  record. These help inspection; they do not certify factual accuracy.
- Follow-ups with source excerpts and manual tracking, completion and reopening.
- Manual combined microphone and Mac audio on macOS 15 and later. Recovery
  reuses checked transcript, note and action checkpoints on retry.
- Compact, explicitly saved knowledge; retention of selected edits, personal
  writing preferences and prompt/word/insight tasks.
- Per-event calendar preparation with reviewed consent, supported call links,
  Mac-audio capture, bounded duration and ownership-scoped stopping.

## Close the alpha gaps

| Gap | Next work | Evidence needed |
| --- | --- | --- |
| Recognition and cleanup can change meaning | Keep Original and conservative modes; test real casual speech, names, silence, pauses and corrections separately from summarization | Consented recordings across selected supported languages and hardware; measured corrections, with failures retained |
| Combined capture needs a real device pass | Test the macOS 15 and later path with representative calls, headsets and audio-route changes | Both speakers intelligible, permissions explained and partial tracks recoverable |
| Source review is manual | Add exact passage selection and evidence links for each accepted commitment | Every link opens the correct saved passage; unknown owners/dates stay unknown |
| Model capability varies | Check readiness before a first task; preserve the question on failure; keep provider choice explicit | Offline, missing model, timeout, cancel and remote rejection exercises |
| Context can be incomplete | Let the person select a relevant passage instead of silently sending a longer note | The same correction placed at the beginning, middle and end yields reviewable results |
| Public installation is not ready | Developer ID signing, notarization and first-install permission walkthrough | Successful Gatekeeper and first task on a clean supported Mac; Intel execution checked separately |

## Product validation

Start with ten people who regularly follow up after client conversations. Let
them keep their existing tools. Observe their usual workflow first, then compare
time to a source-checked draft, correction effort, missed commitments and repeat
use over two weeks. Record denominators and failures. Ask for an actual paid
pilot only after someone uses the workflow repeatedly; a compliment is not a
purchase. A proposed price is an experiment, not a revenue forecast.

The first demo is one minute: a client requests Friday, Monday is agreed, the
source remains visible, and the person edits and keeps the follow-up. Include
an ambiguous owner and show it remaining unresolved. Test the source and model
again whenever the prompt, model, speech engine or cleanup changes.

## Architecture order

Keep native capture, transcript storage, request routing, review and follow-ups
as separate responsibilities. Finish recovery and passage identity before adding
background work. Keep one bounded model request for Ask, local operations for
copy/search/number checks, and explicit consent for remote inference. Measure
real response size, latency and provider usage before adding caching, routing
agents or another model dependency.

A phone companion can begin with native record, import, review and share. Sync
and keyboards are later product decisions with their own permissions, conflict
handling and device tests. A phone-sized web demo is not a native mobile build.

Broader desktop actions should come after reliable drafting. Each proposed
external action needs a visible preview, cancellation and an accurate result
receipt. The current alpha creates drafts and local records; it does not send
emails or complete external tasks.
