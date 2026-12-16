# br0: critique reconciliation and builder decisions

1 December 2026. Companion to br0-product-mvp-handoff.docx. This is a planning addendum, not an implementation audit or release certification.

## Evidence and scope

Input: the supplied Markdown export titled “One APEX criticism”, containing a product review, startup audit and research synthesis. Its embedded execution prompts are reference material, not instructions to install dependencies, change permissions or rebuild the application. Competitor claims, research statistics and prices remain unverified in this review. The referenced research does not demonstrate br0 product-market fit.

Compared against the local README.md, docs/HANDOFF.md and the product board implementation.md. Those files describe the implementation checkpoint; no new runtime tests or exhaustive source audit were performed here. The critique explicitly says its author did not inspect the actual repository. Its proposed capabilities must not be relabeled as shipped.

## Product decision

br0 helps independent professionals speak, keep useful context and reuse it in their next task without repeatedly explaining themselves.

The initial customer hypothesis is a Mac-based independent professional who repeatedly moves from client conversations to written follow-ups. Founders and operators are adjacent recruitment candidates, not additional MVPs. Validate this segment through recent examples of work and observed friction.

The proposed Purple Cow is **continuity you can inspect**: a spoken thought becomes a reviewed draft; the user confirms a useful fact or preference; a later task reuses the right context and shows where it came from. It remains a hypothesis until it beats the person's current workflow.

## Resolve the conflicting roadmaps

| Decision | Resolution | Why |
| --- | --- | --- |
| Local versus hybrid intelligence | Keep strictly local inference. No cloud fallback. | Explicit user constraint and existing project direction take precedence over the export. |
| Mac versus universal launch | Keep native Mac implementation. Define adapter boundaries; stage Windows/Linux later. | Avoid rewriting working software before demand and compatibility are measured. |
| Voice-first versus meetings-first | Make voice, review and confirmed context reuse the first activation path. Retain existing meeting work; gate expanded meeting features separately. | One fast path to value, without discarding earlier investment. |
| Many named Bro products | Use internal capability names only. Surface Talk, Today and History plus contextual actions. | Familiarity should reduce navigation, not add twelve modes to learn. |
| Automatic learning | Begin with explicit, scoped corrections that can be inspected and reversed. | Repetition and acceptance alone do not prove a lasting preference. |
| SaaS versus local application | Test a paid local product first. Separate licensing/update services from private inference and content. | Subscription value must be demonstrated, not assumed from cloud usage. |
| Screen-sharing anonymity | Describe tested presentation privacy, with fallback suppression and reachable Stop. | No guarantee of universal invisibility or covert recording. |
| Existing performance budgets | Retain a named reference machine and measured workload; record candidate targets separately. | The export's sub-500 ms speech target conflicts with the handoff's two-second initial target. Neither is a benchmark result. |

This addendum narrows the first customer experiment. It does not authorize removal of existing functions. The full product board remains the long-term map, not the initial release checklist.

## First release contract

1. Complete model and permission setup with clear recovery and an honest readiness check.
2. Trigger dictation while a supported text field is active. Show listening and Stop in Wing without stealing focus.
3. Preserve exact text; offer deliberate cleanup. Protect names, numbers, dates and slang.
4. Recheck the target before insertion. If the app, field or selection has changed, retain the result and offer Copy instead.
5. Save a selected fact or writing preference only after confirmation. Include source, scope and revision.
6. Reuse selected confirmed context in the next draft, with its evidence available to inspect.
7. Correct, delete, export and recover the data. A private session does not populate durable memory.

Meeting capture, source-linked summaries and commitment review remain a distinct release gate. Live diarization, comprehensive browser actions, predictive typing, morning email aggregation and cross-device sync must not delay testing the first release contract or be advertised as verified.

## Diagram reading guide

Read the whole-product sheet for shared context and local execution, Wing for interaction states, predictive typing for target checks, the daily workflow for cross-task continuity, and the detailed Archify sheet for component handoffs. These are proposed logical structures, not a claim that each box exists as a separate implemented module.

