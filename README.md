# SpeakEZ (codename: VoiceForge)

A local-first macOS voice dictation app that preserves your voice.

Press a shortcut, speak naturally, and get text that sounds like you inserted into
any supported app. Four writing modes: Verbatim, Clean, Voice DNA, Transform.

## Status

- Milestone A (dictation): builds and launches. Menu bar, Right-Option push-to-talk,
  AVAudioEngine capture, SFSpeechRecognizer, AX insertion + clipboard fallback,
  overlay, permissions.
- Milestone B (Voice DNA): four modes, heuristic cleaning, FoundationModels
  rewriting with fallback, entity-diff guard, personal style (opt-in).
- Meeting capture: consent-gated, mic-only. System audio via ScreenCaptureKit
  (macOS 15+, PARTIAL - records to file; audio extraction pending).
- Action intelligence: commitment detection, draft generation, status tracking.
- Multilingual detection: NLLanguageRecognizer (dominant language reported).
- Meeting detection: EventKit calendar awareness + recording prompt.
- Milestones C (daily-use polish), D (full meeting intelligence), E (improvement
  loop): in progress.

## Requirements

macOS 14+. Swift 6. Optional: Apple Intelligence for on-device rewriting;
Screen Recording permission for system audio capture.

## Build

Requires macOS 14+, Swift 6, Xcode or CommandLineTools.

```
swift build
swift run
```

## Permissions

- Microphone
- Speech Recognition
- Accessibility (for text insertion)

## Privacy

Local-first. No default cloud upload. Recordings are temp files. Style profiles
opt-in.

## License

TBD. Uses Apple frameworks only (no third-party deps).