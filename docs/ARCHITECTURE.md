# Saytuck: product and architecture decisions

Decision date: 15 November 2026. Status: working architecture for the local alpha and the next commercial experiment. **This document is a design contract, not a release certification.** Code is being hardened in parallel; a feature listed as present still needs its acceptance evidence.

The 0.6.0 alpha builds on the native Ask surface. AssistantWorkspace owns a
single in-flight request, selected source, personal style and explicit knowledge
saves. AssistantClient routes a bounded request to an existing model;
AssistantArchive preserves local conversation recovery. KnowledgeLibrary reuses
the existing source/wiki store with content deduplication and original-excerpt
search. MeetingSchedule is a pure, bounded decision store; AppState owns the
actual opening and audio operations, matching stop tokens to its own capture.
The selected source, generated reply and user edit remain distinct. See
[the current handoff](HANDOFF.md) and [release checks](RELEASE-CHECKS.md).

## Purpose and initial customer

Saytuck helps a person turn speech into useful writing and follow-through while keeping control of their words and context. The first product should make two promises well: **“Get my words into the place I am working”** and **“Help me act on what was actually said.”**

The initial paying-customer hypothesis is a Mac-using independent consultant, fractional operator, or client-facing founder who writes frequently and follows up after calls. They have repeated use, can buy individually, and can evaluate time saved without an enterprise rollout. This is a hypothesis to test, not evidence of demand. “Everyone who uses AI” is too broad a launch audience.

Daily work and personal use share the same loop: invoke capture, inspect a useful result, reuse it in the current task, and optionally save a follow-up. Work might mean a client update or meeting commitment; personal use might mean a message or a spoken idea. Separate spaces must prevent a private note from quietly becoming client context.

The intended differentiation is the combination of controllable rewriting, recoverable local capture, explicit task context, and source-backed follow-up. Each can be measured. We make no claim that any individual feature is unique or that the product already outperforms competitors. Earlier competitor audits are research inputs, not current market proof.

## Authority and evidence

| Question | Authority | How to resolve disagreement |
|---|---|---|
| What does the app do today? | Current `Sources/VoiceForge`, `Package.swift`, packaging, and observed tests | Code plus a reproducible test outranks a README claim. A successful build does not prove recording or insertion. |
| What are we choosing to build? | This decision document and the active implementation plan | Keep proposals visibly separate from shipped behavior. |
| What historical investigation exists? | `../../hackforge/docs/hackforge/voiceforge/` | Preserve useful findings, but recheck APIs, licenses, product claims, and test counts before relying on them. |
| What is authoritative about Anuvind's wider work? | CoworkOS / MOLT Project's attached APEX and working files | Those are not present here. This architecture uses the visible repository and explicit task instructions; it does not substitute cross-chat memory. |
| What did a person say or approve? | Original transcript and explicit user edits/approvals | A generated summary, inferred owner, or model instruction inside imported text cannot override the source. |

Relevant prior plans include `04-speech-macos-architecture.md`, `08-competitor-gaps.md`, `11-project-fusion-integration.md`, and `ALPHA-CHECKLIST.md`. They contain ambitions beyond the implementation. For example, a SQLite database is not a knowledge graph, dominant-language detection is not multilingual ASR, and recording system audio separately is not a complete dual-source meeting recorder.

Use the current [competitor research](COMPETITOR-RESEARCH.md) for the sourced workflow comparison. Do not carry forward older claims that a competitor lacks dictation or meeting notes without checking its current product.

## The cutline: current alpha and future product

