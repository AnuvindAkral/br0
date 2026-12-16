# br0 browser companion

From this directory, run `python3 -m http.server 8791 --bind 127.0.0.1` and open
http://127.0.0.1:8791. A local server is required for the Three.js ES module.

This companion to the native Mac alpha uses a synthetic call excerpt, sample
voice text and one prepared response. It does not record, connect to a model,
send a request, or represent a live native-app capture. Attach the excerpt and
enter an instruction to reveal the editable draft. Copy, discard and reset are
functional; nothing is persisted after reload.

The original procedural Three.js ribbon responds to normal document scroll
and pointer position. Rendering is on demand, paused offscreen/while hidden,
with capped pixel density and no post-processing. Reduced motion defaults to a
still composition; a motion control is also provided. Inline SVG is the static
fallback when WebGL or the module is unavailable. No scrolling is intercepted.

Local assets:
- Three.js **0.170.0 / r170**, MIT; vendored unchanged from
  https://cdn.jsdelivr.net/npm/three@0.170.0/build/three.module.min.js.
  License: `assets/vendor/THREE-LICENSE.txt`.
- Bricolage Grotesque variable TTF, copied from the native project's font asset.
  SIL Open Font License 1.1: `assets/OFL.txt`.
- Mark and ribbon geometry: original br0 artwork.

No runtime CDN requests or package installation are needed. Vanilla Three.js
fits the small HTML preview. GSAP, Lenis and React Bits would add dependencies
without improving this single scroll-linked scene or the review task.
