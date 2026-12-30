# ADR-0094: Global mixer presets over upstream Strudel buses

- **Status:** Accepted (2026-12-30, operator approval following R-147).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0070](0070-editor-slider-controls.md)
  (editor slider controls), [ADR-0089](0089-formatted-effect-preview.md)
  (formatted effect preview), R-147 in `docs/ROADMAP.md`.

## Context

`:StrdlEffect` attaches one vetted chain to one instrument binding via its own
reassignment line. R-147 asks for an opt-in, extensible global mixer preset
declaring named shared effect buses and independent per-instrument send levels,
including zero (dry), while keeping the single-instrument chain workflow
intact and never exposing arbitrary user code.

## Authoritative runtime evidence

The pinned `@strudel/web` bundle (`runtime-helper/public/vendor/@strudel/web/dist/index.js`)
and offline reference (`lua/strdl/data/reference.json`) establish:

- `Pattern#bus(number)` sends a pattern to `getBus(id)` with gain from
  `Pattern#busgain(number)` (`postgain multiplier prior to sending`).
- `Pattern#dry(0)` zeroes the pattern's direct destination path while leaving
  the bus send intact, preventing doubled dry signal.
- The `bus` synth reads `t.n` to tap a bus, so `s("bus").n(id)<chain>` plays
  one shared bus through a single effect chain.
- Bus ids are numeric in this pin: `.bus("hall")` and `s("bus", { n: 1 })`
  both failed with `u.set is not a function` in headless Chromium. `s("bus")`
  without `.n()` defaults to bus `0`.
- The opt-in real-engine probe `tests/integration/real_mixer.mjs` passed three
  candidate shapes (two sends to one bus, two buses with vetted chains, one
  instrument sending to two buses via distinct stems) with 12/16/16 pattern
  events and zero eval errors.

## Options

1. **Upstream bus routing (chosen).** Preset bus names map to numeric bus ids;
   each instrument's send becomes `<var>.bus(id).busgain(level).dry(0)` plus a
   dry-compensated stem `<var>.gain(1 - sum(sends))`; each bus renders once via
   `s("bus").n(id)<vetted chain>`. Minimal DSP duplication and true shared
   effect processing.
2. **Parallel stem composition.** `stack(...)` of processed per-instrument
   stems with explicit dry gain. No bus API dependency, but duplicates DSP and
   changes phase/timing. **Rejected** in favour of upstream routing.
3. **Hybrid gain-based dry/wet split.** More generated code for the same
   routing result. **Rejected.**

## Config and extension contract

- Additive `effects.mixer = { enable = false, preset = 'studio', file =
  '.strdl/mixer.json' }`; `config_version = 1`, `strdl/1` and all pins stay
  unchanged. Default disabled so existing buffers and evaluations are untouched.
- Named presets are built into `lua/strdl/mixer.lua` and can be extended or
  overridden by a strictly validated JSON file at `effects.mixer.file`:
  `{ "presets": { "<name>": { "buses": [ { "name", "chain", "variant"? } ],
  "sends": { "<instrument>": { "<bus>": <0..1> } } } } }`.
- Chain names resolve only through `strdl.effects.LIBRARY`; no arbitrary code,
  paths or audio nodes from the JSON file. Bounded caps on buses, instruments,
  sends, names and file size.
- `:StrdlMixer [preset|off|toggle] [static|sliders]` applies, refreshes,
  toggles, swaps or removes one marker-delimited mixer block in a single undo
  step, leaving existing effect lines intact. A nil preset name refreshes the
  active block's preset and variant so added or deleted instruments are
  reflected; generated send stems follow buffer declaration order, and the
  optional variant selects static or slider bus chains as with `:StrdlEffect`.
  ADR-0095 amends arrange wiring, send labels, virtual slider rows and toggle
  memory.

## Consequences

- Presets share buses across instruments with independent send levels, and a
  send of zero leaves the instrument dry.
- Because the pinned bus control is numeric, preset bus names are editor-side
  aliases mapped to bus ids `1..N`; bus `0` remains the upstream default.
- Multi-send instruments generate one send stem per bus plus a dry stem; the
  generated code stays readable and bounded.
