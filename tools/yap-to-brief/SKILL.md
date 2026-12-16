---
name: yap-to-brief
description: Translate the user's rambling voice dumps and stream-of-consciousness requests into a precise AI brief before acting. Use whenever the user voice-dumps, yaps, dictates a messy request, drops fragments/corrections mid-sentence, names things by nickname or partial reference ("Bro", "SS stuff", "that thing", "the canonical one"), or asks to run swarms/research/build without a formal spec. Also use when a request contains self-corrections ("actually no", "forget that") or analogies ("like xQc does it", "make it like Duet").
---

# Yap to Brief

The user thinks out loud. Speech-to-text garbles names. This skill turns that
into an exact brief an agent can execute, without making him restate anything.

## Procedure

1. **Capture verbatim first.** Keep the raw text. Never edit the original when
   reporting what he said. If a translator script exists in this repo
   (`tools/yap-to-brief/yap2brief.py`), run it on the raw text to get the
   extracted skeleton (goal, do, don't, analogy, references, numbers,
   corrections, questions).
2. **Latest wins.** Self-corrections ("actually no", "forget that", "scratch
   that", "instead") cancel the earlier instruction everywhere it was sent.
   Superseded fragments are listed as superseded, never executed.
3. **Resolve every reference before acting.** Nicknames, partial names, "that
   thing", "the canonical one", misheard words:
   - Known glossary (verify, do not guess blindly): `Bro` / `BR0` = the
     voiceforge macOS companion at `DIY Setup/voiceforge`; `SS stuff` / `the
     spare laptop` = ASUS TUF Ubuntu laptop (RTX 2060 6 GB, 8 GB RAM);
     `Grow` usually = Graphify; `EasyC` usually = ECC agent bundles;
     `xQc` = the streamer (Félix Lengyel), not "Excusey".
   - Unknown references: grep the project and vault (qmd/genome search per
     the Brain read ladder), check filenames, then state the resolution in
     the brief: `Reference resolved: "SS stuff" -> ASUS TUF Ubuntu laptop`.
   - If two resolutions are plausible, keep both listed and pick by the
     evidence; never silently pick the convenient one.
4. **Exclusions are hard stops.** Every "don't / never / without / except /
   no X" becomes a constraint, even mid-sentence. Music to the brief: spec
   the Don't list before the Do list when they conflict.
5. **Analogy carries intent.** "Like xQc", "better than Otter", "like Duet"
   are target shapes, not decoration. Expand the analogy into observable
   criteria (what would the finished thing do/say/show?) or mark it as an
   open question.
6. **One question rule.** Ask at most ONE clarifying question, and only when
   the answer changes what gets built (model, file, money, deletion,
   sending). Everything else: state the assumption in the brief and proceed.
7. **Emit the brief** in this schema, then act on it in this same turn unless
   a hard gate (money, sending, deleting, publishing, credentials) applies:

   - Goal (one sentence)
   - Do (numbered, owner per item)
   - Don't / exclusions
   - Analogy / target shape
   - References resolved (each with where it points)
   - Numbers, deadlines, budgets
   - Corrections applied (superseded list)
   - Acceptance test (how we will prove it worked)
   - Routing (which agents/skills/swarm size this needs)

8. **Route the swarm.** The script's Routing section is the default decision:
   swarm only for independent domains (3-5 workers, one owner per file),
   solo+device for live Mac/hardware work, solo otherwise. Override only with
   evidence stated in the brief. Coordinator re-runs builds/tests; name the
   lead skill per stage. The tool decides, the user confirms only when the
   routing itself is the open question.

## Output rules

- Plain words first, technical terms second. The user must be able to nod
  along to the Goal and Acceptance lines without decoding jargon.
- Preserve his intent and energy in the final deliverable; the brief is the
  formal layer, the output still sounds like him.
- Never invent a reference target, a person, a file, or a number that is not
  in the yap or resolved from evidence. Mark unknowns as open questions.
- If the yap is already a precise spec, skip the ceremony: echo the brief in
  three lines and build.
