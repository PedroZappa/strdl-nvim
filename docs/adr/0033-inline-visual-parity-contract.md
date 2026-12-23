# ADR-0033: Inline visual parity contract (native-text first)

- **Status:** Accepted
- **Date:** 2026-12-08
- **Implementation:** Historical and superseded by
  [ADR-0041](0041-image-only-inline-visuals.md). The `visual.layout` /
  `visual.eval_inline` keys and the native-text renderer described here no
  longer exist; inline graphics are now real `@strudel/draw` canvas PNG frames
  placed by `vim.ui.img` under [ADR-0044](0044-native-image-backend.md). The
  parity goals below remain useful as a description of what the inline widgets
  depict.

## Verified inline graphics methods

At the `1.2.x` pin the vendored Strudel REPL bundle registered six inline
graphics widget methods
(`runtime-helper/public/vendor/@strudel/repl/dist/index-1NNF4L0p.js:46347-46387`).
The pinned `@strudel/repl@1.4.0` adds a seventh registered widget, `_print`
(`dist/index-BLT7Ytir.js:42078-42082`), so the current upstream count is seven:

`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`,
`_print` (text/debug; excluded from the graphics allowlist)

They are chained Pattern methods (`note("c4 e4")._pianoroll({ cycles: 4 })`).
The REPL transpiler detects these `CallExpression` callee names and gives each
occurrence its own widget id (`index-1NNF4L0p.js:14070-14090`). `_print`
(1.4.0+) is a text widget, not graphics; `wordfall` is a non-inline draw view;
`slider` is a control widget now implemented editor-side (ADR-0070);
`.color()`, `.label()`, `.s()`, and `.note()` do not render graphics. The
plugin's inline renderer therefore uses the six graphics methods as its
allowlist and renders nothing for other code (R-132 tracks `_print` parity).

## Context

`visual.layout = 'inline'` renders a code-derived text widget as virtual lines
below the evaluated line (`lua/strdl/visual/inline.lua`). It opens no window and
never changes the composition buffer. User docs currently call it "the Neovim
equivalent" of Strudel's `_pianoroll()` / `_punchcard()` widgets, which
overstates
what exists: there is no widget-call detection, no option parsing, no playhead,
no color mapping, and no active-step highlighting. The helper's normalized
`pattern_events` carry `onset`, `duration`, `value`, `note`, `velocity`, and
`label` only — no per-event source span, active-hap identity, widget id, or
color.

The next-release work (R-39–R-44) needs a written boundary before code changes
so that documentation does not promise pixel parity and so that each increment
has a testable target.

## Decision

1. **Native text is the parity baseline and now the default.** The inline
   target is the native `steps`, `pianoroll`, and `punchcard` views rendered as
   virtual lines with extmarks and highlights. `visual.layout` defaults to
   `inline` and evaluation posts code-derived inline widgets by default;
   an explicit image source still gets a window. Output stays terminal- and
   colorscheme-friendly, bounded by `visual.inline.max_lines`, and never
   mutates the source buffer.
2. **Target behaviors** (none claimed implemented by this ADR):
   - active mini-notation step highlighting driven by playback;
   - detection of inline widget calls (`_pianoroll()`, `_punchcard()`, and
     equivalents) and their option literals (`cycles`, `playhead`, `vertical`,
     `labels`, `flip*`, colors) using the pinned ABI 15 parser node/range
     helpers — no new Tree-sitter query files;
   - multiple widgets anchored to one evaluated block, each mapped to a source
     range without editing buffer lines;
   - playhead position, `.color()` mapping to native highlights, labels, and
     per-widget options;
   - additive `pattern_events` fields (color, active-hap identity, source
     range, widget id/type, options, playhead) under the existing `strdl/1`
     envelope; older clients ignore unknown fields.
3. **Explicit non-goals:** canvas/WebGL pixel fidelity, image-backed inline
   widgets (R-43 stays deferred), a visible browser, network fetches,
   unbounded widget height, and any new protocol version without a separate
   ADR proving it necessary.
4. **Source mapping boundary:** until R-40/R-41 provide per-event ranges,
   active highlighting uses the shared `source_map` eval anchor and decorates
   a bounded range approximation. No per-event source mapping is claimed.
5. **Documentation rule:** separate *current behavior* from *target behavior*
   in `SPEC.md`, `doc/strdl.txt`, `README.md`, and `docs/USER_MANUAL.md`.
   Phrases such as "equivalent" or "full parity" must not describe what the
   code currently does.
6. **Acceptance corpus:** at least six representative patterns with expected
   inline states live under `tests/fixtures/inline/` so R-41/R-42 can drive
   deterministic tests from a fixed contract.

## Consequences

- User-facing docs are corrected now; future increments can claim only what
  their own exit criteria verify.
- R-40 adds optional fields without a protocol bump; R-41 detects syntax-only
  widget calls; R-42 renders them; R-43 decides on image-backed mode; R-44
  gates the release.
- No new dependency, browser window, or visible renderer is introduced by the
  contract itself.
- ADR-0009 and ADR-0016 remain authoritative for visual sources, windows,
  accessibility, and cleanup; this ADR only narrows the inline layout.

## Alternatives considered

- **Claim parity with the existing text approximation:** rejected because the
  missing widget detection, playhead, colors, and multiple anchors make the
  claim false.
- **Embed canvas/WebGL pixels in virtual lines:** rejected because Neovim
  virtual lines cannot host pixels; R-43 records the feasibility decision.
- **Give each event an exact source span immediately:** rejected because the
  helper payload lacks it; R-40/R-41 are prerequisites.
- **Bump the `strdl/1` protocol version for additive fields:** rejected unless
  a later ADR shows unknown-field tolerance is insufficient.

## Related decisions

- [ADR-0009](0009-in-neovim-visual-pipeline.md) — visual pipeline baseline.
- [ADR-0013](0013-versioned-helper-protocol.md) — `strdl/1` envelopes.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) —
  layouts, cleanup, accessibility.
- [ADR-0032](0032-strdl-editor-engine.md) — editor decoration infrastructure.
- [`../ROADMAP.md`](../ROADMAP.md) — R-39–R-44 and R-51–R-53.
- [`../INLINE_ANIMATION_PLAN.md`](../archive/plans/INLINE_ANIMATION_PLAN.md) —
  per-method
  animation inventory and step-by-step implementation order.
- [`../INLINE_LOOK_PARITY_PLAN.md`](../archive/plans/INLINE_LOOK_PARITY_PLAN.md)
  — pinned-REPL
  look contract, reuse options, and the staged look-parity plan.
