# Kawarp native port

Upstream: https://github.com/better-lyrics/kawarp
Revision: f4a4b29464d2d045d73748fe3c94aa7e311bc09d (2026-11-06)
Core version: 1.4.0
License: MIT, copyright 2026 Better Lyrics. Full license in LICENSE.

The GLSL simplex domain-warp and four-tap Kawase blur stages in
`packages/core/src/shaders/` are adapted to Metal in br0's
NotchKawarpShader.swift. Native code owns texture preparation, rendering,
lifecycle, pause and reduced-motion behavior. Upstream defaults informed the
128-pixel texture, eight blur passes, animation speed and saturation. The
upstream TypeScript/WebGL runtime is not distributed or required. br0 retains
its own cached artwork normalization and readability scrim. Source was studied
at this pinned revision; future upstream changes are not automatically applied.

1.5.2 compact-player customization: the animation clock is 0.82 rather than
0.05, spatial noise frequencies are 0.75/1.7, saturation is 1.12, cached blur
radii scale by 0.65 and a coherent noise-derived traveling light field preserves
visible motion. These are br0 settings, not upstream defaults or beat analysis.
The native music card owns clipping and text contrast; rendering remains local.

Further native music-field refinement preserves the fast 0.82 clock while
reflecting texture coordinates at edges instead of clamping wide regions to a
single edge pixel. A smaller counter-flow samples only the same artwork-derived
texture. Highlight rolloff scales RGB together to a 0.94 maximum, preserving hue
and small white text contrast above the existing 58% black scrim. Source-colored
cache fields have darker valleys, tighter spatial falloff and brighter source
colors; secondary hues need at least 12% of the primary histogram weight. A
grayscale source still produces a grayscale field. These are br0 adaptations,
not upstream defaults, measured audio response or new independently chosen hues.
