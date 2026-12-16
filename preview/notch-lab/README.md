# br0 notch lab

A standalone, interactive design concept with sample data. This browser preview
does not change the native Mac app or the existing preview beside this folder.

From this directory, run:

```sh
python3 -m http.server 8796
```

Open [the local preview](http://localhost:8796). It uses local files and needs no
package installation, CDN, account, model, or build step.

## Explore

Start with **Sidekick**: one connected matte-black camera header, a shallower
media bay and a deeper Today/Clips bay. Compare Bridge and Focus, the default
and artwork-tint themes, and the 368, 460 and 560 logical-point widths. The
center 180 × 32 area is reserved for the camera; important controls stay in the
wings or below it.

The state controls expose the idle, hover, overview, clipboard, Dictation,
meeting, Guide and reader examples. Open and close timing is 280/180 ms, with a 180 ms hover
dwell. Reduced Motion retains the same content without decorative animation.
The autoplay tour is intended for capturing the design and its transitions.

There are ten seeded recent clips. Favorites stay in memory for this browser
session and reset on reload. Copy reports success only after the browser's
Clipboard API confirms the write. Clipboard access may be blocked by the
browser; the preview then presents an error instead of claiming success.

Meeting opens a consent step before **Start demo**. Its timed partial words,
final lines, voice waveform and optional dot-matrix display are synthetic.
Speaker 1 and Speaker 2 are illustrative labels, not identified people.
Pause/resume, end, save-note and action controls operate on this sample only.
The autoplay tour advances from the consent example into a synthetic meeting
automatically; it never starts a real recording.

Dictation reveals sample words over time. **Stop & insert demo** places the
words shown so far into the sample text field below the island. The receipt
shows the date, local start time and simulated duration. It does not insert
text into another application. **Preview Command trigger** offers a visible
start/stop button for this demonstration.

While this page has keyboard focus on a Mac, double-tap the same Command key
to start the dictation demo. Tap Command to stop, or hold it for two seconds
and release. Command shortcuts with another key are excluded from the demo
trigger. These are page-local browser events, not a global Mac shortcut; the
native app's shortcut behavior is a separate integration.

Guide is a simulated cursor-led tutorial over a dummy application. Its
highlight, cursor and step controls demonstrate guidance and actions within
the preview. It is distinct from the reader and the meeting transcript.

## Keyboard

| Key | Action |
| --- | --- |
| Command/Ctrl + K | Open overview |
| Escape | Close the island |
| Space | Play/pause sample media, reader or meeting activity |
| Up / Down, then Enter | Select and copy a clipboard item |
| G, with the page background focused | Open the Guide demo |
| M, with the page background focused | Open the meeting demo |
| Double-tap the same Command key | Start page-local dictation demo |
| Tap Command, or hold two seconds and release | Stop active dictation demo |

Use Tab to reach controls. Pin keeps the island open while the pointer leaves.
Keyboard shortcuts do not replace the visible controls.

## Boundaries and assets

This concept requests no microphone, screen-recording or accessibility
permission. It captures no audio or screen content, controls no real music
player, joins no meeting, and performs no actions in other applications. Its
simulated playback, meeting and Guide states are not evidence of native app
behavior. Nothing is sent to a model or an external service.

**Hide while presenting · demo** demonstrates retracting the island in this
browser scene. It does not detect a presentation or prevent a real Mac window
from appearing in screen sharing or a recording.

`icons.svg` is an original stroke-icon sprite authored for this preview. Icon
buttons carry accessible action names. The bundled Bricolage Grotesque font is
used for short headings; ordinary text uses the system face. Its SIL Open Font
License is included with the local font copy.

## Checked in the browser

Local headless Chromium checks on 24 November 2026 covered all six content
views at 560, 460 and 368 logical points, plus a 390-pixel page viewport.
There were no JavaScript errors, external requests or clipped action controls.
Clipboard rows and transcript content intentionally scroll.

The checks verified the actual clipboard value and a forced blocked-write
fallback; favorite changes; consent gating; partial words becoming final
lines; pause, action selection persistence and an in-memory note snapshot;
all three highlighted Guide actions; sample text insertion and its receipt;
Command double-tap, ordinary Command chords and the two-second stop gesture;
Escape, open, hover, presentation hiding, and tour start/stop. Reduced Motion
stopped the decorative meter while sample transcript words continued.

`qa/` contains the browser captures and the two result files. These are
prototype checks, not native macOS, microphone or real-player validation.

The compact capture pass keeps the 32-point camera header and 210-point
Overview. Live Meeting is 288 points tall at 560 wide and 316 at narrow widths;
Dictation is 230 / 268 points tall. Transcript content scrolls within its
82 / 96-point viewport, leaving Pause, End, Actions and Keep note fixed below.
`qa/compact-report.json` records the layout, pause and Command-key checks.

The [14.2-second interaction video](../../docs/design/notch-concepts/notch-motion-demo.webm)
is an actual 1280 × 900 browser recording: overview, hover reveal, sample
dictation and insertion, live sample transcript, cursor-led Guide, then the
sample dot matrix. It records only this browser scene, with no microphone,
user-desktop capture or real-player content.

The final independent root pass and fresh screenshots are in
`qa/root-final-report.json` and `qa/*-final.png`. It checked the larger type and
compact geometry, all three Guide actions, sample insertion and pause, with no
page errors, external requests or clipped controls. The final motion study is
[notch-motion-final.mp4](../../docs/design/notch-concepts/notch-motion-final.mp4).
