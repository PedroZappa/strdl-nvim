# Global mixer walk (manual)

**Status:** Opt-in operator procedure for `:StrdlMixer` and `<leader>sP`. It is
**not** a gate: `tests/run.sh`, `make check`, `make verify` and CI never open
Neovim or play audio. Deterministic catalog checks live in
[`tests/helper/mixer-wizard.test.mjs`](../tests/helper/mixer-wizard.test.mjs),
and `make real-mixer` verifies bus shapes and generated presets in the pinned
headless engine. Human verdicts are recorded locally by the person running the
walk. The opt-in `make mixer-variant-wizard` walk covers
`:StrdlMixer <preset> toggle`, value carry, edge cases and stress; see
[`docs/MIXER_VARIANT_MANUAL.md`](MIXER_VARIANT_MANUAL.md).

## 1. Purpose

`:StrdlMixer [preset|off|toggle] [static|sliders|toggle]` applies an opt-in
global mixer preset declaring named effect buses and independent
per-instrument send levels, using the pinned Strudel `bus`, `busgain`, `dry`
and `s("bus")` controls (ADR-0094, ADR-0095). `<preset> toggle` switches the
preset's sliders/static variant while keeping the last tuned value in the
parent method; bare `toggle` and `off` remember the active preset, variant
and live bus slider values; no preset name refreshes an active block or
restores that memory. Tuned stem and bus slider values also carry when
switching directly between `static` and `sliders` in the current buffer
(R-148, ADR-0102); static chain gains stay within the vetted slider bounds.
Every successful `:StrdlMixer` edit rewrites the buffer and evaluates it.
Generated
literals use six decimal places, so off-step values can drift by at most
1e-6 across a variant round trip. Stable slider-id extmarks keep each
parameter's identity across variant and preset switches. Arrange
entries route through generated mix stacks, and each send stem and bus chain
carries an effect-name virtual-text label. The default `studio` preset uses
one shared `fx` bus with a combined `studio` delay-and-hall chain and fixed
`roomsize(4)`, so each section evaluates twice (dry + send) rather than once
per extra bus; added or JSON-declared buses receive their own `.orbit(id)` so
their delay and reverb controls stay independent (ADR-0094 amendment).
This walk covers generated bus code, dry compensation, preset swap,
off/undo, bounded project JSON presets, default sliders with explicit
`static` opt-out and shared bus playback.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | apply and inspect | 2 | studio block, dry stems and send levels |
| T2 | swap and extend | 10 | preset swap, off/undo, JSON, toggle memory, send sliders, added buses, bus colours, default sliders, variant value memory |
| STRESS | play shared buses | 1 | audible shared sends across sequenced sections |

Total: **13 cases**. Complexity increases strictly across the catalog; do not
skip ahead: send geometry is easier to judge once the default slider block is
solid.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+, audio output available, and a local Chromium discoverable by
   `scripts/chromium-env.sh` (or `CHROMIUM_PATH` set).
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. The controlled session grants audio consent by default; `:StrdlEval buffer`
   starts a set. With `--no-launch`, grant consent with `:StrdlEnableAudio`.

## 4. Procedure

```sh
make mixer-wizard
make mixer-wizard ARGS="--only MX001 --run"
make mixer-wizard ARGS="--only MX009-bus-slider-colors --run"
make mixer-wizard ARGS="--only MX010-default-sliders --run"
make mixer-wizard ARGS="--only MX011-default-json-sliders --run"
make mixer-wizard ARGS="--only MX012-variant-value-memory --run"
make mixer-wizard ARGS="--tier T2"
make mixer-wizard ARGS="--resume"
node scripts/mixer-wizard.mjs --list
```

Each case writes a temporary `.strudel` fixture containing the numbered steps,
the expected check and a repeatable `--only` command. Case details print before
Neovim opens and again after it closes, because an alternate screen can erase
the first print.

In the controlled session:

- `:StrdlMixer [preset|off|toggle] [static|sliders|toggle]` or `<leader>sP`
  applies, refreshes, toggles, swaps or removes one marker-delimited mixer
  block; `<preset> toggle` toggles the sliders/static variant, preserving the
  last tuned value in the parent method;
- `<Tab>` completion lists built-in presets (`dry`, `studio`, `warm`), `off`
  and `toggle`, then `static`, `sliders` or `toggle` for the second argument
  (`sliders` is the default, ADR-0099);
- `:StrdlMixerBus [effect]` adds a vetted effect bus wired to every track at
  0.25 with dry compensation; no argument opens the fuzzy effect picker;
  under `sliders`, its chain and send bars use that effect's dedicated
  `StrdlSlider<Effect>` colour; distortion and modulation chains (`acid`,
  `lofi`, `pulse`, `tape`) share the purple `Statement` link while dry-stem
  `.gain(...)` bars use `StrdlSliderWarm` (ADR-0096/0097);
- `:StrdlEval buffer`, `:StrdlHush` and `u` evaluate, stop and undo;
- `:q` returns to the wizard so you can record a verdict.

## 5. Response protocol

- `[p]ass` — the check passed as written.
- `[f]ail` — wrong bus id, doubled dry level, stale block or eval error; a
  short reason is requested.
- `[s]kip` — an environment limit such as missing audio output.
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

## 6. Result contract

Each response appends one JSON line to
`tests/fixtures/mixer-wizard/results/<timestamp>.jsonl` (or `--results`)
carrying `version` (`strdl/mixer-wizard/1`), ISO-8601 `at`, `case_id`,
`title`, `tier`, `status`, and optional `note`.

## 7. Triage

- **Wrong bus or doubled dry** — inspect `build_block` and `dry` compensation
  in `lua/strdl/mixer.lua`; pinned bus ids are numeric.
- **Invalid project preset** — check `M.validate_preset` and the 64 KiB / 16
  preset / 16 bus / 128 send caps; chains must resolve through `strdl.effects`.
- **Scaffold rejected** — check `valid_mixer_block` in `lua/strdl/scaffold.lua`;
  generator-created scaffolds already embed the `studio` mixer block and
  `<section>Mix` arrange entries (`mixer = 'off'` opts out).
- **Audio or eval error** — record the chain and bus count; `make real-mixer`
  checks the same shapes in headless Chromium.
