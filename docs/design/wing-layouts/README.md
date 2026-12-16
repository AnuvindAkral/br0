# Wing layouts

Three generated concept images explore the arrangement of the same controls. The images are design studies. The app preserves the physical camera reserve and displays only actions the current player or calendar supports.

| Layout | Daily use | Native treatment |
| --- | --- | --- |
| [Fold](fold.png) | Use music, Talk and Today several times a day | A stable three-column dashboard, with Talk between the album and Today. The utilities have text labels. |
| [Relay](relay.png) | Play something while watching for the next meeting | An album strip carries the transport. The next event takes a full-width line underneath, making more room for its name. |
| [Eclipse](eclipse.png) | Reach for Talk first | A larger right-hand orb gives the pointer a distinct destination. The calendar moves inside, between music and Talk. |

## Measurements

The following images show the native 1.6.1 layouts at 620 points with a sample song and calendar event. Eclipse uses the ASCII voice style. The plain waveform is the actual fallback for a player that supplies no cover. [Fold](fold-native.png) · [Relay](relay-native.png) · [Eclipse](eclipse-native.png) · [Motion with album art](../notch-concepts-2026-11-25/motion/wing-native-kawarp.mp4)

| Item | Design target |
| --- | --- |
| Display alignment | Zero space between the top edge and Wing on a notched Mac. Measure the camera on each display. |
| Adaptive split | Three arrangements from 580 to 620 points. A stacked dashboard below 580 keeps the same actions within reach. |
| Talk area | Fold and Relay reserve a 72-point lane. Eclipse reserves 84 points. Fold uses 16-point gutters and an 8-point caption gap. |
| Type | 14 to 15-point track titles, 12-point artist and time, tabular digits for times. |
| Controls | 30-point utility and transport targets, 34-point primary transport, 28-point minimum for compact primary actions. |
| Timing | 180 ms to reveal on hover, 420 ms to open, 360 ms to close and 150 ms for orb hover feedback. Closing and reopening can interrupt the interaction. |
| Wing contour | The media-side lower edge rises 8 points on compact layouts and 14 points on the wide layout, flowing into the full-height Talk/calendar side. Clipboard, reader, consent and active voice use a level floor. The cursor hit shape follows the same mask. |
| Motion budget | Up to 24 fps for visible artwork and orb. macOS Reduce Motion holds them still. A stationary title and caption preserve the reading position. |
| Contrast | Aim for at least 4.5:1 on body text across covers. A localized scrim protects labels; the generated imagery does not establish contrast. |

## Appearance

Choose the layout, orb style, orb motion, music field and corner shape in Settings. The ASCII option translates the same 3D voice-state geometry to a fixed character grid. It draws only the glyphs that describe the orb. Original inspiration came from the idea of restyling a time-indexed frame using character density. [ASCII Magic Art](https://github.com/kailashsr38/ascii-magic-art)

The source PNGs were generated specifically for br0. The extra app dock icons, seek bars, camera marks and ornamental lower edges visible in some sketches are illustrative. The native app uses supported actions, measured camera geometry and a continuous bottom edge. The earliest sketch is Fold; the intended default is Fold. All three are selectable.