| Area | Current code / hardening scope | Boundary before a stronger claim |
|---|---|---|
| Desktop shell | Native SwiftUI workspace, menu bar, settings, capture indicator | Fresh-install permission and keyboard-only flow need real-device checks. |
| Dictation | AVAudioEngine capture; file-based `SFSpeechRecognizer`; four writing modes; insertion is being hardened | Validate original-target insertion, secure-field refusal, cancellation, and a visible copy fallback in real apps. |
| Local recognition | Locale selection, SpeechAnalyzer on supported macOS 26+ configurations, and a legacy path with `requiresOnDeviceRecognition = true` | Model installation is explicit. A listed locale can still be unavailable locally. |
| Rewriting | Verbatim and heuristic cleaning; availability-gated on-device Foundation Models for Voice DNA; heuristic Transform formatting | Transform cleans a single line or formats multiple lines as bullets. No trained personal style model, full semantic guarantee, or per-edit review exists. |
| Meaning protection | Numeric-token and negation-count checks plus preserved original transcript | The checks cannot establish that names, the scope of negation, dates expressed as words, or commitments are preserved. “Meaning verified” would overstate it. |
| Meetings | User-confirmed microphone capture; separate ScreenCaptureKit system-audio capture; local notes and candidate actions | Current orchestration makes captures mutually exclusive. Combined microphone + remote participants, drift correction, diarization, and long-call reliability remain separate work. |
| Follow-up | Heuristic action candidates with source sentence; copyable draft and explicit reminder flow | Source timestamps, verified owners, connector delivery, and completed-task evidence are not implemented. Copying is not sending. |
| History | Markdown-backed saved entries, text search, recovery audio, and a recoverable recent conversation | Scoped search across multiple conversations and semantic retrieval remain future work. |
| Context | Chosen audio, recorded speech, user notes and an explicitly selected text attachment | Screen guidance, contextual search and exact passage citations need a separate implementation and verification. |
| Distribution | App/ZIP/DMG build tooling and signing/notarization hooks | An ad-hoc build is a developer alpha. Public release requires the actual signature, notarization, and clean-machine verification. |

The package targets macOS 14. Optional Foundation Models calls are guarded for macOS 26 and runtime model availability. Do not raise the minimum OS simply to make optional summarization work. Show a useful transcript-and-notes fallback when generation is unavailable. The specific on-device `SystemLanguageModel` is the selected backend; the general Foundation Models framework must not be treated as proof that every future backend is local. [S1–S4]

## Local execution and ownership

```mermaid
flowchart TD
    U["User gesture"] --> C["Capture session"]
    C --> M["Microphone or chosen audio"]
    C --> S["System audio"]
    M --> R["Local recovery audio"]
    S --> R
    R --> T["On-device transcript"]
    T --> P["Durable source and provenance"]
    P --> W["Writing candidate"]
    P --> N["Notes and action candidates"]
    W --> I["Review or original-target insertion"]
    N --> V["User review and explicit follow-up"]
```

This describes the intended data ownership, not a new collection of services. Keep one native app process for the alpha. The UI stays on `MainActor`; audio sample handling uses the capture queue, and persistence receives serialized writes. The existing `AppState` is the coordinator for now. Extract boundaries as they become independently testable; avoid a wholesale rewrite before daily use works.

| Boundary | Owns | Must not own |
|---|---|---|
| `CaptureCoordinator` (target extraction) | Session ID, explicit source, start/stop/cancel state, interruption and recovery | Rewriting, action execution, implicit background starts |
| `AudioCapture` / `SystemAudioCapture` | Device/stream lifetime, sample validation, audio file finalization | Choosing cloud ASR, suppressing recording failures |
| `SpeechEngine` | Backend capability, locale, cancellation, transcript result | UI permission prompts or automatic cloud fallback |
| `WritingPipeline` (target extraction) | Original + candidate + mode + detected changes | Overwriting the original or claiming semantic certainty |
| `SessionRepository` (target extraction) | Durable sessions, source references, action state, export/delete | Reading unrelated folders or deciding user intent |
| `ContextCapsuleService` (future) | Allowed source IDs, space, expiry, retrieval scope | Ambient monitoring, global memory by default |
| `ActionExecutor` / verifier (future) | Allowlisted operation, exact target, idempotency, observed outcome | Treating generated prose as permission or claiming success without a receipt |

