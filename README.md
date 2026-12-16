# br0

br0 is a Mac companion for thinking aloud, making plans, learning tools and
following through. Talk to it with text or voice and choose the context and AI
model for your conversation.

br0 turns a spoken thought or selected meeting notes into a draft you can review, edit and keep.

**br0 1.8.1 for Mac** runs speech, meetings, Guide and the standard Talk action
locally. Use Apple Intelligence or a model downloaded to your own loopback
server. Check that server's own routing. Model setup may require a download.

For an optional one-time request, write your question in **Talk → Ask another AI**.
Choose OpenAI, Gemini, Claude, OpenRouter, OpenCode or a compatible HTTPS Chat
Completions endpoint. Enter a model ID and API key issued for that endpoint.
The model must match the selected protocol. Inspect the exact text, opt in to
the selected source if needed, then choose **Review request → Send once**.
The provider may charge for usage. Prior turns, saved style and other memories
are excluded. The reply joins the local conversation. A later ordinary Send can
use that conversation locally. There is no automatic remote fallback.
Keys for built-in routes can be saved or forgotten in Keychain. Custom endpoint
keys last only for this sheet. Alternatively, **Copy and open app** copies the
reviewed text to the system clipboard and opens an app you choose. You decide
when to paste and send. No API key is needed for that action.

The separate **br0 Island 1.0.0** is a menu bar utility with a focus timer and
optional player controls. Build it with `bash Island/build.sh --test` and
`bash Island/build.sh --zip`. Use one island at a time to avoid overlap.

### First run and permissions

Use one stable copy of br0. Open the checklist at the top of the compact window
or **Voice and call setup** in the menu bar. Enable Microphone, set up On-device
speech, and allow Screen & System Audio to include sound from your Mac.
Voice shortcuts start off, including after an upgrade from 1.8.0. You can
dictate with the button without setting up keyboard shortcuts. To use a
shortcut in another app, turn on **Voice shortcuts** in the checklist or
**Settings → Dictation**, and allow Accessibility. Switching Voice shortcuts
off stops both Command and Right Control monitoring. When recording manually
with shortcuts off, Escape works while br0 has focus.

Quit older versions before switching builds. A new copy checks for a running
br0 before opening your workspace. Two 1.8.1 copies cannot own the same local
store at the same time. An older version launched afterward lacks this check.
On macOS 27, look for **Device Control and Data Access** in Privacy & Security.
If an older build appears enabled but the checklist disagrees, choose **Reveal
br0 in Finder**, open Accessibility, remove only the obsolete br0 entry and add
the running copy with +. Authenticate in System Settings if asked. Reopen this
copy if macOS requests it and choose **Check again**. A new ad hoc build can
require new approval. No permission database reset is needed by the app.

**⌘K** finds original passages in recent transcripts, dictation, personal notes,
saved sources and confirmed memories. You choose what goes into Talk. In
**Follow-ups**, track a task directly or review candidates from meeting notes.
Open **Show today’s brief** from the menu bar for pending work. In **My writing
style**, opt in to local feedback from edited drafts you save. It uses word
counts, greetings and lists from up to eight edits. Pause learning or forget
the pattern there. Saved drafts and their original versions remain in History.

The compact companion opens from the Dock and menu bar. Use the expand button
for the full workspace and Compact view to return. The compact window starts
at 460 by 510 points and stays within 600 by 720, including on relaunch.
The composer retains your
question and source when you switch. The island sits at the display's top edge
and shows recording, processing and result controls when needed.

Use the waveform-circle beside Talk to start a voice conversation. Choose
Finish turn when you stop speaking; br0 replies aloud and listens again until
you choose Stop voice. Each listening turn is capped at 60 seconds. This is a
half-duplex conversation using finalized local transcription, not live streaming
ASR or automatic end-of-speech detection. Voice and an installed local model
need setup first. The More menu contains **Voice and Calendar setup**.

**Personal memory** in More or Attach lets you explicitly keep, search, edit,
attach and delete facts or preferences. It saves at most 200 notes of 1,000
characters each on this Mac. A saved memory is included in a question only when
you choose Use in Talk and ask. Source labels and dates stay inspectable;
chat imports do not automatically become personal facts. Existing local export
and deletion include these notes.

