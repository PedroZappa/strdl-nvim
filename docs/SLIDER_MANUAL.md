# Live slider control walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns tiers, prerequisites, response protocol, result contract and
triage. It is **not** a required gate: `tests/run.sh`, `make check`,
`make verify` and CI never run the wizard. Deterministic structure checks live
in `tests/helper/slider-wizard.test.mjs`.

## Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | deterministic gate, `:StrdlSlider` toggle, `:checkhealth strdl` |
| T2 | single slider | 3 | defaults, `<Right>`/`<Left>`, step/clamping, custom range |
| T3 | composition | 3 | two independent sliders, visual coexistence, comment/string masking |
| T4 | lifecycle and refinements | 7 | text refresh, nearest column, opt-in mouse drag, disable/re-eval |
| STRESS | stress | 1 | 20+ rapid adjustments with repeated evaluation |

Total: **14 cases**, complexity 1–14. Tiers escalate in order; an early failure
makes later results hard to interpret. Do not skip ahead.

## Prerequisites (explicit, one-time)

1. Run `:StrdlBootstrap` once and make a local Chromium available; clear any
   `:checkhealth strdl` WARN before starting.
2. Use Neovim 0.13+ with `vim.ui.img` and a Kitty-protocol terminal for the
   visual coexistence case (SL007). In tmux, `set -g allow-passthrough on` and
   `set -g focus-events on`.
3. Audio output is needed for audible gain/cutoff checks; a missing audio
   device is an environment `skip`, not a plugin failure.

## Procedure

From the repository root:

```sh
make slider-wizard
```

or directly:

```sh
node scripts/slider-wizard.mjs --run
```

Useful flags:

```sh
node scripts/slider-wizard.mjs --list
make slider-wizard ARGS='--only SL003 --resume'
node scripts/slider-wizard.mjs --tier T2 --run
node scripts/slider-wizard.mjs --no-launch --results /tmp/opencode/sl.json --run
```

`--run` requires a TTY. `--no-launch` repeats case details without launching
Neovim. Through Make, pass wizard flags in `ARGS='...'`; a trailing flag after
the target is parsed by `make` itself and never reaches the wizard.

SL001 runs its shell command with inherited output; SL002–SL014 open an
isolated dev session on the generated `.strudel` fixture with
`STRDL_SESSION_FILE` and `STRDL_ROOT`. SL011 also sets
`STRDL_SESSION_SLIDER_MOUSE=1` to make mouse dragging explicit for that
session (mouse dragging is now enabled by default; ADR-0088). Case details
print before and after each launch because Neovim's
alternate screen can erase the first print. Per ADR-0079, slider arguments in
source stay fixed while the extmark bar, audio and full-window visuals share
the live session value; saving never mutates the buffer.

## Response protocol

At each case: `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`.
Failures and skips ask for a short reason; `q` stops early and keeps results
already recorded.

## Result contract

Verdicts append one JSON line per case under
`tests/fixtures/slider-wizard/results/<timestamp>.jsonl` (or `--results`):

```json
{"version":"strdl/slider-wizard/1","at":"2026-12-23T00:00:00.000Z","case_id":"SL003-single-defaults","status":"pass"}
```

`--resume` reads the latest log (or `--results`) and skips ids with
`status: "pass"`. Logs are local operator evidence and never gate CI.

## Triage

| Observation | Likely cause | Action |
| --- | --- | --- |
| No extmark bar on a `slider(...)` line | slider controls disabled, wrong filetype, or call in comment/string | Check `:StrdlSlider`, `visual.slider.enable`, `:checkhealth strdl` |
| Bar changes but audio/gain does not | runtime not ready, no consent, or `slider.set` rejected | Confirm `:StrdlGo` readiness; check `:StrdlLogs` for `slider_not_found` or `Provider has no slider.set` |
| `Provider has no slider.set` | session control dispatch called with a dotted protocol name instead of a provider method | Fixed: `Session:set_slider()` uses the `set_slider` provider method with positional args |
| Gain changes but a full-window visual (for example `.pianoroll()`) does not respond | widget-capture patterns used unreleased raw `slider()` calls | Fixed: widget patterns are captured from slider-rewritten code and read live `sliderValues` |
| Live slider value resets to the buffer default on re-eval | `sliderWithID` re-registers the initial value during evaluation | Fixed: unchanged slider calls restore their live value after re-eval; editing the initial value still wins |
| First slider line is silent with `note("bd sd")` | `bd`/`sd` are sample names, not pitch names; Strudel reports `not a note: "bd"` | Fixed SL006 fixture to `s("bd sd")` |
| No sidebar reference entry when hovering `slider()` | upstream CodeMirror widget helper is not in the offline Atlas reference dataset | Expected; hover reference covers Atlas patterns only |
| `eval error` on the comment/string masking case | double-quoted `a.slider(0.3)` is parsed as Strudel mini notation | Fixed SL008 fixture to use a single-quoted JS string |
| Edited source value does not update bar or audio | refresh preserved a stale live value across source edits | Fixed: `M.refresh()` adopts edited source values and forwards them via `slider.set` |
| Mouse drag only works inside `slider()` call text | hit region was derived from `slider.col` instead of the EOL extmark bar | Fixed: drag targets the virtual-text bar at end of line; clicks elsewhere pass through |
| Arrow keys do not adjust slider | cursor is not on the slider line or slider UI is disabled | Move cursor onto the line, run `:StrdlSlider` |
| Buffer text changes during adjustment | unexpected editor plugin or mapping | `fail` with exact steps; the plugin must not mutate buffer text |
| Duplicate or stale bars after re-eval | refresh/cleanup regression | `fail` with exact command sequence |
