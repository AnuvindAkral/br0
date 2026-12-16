# br0 companion redesign

The first job is to help someone talk through work, select useful context and
take a reviewable next step. The notch is an extension of that companion, not
a second dashboard. No model training or MiroFish setup is part of this pass.

## Direction and image review

Seven grounded worlds considered, ordered by resonance: conversation notebooks,
small studio organizers, personal correspondence, listening rooms, sketchbooks,
field guides and workshop notes. The direction seed selected the fourth:
listening rooms (`seed:a7dfc6b2411bb46e`). It contributes blue-ink/powder/coral
color, intimate spacing, characterful headings and one listening signal. It
does not replace native navigation or controls with an audio-console costume.
Variable-type and star-atlas challengers add no useful control hierarchy here.

The built-in image tool generated three companion-first, expanded-workspace and
artwork-island concepts before source changes. Images and exact prompts are in
`design/app-redesign/`. They contain synthetic content and are design proposals.

- Companion: keep the clear three starting paths and anchored composer. Use the
  existing br0 mark, not the invented infinity mark. Preserve full model route
  below the input; do not squeeze it between buttons as the image does.
- Workspace: keep a colored rail, readable conversation and fixed input. Source
  comparison remains a protected review sheet, rather than permanently taking
  a third of the conversation width. No invented model or check status ships.
- Music: keep cover colors and restrained ambient drift. Reject the generated
  traffic lights inside the notch, oversized cover and misplaced camera. Keep
  measured physical geometry, current 52-point artwork and camera-safe header.

## Flow and implementation plan

1. Compact companion: three real entry points, Think out loud, Work with a note,
   Pick up a project. Thinking selects Yap and focuses the editor; it never
   silently begins recording. File, source and project actions reuse existing
   review flows. The prewritten example needs no model or microphone setup.
2. Shared Talk surface: a scrollable conversation above a stationary composer
   in both sizes. Today, More and size controls stay in one header. Keep all
   existing source, model, writing-style, stop, recovery and permission actions.
3. Workspace: Talk, Dictation, Meetings, Follow-ups and History. One meaningful
   navigation list. Preserve pending draft/source across sizing and navigation,
   including the review's unsaved edit state.
4. Setup in context: show the exact selected model and Change model at input;
   voice setup stays beside voice, optional permissions beside their feature.
   A typed example remains usable before any integration is configured.
5. Album-led notch: use only published cover data. Decode/downsample/blur once
   per cover, keep one cover in RAM, drift only while playing and revealed.
   Paused and Reduce Motion use a still image. Missing cover stays black with
   the source icon. Motion is ambient, not a claim of beat analysis.

## Critique and verification contract

Current faults addressed: duplicate scrolling around Talk, input scrolling out
of view in the full workspace, actions hidden in divergent size-specific paths,
weak empty-state guidance and excessive gray navigation. Maintain contrast,
native keyboard access, source/provider truth and clear cancel/recovery paths.
Test narrow and default compact, minimum and expanded workspace, light/dark,
long provider/source text, empty/conversation/review states. Native fixtures use
isolated storage and synthetic text, no actual permission, capture or AI call.
Run native tests and package checks, then inspect the normally launched app.

Generated comps do not establish live recognition, diarization, arbitrary app
control, capture invisibility or real player compatibility. Those remain
separate capability work with their existing restrictions.


## Final 1.4.0 result

The latest user explicitly requested whole-notch color, superseding the earlier
media-only plan above. A fourth generated whole-notch image refined the outer
curves. Native artwork now covers Calendar and both wings with a black camera
reserve. Feathered cached clouds remove rotating rectangle edges; native motion
is verified in compositor captures, not inferred from screenshots or code.

Strictly local processing supersedes earlier cloud-provider options. The shared
request guard blocks remote/LAN addresses, cloud presets and known cloud model
IDs before sending or clearing a draft. Read RELEASE-CHECKS.md for evidence and
BR0-NEXT-COMPANION-BUILD-PLAN.md for the wider voice/memory/Guide plan.