Guide can highlight exact native toolbar navigation controls in the chosen app
and review a click. It rechecks the app, window and control before acting.
Web page controls, sending, deletion and arbitrary autonomous clicking remain
outside this narrow navigation capability.

Wing brings your player, Talk and the next meeting to the top edge of the display. Hover over the orb to wake it, then click Talk to start a conversation. The voice panel shows when the microphone is listening, when br0 is working and when it is speaking.

To export all local data, choose a folder in Settings and confirm your identity in the macOS system prompt. br0 receives the result for that export. The selected folder will contain readable copies.

## Run on your Mac

Requires macOS 14 or later. The project builds with Swift 6 and Apple's Xcode or Command Line Tools.

```sh
./script/build_and_run.sh --verify
```

For a prebuilt local alpha, extract the ZIP and open `br0.app`. br0 keeps the previous Saytuck bundle ID, local data and Keychain scope. The local build uses ad hoc signing. The intended public distribution path uses Developer ID signing and Apple notarization.

If macOS says the app is damaged or from an unidentified developer on your first open (expected for ad-hoc builds), clear the quarantine flag yourself and open again:

```sh
xattr -dr com.apple.quarantine /path/to/br0.app
```

Building from source (above) avoids Gatekeeper entirely: a locally built app carries no quarantine flag.

### Use br0 at the notch

Choose **Keep br0 at the notch** from the menu bar. On a Mac with a camera
cutout, br0 hides completely behind the physical camera at rest. Move the pointer
to the cutout or just below it for 180 ms to open the controls, then move away
to close them. Wing keeps its header buttons clear of the camera. A new br0 reminder
briefly reveals the notch. **Open notch controls** in the menu bar or the
workspace menu pins the hub open until you close it.

In **Settings → Notch appearance**, choose how the open notch fits your day.

| Layout | Where things go |
| --- | --- |
| **Fold** | The album, Talk and your next event sit side by side. This is the default. |
| **Relay** | The player and Talk share a strip. The next event gets a full row underneath. |
| **Eclipse** | A larger Talk orb sits at the right edge, with your next event between it and the player. |

Choose a dotted or ASCII orb, set it to move on hover or while visible, or hold it still. The artwork field can be vivid, soft, still or off. The cover stays visible whenever the player supplies one. Choose Wing for the raised music edge and broader right corner, or Rounded for matching corners. These choices stay on this Mac. **Restore defaults** resets the five appearance choices. [View the three concept images](docs/design/wing-layouts/README.md)

**Type** dictates into the focused text field, **Talk** starts a question for
br0, and **Guide** opens the guided-tool flow. The open dashboard uses up to 620 points of width. At a 32-point camera inset it is 210 points tall. Below 580 points it stacks the calendar beneath the player and places Talk in the utility row. Opening takes 420 ms and closing takes 360 ms. Reduce Motion keeps the transition still.

Connect Calendar from the notch or **Settings → Notch**. A supported online
meeting gets a **Join** button during the 15 minutes before it starts and
while it is in progress. Clicking opens its meeting link. **All apps** playback
reads the system's current Now Playing source through a BSD-licensed adapter.
This alpha uses a private macOS interface, so compatibility can change and some
players may ignore controls. It reads available metadata rather than recording
arbitrary audio. Shuffle displays the player's reported state.
Choose **All apps** in Settings to follow compatible browser and app sessions.
Published album or video covers appear beside playback with a source-app badge.
Their colors animate inside the music card. Pausing playback stops its motion. The calendar, camera and utilities sit on black, and Reduce Motion keeps the background still.
Players that supply no artwork keep their app icon; br0 does not fetch a poster
from an unrelated service. Play/Pause uses the reported player state and checks
for a delayed response.

Choose **More → Read from notch** beneath a reply to open its text near the
camera. The reader starts paused. Play, hover pause, previous/next line, local
editing, speed and text-size controls keep the script usable during a call.
Switching to another app keeps reading; system sleep, capture and meeting
prompts pause it. Reduce Motion uses manual line navigation. Scripts stay in
RAM for the current br0 session and are limited to 16,000 characters.

