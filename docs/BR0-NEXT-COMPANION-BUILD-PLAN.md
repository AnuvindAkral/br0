<!-- Current implementation delta: 24 November 2026 -->

The 1.5.x source now implements explicit half-duplex voice turns with local
transcription, TTS completion/resume, interruption and cancellation; manually
confirmed personal memory with provenance/search/edit/delete/attachment; one
setup sheet; and native selected-window navigation highlights/reviewed clicks.
It does not implement streaming ASR/VAD, automatic personal-memory inference,
meeting diarization or arbitrary cursor autonomy. See RELEASE-CHECKS.md for
actual test and normal-launch receipts rather than treating the stage table
below as a shipped-feature list.

# br0: a local companion that follows through

24 November 2026. The current product rule is strictly local processing. Earlier
plans for cloud tokens and a separate GPU laptop do not override it. This is a
build plan; unimplemented stages below are not release claims.

## What the references contribute

[Open-LLM-VTuber](https://github.com/Open-LLM-VTuber/Open-LLM-VTuber) describes
voice interaction, interruption, modular ASR/LLM/TTS providers, persistent chats
and optional Live2D/desktop presence. Its current README says long-term memory
is temporarily removed, while its [overview](https://docs.llmvtuber.com/en/docs/intro/)
describes Letta memory. Treat that as a version/documentation conflict. Chat
history is not proof of a working durable-memory subsystem. No VTuber runtime,
avatar pack or model has been installed as part of this pass.

The useful adaptation is an interruptible conversational pipeline. br0's own
identity can live in the notch through listening/thinking/speaking states; an
optional character view should not be required to dictate, review a note or
complete work. The user-requested MiniMe influence is useful personal memory;
the HeyClicky influence is visual, cursor-led guidance with reviewed actions.
Those describe desired behavior, not verified claims about proprietary internals.

[Aurora](https://github.com/cplus2jules/spicetify-aurora) contributes artwork-led
surfaces, translucent layering, a clear main playback control and palette
transitions. [Spicy Lyrics](https://github.com/Spikerko/spicy-lyrics) contributes
stateful motion and readable focus on changing text. Song timing and imported
lyric infrastructure do not provide meeting diarization or voice recognition.
Native br0 now adapts the color/motion principles with original local code.
Read BR0-ARTWORK-MOTION-SOURCE-STUDY.md for exact inspection coverage and
source locations; the Spicy Lyrics renderer itself remains uninspected.

## The system to build

```mermaid
flowchart LR
  Mic[Chosen microphone] --> Turn[Local turn and capture owner]
  Turn --> ASR[On-device speech recognition]
  ASR --> Text[Editable words]
  Text --> Model[On-device language model]
  Memory[Selected local memory] --> Model
  Model --> Reply[Readable reply and draft]
  Reply --> Voice[Local speech queue]
  Turn --> Cancel[Interrupt and cancel current turn]
  Cancel --> Voice
  Reply --> Actions[Reviewed action broker]
  Actions --> Desktop[Chosen window or local app]
```

Keep one session owner for capture, output speech, cancellation and the visible
state. Every ASR/model/TTS completion carries a turn ID; callbacks from a
cancelled or replaced turn cannot update the UI, append history or resume audio.
Reuse the existing assistant, capture and storage modules before adding services.

## Staged execution and acceptance

| Stage | Build | Evidence required before calling it ready |
| --- | --- | --- |
| Delivered foundation | Local request guard, stable compact Talk, source review, local files, artwork-led notch | 183 native tests, actual normal launch, whole-notch coverage and real frame movement; current 1.4.0 receipts |
| Conversational voice | On-device streaming ASR, sentence-level local TTS, explicit listening state and interruption | Speaking can be interrupted; no stale audio/reply survives; silence produces no invented words; disconnected operation works with installed models; first-audio latency and correction effort measured |
| Personal memory | Editable remembered facts/preferences with original evidence, confirmation, search and deletion | Show why a fact is recalled; corrections supersede old facts; deletion removes retrieval entries; importing a chat never silently makes every sentence a fact; storage size and retrieval relevance measured |
| Meeting continuity | Actual partial transcript, separate final transcript, local speaker labels when supported, source-linked actions | Long-capture recovery works; unknown speaker remains unknown; summaries preserve uncertainty; explicit consent and Stop remain visible; no fabricated diarization |
| Guided work | Observe one chosen window, highlight a control, propose one action, verify its result | Cancel stops control; app/window identity is checked; stale coordinates cannot click another app; a draft or external action needs review; user can always take over |

Current read-aloud already uses the system speech synthesizer. It is not the
continuous, echo-safe voice conversation in stage two. Current recognition is
on-device file transcription; streaming meeting ASR and speaker diarization
still require implementation. Current Guide supports a narrow reviewed desktop
flow, not arbitrary autonomous software control.

## Interaction and personality

The default stays small: Talk, Today, selected context and one next action.
Memory, sources and longer work live in the expanded workspace. Show measured
voice activity while listening; show actual generation/cancellation state while
thinking; show speaking state only while TTS is active. Decorative music motion
never masquerades as audio analysis. Reduce Motion keeps every task usable.

br0 should sound familiar, preserve the user's dialect and challenge a weak
plan with a concrete alternative. It should not agree blindly, force slang,
pretend to be human or suggest abandoning real people. Short useful replies,
editable output and recoverable work create trust more reliably than a large
persona prompt. Names, numbers, slang and originals remain intact.

## Locality, cost and storage

Apple on-device inference is the default. A loopback Ollama/compatible server
must use downloaded local models; br0 blocks external routes and known cloud
model IDs but cannot attest another server's internals. No hidden cloud fallback.
Model/voice asset downloads are a setup action, not inference. Existing local
exports, original text and recovery recordings remain owned and deletable.
Keep one current artwork cache, ten recent clipboard entries and explicitly
saved favorites. Do not record the desktop continuously to create memory.

Measure latency, edits per dictated passage, recalled-fact usefulness, memory
size and energy use. “100x” is the user's ambition, not an established result.
Build the voice turn next, then memory quality, then broader actions. Avoid
training a foundation model, replacing native UI with an embedded web runtime
or adding infrastructure without a measured need.

## Tools applied

Ponytail: reuse native SwiftUI/AppKit, system speech, existing stores and bundled
assets. Graphify's installed CLI produced a local AST map of the web study
(62 nodes, 175 edges), without clustering or an LLM; this is not a Swift graph.
CSS and the already bundled Three.js serve the separately labeled web concept.
The actual notch is native. Four generated concepts with exact prompts precede
the implementation in `design/app-redesign/`; source and render records are
the authority for what shipped.

Detailed voice-turn, interruption and memory acceptance criteria are in
[BR0-COMPANION-VOICE-ARCHITECTURE.md](BR0-COMPANION-VOICE-ARCHITECTURE.md).
Keep this document as the product-stage index and that record as the voice
implementation contract; neither marks planned features as shipped.
