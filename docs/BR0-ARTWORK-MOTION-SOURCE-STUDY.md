# Artwork and motion source study

24 November 2026. Selected public source inspection for the br0 notch. This is a partial study, not a claim to have read every file or operated either extension.

## Sources and coverage

Aurora: local reference copies of `theme.js` and `user.css` under `.build/source-references/aurora`. Inspected background creation, color sampling, image reel, lifecycle cleanup and selected motion/style rules. Public source: [theme.js](https://github.com/cplus2jules/spicetify-aurora/blob/main/theme.js), [user.css](https://github.com/cplus2jules/spicetify-aurora/blob/main/user.css).

Initial Spicy Lyrics review: read the public [README](https://github.com/Spikerko/spicy-lyrics#readme). The source tree request failed, so its background renderer, CSS, frame scheduling and cleanup have **not** been inspected. Do not attribute an implementation technique to it from screenshots or its feature list.

## Aurora: observed implementation

- `theme.js:82–109` creates an image background, two gradient containers, four 256×256 canvases per container and five gradual-blur layers. The two copies keep their own colors. Context restoration repaints their canvases.
- `theme.js:116–131` paints radial alpha falloff and applies each blob's CSS color through compositing. Its comment explains that small raster blobs replaced large gradients after Chromium tile-budget flicker. This is the author's explanation, not an independently measured br0 result.
- `theme.js:136–153` stages new colors on the hidden copy, swaps front/back, and serializes fades with a 1,200 ms timer. A later color change waits rather than recoloring the outgoing layer mid-fade.
- `theme.js:282–319` defines a header-cover reel: 1,100 ms fill, 700 ms settle, 3,000 ms hold. It caps drawing scale at one device pixel per CSS pixel because blur hides extra detail. Cropping fills the available rectangle with a slight vertical bias.
- `theme.js:379–454` uses animation frames during the transition and a timeout while holding. Reduced Motion skips the mosaic transition, but still advances covers. Hidden documents defer advancement; zero-size headers keep scheduling frames. These are useful distinctions, not a universal zero-work guarantee.
- `theme.js:459–477` samples a 24×24 image, averages its RGB values, then averages the most chromatic quarter for an accent. The title color uses OKLCH lightness/chroma constraints. This is a vividness heuristic, not semantic color recognition or contrast certification.
- `theme.js:487–493` cancels the frame and timeout, disconnects the resize observer and removes the reel. `user.css:1464–1538` supplies layered drift and motion-state rules; the selected source uses long, stepped transforms and pause/reduced-motion handling. No measured FPS result was produced in this study.

## Spicy Lyrics: established limits

Its README describes animated lyrics, dynamic backgrounds, customization and word-, line- or static lyric data. Timing depends on the available source. It also acknowledges CPU/memory costs from dynamic backgrounds and other modifications. This supports studying its visual hierarchy later; it does not establish a reusable renderer, transcript engine or cross-app media controller.

## Original native adaptation

Use artwork-derived ambient color across the expanded notch, while keeping the physical camera area black. Put 52-point artwork left, a readable title/artist group beside it, 32-point playback controls beneath, and Today on the right. Keep glass and color behind the material hierarchy; text and controls retain predictable contrast.

Adapt small cached color samples, independent outgoing/incoming palettes and explicit animation cleanup. Pause decorative drift when playback pauses, the notch hides or recording takes priority. Reduced Motion should retain a static palette. Use SwiftUI/AppKit rendering rather than Spotify DOM selectors, CSS injection or a web runtime. Do not bring timed-lyrics dependencies or Spotify-only controls into generic Mac playback. Aurora's long ambient drift is inspiration for restrained material movement, not permission to animate the camera cutout or displace controls.

## Source follow-up for Wing

At revision `1c02f47cd64ed8c34bb76dd8ff00755db9d1d66f`, Spicy Lyrics explicitly imports `@kawarp/core`. Its optional music-reactive flow integrates a clock per frame and uses a smoothed loudness envelope to adjust flow rate and zoom. It also tracks which background instances should render. br0 uses the visual idea with local cover pixels and a visibility-gated clock. It needs no track analysis or audio capture for this effect. The native shader and its MIT upstream provenance are documented separately. [Background controller](https://github.com/Spikerko/spicy-lyrics/blob/1c02f47cd64ed8c34bb76dd8ff00755db9d1d66f/src/components/DynamicBG/dynamicBackground.ts) · [Motion model](https://github.com/Spikerko/spicy-lyrics/blob/1c02f47cd64ed8c34bb76dd8ff00755db9d1d66f/src/components/DynamicBG/BackgroundMotion.ts)