To keep up to 10 recent text copies, enable **Keep the last 10 copied texts**.
Open **Clipboard** from the notch and click an entry to copy it again. History
starts with your next copy, stays in memory, and clears when you quit or turn
it off. Use **Ask** beside an entry to attach it for review in the composer.
If Ask already has a source, br0 asks before replacing it.
With the notch pinned, use Up or Down to select a clip and Return to copy it.
br0 confirms whether the copy worked. Ask is available as a separate button.
Explicitly save up to 10 favorites to keep selected clips across launches.
Favorites live locally in `SpeakEZ/Clipboard/favorites.json` and are included
in local export and deletion. Recent history stays in RAM.

### Teach me, read a chat, and resume work

- **Teach me** opens the system window picker and can launch ChatGPT. On macOS
  15.2 or later, check or watch one chosen window, then choose **Use this text**
  to attach the latest local text preview. For supported native ChatGPT sidebar
  controls, Accessibility enables a reviewed click followed by another check.
- **Attach → Read a chat or file…** accepts pasted text, readable text or JSON
  exports, text PDFs and screenshots. Choose an excerpt, optionally identify
  your name in the chat, and ask. Compare br0's reading with the cited lines,
  ask a follow-up, keep it locally, or export it as Markdown.
- **Attach → Project checkpoints…** saves the project name, where you left off
  and the next action. **Use in Ask** attaches the saved checkpoint. Local
  export and deletion include checkpoints.

The earlier [spare GPU laptop study](docs/OLLAMA-SPARE-LAPTOP.md) is historical.
The standard Talk action accepts only a model running on this Mac.

### Morning, bro

Under **Settings → Morning, bro**, enable **Start br0 when I log in** and the
morning check-in. It checks after login or wake between 5 a.m. and noon, with
your chosen time as a backup. Closing the window keeps br0 in the menu bar.
It waits while recording, generating a reply or showing a dialog.
**Show today’s brief** opens it immediately; this also counts as today's check-in.

The corner popup lists remaining Calendar events, including all-day events,
br0 notification reminders scheduled for today, saved follow-ups and saved
project next steps. Connect Calendar explicitly in Settings. Missing access
appears in the brief. Suggested follow-ups keep their **Needs review** state;
mentioned dates do not become confirmed deadlines. Saved project steps are
not automatically tasks due today. The check-in makes no model request and
does not read your inbox or contacts. **Show in br0** stages the brief in Ask
when the composer is empty, preserving an unfinished draft.

### Writing that sounds like you

Ask, Teach me, chat reading, AI dictation cleanup and meeting summaries share
plain-language writing rules drawn from the installed Humanizer skill.
br0 asks for natural phrasing, useful paragraphs, the person's own register
and specific facts. It avoids canned openings, filler, forced slang, em dashes
in prose and repetitive formatting. Your own writing examples guide new replies.
Code, filenames, paths, URLs and exact source quotations stay intact during
punctuation cleanup. The original
transcript remains available. New recordings keep their start/stop times in
History; their small recovery receipts participate in local export and deletion. Style rules do not verify a model's claims;
compare important details with the source.

### Ask br0

1. Open **Talk**. Try **Try a client-call example** to review a sample follow-up without configuring a model.
2. Type a question or choose **Talk**. Finish recording and review the text before asking. Speaking uses the same on-device speech setup as Dictation.
3. Use **Attach** to select the latest dictation, meeting notes, or a plain text file. Expand the attachment to see the excerpt that will be sent.
4. Open **Change model** to choose Apple Intelligence, Ollama or a compatible server running on this Mac. The full local destination stays visible. External addresses and cloud presets are blocked before sending.
5. Choose **Send**. Review the result beside its selected source, then edit, copy or save it. The number aid flags literal numbers absent from the source. Compare names, dates and commitments yourself. Editing resets the source-review check. Closing an edited draft offers to save, discard or keep editing.

Use **More → Start with a prompt** for **Draft an email**, **Improve a prompt**, or **More tasks** to stage an editable instruction for
summarizing, explaining a word, finding insights or thinking through a problem.
Email drafts include a subject and body for you to review and send. Choose Ask
to submit the staged request. Set optional preferences under
**Settings → My writing style**. They accompany future Ask requests and local
AI meeting summaries. The editor shows its 800-character limit and explains when a long paste is shortened. Your preferred phrases remain editable under Words you say.

