# Mixer performance walk (manual)

**Status:** Opt-in operator procedure for the single-bus mixer performance fix.
It is **not** a gate: `tests/run.sh`, `make check`, `make verify` and CI never
open Neovim or play audio. Deterministic catalog checks live in
[`tests/helper/mixer-perf-wizard.test.mjs`](../tests/helper/mixer-perf-wizard.test.mjs).
This document owns tiers, prerequisites, response protocol, result contract
and triage. Human verdicts are recorded locally by the person running the walk.

## 1. Purpose

The default `studio` mixer previously sent each section to two effect buses
via three stacked stems (dry + delay + hall), evaluating every source pattern
three times. With `runtime.audio.max_polyphony = 16`, dense chorus sections
had voices forcibly culled and audible lag; the `roomsize` slider also
regenerated the stereo convolver impulse response on every step. The default
now uses one shared `fx` bus with a combined `studio` chain and fixed
`roomsize(4)`, and multi-bus presets give extra buses their own orbits
(ADR-0094 amendment). This walk proves the human-visible boundaries a
deterministic test cannot: steady audio timing, smooth slider sweeps,
independent effect buses and clean recovery under rapid mixer churn.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline smoothness | 2 | single-bus shape, dry comparison, whole-buffer playback |
| T2 | interactive controls | 4 | stem and bus sweeps, orbit separation, variant swap |
| STRESS | full arrangement and churn | 2 | all-layer house sketch, rapid preset and bus edits |

Total: **8 cases**. Complexity increases strictly across the catalog; do not
skip ahead: baseline timing is easier to judge before tuning sliders or
churning presets.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+, audio output available, and a local Chromium discoverable by
   `scripts/chromium-env.sh` (or `CHROMIUM_PATH` set).
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. The controlled session grants audio consent by default; `:StrdlEval buffer`
   starts a set. With `--no-launch`, grant consent with `:StrdlEnableAudio`.
4. Set `runtime.audio.max_polyphony` to 64 in the sidebar and reconnect if
   dense sections still chop; reconnect is required for audio config changes.

## 4. Procedure

```sh
make mixer-perf-wizard
make mixer-perf-wizard ARGS="--only MP001 --run"
make mixer-perf-wizard ARGS="--tier T2"
make mixer-perf-wizard ARGS="--resume"
node scripts/mixer-perf-wizard.mjs --list
```

Each case writes a temporary `.strudel` fixture containing numbered steps,
the expected check and a repeatable `--only` command. Case details print
before Neovim opens and again after it closes, because an alternate screen
can erase the first print.

In the controlled session:

- `:StrdlMixer [preset|off|toggle] [static|sliders]` applies, refreshes,
  toggles or removes one marker-delimited mixer block;
- `:StrdlMixerBus [effect]` adds a vetted effect bus on its own orbit;
- `:StrdlEnableAudio` grants per-session audio consent;
- `:StrdlEval buffer`, `:StrdlHush` and `u` evaluate, stop and undo;
- `:StrdlPerf` inspects evaluation and frame counters;
- `:q` returns to the wizard so you can record a verdict.

## 5. Response protocol

- `[p]ass` — the check passed as written.
- `[f]ail` — audible chop, progressive lag, slider stall, doubled dry or
  eval error; a short reason is requested.
- `[s]kip` — an environment limit such as missing audio output.
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

## 6. Result contract

Each response appends one JSON line to
`tests/fixtures/mixer-perf-wizard/results/<timestamp>.jsonl` (or `--results`)
carrying `version` (`strdl/mixer-perf-wizard/1`), ISO-8601 `at`, `case_id`,
`title`, `tier`, `status`, and optional `note`.

## 7. Triage

- **Chop in dense chorus** — check the single-bus block for one send per
  section, then raise `runtime.audio.max_polyphony` to 64 and reconnect.
- **Stall while sweeping bus sliders** — confirm the chain ends in static
  `roomsize(4)`; a `roomsize(slider(...))` regenerates the reverb impulse
  response on every step.
- **Effect parameters fighting** — confirm multi-bus chains carry
  `.orbit(id)` for buses 2..N; shared orbits overwrite delay and reverb
  controls.
- **Doubled dry or stale buses** — inspect `build_block` and dry compensation
  in `lua/strdl/mixer.lua`, then run `make real-mixer`.
- **Eval error** — record the chain and bus count; `make real-mixer` and
  `make real-scaffold` check the same shapes in headless Chromium.
- **Audio unavailable** — record `skip`; deterministic checks still cover
  generation and evaluation without consent.
