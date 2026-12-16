# Thinking Orbs native adaptation

Source: https://github.com/Jakubantalik/thinking-orbs
Pinned revision: de85557ca220332586d070d8788c0e1d6e877a0d
Package version: 0.3.1
License: MIT, copyright 2026 Jakub Antalik. Full notice in LICENSE.

Br0Orb.swift adapts the pure geometry in src/engine/{core,lattice,orbits,ribbon}.ts
and the separate 20/64 presets in src/presets.ts. Native SwiftUI Canvas replaces
the web canvas painter; no JavaScript, React, WebView or package runtime is used
by the app. Source numeric golden vectors test the shared geometry at phase 0.6.

Only listening, working and composing are mapped to native listening, thinking
and speaking. The two dense 64-point modes reduce ghost/segment sampling to
limit the output to 300 dots. Size is bounded to 20–128 points and native frames
clamp circles inside the drawing bounds. Upstream projection, depth sorting,
grayscale ink, wave and ribbon shape language are retained. Real input level
can modulate listening radius by at most 3.5%; the upstream procedural wave and
the speaking ribbon are not measured audio waveforms. Status labels and explicit
Stop controls remain the caller's responsibility.

TimelineView requests at most 24 visual updates per second. A native elapsed
clock freezes with isAnimating false, hidden lifecycle and caller-owned sleep/
visibility gates. Reduce Motion draws a deterministic phase 0.6 with no input
modulation. This view does not start recording, model inference or speech.

The source study, pinned source URLs and offline design preview are under
docs/design/notch-concepts-2026-11-25/. Upstream source is retained for review in
.build/source-references/thinking-orbs, outside the shipping app.
