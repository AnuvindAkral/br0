# VoiceForge

A local-first macOS voice dictation app that preserves your voice.

Press a shortcut, speak naturally, and get text that sounds like you inserted into
any supported app. Four writing modes: Verbatim, Clean, Voice DNA, Transform.

## Status

Milestone A (working dictation): builds and launches. Menu bar app with global
Right-Option push-to-talk, AVAudioEngine capture, on-device SFSpeechRecognizer
transcription, AX-based text insertion with clipboard fallback, floating overlay.

Milestone B (Voice DNA): heuristic cleaning implemented; on-device FoundationModels
rewriting pending. Integrity guard (entity diff) implemented.

Milestones C/D/E: not started.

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