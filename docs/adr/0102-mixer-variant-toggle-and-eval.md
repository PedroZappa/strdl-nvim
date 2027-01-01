# ADR-0102: Mixer preset variant toggle and command evaluation

- **Status:** Accepted (2026-12-31, operator decision).
- **Date:** 2026-12-31
- **Relates to:** [ADR-0094](0094-mixer-presets-and-buses.md),
  [ADR-0095](0095-mixer-slider-layout-and-toggle.md),
  [ADR-0099](0099-default-slider-presets.md).

## Context

`:StrdlMixer studio toggle` was rejected as an invalid variant, so an operator
could not toggle a named preset's sliders from the command line. Bare
`:StrdlMixer toggle` removed or restored the whole mixer block without
switching variants, and no `:StrdlMixer` edit evaluated the rewritten buffer,
so the audible result did not follow the command. R-148 already carried tuned
slider values across explicit `static`/`sliders` switches via stable slider-id
extmarks, but a hand-edited static parent-method literal was not captured as
the starting value for sliders.

## Options

1. **Make `<preset> toggle` switch only the variant, and evaluate after every
   successful `:StrdlMixer` edit.** Chosen: keeps bare `toggle` / `off`
   memory semantics intact, gives the command an immediate audible result, and
   reads the last live slider value (or the parent method's static literal) so
   tuning is not lost when switching forms.
2. **Overload bare `toggle` to switch sliders.** Rejected: breaks the documented
   block removal/restore memory contract and the existing operator walk.
3. **Evaluate inside `strdl.mixer.apply`.** Rejected: the core generator is a
   pure buffer edit and must stay testable and usable without a runtime.

## Decision and implementation

- `lua/strdl/mixer.lua`: `M.toggle_variant(bufnr, name, opts)` computes the
  opposite of the active or remembered variant and calls `M.apply` with
  `capture_literals = true`. `capture_slider_values` reads numeric literals
  inside each parent method only when that flag is set (so `:StrdlMixerBus`
  dry compensation is never frozen from an older block), then overrides them
  with live tuned slider values. `M.apply` returns the rendered `variant`.
- `lua/strdl/api.lua`: `M.mixer_toggle_variant(name)` proxies the core toggle;
  `strdl.init.lua` re-exports it.
- `lua/strdl/commands.lua`: `:StrdlMixer <preset> toggle` dispatches to
  `api.mixer_toggle_variant`, bare `toggle` still dispatches to
  `api.mixer_toggle`, and every successful edit calls
  `api.eval({ scope = 'buffer', bufnr = current })`. Second-argument
  completion offers `static`, `sliders` and `toggle`.
- Regression specs cover tuned live values and hand-edited static literals
  across variant toggles, command dispatch, evaluation and completion.
- The opt-in `make mixer-variant-wizard` walk (`docs/MIXER_VARIANT_MANUAL.md`)
  adds thirteen escalating human cases from baseline toggles through edge
  cases and stress; it never gates CI.

## Consequences

- `:StrdlMixer studio toggle` now switches the studio block between slider
  calls and fixed literals in the parent methods, preserving the last tuned
  value, rewriting the buffer and evaluating it.
- Bare `:StrdlMixer toggle` and `:StrdlMixer off` keep their existing
  remove/restore memory contract and now also evaluate the buffer.
- The `strdl.mixer` core and `strdl.mixer*` API functions remain pure buffer
  edits; evaluation happens only in the user-command layer, so headless
  deterministic tests never require a runtime session.
