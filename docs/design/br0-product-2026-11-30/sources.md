# br0 product design: sources and confidence

Reviewed 30 November 2026. This package proposes a future product. It does not establish that new capabilities have shipped. Public descriptions show intended behavior, not audited proprietary internals.

| Source | Verified input | Interpretation for br0 |
| --- | --- | --- |
| [Cotypist](https://cotypist.app/) and [personalization](https://cotypist.app/help/personalization) | Local completions; optional writing collection starts disabled; writing examples and derived personalization can be deleted | Separate accepting a suggestion from saving a fact. A writing profile is optional, inspectable and bounded. |
| [Cotypist privacy](https://cotypist.app/help/privacy) and [compatibility](https://cotypist.app/compatibility) | Context access and insertion require platform integration with compatibility limits | Start with declared supported fields. Recheck the target before insertion. |
| [Granola security](https://www.granola.ai/security) | User-started microphone and computer audio capture without a participant bot; cloud transcription and summarization | Reuse the workflow idea. br0's strictly on-device processing is its own architectural requirement. |
| [Wispr snippets](https://docs.wisprflow.ai/articles/5784437944-create-and-use-snippets) and [live transcript](https://docs.wisprflow.ai/articles/4091106439-The-live-transcript-in-Notetaker) | Reusable expansions and provisional meeting text | Dictionary, saved answers and live segments should have distinct data contracts. |
| [MiniMi memory](https://www.projectminimi.com/memory) | Indexed official material describes local embeddings and memory access through MCP. The current page redirects and its body was not readable in the fetch. | Directional product evidence only. Do not infer MiniMi's private database schema, deletion semantics or fully offline model behavior. |
| [HeyClicky changelog](https://www.heyclicky.com/changelog) | Cursor guidance, notch status, quieter unsolicited output during calls, supported app skills and insertion fallback | Personable, contextual feedback; quiet presentation mode; app-specific adapters with recovery. |
| [Cluely Live Insights](https://docs.cluely.com/feature/liveinsights) | The guide describes private overlays and documents exceptions to invisibility claims | Verify each capture mode. Offer presentation privacy with sensitive-preview suppression as a fallback. Do not market universal anonymity. |
| [Spicetify Aurora](https://github.com/cplus2jules/spicetify-aurora), [Spicy Lyrics](https://github.com/Spikerko/spicy-lyrics), [Thinking Orbs](https://github.com/Jakubantalik/thinking-orbs) | Previously supplied visual references | Artwork motion and orb behavior are aesthetic inputs. Their implementation is not re-audited in this diagram task. |
| [Open-LLM-VTuber](https://github.com/Open-LLM-VTuber/Open-LLM-VTuber) | Previously supplied companion reference | Voice conversation is a later product stage. No claim of adopting or benchmarking this project's runtime here. |

## Public screen-sharing implementations

[OpenCluely's README](https://github.com/TechyCSR/OpenCluely/blob/main/README.md) describes using Electron content protection and lists platform limitations. This is a public alternative; this review did not establish that it contains Cluely's original leaked source.

[Electron's documented content-protection API](https://www.electronjs.org/docs/latest/api/base-window#winsetcontentprotectionenable-macos-windows) maps to native window capture controls. A declared window setting is not evidence that every recorder honors it. br0 is a native Mac app, so this is a mechanism to evaluate against its native implementation, not a reason to introduce Electron. The proposed design retains a per-app sharing test matrix and private-preview suppression.

## Existing product evidence

- [br0 README](../../../README.md): current capability descriptions and operating constraints.
- [Handoff](../../HANDOFF.md): build state and remaining work.
- [November 30 checkpoint](../../learning/2026-11-30.md): latest source changes and validation.
- [Existing product plan](../../BR0-BUILD-PLAN.md): prior reference research.

The target architecture uses native Mac UI, local processing and explicitly scoped inputs. The source-only saved-answer changes described in the checkpoint must not be treated as an installed release. Proposed predictions, new encryption, broad app automation and live diarization are not verified runtime features.

## Design tools used

Diagram Design for the editorial SVG product board and state sheets; Archify for the interactive target architecture. Neither diagram is a reverse-engineered map of competitor internals. No license bypasses, competitor binary modifications, or cloud inference are required by this proposal.