### Your local knowledge

Choose **More → Keep in my knowledge library** on a useful reply. When editing
a generated draft, you can opt to keep that edited version too. **Attach → A
saved source** searches the originals you chose to keep. Select an excerpt to
attach it or open its saved note. This does not scan other folders or websites.
The library shares identical raw sources, reuses repeated notes and keeps
portable Markdown. Settings shows its storage size; export/delete covers it.

To compare, attach the first source in Ask. Choose **Compare another saved
source…**, find the second excerpt and review both before asking. The reply
stays linked to the two excerpts in History. A comparison can miss details
outside the selected excerpts.

### Yap, writing style and email

Turn on **Yap** next to Speak, then talk or type. **Make a plan** first saves
the raw note to History and asks your chosen model for points, ideas, open
questions and a first step. Keep each input within 6,000 characters. Review
the result against your original note.

Paste your own examples in **Settings → My writing examples** to guide your
next drafts. Choose **More tasks → Pressure-test an idea** for a reasoned
challenge or **Teach me a tool** for a concrete next step.

Use **Copy draft** or **Save to history** from draft review. br0 does not send
mail. Review anything you share through the clipboard or an external AI.

### Meetings

On macOS 15 or later, **Record meeting…** captures the microphone and audio
playing on your Mac after you confirm consent. br0 aligns both sources into
one local audio file for transcription. **Recording options** offers a single
source or a chosen audio file. macOS 14 records one source at a time. Use the
visible controls to stop recording. Combined capture stops after at most
three hours. **Keep audio after transcription** is off by default. When enabled,
the app moves successfully processed owned audio to **Recordings**, which is
included in export and deletion. Imported originals stay untouched. If speech
is unavailable, manual recordings remain in **History** for retry.

Paste a supported invitation in Meetings or open a calling app there. A phone
or WhatsApp call must be routed through the Mac. A call confined to a handset
is outside this capture path. Other audio playing on the Mac may be included.
Verify both voices on a short consented test call before relying on it.

Transcription does not yet separate anonymous speakers or identify participants.

Type under **Your notes** at any time. **Help with these notes** attaches the
chosen text to an editable Ask draft. **Save note** saves the full note without
recording. The first 16,000 characters survive a relaunch.

### Prepare a calendar meeting

In Meetings, **Check Calendar** requests access to the Mac's calendars and lists
supported online invites for the next 24 hours. Open a call link, or choose
**Arm Mac audio recording** for one meeting after participants agree. Set up
speech and system audio access first and keep br0 open. The app opens the
link at its start and records audio playing on the Mac until the event ends or
the three-hour limit. You may still need to join or be admitted. The arming
confirmation specifies Mac audio only. Stop anytime. Restarted or changed plans require
confirmation again. Current supported link formats include Zoom, Google Meet,
Teams and WhatsApp call links. Other WhatsApp calls can use manual Mac audio.

Automatic capture and call-platform behavior still need live device verification
in this alpha.

With Calendar already connected, meeting reminders can offer recording in the
top island from one minute before until five minutes after an online meeting
starts. Each invite revision prompts once; **Not now** and snooze keep the choice
yours. **Record** asks for participant-consent confirmation before capturing
microphone and Mac audio. The recording keeps the meeting title and stops at
the event end or the three-hour limit. Its stop timer owns only that recording.
**Join** opens the validated call link; br0 does not admit a bot to the meeting.
The corner popup is the fallback when the notch is disabled.

To start from another app, select some text and use **Ask About Selected Text**
in the br0 menu bar. This uses the optional macOS Accessibility permission
and apps that expose their text selection. br0 shows the selection as an
attachment for review before you choose Ask.

Apple Intelligence needs a supported Mac and a ready on-device model. For
Ollama, start your local service and enter a downloaded local model name. For a
local OpenAI-compatible server, use its loopback base URL, usually ending in
`/v1`, and model name. Allowed hosts are `localhost`, `127.0.0.1` and `::1`.
In this local model selector, cloud presets, nonlocal addresses, cloud-model suffixes and
redirects are blocked. Earlier cloud profiles and keys are retained without
authorizing a request. A restored nonlocal active setting selects Apple
Intelligence and explains the change.

