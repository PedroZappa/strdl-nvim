# ADR-0045: Current-note source highlight as an editor decoration

- **Status:** Accepted
- **Date:** 2026-12-11
- **Relates to:** [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0042](0042-layered-visualization-engine.md)
- **Amended by:** [ADR-0046](0046-filled-source-highlight.md) replaces the
  underline+bold presentation with a filled background; filtering, ranges, and
  lifecycle are unchanged.

## Context

The pinned Strudel REPL highlights the mini-notation token that is currently
sounding:
`runtime-helper/public/vendor/@strudel/repl/dist/index-1NNF4L0p.js:38270-38330`
keys `miniLocations` by `start:end`, keeps the active hap with the smallest
`whole.begin`, and adds a CodeMirror mark with
`outline: solid 2px <hap.value.color ?? var(--foreground)>`, overridable by
`.markcss()`. The `@strudel/draw` painter marks the sounding note the same way:
`strokeActive = 1`, `fillActive = 0` (`draw/dist/index.mjs:408-440`).

Our helper already emits precise per-token `source_range` values and an
`active` flag. A probe with `note("c4 e4 g4 b4")` returned ranges `6..8`,
`9..11`, `12..14` with exactly one `active: true` event per batch.

The existing `strdl.visualization.editor` bridge consumed those events but
highlighted every event in the four-cycle window, snapped each token range to
the whole quoted string, and used a static `Search` -linked fill. It was also
gated by `editor.enable = true`, which is false by default, so the feature was
effectively unavailable.

ADR-0041 removed ASCII/native pattern rendering and visual windows. A source
range decoration is not a pattern renderer or a visual widget: it changes no
buffer text, opens no window, and has no image backend. It is an editor
decoration layered on the source, so it does not contradict that decision.

## Decision

- `visual.source_highlight` is a standalone config section with `enable = true`
  by default (together with the existing `visual.enable` gate). It works
  without `editor.enable`, using `strdl.editor.decorations` directly plus the
  shared `source_map`.
- `lua/strdl/visual/source_highlight.lua` filters `pattern_events` to
  `active == true`, uses the exact mapped `source_range` instead of snapping to
  a whole quoted span, deduplicates per token, and chooses the earliest onset
  per token (the REPL's smallest-`whole.begin` rule).
- The sounding token is underlined in bold, with the underline colour taken
  from the hap's `color`. Haps without a colour use a default
  `StrdlVisualSource`
  group. Colour groups are bounded and validated; invalid values fall back.
  The outline is an approximation: Neovim extmarks have no CSS border.
- The canvas path leaves `fillActive` at the pinned painter default (`false`),
  so the sounding note is stroked and inactive notes are filled, matching the
  REPL default.
- `:StrdlVisual on|off|toggle` enables and disables the source highlight along
  with the inline image bridges. Stop, disconnect, `VimLeavePre`, and an
  unresolved source anchor clear the decorations rather than guessing.
- `.markcss()` overrides and a configurable fill style are out of scope for
  this decision.

## Consequences

- The current note is highlighted in the editor by default once visuals are
  enabled, even when the Editor Engine remains off.
- Highlight fidelity is exact for *which token*, *when*, and *in what colour*;
  the 2px outline itself is represented as underline + bold. Users wanting a
  different colour scheme can override `StrdlVisualSource` and the generated
  per-colour groups.
- The helper now emits active non-onset haps as well as onsets, bounded by a
  four-cycle event cap, so sustained notes stay highlighted after their onset
  leaves the query window. The cap was 64 when this decision was accepted; on
  2026-12-16 it was raised to 256 events (64 notes per cycle) so long note
  patterns get marks on every token. The bounded-window principle is unchanged.
  On the same date the active-token rule was widened: a hap whose onset happened
  since the previous `pattern_events` poll is also highlighted, so notes shorter
  than the 12 fps poll interval still get a frame. A fast pattern may therefore
  show two adjacent tokens briefly instead of exactly one. That overlap was
  then removed on the editor side: timed batches cache all onsets and resolve
  one token from the batch phase at 30 fps (`visual.source_highlight.fps`).
  The page's `active` hint remains additive for other consumers.
- Helper source locations for multi-line buffers refer to the generated
  `stack(...)` program. `runtime-helper/public/source-offset-map.mjs` translates
  them back to original buffer offsets before events are emitted; without it the
  editor maps them into comment lines or the wrong columns.
- `pattern_events` arrive in Neovim's fast event context, where buffer lookups
  are forbidden. Both source bridges defer ingestion to the main loop via
  `vim.schedule`. `setup()` must also install `source_map` 's `StrdlEvalPre`
  listener; otherwise no anchor exists and no decoration is ever applied.
- The source highlight inherits the visual stream's fps (12 by default), so it
  can lag audible onset by up to ~83 ms. Changing fps needs a measurement, not
  an intuition (ADR-0028).
- The old `strdl.visualization.editor` bridge remains for Editor Engine users;
  it is unchanged and may decorate whole mini strings at the same time. Both
  use separate decoration providers, so neither clears the other.

## Alternatives considered

- **Enable the Editor Engine by default:** rejected because it activates
  unrelated providers and changes editor behavior well beyond visuals.
- **Keep the `editor.enable` gate:** rejected because the user asked for REPL
  parity by default and `:StrdlVisual on` alone could not activate it.
- **Render the outline into the inline image:** rejected because that would
  couple source text to screen coordinates and image placement; extmarks are
  the correct surface for source decorations.
- **Fill highlight (`bg`) instead of underline:** rejected in this decision
  because the REPL deliberately uses an outline to keep the token readable;
  revisited in [ADR-0046](0046-filled-source-highlight.md) at the user's
  request.
