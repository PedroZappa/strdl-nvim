# ADR-0089: Formatted effect-chain picker preview

- **Status:** Accepted (2026-12-30, operator decision).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0088](0088-section-hud-and-slider-mouse.md)
  (section HUD and slider mouse), `docs/EFFECTS_MANUAL.md`.

## Context

The `:StrdlEffect` fuzzy picker rendered its live preview as one long line
(`intro = intro.lpf(slider(...)).gain(slider(...))`). Slider chains exceed the
56-column preview pane, wrap mid-call, and hide the slider argument order
(`value, min, max, step`), making the preview hard to parse before applying.
The operator asked for the preview contents to be formatted for easier parsing.

## Options

1. **Widen or wrap the preview pane.** **Rejected:** wrapping still splits
   nested `slider(...)` calls arbitrarily and does not expose bounds.
2. **Structured, one-call-per-line preview with a slider parameter table.**
   Keep the generated Strudel chain valid across lines, label the target and
   variant, and list each slider's value, range and step on its own aligned
   row. Chosen.
3. **Free-form prose description only.** **Rejected:** loses the exact code
   that will be written to the buffer.

## Decision and implementation

- `lua/strdl/effects.lua` gains pure `M.calls(suffix)` (parenthesis-depth-aware
  suffix splitter producing `{ method, args, slider }` descriptors) and
  `M.format_chain(suffix)` (one indented `.method(args)` per line). The
  indented chain is valid multi-line Strudel/JavaScript syntax.
- `lua/strdl/effects_apply.lua`'s `M.preview` returns a labelled header
  (`<name>[*]  <title>`, `target: <var>  variant: <mode>`, `result:`), the
  assignment line `var = var`, the formatted call lines, and for slider
  variants an aligned `sliders (value   min..max   step)` table. Toggle-off
  and clear previews stay compact. Buffer text is never mutated.
- Deterministic coverage in `tests/unit/effects_spec.lua` asserts parsed
  slider descriptors, exact call lines, parameter table contents and
  toggle-off/clear previews; the opt-in `make effects-wizard` FX010 case
  checks the human-visible formatting.
