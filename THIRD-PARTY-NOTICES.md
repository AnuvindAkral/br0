# Third-party notices

Saytuck's heading font is Bricolage Grotesque, obtained from the Google Fonts
repository on 16 November 2026. The unmodified variable font and SIL Open Font
License 1.1 are included under `Sources/VoiceForge/Resources/Fonts/` and in the
packaged app's `Contents/Resources/Fonts/` directory.

Source: https://github.com/google/fonts/tree/main/ofl/bricolagegrotesque

The separate browser companion vendors Three.js under its MIT license. See
`preview/README.md` and `preview/assets/vendor/THREE-LICENSE.txt`. Its models,
geometry and synthetic content are original demonstration material. Competitor
code, fonts and video assets are not included in Saytuck.


System-wide media snapshots use ungive/mediaremote-adapter, pinned to the
revision recorded in `ThirdParty/mediaremote-adapter/VENDORED.md`, under the
BSD 3-Clause License. Its independent source is compiled locally into
MediaRemoteAdapter.framework. The complete copyright/license and vendoring
record are distributed in `Contents/Resources/SystemMedia/`. No Atoll or
Boring Notch GPL application code is included.

Source: https://github.com/ungive/mediaremote-adapter

The native notch background adapts Kawarp's simplex domain-warp and Kawase blur
shaders from better-lyrics/kawarp under its MIT license. The native Metal port
uses local artwork only. The complete copyright/license and pinned source
record are distributed in `Contents/Resources/Kawarp/`.

Source: https://github.com/better-lyrics/kawarp

The native voice-state orb adapts listening, working and composing geometry from
Jakub Antalik's thinking-orbs 0.3.1 under the MIT license. The pinned source,
native changes and complete license are distributed in
`Contents/Resources/ThinkingOrbs/`. No React or browser runtime is needed in br0.

Source: https://github.com/Jakubantalik/thinking-orbs

Notch opening/closing easing is adapted from the user-supplied Annnimate Starter
Pack's floating-navbar animation. Its README grants component reuse in any
project without attribution or expiry. Full supplied sources, original
permission and a per-file checksum inventory remain in the local development
catalog under docs/design/component-library/annnimate-starter-pack. No demo
images, videos, fonts, GSAP or web component runtime ship in the Mac app.

Wing’s hover timing is generated from the MIT-licensed Rune easing implementation by Anomaly. The generator, original source and revision are in `ThirdParty/Rune/`. The app ships its license and provenance in `Contents/Resources/Rune/`.

Source: https://github.com/anomalyco/rune

Handy's deterministic vocabulary post-correction (fuzzy Levenshtein plus
Soundex matching, vocabulary echo guard, and language-gated filler tiers) is
adapted in `SpeechVocabulary.swift` under the MIT license (CJ Pais, 2025).
Only the algorithm is ported; no Handy code or model weights ship in br0.

Source: https://github.com/cjpais/Handy
