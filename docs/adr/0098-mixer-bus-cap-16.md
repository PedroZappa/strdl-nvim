# ADR-0098: Raise the global mixer bus cap to sixteen

- **Status:** Accepted (2026-12-30, operator request).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0094](0094-mixer-presets-and-buses.md) (global mixer
  presets), [ADR-0095](0095-mixer-slider-layout-and-toggle.md) (slider layout
  and toggle memory), [ADR-0096](0096-mixer-bus-slider-colors.md) (bus colours).

## Context

ADR-0094 set editor-side bounds on generated mixer code, including
`MAX_BUSES = 4` and `MAX_SENDS = 32`. Inspection of the pinned `@strudel/web`
bundle shows upstream `getBus(id)` lazily allocates buses in a plain object
with no count or id-range cap; the only upstream constraint is that bus ids
are numeric in this pin. The four-bus limit was therefore a plugin-side bound,
not an upstream requirement, and prevented larger vetted mixer setups.

## Options

1. **Raise `MAX_BUSES` to 16 and widen the coupled send and block bounds.**
   Chosen: keeps generated code and JSON presets bounded while allowing
   sixteen shared effect buses.
2. **Remove the bus cap entirely.** **Rejected:** unbounded presets could
   generate arbitrarily large mixer blocks and slider extmarks.
3. **Make the cap user-configurable.** **Rejected:** adds config surface and
   validation cases without a demonstrated need.

## Decision and implementation

- `lua/strdl/mixer.lua`: `MAX_BUSES = 16`, `MAX_SENDS = 128`
  (`MAX_INSTRUMENTS * MAX_BUSES`) and `MAX_BLOCK_LINES = 192` (worst-case
  generated block is 178 lines: 8 strips x (3 + 1 dry + 16 sends), plus 16
  bus chains and two markers).
- `lua/strdl/scaffold.lua`: `valid_mixer_block` reads `MAX_BLOCK_LINES` from
  `strdl.mixer` instead of hardcoding 48; `MAX_LINES = 256` and
  `MAX_BYTES = 32768` so `scaffold.validate` accepts sixteen-bus buffers.
- Vetted chain names, numeric bus ids `1..16`, dry compensation, slider
  colour links and toggle memory are unchanged. ADR-0095's `MAX_BUSES = 4`
  clause is superseded by this decision.

## Consequences

- `:StrdlMixerBus` and `.strdl/mixer.json` accept up to sixteen buses; the
  seventeenth is rejected with `mixer bus cap reached (16)` or
  `mixer buses must have 0 to 16 entries`.
- Generated blocks remain bounded and validated by `strdl.scaffold.validate`,
  with regression coverage at the sixteen/seventeen boundary. ADR-0100 raises
  the editor and runtime slider caps to 128 so large slider mixers stay live.
