# br0 build plan

16 November 2026. The shared session and pasted checkpoint agree on the
product direction. br0 is a Mac companion for talking through ideas, planning,
learning tools and following through. It should be quick to call, remember what
the person keeps, and say when a plan has a concrete blind spot. The useful
response names the concern, why it matters, and one better approach or small
test. The person chooses what to do next.

## Product loop

1. Call br0 with the shortcut or open Ask. Speak or type in your own words.
2. Choose what br0 should use. Attach a note or excerpt, compare two sources,
   or turn on Yap and talk through an idea.
3. See the destination before making a request. Use Apple Intelligence or a
   local Ollama model for local inference, or choose a provider and key.
4. Review what br0 kept, suggested, or left open. Correct the draft and keep
   the parts worth returning to. Use the source again when preparing a reply.
5. Track a commitment or hand off an email draft. The user decides what counts
   as done.

Wispr Flow supplied the shortcut and fast recovery pattern. Granola supplied
the progression from notes to decisions and follow-ups. Minimi supplied the
idea of returning to open commitments. HeyClicky supplied a small surface for
one step of guidance while work stays in view. The distinct br0 workflow is
remembering the reason a decision changed and reusing that evidence when the
person acts. [Wispr Flow](https://docs.wisprflow.ai/articles/2772472373-what-is-flow)
· [Granola](https://www.granola.ai/blog/meeting-follow-up-workflow)
· [Minimi](https://www.projectminimi.com/memory) · [HeyClicky](https://www.hiclicky.com/)

## Build order

The 1.0 alpha implements the first checkpoint and selected-window steps below
as bounded workflows: user-written project checkpoints, explicitly chosen
window snapshots with local OCR, chat/file excerpts with follow-up questions,
and a compact notch/panel. The morning check-in adds a local daily overview
without an AI request. Full dated correction history, spatial pointer guidance,
confirmed action tools and connected inbox access remain later work.

| Order | Work | Evidence to earn |
| --- | --- | --- |
| 0.9 | Yap and raw notes, two-source comparison, one follow-up inspector, writing examples, Gmail compose, model profiles, constructive challenge and text-based teaching. | Compare an earlier proposal with a later agreement. Recover every substantive point from a Yap. Find, review and stage the right follow-up. |
| 1 | Editable passage selection and named project memory. Capture the original, evidence range, dated user corrections and which records are current. Offer explicit Keep, Edit and Forget. | Test conflicting notes, corrections at the end of long excerpts, restart and export. Track missing evidence and how often the user changes a suggested memory. |
| 2 | Teach me on a chosen window. Preview the current snapshot, give one practical step, and check the new state when asked. Use a visible session indicator and Stop. | Run novice tasks in a small Mac app set. Measure successful next steps, wrong targets, stale screenshots, display and accessibility behavior. |
| 3 | Reviewed integrations. A Gmail account connection can return a draft ID. A registered coding or desktop adapter can stage a supported action with a preview, cancellation and a real result. | Verify OAuth, respectful permissions, duplicate and failure recovery. Compare each supported action on the intended app and OS. |
| 4 | Live voice and a compact cursor presence. Keep access quick and let the user start or end a listening or screen session. Check-ins are a user setting. | Measure interruptions, latency, false starts, battery and time spent with the overlay active. Verify on actual devices. |

Use the original short prompt to set behavior. Use application code to enforce
capabilities, destination, source selection and writes. A provider can be used
through a supported API or an explicit compatibility gateway. A browser
subscription, an OpenCode configuration or an agent listing alone supplies no
model endpoint. Compare prompt changes with real model fixtures for casual
speech, open commitments, limited evidence and disagreement. Track misses
alongside successes. [Prompt design](BR0-PROMPT-DESIGN.md)

Keep the detailed findings in the private companion architecture, prompt and
repository research, user signals, Docker search, and earlier REA notes. The
portable weekly improvement loop uses these records to choose one measured gap
per run. [Improvement loop](../IMPROVEMENT-LOOP.md)
