# ADR-0097: Warm gain bars and purple distortion/modulation buses

- **Status:** Accepted (2026-12-30, operator request).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0096](0096-mixer-bus-slider-colors.md)
  (dedicated slider colours per vetted mixer effect bus).

## Context

ADR-0096 gave each of the nine vetted effect chains a distinct theme-linked
core highlight link. Under the operator's Dracula colorscheme, the default
`StrdlSlider` (`Special`) and the `space` bus (`Special`) shared a green hue,
so mixer dry-stem `.gain(slider(...))` bars were indistinguishable from the
reverb bus. Distortion and modulation buses (`acid`, `lofi`, `pulse`, `tape`)
also drew unrelated hues (red, cyan, yellow) instead of a recognisable purple
family. The operator requested warm gain bars and purple for distortion and
modulation effects.

## Options

1. **Hardcode purple and warm RGB values on the slider groups.** **Rejected:**
   ADR-0096 and `lua/strdl/highlights.lua` keep every `Strdl*` UI group
   theme-linked with no fixed foreground or background.
2. **Add effect-name prefixes to every bar.** **Rejected:** ADR-0095 aligns
   virtual rows to parent method columns; extra prefixes would collide.
3. **Group the existing theme-linked `StrdlSlider<Effect>` links by sonic
   category and resolve dry-stem gain bars to `StrdlSliderWarm`.** Chosen.
   Distortion and modulation chains share `Statement` (purple in Dracula) and
   dry-stem gain bars share `DiagnosticWarn` with `warm`; the remaining
   categories stay distinct and users can still override any single group.

## Decision and implementation

- `lua/strdl/effects.lua` publishes `M.PURPLE_LINK = 'Statement'` and
  `M.PURPLE_EFFECTS` (`acid`, `lofi`, `pulse`, `tape`). Those four entries in
  `SLIDER_LINKS` use `M.PURPLE_LINK`; `warm` keeps `DiagnosticWarn` and the
  other four chains keep their ADR-0096 links.
- `lua/strdl/slider.lua` resolves mixer dry-stem `.gain(...)` bars to
  `effects.highlight('warm')` (`StrdlSliderWarm`), matching the warm bus
  colour. Bus chain bars, send-stem bars and live `set_value` updates keep
  their existing group resolution.
- `tests/unit/highlights_spec.lua` asserts the categorical colour contract
  (purple category shares `Statement`, other links stay distinct and no other
  category collides with purple). `tests/unit/slider_spec.lua` asserts dry
  stems use `StrdlSliderWarm` and a `tape` bus uses `StrdlSliderTape` linked
  to `M.PURPLE_LINK`. `scripts/mixer-wizard.mjs` MX009 checks the visible
  gain and purple tape colours.

## Consequences

- Gain bars are visually tied to the warm bus; distortion and modulation
  buses are visually tied to one purple family, including their send stems.
- Colours still follow the active colorscheme, so `Statement` is purple in
  Dracula but another theme's `Statement` hue may differ; users can override
  any `StrdlSlider<Effect>` group with `:highlight`.
- Distinctness is now per category rather than per individual chain within the
  purple category; within purple, bars remain identifiable by the effect-name
  virtual-text prefix on shared lines (ADR-0090).
