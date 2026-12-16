# Saytuck build brief

You own the native macOS Saytuck app in `voiceforge`. Improve the existing app through its real launch path. Use the repository, crash reports, the prior Saytuck diagnostics, and the DIY Setup Brain project notes as evidence. If working in CoworkOS / MOLT, use its attached APEX materials for project decisions. Keep hypotheses separate from observed behavior.

## Purpose and audience

Give people a quick, playful way to say something in their own voice, see what was captured, and take the next step. Start with Mac users who move between writing and client meetings. The shortest daily loop is hold to speak, see immediate feedback, release, and insert or copy. The second loop is deliberately capture meeting audio, add personal notes, and review a commitment alongside the source sentence before setting a reminder or drafting a reply.

## Plan the release

1. Reproduce the failing build and the failing launch separately. Read the newest crash report. Compare executable name and architecture, Info.plist, code signature and activation. A successful `open` exit is insufficient.
2. Use Ponytail to find the smallest complete native implementation. Use Graphify locally to map capture, speech, workspace, and storage boundaries. Apply ECC's defect workflow to launch and its feature workflow to the notch and meeting paths. Use OpenCode as a reproducibility surface for this prompt and the project scripts. Parallelize independent audio, signing, interaction, competitor and business reviews. Keep one code owner per path.
3. Compare public workflows from Wispr Flow, Granola, Minimi, Hey Clicky, Boring Notch and FunNotch. Inventory local packages with scoped read-only REA where available. Record versions, inputs, limits, and observations. Compare credible GitHub dependencies and their licenses before integration. Implement original UI from usable interaction patterns and native APIs.
4. Present a standard workspace from a reproducibly signed app bundle. Keep dictation and recording permissions independent and show useful recovery for denial. Provide on-device recognition, raw-text review, safe insertion into the original focused field and a manual copy fallback. Make the recording notch legible, interactive, and respectful of Reduce Motion.
5. Store the user-chosen result locally. Preserve audio after processing errors so retry works. Keep capture visible. Ask for meeting consent before capture. Export and delete the app's stored data. Make generated actions reviewable and trace them to transcript evidence. Keep outbound actions user-controlled.
6. Run isolated tests, sign the complete bundle, launch the exact packaged app, confirm an on-screen workspace, close and reopen, then validate permissioned workflows with synthetic or consented audio. Build and verify the private artifact. Treat Intel execution, live permissions, notarization, and publication as separate release gates with their own evidence.

## Product decisions and acceptance

- MVP success is one completed first dictation, then repeat voluntary use paired with a recoverable transcript. Begin with Verbatim and Clean behavior before testing more speculative writing or assistant modes.
- Validate repeat follow-up use and willingness to pay with Mac-based client-facing operators. Consider a paid local app first and test whether opt-in sync or team handoff solves a recurring paid problem. The app must work locally without an account.
- A release report includes exact commands, supported OS versions, tested architectures, what actually ran, known limitations, the artifact, and the remaining launch or microphone checks. Keep private inputs and analysis output off public services by default.