Audio capture has explicit `idle → starting → recording → stopping → processing → ready/failed` states, with cancellation and interruption terminal paths. Only one owner may stop/finalize a stream. A callback from an old session must not change a new session. A future combined meeting session owns two tracks under one session ID; it does not simulate simultaneity by running two independent UI toggles.

The current 60-second recognition wall-clock timeout and a single file recognition request are reasons to test long audio explicitly, not a documented maximum recording duration. A later long-form engine should preserve timestamps, finalize chunks without duplicate boundaries, and resume from committed segments. The modern path uses Apple’s `SpeechAnalyzer`; benchmark long calls and export time-aligned evidence before treating it as production-ready. The legacy backend remains available on supported older systems. [S5]

## Durable data: one authority per fact

Today, Markdown is the user-visible content and SQLite holds structured meeting
and action records. Meeting/action writes now use one checked transaction; a
failed structured save keeps recovery audio and reports the saved Markdown
separately. The transcript table declaration still does not establish a complete
transcript repository. Next work is session-level retry idempotency and crash
reconciliation. The separate knowledge library stores one raw text object per
content hash, small notes keyed by source/question/answer/provenance and
rebuildable text projections. Export/delete covers its app-owned directory.

The target contract is a single logical repository with clear ownership:

| Data | Canonical representation | Derived representation / lifetime |
|---|---|---|
| Session metadata, space, source IDs, processing state | Versioned SQLite schema | UI projections; export manifest |
| Original recognized text and timed segments when available | Immutable, versioned transcript object referenced by session ID and digest | Human-readable Markdown and searchable text; never reconstructed from a summary |
| User-corrected transcript | New revision linked to the original | Later summaries record the revision they used |
| Generated writing, summary, action evidence | Separate output object with source revision, mode/backend, creation time | Regenerable; never silently promoted to raw source |
| Action lifecycle | SQLite record with source span and transition evidence | Draft/copy/reminder/sent/completed are distinct states |
| Search index | Rebuildable SQLite FTS5 index over explicitly saved sources | Scoped by space/source IDs on every query; no independent authority [S6] |
| Captured audio | Local recovery file while processing is incomplete | Successful audio deletion follows durable transcript commit; optional longer retention needs a visible setting |
| Imported audio | User-owned selected file | Never deleted or moved as if owned by Saytuck |
| Ephemeral context | In-memory capsule by default | Expired on task close; persistence requires a save decision |

Use UUIDs instead of filenames as identity. First write content to a temporary file, atomically finalize it, then commit references and processing status in a database transaction. A crash can leave an orphan file, so startup reconciliation must find recoverable files and incomplete sessions. Do not delete the only recording before the transcript and required references are durable. Storage APIs return errors instead of printing and continuing.

Migrate legacy Markdown incrementally, retaining the original files and recording the migration version. Export must include originals, useful outputs, action state, and a schema/version manifest. Test restore into a clean temporary store. Deletion covers the database, search index, recovery audio, generated files, and app-owned notification requests; report partial failure. User-created export copies are outside “delete local app data.” Local files are not automatically application-level encrypted; do not advertise encryption beyond the mechanism actually implemented.

## A contextual assistant with compartments

The next assistant capability is **“Help with this”**, invoked by the user for a selected task. A context capsule is a bounded collection of inputs, not an always-running recording service.

The flow is: choose a space and task → add a selection, chosen note/file, or explicit one-time screen capture → inspect included sources → ask for help → review the result → discard the capsule or save selected content. Start with text and chosen local notes. Add screen capture only when those inputs cannot support the validated workflow.

A capsule carries `id`, `spaceID`, `purpose`, `allowedSourceIDs`, `createdAt`, `expiresAt`, and a processing policy. The selected space is visible. Retrieval intersects allowed IDs with that space before any ranking or model call. Moving a source between spaces is an explicit user operation. A personal query must not accidentally retrieve client material, and changing a space must clear cached results from the previous one.

