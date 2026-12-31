# ADR-0099: Default mixer and effect presets to sliders

- **Status:** Accepted (2026-12-30, operator request).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md),
  [ADR-0094](0094-mixer-presets-and-buses.md),
  [ADR-0095](0095-mixer-slider-layout-and-toggle.md),
  [ADR-0098](0098-mixer-bus-cap-16.md).

## Context

`:StrdlEffect` already defaulted to `sliders` at the command layer, but
`strdl.effects_apply.apply` / `preview` and `strdl.mixer.generate` defaulted
to static numeric chains when no variant was supplied. Generated scaffolds
therefore embedded a static `studio` mixer while interactive commands offered
live slider bars. Operators had to append `sliders` to `:StrdlMixer` to get
the same live controls.

## Options

1. **Default both mixer and effect application to `sliders`; keep `static`
   explicit.** Chosen: one consistent default across commands, Lua API and
   generated scaffolds, with an explicit opt-out.
2. **Default only `:StrdlMixer` to sliders.** **Rejected:** leaves API effect
   presets and command behaviour inconsistent.
3. **Add a config option for the default variant.** **Rejected:** unnecessary
   surface when `static` is already available per invocation.

## Decision and implementation

- `lua/strdl/mixer.lua`: `M.DEFAULT_VARIANT = 'sliders'`. `build_block`
  resolves stems with `variant or M.DEFAULT_VARIANT` and bus chains with
  `variant or bus.variant or M.DEFAULT_VARIANT`, so an explicit variant wins
  over per-bus JSON variants, and unspecified presets render sliders.
- `lua/strdl/effects_apply.lua`: `M.apply` and `M.preview` treat
  `use_sliders == nil` as true; `false` (or `:StrdlEffect ... static`) keeps
  fixed values. `lua/strdl/commands.lua` reports `, sliders` whenever the
  rendered variant is not static.
- `scaffold.generate` inherits the sliders default, so generated templates
  and the 15 committed `tests/fixtures/scaffold/*.strudel` fixtures embed the
  sliders `studio` mixer; wizard `SCAFFOLD_LINES` and expected steps match.
- The opt-in `make mixer-wizard` and `make effects-wizard` catalogs gain
  default-slider cases (`MX010-default-sliders`, `MX011-default-json-sliders`
  and `FX016-default-slider-variant`) covering the no-variant default, the
  explicit `static` opt-out and per-bus JSON variant precedence.

## Consequences

- `:StrdlMixer`, `:StrdlMixerBus`, `strdl.apply_effect` and scaffolds show
  live `slider(...)` bars by default; `:StrdlMixer <preset> static` and
  `:StrdlEffect <chain> static` remain available for fixed numeric values.
  ADR-0100 raises the editor and runtime slider caps to 128 to cover large
  default-slider mixers.
- `tests/unit/slider_spec.lua` reads extmarks via a full-buffer query and row
  filter, avoiding a row-range extmark lookup failure seen on Neovim 0.13.0
  after a namespace clear and line edit.
