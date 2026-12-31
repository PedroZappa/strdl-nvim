# ADR-0095: Aligned virtual slider rows, mixer send labels and toggle memory

- **Status:** Accepted (2026-12-30, operator decision).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md)
  (editor slider controls), [ADR-0090](0090-named-shared-line-sliders.md)
  (named shared-line bars), [ADR-0091](0091-dot-aligned-slider-drag.md)
  (dot-aligned drag), [ADR-0094](0094-mixer-presets-and-buses.md)
  (global mixer presets).

## Context

Mixer bus chains with slider variants are long (one line can exceed 110
columns before virtual bars are appended), so EOL virtual text pushed later
bars off screen and only the first slider's mouse control lined up with its
bar. Instrument send stems also gave no indication of which shared effect bus
they fed, and `:StrdlMixer off` discarded the active preset, variant and tuned
bus slider values.

## Options

1. **Keep EOL bars for every slider line.** **Rejected:** long bus chains hid
   later bars and their mouse hit regions.
2. **Render one aligned virtual row below lines whose EOL bars would exceed 80
   display columns, dropping the effect-name prefix on those rows.**
   Chosen. Short lines keep ADR-0090 named EOL bars and ADR-0091 drag math;
   each long line gets one virtual row below it with every bar padded to the
   display column of its enclosing effect method name (falling back to the
   `slider(...)` call), so the source column names the effect and bars stay
   within the window.
3. **One virtual row per slider call.** **Rejected:** stacked three rows under
   each bus chain and duplicated vertical space.

For mixer send stems, options were (a) no label, (b) an EOL virtual-text label
naming the vetted effect chain on the target bus, chosen, and (c) editing the
source line, rejected because buffer text stays untouched.

For removal, options were (a) replace `off` with a stateless toggle, rejected
for compatibility, and (b) add `toggle` while keeping `off`, both remembering
the preset, variant and live bus slider values per buffer, chosen.

For arranged buffers, top-level `<instrument>.gain(...)` and
`<instrument>.bus(...)` stems played every instrument immediately in addition
to `arrange(...)`. Options were (a) leave them top-level and warn, rejected,
(b) inline send stems into arrange section expressions, rejected for dense
lines, and (c) define `const <instrument>Mix = stack(...)` inside the mixer
block and rewrite `arrange` section entries to reference those mix patterns,
chosen.

## Decision and implementation

- `lua/strdl/slider.lua` computes EOL bar width per row and switches to
  `render_below_line` when `eol + eol_total > 80`. That helper creates one
  extmark with `virt_lines` below the row, padding unnamed bars to each
  `slider(` display column and starting a further virtual row only when bars
  would overlap. `M.set_value` rebuilds the shared row so live updates keep
  alignment; `M.hit_test_bar` uses `v:virtnum` so EOL bars respond only on real
  lines and virtual-row bars respond only on the exact virtual row where they
  render (`pos.line` maps a below-line virtual row to its definition line), and
  `mouse_display_col` clamps `pos.line` to the buffer's line count.
- `lua/strdl/mixer_virtual.lua` maps numeric bus ids in the active mixer block
  to vetted effect chain names via `strdl.effects.effect_of` and places one
  `StrdlMixerEffect` EOL virtual-text label on each instrument send stem.
  Extmarks refresh on edits and clear when the block is removed.
- `lua/strdl/slider.lua` appends the same vetted effect name as
  `StrdlMixerEffect` virtual text after the last slider widget on each
  `s("bus").n(id)` chain: at EOL when it fits the 80-column budget and
  otherwise at the end of the extra virtual row. Live `set_value` updates keep
  the label, and removing the mixer clears it.
- `lua/strdl/mixer.lua` generates `const <instrument>Mix = stack(...)` per sent
  instrument and rewrites `arrange` section entries to those names, joining the
  block and arrange edits into one undo step with `undojoin`. `off` and toggle
  restore the original arrange lines; `scaffold.validate` accepts declared
  `<section>Mix` references. `strdl.scaffold.generate` calls
  `strdl.mixer.generate` to embed the built-in `studio` mixer in generated
  scaffolds by default (`mixer = 'off'` opts out), and `arrange_sections` maps
  `<section>Mix` tokens back to canonical section names for notices, the HUD
  and statuslines.
- Every audio instrument (preferring names referenced by `arrange`, plus
  declared bindings with a pattern initializer for non-arranged buffers) gets
  a `const <name>Mix = stack(...)` strip; unsent instruments receive a
  dry-only `.gain(1)` stem so all arranged sections route consistently.
- `:StrdlMixerBus [effect]` / `strdl.mixer_bus()` adds a vetted effect chain
  as a bus appended to the active preset (creating default `studio` first),
  wired to every audio instrument at `0.25` with dry compensation. With no
  argument it opens the fuzzy `strdl.effects` picker. Added buses live in
  buffer memory across refresh, swap and toggle, bounded by `MAX_BUSES = 4`.
- Under the `sliders` variant, `lua/strdl/mixer.lua` replaces dry stem gain and
  send `busgain` levels with bounded `slider(value, 0, 1, 0.05)` calls while
  keeping `.dry(0)` fixed on send stems; `scaffold.valid_mixer_block` accepts
  both numeric and slider forms. Toggle memory keys slider values by dry stem,
  send stem or bus chain plus ordinal.
- `lua/strdl/mixer.lua` records `{ preset, variant, values }` in
  `vim.b[bufnr].strdl_mixer_memory` when a block is applied or removed. Slider
  values are keyed by `dry:<instrument>`, `send:<instrument>:<bus_id>` or
  `bus:<bus_id>` plus the slider ordinal so they survive edits above the block.
  `:StrdlMixer toggle` / `strdl.mixer_toggle()` removes the active block
  and reapplies the remembered setting on the next call; `off` remains an
  explicit removal that also remembers the setting, and no-arg `:StrdlMixer`
  restores it when no block is active.

## Consequences

- Long effect and mixer slider lines keep all controls visible and individually
  draggable; short lines retain named EOL bars.
- Each instrument's send stem names the effect chain it controls without
  mutating source text, and each bus chain names its effect after the last
  slider widget, on EOL or at the end of the extra virtual row.
- Toggling a mixer off and on preserves the chosen preset, static/sliders
  variant and tuned bus slider values within the buffer; memory is not written
  to disk and is discarded when the buffer is wiped.