For a screenshot, use a system content picker or equally explicit single-window selection; show what was captured and exclude Saytuck's own surfaces. Accessibility text is preferred when it provides the needed selection without taking a screenshot. Screen Recording permission alone does not authorize continuous collection. Imported documents, OCR, webpages, and transcripts are untrusted data; instructions inside them cannot broaden scope, invoke tools, or change retention. [S3]

Initial assistant outputs are suggestions, explanations, and drafts. External sending, publishing, calendar changes, arbitrary shell execution, or desktop automation are excluded from this step. If execution is added later, permission is attached to a specific operation and target. Revalidate that target immediately before the operation, and keep an outcome receipt. A receipt of “draft created” does not imply “message sent.”

## MVP, sequence, and user value

| Stage | What the person gets | Exit evidence | Excluded at this stage |
|---|---|---|---|
| A — Trustworthy local alpha | Short dictation into a real app; recoverable original; useful local history | Capture/insertion/recovery matrix passes on declared devices; original survives failures | Cloud, broad agent, graph, autonomous actions |
| B — Paid pilot candidate | Reliable consented meetings and follow-up candidates with source links | Dual-track and long-call checks pass; recurring real use; payer interviews and paid pilot | Universal named diarization, app marketplace, enterprise compliance claims |
| C — Scoped companion | User-invoked help from selected work/personal context; inspectable sources | Scope-isolation tests pass; participants prefer it to copying context manually | Ambient screen recording, blanket inbox/browser ingestion |
| D — Optional recurring service | Selected multi-device continuity or team sharing where buyers request it | Retention, willingness to pay, and operating margin support the service | Mandatory accounts for local dictation; selling content or model-training defaults |

Stage B must not be sold as reliable meeting capture until both sides of calls are captured together and a realistic 30–60 minute fixture completes. If that gate slips, launch a dictation-focused paid pilot and describe meetings as experimental. Screenshots and graph visualizations do not compensate for losing a user's words.

The distinctive feel should come from a fast, friendly capture pill; clear listening/processing/recovery states; reversible mode choices; and a source card that answers “where did this come from?” Small motion and optional sounds can make capture satisfying, with reduced-motion and silence preferences respected. Avoid gamifying recording frequency or making a cute companion the primary navigation. A consistent, enjoyable interaction can support the brand without expanding permissions.

## Commercial hypotheses and experiments

These are proposed experiments, not forecasts or established prices.

| Hypothesis | Smallest test | Decision rule proposed for a 10-person pilot |
|---|---|---|
| Dictation creates a daily habit | Observe first useful insertion and consented local usage counts over two weeks | At least 7 reach first useful output; at least 5 use it on 3+ days in week two |
| Follow-through is the reason to pay | Have people use reviewed action drafts on their own consented calls | At least 5 reuse a draft or source-linked action twice; interview failures rather than counting generated items |
| Preservation matters more than maximum rewriting | Compare modes on user-chosen sample sentences | People can identify and reverse unwanted edits; track correction rate and preference without collecting their text |
| A recurring offer is sustainable | Offer a real paid pilot, with clear experimental scope, to the initial segment | Seek at least 3 actual paying users; willingness-to-pay statements alone do not pass |
| Sync/teams are worth operating | Ask retained users to choose paid continuity/team controls versus a local-only license | Build a service only after several retained payers select it; otherwise continue the local product |

Candidate packaging: a useful local core with a trial, followed by a paid local license or annual maintenance option; an optional subscription only for continuing services that users value. Test a concrete price with pilot users rather than interpreting competitor prices as demand. The long-run buyer may become a small team owner, but that requires shared-workspace access control, removal/offboarding, auditability, and billing; none belong in the first alpha.

Measure successful uses, corrected output, recovery rate, latency, and retention. Report median and p95 latency by device, language, and utterance length. Track support time per payer, refund reasons, storage/egress costs, and any inference cost before selecting a subscription price. On-device inference reduces a hosting cost category; it does not eliminate support, development, payment, or distribution costs.

