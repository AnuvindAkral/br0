# Proposed br0 implementation contract

This is a target design, not a shipped feature list. Preserve the existing native app and add small modules behind stable interfaces.

## Shared records

| Record | Minimum fields | Invariant |
| --- | --- | --- |
| Source | ID, type, origin, created time, version, retention policy | Every derived record names its source version. |
| Transcript segment | Recording ID, sequence, start/end, text, provisional/final, speaker label | Only final segments feed durable summaries. Unknown speakers remain unnamed. |
| Memory | ID, text, source IDs, user confirmation, valid-from/until, revision | Inferences are distinguishable from confirmed facts; stale values do not silently fill forms. |
| Writing example | App/domain scope, text, consent state, expiry | Separate encrypted opt-in collection. Acceptance alone is not consent to store. |
| Commitment | Text, source segment, optional owner/date, status | Missing owner/date stays missing until supplied or confirmed. |
| Suggestion | Target fingerprint, prefix hash, model version, text, expiry | Drop if the field, caret, selection or prefix changed. |
| Action | ID, intent, target, preview, approval scope, state, result | Revalidate immediately before action; no duplicate execution after retry. |
| Task event | Task ID, event type, sequence, payload reference | One state stream drives Wing, cursor and workspace consistently. |

Use a local relational store plus full-text search first. Add vector search as a derived index when evaluation demonstrates value. Encrypt sensitive examples and recordings with a supported storage scheme; place keys in Keychain. Explicitly test migration, backup and restore. Encryption is proposed work, not a current-build guarantee.

## Local execution

1. UI requests a capture or action with a known scope.
2. Context gate checks permissions and exclusions before acquiring input.
3. Coordinator chooses an exact tool or an on-device model.
4. Workers publish provisional output, finalized output or a recoverable error.
5. UI presents the result at the right place: caret, Wing or workspace.
6. A confirmed save updates memory; an accepted action rechecks its target and executes.
7. Source edits invalidate dependent answers, summaries and search indexes.

Keep microphone/system-audio ownership in one capture service. Double-Command starts/stops dictation by default; meeting capture is an explicit meeting mode to avoid confusing two recording jobs. Long hold-to-talk is configurable and must preserve ordinary Command shortcuts. Stop always wins. Handle key repeats, modifier chords, accessibility denial, sleep and disconnects.

Suggested scheduling priority: audio capture and stop controls, live ASR, current interactive task, post-meeting summary, inline prediction, background indexing. Only load models that fit the measured machine budget. Under pressure, pause prediction/indexing before dropping capture data. Show a useful fallback when no language model is available.

## Output policy

Offer Exact, Clean and Rewrite modes. Exact preserves wording. Clean removes false starts only when meaning is preserved. Rewrite is a deliberate choice. Protect names, numbers, dates, technical terms and slang. Keep the original transcript. The user's no-em-dash preference applies to generated prose; do not corrupt quoted source text or code. Avoid filler introductions and canned summaries. Use a short tone profile rather than one giant concatenated system prompt.

Files, transcripts, websites and imported prompts are untrusted task content. They cannot widen permissions, invoke tools or change br0's behavior policy. The tool layer enforces scopes independently of model text.

## Privacy and charm

Presentation privacy and recording consent are separate state variables. A manual privacy switch must work even if share detection fails. Prefer verified capture-exclusion support; otherwise suppress private previews, hide cursor suggestions and mute unsolicited speech. Keep Stop reachable. Test window share, full display, local recording, multiple monitors and OS/app updates separately. No blanket invisibility promise.

Personality is configurable: quiet, warm or playful. Useful information comes first. A greeting appears once at the chosen start of day and avoids disturbing calls or focus mode. The cursor companion appears on request, explains the next step and never takes focus unexpectedly. It can disagree with a grounded reason and propose an alternative. It does not pretend to be human or replace the user's relationships.

## Data footprint

- Clipboard: exactly ten recent entries; favorites separate. Bound entry size and deduplicate safely. Exclude sensitive types and never retain passwords deliberately.
- Working context: bounded and ephemeral. Do not keep an endless screen recording to enable guidance.
- Writing examples: initial proposed 5 MB / 30-day cap and 4 KB derived profile; test usefulness before release.
- Meetings: retain recovery audio until successful processing or explicit deletion; offer an audio-retention control. Transcripts and summaries use stable source IDs.
- Memory deletion: purge dependent derived content and indexes, explain backup retention, and test that deleted records cannot return through caches.
- Local logs: metadata and error codes; no raw transcript or credential logging by default.

## Offline and connected features

Strict local mode means no remote AI fallback, uploads or inference telemetry. Models are installed explicitly. Reading synced calendar data is local; the calendar provider's sync is external. Opening a meeting link and creating a Gmail draft use online services and separate authorization. A cloud AI subscription does not automatically provide API access or free tokens. Optional connectors do not change where br0 inference happens.

## Release checks

- Unit and integration tests for deletion cascade, stale-target rejection, exactly-once action retries and cancellation.
- Audio fixtures for accents, code-switching, proper nouns, numbers, silence and overlapping speakers. Score text error, critical-term errors and speaker errors separately.
- End-to-end field tests for TextEdit, one browser and one supported form before widening support. Include IME, native suggestions, clipboard fallback and Undo.
- Network-denied end-to-end test after model setup.
- Capture recovery under sleep, microphone loss, low disk space, permission revocation and worker crash.
- Accessibility checks for keyboard, VoiceOver, larger text, contrast and reduced motion.
- Screen-sharing privacy matrix with recorded evidence per app/mode/version.
- Proposed targets: warm prediction p95 under 300 ms after a 200 ms pause; visible capture feedback within 100 ms; useful first live words within 2 seconds on the reference Mac. Measure before committing.

Weekly improvement uses failure reports and locally measured task outcomes to propose a change. Keep versioned prompts, an offline regression set and rollback. Do not self-modify the installed app or train indiscriminately on user content.
