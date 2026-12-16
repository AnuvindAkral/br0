# NotchPeek study and br0 reader · 23 November 2026

## Evidence boundary

NotchPeek is a camera-aligned teleprompter. The user confirmed they do not have
its native app. No NotchPeek artifact was found in the checked application and
download folders or Spotlight. The official site exposes purchase links rather
than a public native download. Native code, window behavior, CPU use and capture
exclusion could not be inspected. No purchase, activation or installation was
performed.

The public [homepage](https://notchpeek.app/) and
[demo JavaScript](https://notchpeek.app/main.js) were available. The demonstration
is HTML/CSS/JavaScript, without a native recording or embedded video in the
checked page. Downloaded text snapshots live only under
`.build/research/notchpeek-2026-11-23/website/`; no competitor source or artwork
is bundled with br0.

REA actually analyzed that demo snapshot as inert JavaScript:

- Parent Evidence: `ev_a27d7fc0985a6f4bc78c8c2275084398ba0988d67b5a52b81b986a7a8d3efad6`.
- Summary Evidence: `ev_749193d1ea129458f9fec979290dbb5b1318657dc64158f6b1aea48ed6ad2fb3`.
- Snapshot root SHA-256:
  `80a335b7da230673bff27e806c7b4edabdc3ea2d56248dcc80f6ed9ac967ce45`.
- REA examined main.js: one JavaScript source parsed, no syntax failures.
  Application relationships are partial and semantic coverage is unknown;
  814 semantic unknowns remain. Parsing does not observe native execution.
- Full retained Evidence was saved before resetting the investigation to
  `.build/research/notchpeek-2026-11-23/rea-evidence.json` (2,887,203 bytes).

The website snapshot came from the fetch tool's UTF-8 representation. It is
not a network response-byte digest or a native binary identity. The saved
main.js file hashes to
`e222604915a96df4e10685d0207aff7ab97f68e2a548daa3a1c88eb1f836cd30`;
styles.css hashes to
`e132052da8d0ad575c8af2f76103a99e36acdd912c550af41beda50f2ab6a5a6`.

## Functionality and limits

| Feature | Evidence | Implication for br0 |
| --- | --- | --- |
| Scrolling script below the camera | Advertised on the official homepage; public demo has an independent scroll loop. | A reading mode complements br0's existing dictation, Calendar, clipboard and media dashboard. |
| Hover pauses; arrows move through the script | Official FAQ; demo includes hover, wheel and arrow handling. | Keep temporary hover suspension separate from the explicit Play/Pause state. |
| Adjustable speed, text and panel appearance | Official FAQ. Demo exposes settings and multiple glow colours. | Prioritize readable system type, bounded speed and text controls within br0's existing geometry. |
| Voice glow | [Privacy policy](https://notchpeek.app/privacy.html) describes local loudness response without saved or uploaded audio. Demo glow uses scripted bursts, not microphone input. | This does not establish speech-following scroll or transcription. br0's reader needs no microphone. |
| Screen-share exclusion | Homepage advertises it, while [Terms §5](https://notchpeek.app/terms.html) makes effectiveness dependent on macOS and the capture application. | No universal invisibility claim, capture-exclusion implementation or hidden recording added. |
| Local scripts/settings; licensing checks | Privacy policy describes local data and periodic licence checks. Terms describe a proprietary personal licence. | br0 uses its own native implementation. No NotchPeek licence code, protected implementation or source redistribution is involved. |

The executable demo constants specify a 340×100 body, 16-point type,
26-point/second movement, concave shoulders and rounded lower corners. CSS
comments contain older conflicting dimensions. These are website parameters,
not verified native dimensions or animation timings. br0 retains its own measured
camera reservation and 520–600-point island instead of adopting these numbers.

## Product decision and implementation

Add an explicit **Read from notch** action to a reply's More menu. The reader
keeps the exact chosen text in RAM, starts paused and allows editing locally.
It does not rewrite the script, call a model, save another source copy or create
another permanent workspace section. The user remains responsible for reviewing
the draft before delivery.

The original SwiftUI/AppKit implementation follows br0's powder/coral palette,
black island surface and system reading type. Its 178-point body sits beneath
the existing camera-reserved header. Controls provide Play/Pause, previous/next
line, restart, speed (10–60 points/second) and text size (16–28 points). Scripts
are bounded to 16,000 characters. Rejected input preserves the existing session.
Reflow retains the current passage rather than jumping back to the beginning.

Only visible native-measured lines are rendered. A bounded 30 Hz timer runs
while scrolling; hover, pause, hiding, completion and Reduce Motion stop it.
Long elapsed frames after a blocked loop do not skip passages. With Reduce
Motion, manual line navigation remains available. Keyboard controls are scoped
to the focused reader instead of intercepting keys in another application.

Critique caught two implementation problems before packaging: unconditional
normalization inside a published property's observer could recurse, and pausing
when br0 lost focus would break reading while Zoom or a browser was in front.
Normalization now assigns only changed values. App switching keeps reading;
system/display sleep pauses at the same place without auto-resuming on wake.
Capture, meeting prompts and explicit hiding retain priority.

This is a session reader, not durable script management, voice-following scroll,
a meeting speaker coach or a clone of the native NotchPeek implementation.

## Media follow-up requested during this work

The installed source was pinned to Music. The user asked for all-source
playback, so Settings was explicitly changed to All apps. It follows the
single session macOS selects through Now Playing; arbitrary sound and all
simultaneous sources cannot be enumerated by this interface.

Source inspection also found the bridge was rejecting controllable sessions
without titles. It now accepts attributed sessions, reports a neutral status
when text is absent, and re-reads the player's state after an explicit command.
The adapter's documented missing-title flag is used.

The user then requested covers. Embedded Now Playing artwork is converted
off-main into a maximum 128-pixel PNG and displayed in the existing 34-point
image area with a source-app badge. Invalid, missing or oversized artwork falls
back to the app icon without disabling controls. Input has compressed-byte,
dimension and total-pixel ceilings; oversized helper output retries metadata
without artwork. There is no arbitrary artwork URL fetch or disk image cache.

The first read-only live metadata check detected Spotify's paused session.
That establishes current-source detection, not browser-video coverage. Final
tests and device observations are recorded in RELEASE-CHECKS.md, with the
reader/source/action limits kept separate from synthetic fixture results.

Build 25 additionally uses explicit Pause1/Play0 commands and a bounded
observation window without command resends. A one-request queue preserves an
explicit click during polling. The final source suite passed 156 tests, and
the extracted package passed ten self-checks. Desktop tools were removed before
the final GUI command check; current release evidence records that limit.
