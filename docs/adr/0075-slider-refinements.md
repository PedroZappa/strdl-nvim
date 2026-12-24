# ADR-0075: Slider text refresh, nearest-column selection and opt-in mouse drag

- **Status:** Accepted
- **Date:** 2026-12-24
- **Relates to:** [ADR-0024](0024-editor-decorations.md),
  [ADR-0070](0070-editor-slider-controls.md), [ROADMAP R-134](../ROADMAP.md)

## Context

ADR-0070 introduced editor-side live `slider()` controls via virtual-text
extmarks and additive `slider.set` control. Three limitations remained:

- Extmarks refreshed only on `StrdlEvalPost`, so editing a slider call left a
  stale bar until the next evaluation.
- `M.adjust()` picked the first tracked slider on the cursor row via unordered
  `pairs()`, which was ambiguous when several sliders shared a line.
- Mouse dragging was deferred.

## Decision

- **Text-change refresh:** `M.setup()` now installs `TextChanged`,
  `TextChangedI` and `FileType` autocmds in the `strdl_slider` augroup,
  filtered to `filetype == 'strudel'`, alongside `StrdlEvalPost`. Buffer text
  is never modified; `find_slider_calls()` remains capped at 32 sliders.
- **Nearest column:** `M.adjust()` and `M.hit_test()` select the slider on the
  cursor row with the smallest `math.abs(col - slider.col)` distance, breaking
  ties to the leftmost column so behavior is independent of `pairs()` order.
- **Opt-in mouse dragging:** `visual.slider.mouse = false` by default. When
  enabled, `M.mouse_down/drag/release` map `<LeftMouse>`, `<LeftDrag>` and
  `<LeftRelease>` in slider buffers: a hit maps the 0-based column across 10
  cells (`BAR_WIDTH`) to `[min, max]`, quantized to `step`; clicks outside a
  slider feed the built-in mouse key with `'n!'` (no remap), preserving normal
  cursor placement and selection. Dragging never edits buffer text, and
  `M.set_value()` rejects non-finite numbers before calling `slider.set`, so
  runtime validation is unchanged.
- `M.set_value()` is the single bounded update path for keyboard, mouse and
  API-driven slider changes.
- The opt-in wizard case SL011 launches its isolated dev session with
  `STRDL_SESSION_SLIDER_MOUSE=1` (`scripts/dev-session.sh`), so mouse support
  is enabled only for that case without changing the plugin default.

## Consequences

- Extmarks stay synchronized with live editing without evaluation, and
  multi-slider lines have deterministic keyboard and mouse targeting.
- Mouse interception is strictly opt-in; default mouse behavior is untouched.
- New deterministic specs cover text refresh, nearest-column/tie-breaking,
  non-finite rejection and mouse drag; `docs/SLIDER_MANUAL.md` adds three
  opt-in wizard cases (SL009–SL011).

## Alternatives considered

- **Always intercept `<LeftMouse>`:** rejected; would override normal editing
  gestures for all Strudel buffers.
- **Quantize drag by arbitrary pixels:** rejected; column-based mapping stays
  independent of font size and terminal cell geometry.

## Amendment (2026-12-24)

Operator walk SL011 showed that mapping `<LeftMouse>`/`<LeftDrag>` from
`slider.col` put the hit region inside the `slider(...)` call text instead of
the rendered virtual-text bar. `M.refresh()` now records each bar's EOL display
column (`bar_col`), `M.hit_test_bar()` hits that visual bar, and
`value_from_col()` maps `[bar_col, bar_col + BAR_WIDTH]` to `[min, max]`.
Clicks elsewhere pass through to native mouse behavior. A follow-up operator
run showed `getmousepos().column` stays on the last real buffer character when
the pointer is over EOL virtual text, so mouse coordinates are resolved from
`screencol` relative to `screenpos(win, line, 1).col`; dragging across the bar
now tracks the pointer instead of sticking at the minimum.