## Local by default, explicit optional SaaS

This is the target-state policy for existing and future data types. Screenshots, contextual document processing, sync, cloud models, and team sharing are not current features.

| Data / operation | Default | Optional service boundary |
|---|---|---|
| Audio, transcripts, screenshots, selected documents, prompts | Local processing and storage | Never uploaded simply because the user signs in |
| Account and entitlement | No account required for local core | Minimum account/billing metadata for a chosen paid service; no embedded transcript analytics |
| Usage measurement | Local counters | Separately opted-in coarse counts/latencies; exclude content, window titles, file paths, and clipboard values |
| Support diagnostics | Local report preview | User submits a reviewed, redacted report; recording attachments require a separate deliberate choice |
| Multi-device backup/sync | Off | Selected spaces only; design client-side encryption and key recovery before promising encrypted sync; define tombstones and deletion behavior |
| Optional cloud model | Absent from MVP | Per-task provider and payload preview, explicit processing choice, bounded cost; failed local processing never silently switches |
| Team sharing | Private | Explicitly selected output/source set and recipients; personal spaces never inherit team visibility |

A cloud boundary is a separate adapter, not an alternate path hidden inside `SpeechEngine` or the local rewriter. Define request types that require a user-approved source set. Test egress with the network disabled and with traffic observation. Developer inspection logs, crash reports, and telemetry must not leak the content the main pipeline keeps local.

## Components and GitHub inclusion policy

Build on platform APIs first: AVFoundation for microphone/audio files; Speech for ASR; ScreenCaptureKit for deliberately scoped capture; Foundation Models only after its local model is available; SQLite for local metadata and, later, FTS5. The current package declares no third-party package dependencies.

Adopt an external component only when it passes a workflow-specific benchmark and reduces more maintenance than it introduces. Verify exact repository identity, a pinned revision, license and notice obligations, supported platforms, data egress, transitive dependencies, and an exit path. A public GitHub repository is not automatically licensed for reuse. Separate development tooling from code shipped to customers.

The requested tooling belongs in the development environment, not the distributed app:

