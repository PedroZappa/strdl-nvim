# ADR-0034: Feasibility of animated `_scope` and `_spectrum` inline widgets

- **Status:** Accepted (2026-12-08) — Option A, native downsampled analyser text
  rendering; no new dependency.
- **Date:** 2026-12-08
- **Decision needed:** whether to add a downsampled analyser feed and render
  coarse native text graphics for `_scope` / `_spectrum`, or to keep them as a
  documented parity boundary. This ADR does **not** authorise an image-backed
  inline mode or a new dependency.

## Context

ADR-0033 accepts the six Strudel REPL inline graphics methods and sets native
text as the parity baseline. Four of them (`_pianoroll`, `_punchcard`,
`_spiral`, `_pitchwheel`) are driven by hap time/value data and now have native
animated approximations (`docs/archive/plans/INLINE_ANIMATION_PLAN.md`,
R-42/R-52). The
remaining two are fundamentally different:

- `_scope` (time-domain oscilloscope) reads
  `getFloatTimeDomainData(Float32Array)`
  from an analyser on every animation frame, optionally aligns to a zero
  crossing (`trigger`), and colours by the first visible hap
  (`runtime-helper/public/vendor/@strudel/web/dist/index.mjs:8372-8379,
  9793-9857`). Without an analyser it draws a flat line.
- `_spectrum` reads `getFloatFrequencyData`, shifts the previous `ImageData`
  left by `speed` pixels each frame, and draws dB-normalised bars with sticky
  colour (`web/dist/index.mjs:9862-9890`). Without an analyser it draws nothing.

Neither can be derived from `pattern_events`: the helper currently exports
only event metadata (onset, duration, value, note, velocity, active, color,
source range, tags) and `visual_status`; there is no sample array or frame
history. The inline layout explicitly rejects PNG frames and opens no window,
and Neovim virtual lines cannot host pixels.

## Options considered

### A. Native downsampled analyser text graphics (recommended)

Add bounded, optional `analyser` samples to `strdl/1` as an additive field:
`{ type: 'time'|'frequency', samples: number[], max, min, seq, session }`.
Cap sample count (e.g. 64) and rate (e.g. 12 Hz), redact all composition text,
and emit only when audio consent is granted and an analyser exists. Render
`_scope` as an ASCII/braille waveform and `_spectrum` as coarse frequency bars
with a bounded virtual-line height. No new dependency, no image backend, and
graceful flat-line/no-output behavior when analyser data is absent.

Trade-off: quantised and lower fidelity than Strudel's per-frame canvas; the
waterfall history is approximate because only a bounded sample window is kept.

### B. `vim.ui.img` inline placement

Neovim 0.13+ offers experimental `vim.ui.img` with PNG/Kitty support. It could
place a real canvas frame inline, but it is experimental, backend-dependent,
unavailable on 0.11/0.12, and would require the helper to export analyser
frames rather than event data. It also breaks the "no dependency, terminal
first" contract and is explicitly deferred by ADR-0009/ADR-0033.

### C. image.nvim or external graphics protocols

Third-party plugin/protocol dependency, inconsistent terminal support, extra
licensing and compatibility review, and no guarantee of inline placement in a
composition buffer. Not justified for two visual methods.

### D. Documented parity boundary

Keep `_scope` / `_spectrum` detected and labelled but non-animated, and state
plainly that analyser-driven visuals are out of scope. Zero new data contract
or dependency, but leaves two of six REPL methods without animation.

## Decision

Choose **Option A**: add a bounded additive analyser sample feed and implement
coarse native text rendering for `_scope` and `_spectrum` (R-53). Retain
**Option D** as the fallback if the analyser feed cannot be added without a
protocol-version bump or without audio consent. Do **not** implement Options B
or C without a separate ADR and explicit dependency approval.

Constraints for R-53:

- `strdl/1` version stays unchanged; older clients ignore the new field.
- Samples are numeric only, bounded in count and rate, and never include
  composition text, base64 payloads, or telemetry.
- Analyser data is emitted only for a session with granted audio consent.
- `visual.accessible.reduce_motion` freezes the sweep; text-only terminals and
  missing analyser data produce a stable flat/empty frame, never an error.
- Rendering uses the existing inline extmark/virtual-line renderer and the
  `visual.inline.max_lines` cap.

## Consequences

- Two more REPL graphics methods become animated with no new dependency.
- Helper and Lua contracts gain a small, strictly bounded optional field.
- Native fidelity is approximate; docs must say so (ADR-0033 documentation
  rule). Pixel-accurate scope/spectrum remains an explicit non-goal.
- If rejected, R-53 is closed as a documented parity boundary and no analyser
  data is added.

## Related decisions

- [ADR-0009](0009-in-neovim-visual-pipeline.md) — visual pipeline baseline.
- [ADR-0013](0013-versioned-helper-protocol.md) — `strdl/1` envelopes.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) —
  layouts, cleanup, accessibility.
- [ADR-0026](0026-privacy-and-security-boundaries.md) — consent and privacy.
- [ADR-0028](0028-visual-performance-and-export-decisions.md) — advisory
  budgets.
- [ADR-0033](0033-inline-visual-parity-contract.md) — inline parity contract.
- [`../INLINE_ANIMATION_PLAN.md`](../archive/plans/INLINE_ANIMATION_PLAN.md) —
  Step 6 / R-53.
