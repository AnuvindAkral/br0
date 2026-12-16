# br0 app redesign research

24 November 2026. Scope: the native Mac companion and workspace. The running 1.2.4 Sidekick notch remains a separate, working surface. This brief informs the redesign; it does not certify newly proposed behavior as implemented.

## Direction

Make Talk the front door. Let someone arrive with an unfinished thought, choose context, get a useful answer, then review a draft beside its source. The product should feel like a calm place to resume work with a familiar companion. Warm language and reliable recovery matter more than decorative intelligence.

## Six primary references

All accessed 24 November 2026. These are public documentation and product examples, not inspections of proprietary internals or measured usability studies.

| Reference | Verified pattern | br0 application, a design inference |
| --- | --- | --- |
| [Raycast AI Chat](https://manual.raycast.com/ai/ai-chat) | Quick AI can continue in a full chat with its history. Attachments are scoped to the message. | Compact and expanded br0 should share one conversation, source selection and composer. Expansion should preserve the exact task. |
| [Claude quick entry](https://support.claude.com/en/articles/12626668-use-quick-entry-with-claude-desktop-on-mac) | A small shortcut window accepts text, selected visual context and optional voice. | Put a usable composer in the first viewport. Ask for microphone access when voice is chosen, rather than blocking typed use. Keep br0's existing shortcut conventions. |
| [Linear My Issues](https://linear.app/docs/my-issues) | Work is grouped in a curated priority order; some sections appear only when relevant. | Today should show the next meeting and open follow-ups, with useful empty states. Avoid a wall of empty cards and counters. |
| [Granola usage guide](https://www.granola.ai/blog/get-the-best-from-granola) | Personal notes steer enhanced notes. Outputs remain editable; surprising points can be traced to transcript or raw notes. | Preserve original recognition, separate personal notes from generated material, and make source review one action away. Create follow-ups from a chosen meeting. |
| [Apple sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars) | Familiar symbols, succinct labels, shallow hierarchy and collapse on constrained widths are recommended. | Keep a stable, labeled sidebar in the workspace and omit it in compact mode. Use SF Symbols with accessible labels. |
| [Apple motion](https://developer.apple.com/design/human-interface-guidelines/motion) | Motion should explain change, remain brief and cancelable, and support accessibility preferences. | Animate entry, attachment and completion once. Keep editing immediate, offer Reduce Motion, and avoid perpetual ornament. |

## Current workflow criticism

The 1.2.4 baseline sidebar mixes tasks and content: Ask, Dictation, Meetings, Follow-ups and History. It asks people to understand internal categories before they can begin. Today is discoverable mainly through the compact header. Project checkpoints sit behind More and Attach; saved knowledge is reached through Attach and reply actions. Those entry points are useful but don't explain where retained material belongs.

The composer competes with task starters, Attach, Yap, voice and model controls. These are not equally important. Present the editor first, microphone and Attach second, then one clear Send action. Keep destination readable. Secondary task starters should prepare editable text rather than start work silently.

“Teach me a tool” can describe both a text prompt and the limited chosen-window guide. Those are different capabilities. Use “Guide a window” for inspection and supported reviewed clicks. Label text-only help accordingly. Do not imply arbitrary software control.

## Build now, then consolidate

For this redesign, retain the five existing destinations and their recovery paths. Rename Ask to Talk, use consistent icon/text rows without the arbitrary divider, and expose Today from both window sizes. This reduces change risk while improving the front door.

Proposed later information architecture: **Talk / Today / Library**. Today owns upcoming meetings and the existing follow-up queue. Library filters Meetings, Dictations, Conversations and Saved. Checkpoints remain resumable work inside the relevant conversation. This consolidation needs a real embedded Today view and explicit routes back to every source before replacing current navigation.

## First useful session

Open to “What's on your mind?” with the composer focused. Offer one clearly labeled example. It should demonstrate an original passage, a corrected follow-up and editable review without microphone or model setup. Ask for provider setup when a real request needs it, with the actual destination visible. Calendar, dictation and chosen-window access each receive contextual setup when first used.

Keep the existing meeting flow legible: upcoming event → validated Join → explicit recording consent → capture → transcript/source → selected summary or follow-up → editable review → copy, save or Gmail draft preparation. No silent recording or automatic sending.

## Placement, type and motion

Compact header: wordmark left; Today, More and Expand right. Composer: paperclip and microphone left; Send right. Place the model destination beneath it. Workspace: stable sidebar left, work center, source beside the draft during review. Put Stop beside the live task, never inside More.

Use the bundled Bricolage face for the wordmark and short headings, native system text for controls and long reading. Keep 15–17-point primary text and 12–13-point secondary labels readable. Powder blue identifies selected context; poppy marks the main action; recording/error states also require text or icons. Avoid glass behind long drafts.

Use short opacity and position transitions around 160–220 ms as an initial tuning choice, not a measured optimum. Preserve scroll position and keyboard focus. The microphone meter reflects measured audio, not simulated transcription. Three.js, ASCII decoration and scroll spectacle belong in optional web showcases, not this small native work surface.

## Truth and validation

Existing: typed/voice input paths, selected context, provider routing, editable source/draft review, local history and knowledge, meeting capture and calendar prompts. Not yet established: streaming transcript, speaker diarization, reliable general cursor-led automation, autonomous memory updates or broad Gmail automation. Keep originals and local export; remote use requires destination confirmation.

Test first-use completion, compact/expanded continuity, keyboard focus, failed-request recovery and draft-close protection. Compare the original source before describing an output as verified. Research limitation: public pages were read; competitor applications and videos were not operated in this pass. Brain search was attempted but its local database could not open; repository product/design/handoff records supplied project context. No new services or dependencies were installed.