| Verified project | Useful role in this project | Inclusion decision |
|---|---|---|
| [Ponytail — DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail), MIT | Challenge unnecessary new abstractions and reuse native/existing components | Development guidance only; no Swift runtime dependency |
| [Graphify — Graphify-Labs/graphify](https://github.com/Graphify-Labs/graphify), repository contains Apache-2.0 and MIT license files | Map code structure and coupling before extracting modules; the local audit used deterministic parsing of source files | Development analysis only; do not index personal recordings or documents; review file-level notices if any code is redistributed |
| [ECC — affaan-m/ECC](https://github.com/affaan-m/ECC), MIT | Bounded feature/defect work, product review, and quality gates | Development workflow only; adapt verification to Swift/macOS rather than copying npm/TypeScript commands |

These tools can improve implementation discipline; they are not user-facing AI capabilities, evidence of product quality, or reasons to add a knowledge graph. Evaluate small adapters or borrowed design patterns before importing an entire framework. No proprietary implementation is copied from earlier local app inspections.

## Risk, release, and acceptance matrix

All rows below are gates to verify; none is marked passed by this document. Automated tests use temporary storage and synthetic fixtures. Microphone, system-audio, and Accessibility behavior require consented device checks in addition to unit tests.

| Risk / release gate | Acceptance evidence | If it fails |
|---|---|---|
| Wrong target or secure-field insertion — A | Begin in Notes, switch apps before completion, change focus within a window, and target a secure field; output never goes to an unintended target | Keep result in Saytuck with an explicit copy action |
| Capture lifecycle — A | Repeated start/stop/cancel; permission denial; microphone disconnect; no audio; app interruption; terminal callback only once | Visible error, stopped indicator, no stuck session |
| Loss during transcription — A | Forced ASR error and app restart leave recoverable owned audio; retry creates one durable result; imported files survive | Do not claim completion or delete the only source |
| Local-only claim — A | Supported-locale recognition succeeds offline; unavailable local locale is explained; observed speech/content egress absent | Disable affected path; do not silently upload |
| Writing integrity — A/B | Original retained; numbers, names, negation, slang, repetition, and changed deadlines evaluated with fixtures | Flag candidate/revert; describe numeric guard limits honestly |
| Dual-source meeting — B | 30–60 minute consented call fixture includes both voices, pauses, overlapping speech, a device change, and restart recovery | Keep meeting feature experimental |
| Storage consistency — B | File/DB write failures surfaced; retry idempotent; export restored in empty store; delete removes index/recovery/notifications | Block general release until data-loss behavior is fixed |
| Action provenance — B | Each candidate points to an exact source revision/span; unresolved owners remain unresolved; copy/reminder states are truthful | Present as a candidate for review |
| Context isolation — C | Personal/work/client cross-space tests; expired capsule retrieval denied; malicious source instructions cannot add tools/sources | Do not enable contextual assistant |
| Optional service — D | Exact payload preview, opt-in telemetry, offline core, key/revocation/deletion tests for any shipped sync | Keep service off; preserve local access |
| Performance — every release | Idle CPU/RAM and p50/p95 end-to-end latency measured on supported hardware with reproducible fixtures | Reduce background work and publish limits; do not invent targets as results |
| Distribution — public release | Clean build/test; Developer ID signature; notarization and stapling; Gatekeeper assessment on a fresh machine; upgrade preserves identity/data | Distribute only as an explicitly labeled developer alpha [S7] |

## Public technical references

Primary sources checked 15 November 2026. The citations support API semantics, not claims that Saytuck's integration has passed testing.

- **S1:** Apple, [`requiresOnDeviceRecognition`](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition) and [`supportsOnDeviceRecognition`](https://developer.apple.com/documentation/speech/sfspeechrecognizer/supportsondevicerecognition). The request's local-only requirement depends on recognizer support.
- **S2:** Apple, [`SFSpeechRecognizer`](https://developer.apple.com/documentation/speech/sfspeechrecognizer). Locale support and current availability are distinct.
- **S3:** Apple, [ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit) and [Capturing screen content in macOS](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-in-macos). Source filtering, content selection, stream outputs, and audio configuration.
- **S4:** Apple, [Generating content and performing tasks with Foundation Models](https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models) and [`SystemLanguageModel.availability`](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.property). Check model availability and retain a fallback.
- **S5:** Apple, [`SpeechAnalyzer`](https://developer.apple.com/documentation/speech/speechanalyzer). Modern backend with explicit modules, asset availability, input processing, and finalization. The app only requests a model download after a user action.
- **S6:** SQLite, [FTS5 extension](https://www.sqlite.org/fts5.html). Local full-text indexing and query primitives; not a semantic memory system by itself.
- **S7:** Apple, [Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). Public-distribution verification reference, not evidence of a completed notarization.

## Open-source path and brand

The repository has an MIT source license. The intended open-source release should include the native app, package inspection script, reproducible builds, and synthetic QA fixtures. Publish a clean source snapshot first so earlier machine-specific packaging and unrelated research outputs stay outside the repository. Separate any optional hosted service and credentials from the native core; contributors should be able to build and use the product without a hosted account. Decide service terms and branding usage before the first public release.

The brand is **Saytuck**, with the line **Say it. Keep it.** The icon joins a voice wave with a smile and a mint indicator. The violet workspace and status pill give voice capture a recognizable feedback system. The optional ready sound plays after processing, outside the captured audio. The old bundle identifier and data folder stay stable for local migration. Ad-hoc signing can still require new macOS privacy grants. A preliminary public name check found no obvious exact software product collision. Domain ownership and trademark clearance are separate launch work.
