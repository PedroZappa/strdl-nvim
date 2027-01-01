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

The pinned `@strudel/web` bundle
(`runtime-helper/public/vendor/@strudel/web/dist/index.js`) and offline
reference (`lua/strdl/data/reference.json`) establish:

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

## Amendment (2026-12-31): single-bus default and orbit separation

### Problem

The original claim of "minimal DSP duplication" conflated shared *effect
processing* with shared *source synthesis*. In the pinned runtime, `bus` is a
single numeric control per hap, and each `<var>.bus(id)` stem re-evaluates the
whole pattern (`superdough.mjs:972-976`, `@strudel/core/controls.mjs:80-91`).
The default two-bus `studio` preset therefore evaluated every section three
times (dry + delay send + hall send): a 16-cycle `arrange` produced 603 haps
instead of 204 without the mixer, with 63 haps in one chorus cycle against
`runtime.audio.max_polyphony = 16`. Both bus receivers also defaulted to
orbit 1, so their delay and reverb controls overwrote each other, and the
`space` chain's `roomsize(slider(...))` regenerated the stereo convolver
impulse response (up to 15 seconds of audio) on every slider step
(`superdoughoutput.mjs:69-93`, `reverb.mjs:26-56`).

### Decision

1. `BUILTIN.studio` now declares one shared `fx` bus with a new vetted
   `studio` chain (`.delay(...).delayfeedback(...).room(...).roomsize(4)`),
   combining the previous delay and hall character with a fixed reverb size.
   Total send levels per section are unchanged (0.35 / 0.4 / 0.55 / 0.35), so
   dry compensation and mix balance stay the same. Default generated sections
   evaluate twice (dry + send), not three times: 402 haps over the same
   16-cycle arrange.
2. `space`'s slider variant keeps `roomsize(4)` fixed so tuning `room` or
   `delay` never regenerates the impulse response.
3. Multi-bus presets (JSON files and `:StrdlMixerBus`) remain supported and
   now emit `.orbit(index)` on buses 2..N so each bus owns independent delay
   and reverb nodes. Their per-instrument send stems still multiply source
   evaluation by `(1 + number of active sends)`; this cost is opt-in.

### Alternatives considered

- **Serial bus chaining** (bus 1 chain feeding bus 2) would also cap source
  evaluation at 2x for multi-bus presets, but changes `:StrdlMixerBus` from
  parallel independent sends to a serial effect chain and invalidates its
  documented dry-compensation contract. Rejected for this change.
- **Removing bus sends entirely** would restore 1x evaluation but drop shared
  send sliders; available to operators as `:StrdlMixer off`.

### Consequences

Generated scaffolds and default mixer blocks are five lines shorter (52 vs 57
lines), expose 12 sliders instead of 18, and no longer include a `roomsize`
slider. Existing buffers with older marker blocks remain valid; refreshing
them regenerates the new single-bus block.
