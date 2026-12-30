# ADR-0091: Dot-aligned slider drag coordinates

- **Status:** Accepted (2026-12-30, operator decision).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0075](0075-slider-refinements.md) (slider mouse drag),
  [ADR-0090](0090-named-shared-line-sliders.md) (named shared-line bars).

## Context

Mouse dragging used `bar_col` as the start of the whole virtual-text label
(`[━━━●───] 0.5`, optionally prefixed by `gain ` or `lpf ` on shared lines)
and mapped `(col - bar_col) / BAR_WIDTH` to the value. The dot is drawn at
`prefix + '[' + filled` cells from the label start, so clicking the dot set a
value one cell (or, with a named prefix, several cells) higher than the one
the dot represented. The operator reported the drag offset by a few characters
from the dot's placement.

## Options

1. **Compensate with a heuristic fudge factor.** **Rejected:** would break as
   soon as effect names change length.
2. **Track the true first bar cell.** Store `label_col` for the hit region and
   `bar_col = label_col + display_width(prefix) + 1` (skipping the name prefix
   and the opening bracket) for value mapping. Chosen.
3. **Remove the `●` glyph and use only the filled bar.** **Rejected:** loses
   the precise cell the user aims at.

## Decision and implementation

- `lua/strdl/slider.lua` computes `bar_prefix(name)` once and uses it in both
  `format_bar` and `M.refresh`, where `label_col` marks the start of the
  virtual-text label and `bar_col` marks the first bar cell after the prefix
  and `'['`.
- `value_from_col` and `mouse_down` / `mouse_drag` use `bar_col`, so clicking
  the dot at `bar_col + floor(ratio * BAR_WIDTH + 0.5)` reproduces the exact
  displayed value. `hit_test_bar` uses `label_col` for the lower hit bound and
  `bar_col + BAR_WIDTH + 3` for the upper bound, so clicks on the prefix and
  bracket still hit the intended bar.
- Deterministic coverage in `tests/unit/slider_spec.lua` walks all eleven dot
  cells for both single-slider and named shared-line bars and asserts that
  clicking each rendered dot reproduces its value.