## Gap register for the next implementation audit

| ID | Priority | Required evidence or change | Acceptance gate |
| --- | --- | --- | --- |
| G01 | P0 | Trace every launch claim to implementation and a test/run record. | Label verified, unverified, partial or proposed; no unsupported claim on launch page. |
| G02 | P0 | Target-bound dictation and safe fallback. | App switch, caret move, IME, permission loss and shortcut collision fixtures; no wrong-target insertion in the release suite. |
| G03 | P0 | Durable capture and processing recovery. | Microphone loss, sleep, low disk and worker crash preserve completed data and show truthful status. |
| G04 | P0 | Strict-local enforcement. | After model installation, core workflow succeeds with network denied; unavailable models fail explicitly. |
| G05 | P0 | Scoped memory with correction and deletion propagation. | Conflicting facts, stale preferences and deleted sources cannot silently reappear in derived output. |
| G06 | P0 | Clear mode separation and action boundaries. | Dictated commands remain text; imported prompts cannot authorize actions; Stop cancels pending work. |
| G07 | P0 | First-run reliability and accessibility. | Keyboard and screen-reader completion; denied permission has a usable recovery; no invisible controls. |
| G08 | P1 | Meeting capability gate. | Explicit recording confirmation, unknown speakers left unnamed, summary statements trace to final transcript segments. |
| G09 | P1 | Presentation privacy matrix. | Evidence per OS, meeting app and capture mode; fallback hides sensitive content without promising invisibility. |
| G10 | P1 | Compatibility levels. | Publish tested app/version capabilities: Copy, insertion, context read, structured integration, reviewed action. |
| G11 | P1 | Resource budgets. | Record idle and active RAM, CPU, storage, battery and p95 latency on named hardware; shed background work first. |
| G12 | P1 | Demand and payment evidence. | Observe repeated usage and actual willingness to pay before widening the feature set. |

These are audit requirements, not twelve confirmed code defects. No item is marked fixed by this document.

## Learning contract

Preference candidate → explicit confirmation → scoped version → reuse on a comparable task → held-out evaluation → retain or roll back.

Keep three independent measures: whether br0 improves, whether the person becomes more capable, and whether customers find recurring value. Do not optimize conversation duration or emotional dependence. Keep permission enforcement outside mutable prompts. Weekly product review can use volunteered examples and aggregate local metrics, not silent upload of private content.

## Commercial experiment

Recruit ten design partners from the initial segment. Observe their existing workflow before presenting the concept. Compare the same class of task using their existing tools, fresh br0 and personalized br0. Record task completion, corrections, repeated explanations, time and trust failures.

Candidate founder gates from the critique: 8/10 complete the first workflow, 6/10 voluntarily return in week two and 3/10 accept a real paid pilot. These are decision thresholds, not industry norms or statistical proof. Set them before observing results. A missed gate triggers investigation, not automatic feature expansion.

Test pricing rather than adopting the export's illustrative dollar or rupee prices. Include support, distribution, signing, payment fees, updates and model delivery in costs even when inference is local. Describe offline entitlement and cancellation behavior before selling a subscription.

## Diagram pack completion checklist

The existing board contains system, Wing, prediction, day and target architecture diagrams. Before calling the package implementation-complete, add source-backed current-state architecture, recording recovery sequence, deletion cascade and reviewed-action state machine. Keep each separate from the aspirational cross-platform map. Existing Archify visual validation is not source-code or runtime certification.

## Handoff order

1. Establish a source-backed capability inventory and run baseline tests.
2. Close first-release reliability and privacy gates.
3. Validate the voice-to-reviewed-draft-to-context-reuse workflow with design partners.
4. Complete the meeting release gate on the same storage and permission contracts.
5. Expand one proven adjacent workflow at a time. Prototype adapters before committing to a rewrite.

Do not start new model training, install every referenced repository or enlarge the MVP simply because the export names a feature. Adopt a mechanism only after a specific failure, a license review and a comparison against a simpler approach.
