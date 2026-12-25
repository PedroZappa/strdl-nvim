# ADR-0074: `_print` log bridge and `markcss` exclusion

- **Status:** Accepted (amends ADR-0033 R-93 and ADR-0039)
- **Date:** 2026-12-24
- **Relates to:** [ADR-0033](0033-inline-visual-parity-contract.md),
  [ADR-0039](0039-offline-strudel-reference-data.md),
  [ADR-0041](0041-image-only-inline-visuals.md), [ROADMAP R-132](../ROADMAP.md)

## Context

`@strudel/repl@1.4.0` registers seven `_`-prefixed widgets, including `_print`,
and `markcss` in its CodeMirror extension. ADR-0041 restricts visuals to
image-only `@strudel/draw` canvas frames placed through `vim.ui.img`; text
canvas renderers and managed windows are excluded. The console drawer and
preset browser are `strudel.cc` website UI, not part of the pinned packages.

Inspecting the pinned source showed two separable paths:

- `Pattern#print` (`@strudel/draw/dist/index.mjs:649-665`): without `el`, it
  calls `@strudel/pattern`'s `logger`, which logs
  `%c[print(line:N)] ...` to `console.log`; with `el`, it appends bounded text
  lines via `et()` to a DOM-like sink. Both can be routed into the existing
  bounded `:StrdlLogs` structured log bridge without any window or canvas.
- `markcss` (`@strudel/repl/dist/index-BLT7Ytir.js:33244`): injects an
  arbitrary CSS string into a CodeMirror decoration `style` attribute. There
  is no portable CSS-to-Neovim-extmark translation, and parsing arbitrary CSS
  would introduce a new highlight/parsing surface for no upstream fidelity
  gain; `strdl.nvim` already highlights sounding tokens via
  `strdl.visual.source_highlight`.

## Decision

- **Approve `print` / `_print` → `:StrdlLogs`:**
  `runtime-helper/public/print-sink.mjs` normalizes the `%c` logger prefix and
  emulates the minimal DOM-shaped sink
  expected by upstream `et()`, capped at 500 emitted lines per `maxLines`
  setting and 512 characters per line; the hidden page also bounds console-path
  `print()` emissions to 500 per evaluation.
  The hidden page routes both paths as bounded `strudel.log` entries with
  `data.code = 'strdl_print'`; `_print` gets a bounded per-call `widget_key`.
  The existing console listener remains unchanged for non-print lines.
- **Include `print` in the offline reference dataset**
  (`scripts/build-reference.mjs`) with a description stating the `:StrdlLogs`
  bridge; `markcss` stays excluded
  by package scope.
- **Decline `markcss` parity** and keep the image-only visual allowlist
  (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`,
  plus plugin-specific `_animate`). `_print` produces no image frames and is
  not added to `GRAPHIC_METHODS`.
- Upstream's `logger` deduplicates identical messages within 250 ms; this
  behavior is preserved as documented upstream behavior.

## Consequences

- Users can write `print()` or `_print(...)` and read bounded event values in
  `:StrdlLogs` with the `strdl_print` code, no managed window, and no text
  canvas renderer (preserving ADR-0041).
- No new dependencies, protocol methods or config keys are introduced.
- `markcss` and the website-only console drawer / preset browser remain
  documented exclusions.

## Alternatives considered

- **Keep both exclusions (ADR-0039 unchanged):** rejected by operator;
  `_print` is a small, useful debug bridge.
- **Translate `markcss` into a whitelisted Neovim extmark style:** rejected;
  partial fidelity with a new arbitrary-CSS parsing and highlight surface.
