# br0 companion voice direction

24 November 2026. The first half-duplex voice session is implemented in 1.5.x. Streaming ASR and measured live-audio performance remain next-stage work.

br0 should let a person think aloud, get a useful answer, interrupt it, and keep the parts they choose. The notch is the quiet entry point. Typed conversation must remain usable before any optional speech model setup.

## What the reference establishes

[Open-LLM-VTuber](https://github.com/Open-LLM-VTuber/Open-LLM-VTuber) describes a real-time ASR → language model → TTS conversation system with interruption and optional Live2D presentation. These are useful architectural ideas for separating recognition, reasoning, playback and presentation.

Its [README](https://github.com/Open-LLM-VTuber/Open-LLM-VTuber/blob/main/README.md) says long-term memory was temporarily removed. The [documentation overview](https://docs.llmvtuber.com/docs/intro/) describes Letta-based memory. That is a version conflict, not proof that the current application has integrated durable memory. Pin and inspect a specific version before adopting an implementation. This plan does not import its prompts, packages, models or executable code.

## Current br0 boundary

- [`AssistantWorkspace.swift`](../Sources/VoiceForge/Modules/Assistant/AssistantWorkspace.swift) owns conversation, cancellation, selected context, model receipts, local archive and explicitly kept knowledge. Its existing spoken-reply path uses AVSpeechSynthesizer. VoiceConversationCoordinator now owns an explicitly armed half-duplex turn loop around this path; Finish finalizes each utterance.
- Speech recognition already requires on-device recognition. Global dictation and question recording remain explicit capture modes. Strict-local model routing now allows Apple on-device inference and loopback services, with no cloud fallback. Old credentials remain stored without authorization to use them. LAN inference is outside the default policy.
- [`AssistantView.swift`](../Sources/VoiceForge/Modules/Assistant/AssistantView.swift) provides typed/recorded questions, Yap, sources, review, recovery and reuse. Preserve original transcripts, dates, capture receipts and edited versions separately.
- [`CompanionGuide.swift`](../Sources/VoiceForge/Modules/Assistant/CompanionGuide.swift) offers selected-window observation and narrow, reviewed native ChatGPT clicks. It does not provide arbitrary desktop automation or learn a reusable skill by watching every screen.
- Meeting capture and summaries exist. Continuous live meeting transcription and speaker diarization remain future work. A microphone meter is measured level, not a live transcript or speaker detector.

## Stage 1: Reliable local voice turns

Introduce one turn coordinator above the existing speech/model adapters. Use explicit states: idle, listening, transcribing, thinking, speaking, interrupted and failed. Every turn has an ID; every callback carries that ID. Ignore stale recognition, model and playback events after cancellation. Keep final transcript, provisional transcript and generated reply distinct.

Start with push-to-talk and the existing command gestures. Optional VAD can end a spoken turn only within an explicitly active voice session. It must not turn the app into ambient recording. Use existing on-device ASR and system TTS first. Downloading an alternative local model is a separate, explicit setup step, with size and required space shown before download. Failure remains local and recoverable.

Acceptance: typed input and the prewritten example work offline before speech setup; generating a new answer requires an available local language model; recording is visible; stop/cancel works in every state; an old turn cannot append to a new conversation; original text survives processing failure; no request leaves the device, including redirects, model discovery or fallback. Verify the selected TTS voice works offline rather than assuming every installed voice does.

## Stage 2: Interruption and useful motion

Stream model output through a sentence buffer into a bounded TTS queue. Keep generated, queued and actually spoken text separate. On interruption, stop synthesis immediately, clear queued sentences, cancel generation and retain the completed visible text. Start a fresh turn ID before accepting new input.

Prevent br0 from hearing itself. The first version is half-duplex: pause microphone recognition during TTS and provide a clear Stop speaking control and keyboard interruption. Full duplex needs measured echo cancellation and device-route tests before release. Meeting capture must exclude or explicitly account for br0 playback; use a single audio-session arbiter rather than competing recorders.

Acceptance: repeated interruption never plays stale queued speech; headset/speaker and sleep/wake changes recover; capture conflicts are explained; Reduce Motion removes spatial effects. Animate the notch from real listening/thinking/speaking states. Any avatar is optional and minimal, such as a small abstract br0 mark, with no simulated emotional awareness. Keep playback artwork, voice level and AI state visually distinct.

## Stage 3: Memory the person controls

Propose memories from selected conversations instead of silently saving inferred personal facts. Each record needs text, source/turn reference, timestamp, origin (user-confirmed or generated suggestion), scope and edit history. Only confirmed memories influence future turns by default. Show what was used and allow correction, deletion and disabling retrieval. Keep raw sources separate from interpretations.

Use the existing local knowledge and export/deletion ownership boundaries. Retrieve a bounded set of relevant excerpts with source links; do not replay the entire archive into every request. Summaries may expire or be rebuilt without replacing the originals. Do not call stored preferences model training.

Acceptance: a proposed memory can be rejected; edits affect subsequent retrieval; deleted memories and derived indexes disappear; exports retain provenance; missing sources are marked unavailable; memory never silently broadens window, microphone or folder access.

Keep unrelated expansion separate: richer Guide actions need their own capability and confirmation contract; streaming meetings need incremental ASR and speaker-quality evaluation. Neither is established by adding a conversational voice pipeline.
