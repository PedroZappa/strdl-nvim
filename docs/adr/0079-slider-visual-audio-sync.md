# ADR-0079: Keep slider source args fixed and sync visual feedback with audio

- **Status:** Accepted
- **Date:** 2026-12-24
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md),
  [ADR-0075](0075-slider-refinements.md),
  [ADR-0078](0078-save-live-slider-values.md)

## Context

ADR-0078 tried to persist live slider values by rewriting `slider()` arguments
in the buffer on `BufWritePre`. An operator walk confirmed that audio kept the
live value, but the visual feedback was not synced and the source arguments
were not supposed to change: "the visual feedback of the slider is not synced
with what is being hear as it should. The values in the args of the slider()
should stay the same".

Investigation found the visual desync in `M.refresh()`: it computed the tracked
live value but then stored the fresh source descriptor, so `TextChanged`,
`StrdlEvalPost` or save-eval reset the extmark bar to the source default while
the hidden runtime's `sliderValues` still held the live value.

## Decision

- Revert the `BufWritePre` source rewrite from ADR-0078. Slider arguments in
  `.strudel` files are never mutated by editing, adjustment or saving.
- Fix `M.refresh()` to reuse the tracked slider descriptor for a stable id,
  updating its range metadata and clamping the preserved live value instead of
  replacing it with the source default. Bar labels therefore stay synced with
  the audible value across `TextChanged`, `StrdlEvalPost` and save-eval.
- Track each slider's source `initial` value separately from its live `value`.
  When `TextChanged` or `StrdlEvalPost` sees an edited initial value, bound or
  step, adopt the new source value for both the bar and `slider.set`, so an
  explicit source edit updates what is heard and seen.
- Hidden-page `restoreSliderValues()` (ADR-0070 amendment) keeps audio and
  widget-capture patterns on the same live value across re-evaluation for
  unchanged slider calls.

## Consequences

- Saved source keeps its authored `slider(...)` defaults; live performance is
  session state shared by the extmark bar, audio and full-window visuals.
- No buffer mutation occurs anywhere in the slider lifecycle, restoring the
  original ADR-0070 guarantee.
- `tests/unit/slider_spec.lua` asserts that saves keep source args while the
  bar and tracked value survive refresh.
