# ADR-0096: Dedicated slider colours per vetted mixer effect bus

- **Status:** Accepted (2026-12-30, operator request); colour categories
  amended by [ADR-0097](0097-gain-warm-and-purple-distortion-colors.md).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md)
  (editor slider controls), [ADR-0090](0090-named-shared-line-sliders.md)
  (named shared-line bars), [ADR-0094](0094-mixer-presets-and-buses.md)
  (global mixer presets), [ADR-0095](0095-mixer-slider-layout-and-toggle.md)
  (aligned virtual slider rows).

## Context

Mixer bus chains render one `slider(...)` bar per vetted effect parameter, and
each instrument send stem renders a send-level bar. All of them used the single
`StrdlSlider` highlight. Aligned virtual rows drop effect-name prefixes
(ADR-0095), so with several added buses (`dub`, `space`, `warm`, `acid`) the
bars gave no at-a-glance indication of which effect bus they controlled.

## Options

1. **Hardcode an RGB palette per effect.** **Rejected:** the plugin's `Strdl*`
   UI groups link to standard Neovim groups so they follow the active
   colorscheme, and hardcoded colours would clash with user themes.
2. **Add effect names to every bar label.** **Rejected:** aligned virtual rows
   are padded to source columns (ADR-0095); extra prefixes would collide or
   push bars off screen.
3. **Define one theme-linked `StrdlSlider<Effect>` group per vetted effect and
   use it for that bus's chain bars and send-stem bars.** Chosen. Users can
   override any single group with `:highlight StrdlSliderDub ...`.

## Decision and implementation

- `lua/strdl/effects.lua` owns a distinct core highlight link for each of the
  nine vetted chains: `acid` → `DiagnosticError`, `dub` → `DiagnosticInfo`,
  `lofi` → `DiagnosticHint`, `panned` → `Type`, `pluck` → `DiagnosticOk`,
  `pulse` → `PreProc`, `space` → `Special`, `tape` → `Function`, `warm` →
  `DiagnosticWarn`. `effects.slider_highlights()` publishes the group specs and
  `effects.highlight(name)` resolves `StrdlSlider<Effect>`, falling back to
  `StrdlSlider` for unknown or nil names.
- `lua/strdl/highlights.lua` registers `StrdlSlider` and every per-effect group
  in `M.GROUPS` as `default = true` theme links. `lua/strdl/slider.lua` calls
  `highlights.ensure()` in `setup` instead of defining `StrdlSlider` directly,
  so user and colorscheme definitions take precedence.
- `lua/strdl/mixer.lua` exposes `bus_effects(lines)` mapping numeric bus ids in
  the active mixer block to vetted effect names; `mixer_virtual.lua` and
  `slider.lua` share it rather than duplicating the scan.
- `lua/strdl/slider.lua` resolves each row's highlight from its mixer bus
  context: `s("bus").n(id)` chain bars use that bus's effect, and
  `<instrument>.bus(id).busgain(...)` send bars use the effect of the bus they
  feed. Dry stems and sliders outside a mixer block keep `StrdlSlider`.
  Live `set_value` updates keep the group so adjustments do not flash back to
  the default colour.

## Consequences

- Each effect bus type is identifiable by bar colour across both bus chains and
  send stems, including buses added later with `:StrdlMixerBus`.
- Colours follow the active colorscheme; schemes where two core groups share a
  hue can be disambiguated with `:highlight StrdlSlider<Effect>`.
- Non-mixer slider lines and non-bus dry stems are visually unchanged.