### First dictation

1. Open **Dictation**. Enable **Microphone** and set up **Speech Model**. **Download Model** retrieves the selected language asset from Apple when needed.
2. Choose **Verbatim** to keep the recognized text or **Clean** for light editing. Choose a speech language in **Settings** if needed.
3. Click **Start Dictation**, speak a sentence, then click **Stop Dictation**. Compare the output with the original transcript and copy it.
4. For hands-free insertion, enable **Voice shortcuts** and **Accessibility**, focus a supported text field in another app, then hold **Right Control** to speak and release to transcribe. Words land in the field focused when you release. If no supported field is focused then, copy the result from the workspace or notch.

With **Also use Command for dictation** on, tap the same **Command** key twice
to start and once to finish. You can also hold Command for two seconds and
release to finish. Use **Speak** in the composer to record a question for br0
and review it before asking. **Escape** in br0 cancels dictation or a voice
request. To exit completely, choose **Quit br0** in the menu bar.

**Follow-ups** groups candidates into **Needs review**, **Tracked** and
**Completed**. Select a row to review its source and track, complete or reopen
the item. **Draft in Ask** prepares a follow-up with that source and your
selected provider. **Open meeting notes** opens the saved source. **History**
searches saved text and lists local audio available for retry. **Settings**
exports or deletes local records. Local exports include unfinished meeting
checkpoints with their recovery audio, generated notes and action evidence.

Add names, slang or short phrases in **Settings → Words you say**. The list is
stored locally and used as a recognition hint. Clean and Voice DNA keep the
speaker's phrasing and remove em dashes from their output. The original and
Verbatim still show what macOS recognized. br0 applies the same punctuation
rule and removes common assistant wrappers from new summaries and Ask replies.

## Local processing and alpha limits

Speech recognition requires an available on-device Apple language model. Supported macOS 26+ configurations use SpeechAnalyzer with an explicitly installed language asset. Compatible older configurations use Apple's local recognition API and its Speech Recognition permission. Voice DNA uses Apple Intelligence where supported and otherwise uses the local cleaner. Local records use `~/Library/Application Support/SpeakEZ`. This build includes no br0 account, server synchronization or telemetry.

Long calls, mixed microphone and Mac audio on physical devices, and cross-app
insertion still need device testing. See [architecture and product decisions](docs/ARCHITECTURE.md) for the MVP and commercial experiments.

## Build and verify

```sh
./script/build_and_run.sh --test
./script/build_and_run.sh --build
./dist/br0.app/Contents/MacOS/br0 --selftest
./script/build_and_run.sh --zip
./script/build_and_run.sh --dmg
```

The ZIP and DMG targets build a universal release in `dist/release`. The
`SAYTUCK_OUTPUT_DIR` environment variable overrides the output directory. For
distribution, set `SAYTUCK_SIGNING_IDENTITY` and `SAYTUCK_NOTARY_PROFILE` to your
Developer ID Application identity and configured notarytool Keychain profile.
The script signs, notarizes and staples the artifact when configured.

The [project handoff](docs/HANDOFF.md) records the current build and open
verification work for any coding harness. The existing [build brief](docs/BUILD-PROMPT.md)
covers the original dictation and meetings work.

The [improvement loop](IMPROVEMENT-LOOP.md) defines the recurring research,
critique, implementation and verification process. The [next stages](docs/NEXT-STAGES.md)
distinguish current capabilities from the remaining product experiments.

For the separate 3D web demonstration, follow [preview instructions](preview/README.md).
It runs locally with vendored Three.js and fonts, uses synthetic data and makes
no model requests. Its phone layout is a web demo, not a native mobile app.

## Source and branding

The source tree carries an MIT license. The app PNG and Apple icon are in `packaging/`. See `docs/ARCHITECTURE.md` for the open-source product strategy and `docs/RELEASE-CHECKS.md` for the private alpha's actual verification results.

### Explore the next notch design

`preview/notch-lab` is a separate interactive concept with synthetic media,
meeting text and cursor guidance. Run its local server on port 8796 and open
[the design lab](http://localhost:8796). Its images, waveform/dot-matrix motion
and page-local dictation demo do not replace the native interface or establish
live speech recognition. See the folder's README for controls and boundaries.
