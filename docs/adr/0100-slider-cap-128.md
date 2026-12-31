# ADR-0100: Raise the live slider cap from 32 to 128

- **Status:** Accepted (2026-12-31, operator approval after full project audit).
- **Date:** 2026-12-31
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md),
  [ADR-0075](0075-slider-refinements.md),
  [ADR-0098](0098-mixer-bus-cap-16.md),
  [ADR-0099](0099-default-slider-presets.md).

## Context

ADR-0075 capped `find_slider_calls()` at 32 sliders, matched by
`MAX_SLIDERS = 32` in `runtime-helper/public/slider-options.mjs`. After
ADR-0098 raised `MAX_BUSES = 16` and ADR-0099 defaulted mixer and effect
presets to sliders, a sixteen-bus mixer with eight instruments produces 116
slider calls; calls beyond 32 received no editor bars and were not rewritten
to `sliderWithID`, so live tuning silently stopped after the third added bus.

## Options

1. **Raise both editor and runtime caps to 128.** Chosen: covers the worst-case
   generated mixer (`MAX_BUSES * MAX_INSTRUMENTS` sends plus dry and chain
   sliders) with a bounded extmark and rewrite cost.
2. **Keep the 32-slider cap and bound mixer slider generation.** Rejected:
   forces silent fallback to static stems in large default-slider mixers.
3. **Remove the cap.** Rejected: unbounded extmarks and widget rewrites.

## Decision and implementation

- `lua/strdl/slider.lua`: `MAX_SLIDERS = 128`.
- `runtime-helper/public/slider-options.mjs`: `MAX_SLIDERS = 128`.
- Regression specs prove 40 runtime calls are all tracked and a 116-slider
  sixteen-bus mixer tracks every call with live `set_value` past index 32;
  excessive input is still bounded at 128.
- ADR-0075's 32-slider cap clause is superseded by this decision.

## Consequences

- Default-slider mixers up to sixteen buses keep every send, dry stem and bus
  chain slider live in both the editor and the hidden page.
- Extmark and rewrite work grows with slider count, bounded at 128; advisory
  benchmarks and the 16-bus apply timing remain the performance baseline.
