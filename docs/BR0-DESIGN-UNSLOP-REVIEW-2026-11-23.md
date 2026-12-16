# br0 design and writing review

23 November 2026 · 1.2.2 build 26

## Outcome

Impeccable Doctor initially reported three setup findings: an older design
sidecar, an unset build preference and missing hook wiring. The fresh report
has no findings. The existing native visual direction was retained: Bricolage
headings, system reading text, powder source surfaces, poppy actions and a
connected black camera island.

The user chose comp-first for future landing pages and showcases. That choice
is saved as `buildPath: comp`; native operating screens continue in SwiftUI and
AppKit. The workspace brief now carries matching target metadata. Its previous
body is backed up at `.build/impeccable/legacy-workspace.md`. The existing
sidecar was refreshed against current behavior without replacing palette,
typography or radius primitives in DESIGN.md.

## Findings fixed

| Finding | Change | Evidence |
| --- | --- | --- |
| Closing draft review discarded edits | Close, Escape and the sheet binding share a dirty-state guard. Changed text offers Save to history, Discard changes and Keep editing. Failed persistence leaves review open. | Independent source rereview; compiled in the full native suite. Confirmation interaction remains a live check. |
| Compact first use hid the setup-free example | The compact empty conversation exposes the same labeled prewritten example. Its actions use ViewThatFits and its contents remain in the scrolling area above the fixed composer. | Current-source renders at 390×440 and 460×510, light and dark. At the smallest size the example requires scrolling. |
| Writing preferences silently truncated long input | A live count, 800-character explanation and native accessibility announcement accompany shortening. Editing below the limit clears the notice. | Source review and light/dark renders of the limit state. A live paste/VoiceOver test remains open. |
| Cleanup could alter technical text or a direct source quotation | Protect filename-shaped tokens, code, URLs, paths and exact single-line quotations present in the source, including blockquotes; merge overlapping protected ranges. Normalize adjacent generated prose. | Four new regressions, including Unicode filenames, quotation styles, overlap, idempotence and Verbatim preservation. |
| Copy overstated timing or deletion scope | Use “Record this meeting?”, specify microphone and Mac audio after agreement, clarify the inclusive reader limit and describe saved-content deletion accurately. | Source review and fresh narrow meeting-prompt render. |

## Writing behavior

Generation instructions favor direct answers, natural paragraphs, plain labels,
sentence case and the person's supplied voice. They reject stock assistant
wrappers, repetitive summaries, forced slang and em dashes in generated prose.
Original transcripts and Verbatim output remain unchanged. Source quotations
are preserved rather than edited to satisfy a style rule.

The quote check is exact and single-line. Markdown blockquotes are checked per
line. Bare filenames must be filename-shaped tokens with an ordinary extension;
filenames with spaces should be quoted, backticked or expressed as paths.
These are text-preservation rules, not a guarantee of factual accuracy,
human authorship or recognition of every spoken dialect.

## Design verification

The full native suite passed **160 tests in 31 suites**, with no skips, including
notch/window fixtures. Its log is `.build/br0-design-unslop-native-test.log`.
The four writing regressions raise the previous count from 156 to 160.

A separate, isolated copied-source render job produced 14 light/dark PNGs for
compact empty/example states, dirty review content at 610×540 and 800×580, and
the preference-limit section. The root reviewer inspected compact light/dark,
minimum review and dark preference states; the delegated reviewer inspected all
14. Fresh native notch dashboard and narrow meeting-prompt fixtures were also
inspected. No material clipping or legibility defect was found in those states.

Fixture provenance, original source hashes and the successful log are under
`.build/design-unslop-review/`. The copied initializer skipped all startup work;
defaults and storage were isolated. No window was ordered, and no normal app,
model request, audio capture, global shortcut or clipboard monitor was started.
The render entry is an artifact generator and does not increase the 160-test
behavioral count. It cannot prove save/discard interaction, keyboard traversal,
scroll behavior, system sheet chrome or spoken accessibility feedback.

## Tooling boundaries

The installed Impeccable 4.9.0 platform enum does not include native macOS. Its
context treats `macOS` as unrecognized and falls back to web. PRODUCT.md keeps
the truthful macOS value; no iOS or web label was substituted. Doctor's empty
findings array does not repair that engine limitation. Native code and rendered
fixtures supply the evidence here. The web mechanical detector does not apply
to the changed SwiftUI files, and no web surface changed in this pass.

The hook manifest is installed and `hooks status` reports the .agents wiring.
The local consent file is ignored by Git. This proves configuration, not that
Codex has loaded or trusted it in this session. The documented harness reload
and trust requirements still apply. Its web extension list does not provide
continuous SwiftUI auditing. Impeccable 4.9.1 was reported available; no skill
update was performed during a session reading 4.9.0.

## Package and remaining device checks

The extracted 1.2.2 ZIP passed strict deep ad hoc signature verification, ZIP
integrity, Info.plist identity/version checks and ten executable self-checks.
The app and media adapter contain arm64 and x86_64. All 55 entries remain under
br0.app, with no private research, reference media or design-review records.

Archive: `dist/br0-1.2.2/release/br0-1.2.2.zip`.
Size: 4,600,851 bytes.
SHA-256: `4254d48ae08b93f8ba5fe9f81db6ca963afddd878ea317649cd8ad53694900ac`.

Desktop control remains unavailable. This package was not opened through its
normal GUI entry and did not replace or quit the previously observed running
1.2.0 copy. Verify safe relaunch, dirty Close/Escape/save failure, compact example
scrolling, limit paste/VoiceOver and current-player Play/Pause before claiming
those live interactions pass. Player-provided covers remain conditional on
published metadata. Intel execution, Developer ID signing, notarization and
clean-machine installation also remain open. No external release was published.
