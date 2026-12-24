# ADR-0078: Persist live slider values on save

- **Status:** Superseded by [ADR-0079](0079-slider-visual-audio-sync.md)
- **Date:** 2026-12-24
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md),
  [ADR-0075](0075-slider-refinements.md), [ROADMAP R-134](../ROADMAP.md)

## Context

ADR-0070 deliberately kept live slider values in extmark state and the hidden
page's `sliderValues` map, never writing to the user's buffer. An operator walk
on 2026-12-24 (SL005 note) rejected that trade-off: after saving and reloading a
pattern, the source still contains the original `slider(...)` value, so the
performance sounds different from what was just played. The operator explicitly
decided: "The saves should be mutating if there is a slider in the buffer
otherwise the live performance would sound wrong."

## Decision

- Register a `BufWritePre` autocmd in `strdl.slider` for `filetype == 'strudel'`.
  On save, rewrite only the first argument of each `slider(...)` call whose
  tracked live value differs from the source initial value.
- Keep the replacement byte-width identical whenever the value fits, preferring
  an exact decimal representation, then a space-padded shorter one, and finally
  a shorthand negative decimal such as `-.2`. This preserves buffer-derived
  `slider_buf_<offset>` ids and the hidden runtime's `sliderValues` keys, so
  subsequent live adjustments still target the right slider without a
  re-evaluation.
- Slider detection, adjustment, text-change refresh and mouse drag still never
  mutate buffer text; only an explicit save writes live values into the source.
- `M.apply_values_to_buffer()` refreshes extmarks after rewriting so the bar
  state matches the saved source.

## Consequences

- Saved `.strudel` files reproduce the live performance when reloaded.
- Normal editing and live adjustment stay non-mutating; the no-buffer-mutation
  guarantee is narrowed to everything except the explicit save hook.
- When a live value cannot be represented in the original byte width (for
  example a much longer decimal), the replacement changes length and
  buffer-derived ids shift; the next evaluation resynchronizes hidden-page ids.
- `tests/unit/slider_spec.lua` covers save-time writing, width preservation,
  unchanged saves and id stability.
