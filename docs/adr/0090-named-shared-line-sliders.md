# ADR-0090: Name shared-line slider bars after their effect

- **Status:** Accepted (2026-12-30, operator decision).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md)
  (editor slider controls), [ADR-0075](0075-slider-refinements.md),
  [ADR-0088](0088-section-hud-and-slider-mouse.md).

## Context

Effect chains with slider variants such as `dub` append several
`slider(...)` calls to one line:
`intro = intro.delay(slider(...)).delayfeedback(slider(...)).room(slider(...))`.
`strdl.slider` renders one EOL virtual-text bar per call, but all bars looked
identical (`[━━━●───] 0.5`), so there was no way to tell which bar controlled
which effect before dragging.

## Options

1. **Leave bars unnamed and rely on source column order.** **Rejected:** the
   operator could not map a bar to its effect on shared lines.
2. **Prefix each bar with its enclosing effect method when the line has more
   than one slider.** Chosen. Single-slider lines keep the existing compact
   bar, and `slider.set` / mouse hit testing stay unchanged.
3. **Add separate HUD rows per slider.** **Rejected:** unnecessary layout for
   an inline control that already lives on the source line.

## Decision and implementation

- `find_slider_calls` in `lua/strdl/slider.lua` resolves the nearest enclosing
  `.method(` for each `slider(...)` by scanning backwards at parenthesis depth
  zero and stores it as `effect` on the descriptor.
- `M.refresh` counts sliders per row and passes `effect` as a name prefix to
  `format_bar` only when that row has more than one slider. The name is stored
  on the tracked entry so `M.set_value` preserves it during live updates.
- `hit_test_bar` widens its hit region to the full named label while keeping
  `bar_col` and `value_from_col` unchanged, so mouse dragging is unaffected.
- Deterministic coverage in `tests/unit/slider_spec.lua` asserts resolved
  effect names, named extmark labels, live-update preservation and named-bar
  mouse hit testing.
